# Ollama GPU Setup - Windows Installer
# Ensures WSL2 + Docker Desktop are available, then delegates to install.sh.

#Requires -RunAsAdministrator

$ErrorActionPreference = "Stop"

Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Ollama GPU Setup - Windows Installer" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# --- Step 1: Check WSL2 ---
Write-Host "[WSL2] Checking WSL installation..." -ForegroundColor Yellow
$wslInstalled = $false
try {
    $wslOutput = wsl --status 2>&1
    if ($LASTEXITCODE -eq 0) {
        $wslInstalled = $true
        Write-Host "[WSL2] WSL2 is installed." -ForegroundColor Green
    }
} catch {}

if (-not $wslInstalled) {
    Write-Host "[WSL2] Installing WSL2 + Ubuntu..." -ForegroundColor Yellow
    wsl --install
    Write-Host ""
    Write-Host "WSL2 has been installed. Please RESTART your computer," -ForegroundColor Red
    Write-Host "then re-run this script." -ForegroundColor Red
    exit 0
}

# Check for a distro
$distros = wsl --list --quiet 2>&1
if (-not $distros -or $distros -match "no installed distributions") {
    Write-Host "[WSL2] Installing Ubuntu..." -ForegroundColor Yellow
    wsl --install -d Ubuntu
    Write-Host ""
    Write-Host "Ubuntu has been installed in WSL2." -ForegroundColor Green
    Write-Host "Please set up your Ubuntu user, then re-run this script." -ForegroundColor Yellow
    exit 0
}

Write-Host ""

# --- Step 2: Check Docker Desktop ---
Write-Host "[Docker] Checking Docker Desktop..." -ForegroundColor Yellow
$dockerPath = Get-Command docker -ErrorAction SilentlyContinue
if (-not $dockerPath) {
    Write-Host "[Docker] Installing Docker Desktop via winget..." -ForegroundColor Yellow
    winget install -e --id Docker.DockerDesktop --accept-source-agreements --accept-package-agreements
    Write-Host ""
    Write-Host "Docker Desktop installed. Please:" -ForegroundColor Yellow
    Write-Host "  1. Open Docker Desktop" -ForegroundColor White
    Write-Host "  2. Enable WSL2 integration in Settings > Resources > WSL" -ForegroundColor White
    Write-Host "  3. Re-run this script" -ForegroundColor White
    exit 0
}

# Verify Docker is running
try {
    docker info 2>&1 | Out-Null
    Write-Host "[Docker] Docker Desktop is running." -ForegroundColor Green
} catch {
    Write-Host "[Docker] Docker Desktop is installed but not running." -ForegroundColor Red
    Write-Host "Please start Docker Desktop and re-run this script." -ForegroundColor Yellow
    exit 1
}

Write-Host ""

# --- Step 3: Check NVIDIA drivers ---
Write-Host "[GPU] Checking NVIDIA drivers..." -ForegroundColor Yellow
try {
    $nvidiaSmi = nvidia-smi --query-gpu=name --format=csv,noheader 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[GPU] NVIDIA GPU detected: $($nvidiaSmi.Trim())" -ForegroundColor Green
    }
} catch {
    Write-Host "[GPU] WARNING: nvidia-smi not found." -ForegroundColor Red
    Write-Host "  Install NVIDIA drivers from: https://www.nvidia.com/Download/index.aspx" -ForegroundColor Yellow
    Write-Host "  Continuing in CPU-only mode..." -ForegroundColor Yellow
}

Write-Host ""

# --- Step 4: Run install.sh in WSL2 ---
Write-Host "[Setup] Launching install.sh in WSL2..." -ForegroundColor Yellow
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$wslPath = ($scriptDir -replace '\\', '/' -replace '^(\w):', { "/mnt/$($_.Groups[1].Value.ToLower())" })

wsl bash -c "cd '$wslPath' && chmod +x install.sh scripts/*.sh && ./install.sh $args"
