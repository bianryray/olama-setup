# Ollama GPU Setup - Windows Installer
# Ensures WSL2 + Docker Desktop are available, then delegates to install.sh.
# Run it through install.cmd (double-click), which handles admin rights and execution policy.

#Requires -RunAsAdministrator

$ErrorActionPreference = "Stop"
# Make wsl.exe print UTF-8 instead of UTF-16 so its output can be parsed.
$env:WSL_UTF8 = "1"

function Write-Step($msg)  { Write-Host $msg -ForegroundColor Yellow }
function Write-Ok($msg)    { Write-Host $msg -ForegroundColor Green }
function Write-Fail($msg)  { Write-Host $msg -ForegroundColor Red }

# Run a native command and return its exit code without letting stderr output
# abort the script (Windows PowerShell 5.1 turns stderr into terminating errors).
function Invoke-Quiet([scriptblock]$cmd) {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try { & $cmd *> $null; return $LASTEXITCODE }
    catch { return 1 }
    finally { $ErrorActionPreference = $prev }
}

Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Ollama GPU Setup - Windows Installer" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# --- Step 1: Check WSL2 ---
Write-Step "[WSL2] Checking WSL installation..."
if (-not (Get-Command wsl -ErrorAction SilentlyContinue) -or (Invoke-Quiet { wsl --status }) -ne 0) {
    Write-Step "[WSL2] Installing WSL2 + Ubuntu..."
    wsl --install -d Ubuntu
    Write-Host ""
    Write-Fail "WSL2 has been installed. Please RESTART your computer, then run install.cmd again."
    exit 0
}
Write-Ok "[WSL2] WSL2 is installed."

# Pick a real Linux distro. Docker Desktop adds its own internal distros
# (docker-desktop, docker-desktop-data), which cannot run the installer.
$prev = $ErrorActionPreference; $ErrorActionPreference = "Continue"
$distros = @(wsl --list --quiet 2>$null) |
    ForEach-Object { ($_ -replace "`0", "").Trim() } |
    Where-Object { $_ -and $_ -notmatch '^docker-desktop' }
$ErrorActionPreference = $prev

if (-not $distros) {
    Write-Step "[WSL2] No Linux distro found. Installing Ubuntu..."
    wsl --install -d Ubuntu
    Write-Host ""
    Write-Ok "Ubuntu has been installed in WSL2."
    Write-Step "Finish creating your Ubuntu user in the window that opened, then run install.cmd again."
    exit 0
}
$distro = ($distros | Where-Object { $_ -match '^Ubuntu' } | Select-Object -First 1)
if (-not $distro) { $distro = $distros | Select-Object -First 1 }
Write-Ok "[WSL2] Using distro: $distro"
Write-Host ""

# --- Step 2: Check Docker Desktop ---
Write-Step "[Docker] Checking Docker Desktop..."
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Write-Step "[Docker] Installing Docker Desktop via winget..."
    winget install -e --id Docker.DockerDesktop --accept-source-agreements --accept-package-agreements
    Write-Host ""
    Write-Step "Docker Desktop installed. Please:"
    Write-Host "  1. Open Docker Desktop and finish its first-run setup" -ForegroundColor White
    Write-Host "  2. Settings > Resources > WSL Integration: turn on '$distro'" -ForegroundColor White
    Write-Host "  3. Settings > General: turn on 'Start Docker Desktop when you sign in'" -ForegroundColor White
    Write-Host "  4. Run install.cmd again" -ForegroundColor White
    exit 0
}

if ((Invoke-Quiet { docker info }) -ne 0) {
    Write-Fail "[Docker] Docker Desktop is installed but not running."
    Write-Step "Start Docker Desktop, wait until it says 'Engine running', then run install.cmd again."
    exit 1
}
Write-Ok "[Docker] Docker Desktop is running."
Write-Host ""

# --- Step 3: Check NVIDIA drivers ---
Write-Step "[GPU] Checking NVIDIA drivers..."
$gpuName = $null
if (Get-Command nvidia-smi -ErrorAction SilentlyContinue) {
    $prev = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    $gpuName = (nvidia-smi --query-gpu=name --format=csv,noheader 2>$null | Select-Object -First 1)
    $ErrorActionPreference = $prev
}
if ($gpuName) {
    Write-Ok "[GPU] NVIDIA GPU detected: $($gpuName.Trim())"
} else {
    Write-Fail "[GPU] WARNING: no NVIDIA GPU found (nvidia-smi missing or failed)."
    Write-Host "  Install drivers from https://www.nvidia.com/Download/index.aspx for GPU speed." -ForegroundColor Yellow
    Write-Host "  Continuing in CPU-only mode..." -ForegroundColor Yellow
}
Write-Host ""

# --- Step 4: Run install.sh in WSL2 ---
Write-Step "[Setup] Launching install.sh in WSL2 ($distro)..."
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if ($scriptDir -notmatch '^[A-Za-z]:\\') {
    Write-Fail "Run the installer from a local drive (e.g. C:\...), not a network path: $scriptDir"
    exit 1
}
# C:\Users\me\olama-setup -> /mnt/c/Users/me/olama-setup
$wslPath = "/mnt/" + $scriptDir.Substring(0, 1).ToLower() + ($scriptDir.Substring(2) -replace '\\', '/')
$quotedPath = "'" + ($wslPath -replace "'", "'\''") + "'"
$extraArgs = ($args | ForEach-Object { "'" + ($_ -replace "'", "'\''") + "'" }) -join ' '

# Strip Windows line endings in case the repo was checked out before .gitattributes existed.
$bashCmd = "cd $quotedPath && sed -i 's/\r`$//' install.sh setup.sh scripts/*.sh && bash ./install.sh $extraArgs"
wsl -d $distro -- bash -c $bashCmd
$code = $LASTEXITCODE

Write-Host ""
if ($code -eq 0) {
    # Trust the local CA on this PC so the browser shows no warning here.
    $caFile = Join-Path $scriptDir "certs\local-ca.crt"
    $envVals = @{}
    Get-Content (Join-Path $scriptDir ".env") | ForEach-Object {
        if ($_ -match '^([A-Z_]+)=(.*)$') { $envVals[$matches[1]] = $matches[2].Trim('"') }
    }
    $portSuffix = if ($envVals.HTTPS_PORT -and $envVals.HTTPS_PORT -ne "443") { ":" + $envVals.HTTPS_PORT } else { "" }
    $url = switch ($envVals.HTTPS_MODE) {
        "off"         { "http://localhost:" + $envVals.WEBUI_PORT }
        "letsencrypt" { "https://" + $envVals.HTTPS_DOMAIN + $portSuffix }
        default       { "https://localhost" + $portSuffix }
    }
    if ((Test-Path $caFile) -and $envVals.HTTPS_MODE -ne "off") {
        $ca = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 $caFile
        if (-not (Get-ChildItem Cert:\LocalMachine\Root | Where-Object Thumbprint -eq $ca.Thumbprint)) {
            Import-Certificate -FilePath $caFile -CertStoreLocation Cert:\LocalMachine\Root | Out-Null
            Write-Ok "[HTTPS] Local CA added to this PC's trusted certificates."
        }
        Write-Host "[HTTPS] For other devices, install: $caFile" -ForegroundColor White
    }
    Write-Ok "Install finished. Open $url and create your admin account."
    Write-Host "From now on use start.cmd / stop.cmd in this folder." -ForegroundColor White
} else {
    Write-Fail "Install failed (exit code $code). Scroll up for the first error."
}
exit $code
