@echo off
rem Start Ollama + Open WebUI (after install.cmd has been run once).
setlocal
cd /d "%~dp0"

findstr /b "COMPOSE_FILE=" .env >nul 2>&1
if errorlevel 1 (
    echo .env is missing or out of date. Run install.cmd first.
    pause
    exit /b 1
)
set WSL_UTF8=1
wsl -l -q | findstr /x /c:"OllamaStack" >nul 2>&1
if errorlevel 1 (
    echo The OllamaStack WSL environment is missing. Run install.cmd first.
    pause
    exit /b 1
)

for /f "tokens=2 delims==" %%p in ('findstr /b "WEBUI_PORT=" .env') do set WEBUI_PORT=%%p
for /f "tokens=2 delims==" %%p in ('findstr /b "HTTPS_MODE=" .env') do set HTTPS_MODE=%%p
for /f "tokens=2 delims==" %%p in ('findstr /b "HTTPS_DOMAIN=" .env') do set HTTPS_DOMAIN=%%p
for /f "tokens=2 delims==" %%p in ('findstr /b "HTTPS_PORT=" .env') do set HTTPS_PORT=%%p
if not defined WEBUI_PORT set WEBUI_PORT=3000
set PORT_SUFFIX=
if defined HTTPS_PORT if not "%HTTPS_PORT%"=="443" set PORT_SUFFIX=:%HTTPS_PORT%
set URL=https://localhost%PORT_SUFFIX%
if "%HTTPS_MODE%"=="off" set URL=http://localhost:%WEBUI_PORT%
if not defined HTTPS_MODE set URL=http://localhost:%WEBUI_PORT%
set PROBE=https://127.0.0.1%PORT_SUFFIX%
if "%HTTPS_MODE%"=="off" set PROBE=http://127.0.0.1:%WEBUI_PORT%
if not defined HTTPS_MODE set PROBE=http://127.0.0.1:%WEBUI_PORT%
if "%HTTPS_MODE%"=="letsencrypt" set URL=https://%HTTPS_DOMAIN%%PORT_SUFFIX%

curl.exe -skf -o NUL -m 3 "%PROBE%/health" >nul 2>&1
if not errorlevel 1 (
    echo Already running: %URL%
    timeout /t 5 >nul
    exit /b 0
)

echo Starting...
powershell -NoProfile -Command "Start-Process wsl.exe -ArgumentList '-d OllamaStack -u root --cd \"%~dp0.\" --exec /bin/bash scripts/stack-run.sh' -WindowStyle Hidden"

rem Wait up to 3 minutes (by the clock) for the portal to answer.
powershell -NoProfile -Command "$sw=[Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt 180) { $c = curl.exe -sk -o NUL -w '%%{http_code}' -m 3 '%PROBE%/health' 2>$null; if ($c -eq '200') { exit 0 }; Start-Sleep 3 }; exit 1"
if not errorlevel 1 goto running

echo.
echo Did not come up within 3 minutes. Current state:
echo.
wsl -d OllamaStack -u root -- systemctl is-active docker
wsl -d OllamaStack -u root -- /usr/local/bin/docker ps -a --format "table {{.Names}}\t{{.Status}}"
echo.
echo Logs: wsl -d OllamaStack -u root -- docker logs --tail 40 open-webui
echo If it stays stuck: shutdown.cmd, then start.cmd again.
pause
exit /b 1

:running
echo.
echo Running. Open WebUI: %URL%
timeout /t 5 >nul
