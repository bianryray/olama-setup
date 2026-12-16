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

docker info >nul 2>&1
if not errorlevel 1 goto running
echo Starting Docker Desktop...
start "" "%ProgramFiles%\Docker\Docker\Docker Desktop.exe"
set /a tries=0
:wait
timeout /t 5 /nobreak >nul
docker info >nul 2>&1
if not errorlevel 1 goto running
set /a tries+=1
if %tries% lss 36 goto wait
echo Docker Desktop did not start within 3 minutes. Start it manually and try again.
pause
exit /b 1

:running
docker compose up -d
if errorlevel 1 (
    echo.
    echo Failed to start. See the error above.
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
if "%HTTPS_MODE%"=="letsencrypt" set URL=https://%HTTPS_DOMAIN%%PORT_SUFFIX%
echo.
echo Running. Open WebUI: %URL%
timeout /t 5 >nul
