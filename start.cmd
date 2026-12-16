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
if not defined WEBUI_PORT set WEBUI_PORT=3000
echo.
echo Running. Open WebUI: http://localhost:%WEBUI_PORT%
timeout /t 5 >nul
