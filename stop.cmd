@echo off
rem Stop Ollama + Open WebUI. Models, accounts and chats are kept.
setlocal
cd /d "%~dp0"
docker compose stop
echo.
echo Stopped. Run start.cmd to start again.
timeout /t 5 >nul
