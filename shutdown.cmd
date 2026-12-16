@echo off
rem Stop Ollama + Open WebUI completely: containers, Docker and the WSL
rem environment, freeing all memory and GPU memory. Models, accounts and chats
rem are kept. Start again with start.cmd (or at next boot if autostart is on).
setlocal
cd /d "%~dp0"

echo Stopping containers...
wsl -d OllamaStack -u root --cd "%~dp0." -- /usr/local/bin/docker compose stop >nul 2>&1
echo Shutting down the OllamaStack WSL environment...
wsl --terminate OllamaStack >nul 2>&1
echo.
echo Stopped. Everything is off until you run start.cmd.
timeout /t 5 >nul
