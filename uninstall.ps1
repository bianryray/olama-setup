# Ollama GPU Setup - Windows Uninstaller
#
# Removes everything install.ps1 set up and puts the PC back the way it was:
# the OllamaStack WSL environment (with Docker, models, accounts and chats), the
# autostart task, firewall rule, localhost forwards, the local CA, the WSL
# networking settings, and the generated .env / certs. Optionally WSL itself, if
# this setup installed it. Docker Desktop and your other WSL distros are not touched.
#
# Run it through uninstall.cmd (double-click). -Yes skips the questions (keeps WSL).

param(
    [switch]$Yes,
    [string]$Distro = "OllamaStack"
)

$ErrorActionPreference = "Stop"
$env:WSL_UTF8 = "1"

$TaskName  = "OllamaStack"
$DistroDir = Join-Path $env:LOCALAPPDATA $Distro
$StateDir  = Join-Path $env:LOCALAPPDATA "OllamaStack-setup"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$envFile   = Join-Path $scriptDir ".env"
$wslConfig = Join-Path $env:USERPROFILE ".wslconfig"

function Write-Step($msg) { Write-Host $msg -ForegroundColor Yellow }
function Write-Ok($msg)   { Write-Host $msg -ForegroundColor Green }
function Write-Fail($msg) { Write-Host $msg -ForegroundColor Red }

function Invoke-Quiet([scriptblock]$cmd) {
    $prev = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    try { & $cmd *> $null; return $LASTEXITCODE } catch { return 1 } finally { $ErrorActionPreference = $prev }
}
function Get-Distros {
    $prev = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    $list = @(wsl --list --quiet 2>$null) | ForEach-Object { ($_ -replace "`0", "").Trim() } | Where-Object { $_ }
    $ErrorActionPreference = $prev
    return $list
}
function Read-EnvFile {
    $vals = @{}
    if (Test-Path $envFile) {
        Get-Content $envFile | ForEach-Object { if ($_ -match '^([A-Za-z_]+)=(.*)$') { $vals[$matches[1]] = $matches[2].Trim('"') } }
    }
    return $vals
}
function Confirm-Step([string]$question, [bool]$default) {
    if ($Yes) { return $default }
    $hint = if ($default) { "[Y/n]" } else { "[y/N]" }
    $ans = Read-Host "$question $hint"
    if (-not $ans) { return $default }
    return ($ans -match '^[yY]')
}
# Run one cleanup step; a failure is reported but doesn't stop the others.
$script:problems = 0
function Invoke-Step([string]$name, [scriptblock]$body) {
    try { & $body }
    catch { Write-Fail "  $name failed: $($_.Exception.Message)"; $script:problems++ }
}

# --- ini helpers for .wslconfig ---
function Get-IniLines([string]$path) {
    $lines = New-Object System.Collections.Generic.List[string]
    if (Test-Path $path) { (Get-Content $path) | ForEach-Object { $lines.Add($_) } }
    return ,$lines
}
function Get-IniValue([string]$path, [string]$section, [string]$key) {
    $cur = ""
    foreach ($l in (Get-IniLines $path)) {
        if ($l.Trim() -match '^\[(.+)\]$') { $cur = $matches[1]; continue }
        if ($cur -ieq $section -and $l -match "^\s*$key\s*=\s*(.*?)\s*$") { return $matches[1] }
    }
    return $null
}
# Set (or with $null remove) key in [section]; drops sections left empty.
function Set-IniValue([string]$path, [string]$section, [string]$key, $value) {
    $lines = Get-IniLines $path
    $cur = ""; $secIdx = -1; $keyIdx = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Trim() -match '^\[(.+)\]$') { $cur = $matches[1]; if ($cur -ieq $section) { $secIdx = $i }; continue }
        if ($cur -ieq $section -and $lines[$i] -match "^\s*$key\s*=") { $keyIdx = $i }
    }
    if ($null -eq $value) {
        if ($keyIdx -ge 0) { $lines.RemoveAt($keyIdx) }
    } elseif ($keyIdx -ge 0) {
        $lines[$keyIdx] = "$key=$value"
    } elseif ($secIdx -ge 0) {
        $lines.Insert($secIdx + 1, "$key=$value")
    } else {
        $lines.Add("[$section]"); $lines.Add("$key=$value")
    }
    # Drop sections with nothing but blank lines left in them.
    $out = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Trim() -match '^\[.+\]$') {
            $j = $i + 1
            while ($j -lt $lines.Count -and $lines[$j].Trim() -eq "") { $j++ }
            if ($j -ge $lines.Count -or $lines[$j].Trim() -match '^\[.+\]$') { $i = $j - 1; continue }
        }
        $out.Add($lines[$i])
    }
    while ($out.Count -gt 0 -and $out[$out.Count - 1].Trim() -eq "") { $out.RemoveAt($out.Count - 1) }
    if ($out.Count -eq 0) { Remove-Item $path -Force -ErrorAction SilentlyContinue }
    else { Set-Content -Path $path -Value $out -Encoding ascii }
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Fail "Run this as Administrator (double-click uninstall.cmd)."
    exit 1
}

Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Ollama GPU Setup - Uninstall" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "This permanently deletes:" -ForegroundColor White
Write-Host "  - the '$Distro' WSL environment: Docker, all models, accounts and chats"
Write-Host "  - the autostart task, firewall rule, localhost forwards and the local CA"
Write-Host "  - the WSL networking settings this setup added"
Write-Host "  - .env and certs\ in this folder"
Write-Host "Docker Desktop and your other WSL distros are not touched." -ForegroundColor Gray
Write-Host ""
if (-not $Yes) {
    $ans = Read-Host "Type 'uninstall' to continue"
    if ($ans -ne "uninstall") { Write-Host "Cancelled. Nothing was changed."; exit 0 }
}
$envVals = Read-EnvFile
$distroExists = (Get-Distros) -contains $Distro

# --- Optional backup of accounts and chats ---
if ($distroExists -and (Confirm-Step "Back up accounts and chats to this folder first?" $false)) {
    Invoke-Step "Backup" {
        $file = "webui-backup-$(Get-Date -Format 'yyyyMMdd-HHmmss').tgz"
        wsl -d $Distro -u root --cd $scriptDir -- bash scripts/backup.sh $file
        if ($LASTEXITCODE -ne 0) { throw "backup did not finish (exit $LASTEXITCODE)" }
    }
    if ($script:problems -gt 0 -and -not (Confirm-Step "The backup failed. Continue uninstalling anyway?" $false)) {
        Write-Host "Cancelled. Nothing else was changed."; exit 1
    }
}

# --- Autostart task ---
Write-Step "[1/7] Autostart task"
Invoke-Step "Removing the task" {
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
        Write-Ok "  Removed."
    } else { Write-Host "  None." }
}

# --- The WSL environment (Docker, models, data) ---
Write-Step "[2/7] WSL environment '$Distro'"
Invoke-Step "Removing the environment" {
    if ($distroExists) {
        Invoke-Quiet { wsl --terminate $Distro } | Out-Null
        wsl --unregister $Distro | Out-Null
        if ((Get-Distros) -contains $Distro) { throw "wsl --unregister did not remove it" }
        Write-Ok "  Removed (models, accounts and chats deleted)."
    } else { Write-Host "  Not present." }
    if (Test-Path $DistroDir) { Remove-Item $DistroDir -Recurse -Force }
}

# --- Firewall ---
Write-Step "[3/7] Firewall rule"
Invoke-Step "Removing the firewall rule" {
    $rules = @(Get-NetFirewallHyperVRule -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "OllamaStack-*" })
    foreach ($r in $rules) { Remove-NetFirewallHyperVRule -Name $r.Name }
    if ($rules.Count) { Write-Ok "  Removed." } else { Write-Host "  None." }
}

# --- IPv6 localhost forwards (only the ones this setup added) ---
Write-Step "[4/7] Localhost forwards"
Invoke-Step "Removing the forwards" {
    $ports = @("$($envVals.PORTPROXY_PORTS)" -split ',' | Where-Object { $_ })
    foreach ($p in $ports) {
        Invoke-Quiet { netsh interface portproxy delete v6tov4 listenport=$p listenaddress=::1 } | Out-Null
    }
    if ($ports.Count) { Write-Ok "  Removed ports $($ports -join ', ')." } else { Write-Host "  None recorded." }
}

# --- Local CA ---
Write-Step "[5/7] Local certificate authority"
Invoke-Step "Removing the CA" {
    $certs = @(Get-ChildItem Cert:\LocalMachine\Root | Where-Object { $_.Subject -like "CN=Ollama Portal Local CA*" })
    foreach ($c in $certs) { Remove-Item -Path $c.PSPath -Force }
    if ($certs.Count) { Write-Ok "  Removed from trusted certificates." } else { Write-Host "  None." }
}

# --- .wslconfig: put back what was there before ---
Write-Step "[6/7] WSL networking settings"
Invoke-Step "Restoring .wslconfig" {
    $beforeFile = Join-Path $StateDir "wslconfig.before"
    $absentFile = Join-Path $StateDir "wslconfig.absent"
    $ours = @(@("wsl2", "networkingMode", "mirrored"), @("experimental", "hostAddressLoopback", "true"))
    $haveRecord = (Test-Path $beforeFile) -or (Test-Path $absentFile)
    $present = @($ours | Where-Object { (Get-IniValue $wslConfig $_[0] $_[1]) -eq $_[2] })
    if (-not $present.Count) {
        Write-Host "  Nothing to change."
    } elseif ($haveRecord -or (Confirm-Step "  Turn off WSL mirrored networking (no record of the original settings)?" $true)) {
        foreach ($o in $present) {
            $orig = if (Test-Path $beforeFile) { Get-IniValue $beforeFile $o[0] $o[1] } else { $null }
            Set-IniValue $wslConfig $o[0] $o[1] $orig
        }
        Write-Ok "  Restored. Takes effect the next time WSL starts (or after 'wsl --shutdown')."
    } else { Write-Host "  Kept." }
}

# --- Generated files in this folder ---
Write-Step "[7/7] Settings and certificates in this folder"
Invoke-Step "Deleting .env and certs" {
    $removed = @()
    if (Test-Path $envFile) { Remove-Item $envFile -Force; $removed += ".env" }
    $certDir = Join-Path $scriptDir "certs"
    if (Test-Path $certDir) { Remove-Item $certDir -Recurse -Force; $removed += "certs\" }
    if ($removed.Count) { Write-Ok "  Deleted $($removed -join ', ')." } else { Write-Host "  None." }
    if (Test-Path (Join-Path $scriptDir "dns.env")) { Write-Host "  Kept dns.env (your DNS API token): delete it yourself if no longer needed." }
}

# --- WSL itself, only if this setup installed it and nothing else uses it ---
$wslMarker = Join-Path $StateDir "wsl-installed"
if (Test-Path $wslMarker) {
    $others = @(Get-Distros)
    if ($others.Count -eq 0) {
        Write-Host ""
        if (Confirm-Step "WSL was installed by this setup and nothing else uses it. Remove WSL too?" $false) {
            Invoke-Step "Removing WSL" {
                wsl --uninstall
                Write-Ok "  WSL removed. Restart the PC to finish."
            }
        }
    } else {
        Write-Host "WSL stays installed: it was installed by this setup, but these also use it: $($others -join ', ')" -ForegroundColor Gray
    }
}
if ($script:problems -eq 0 -and (Test-Path $StateDir)) { Remove-Item $StateDir -Recurse -Force }

Write-Host ""
if ($script:problems -eq 0) {
    Write-Ok "Uninstalled. This folder (the scripts) can now be deleted, or run install.cmd to start fresh."
} else {
    Write-Fail "Finished with $($script:problems) problem(s) above. Fix them and run uninstall.cmd again."
    exit 1
}
exit 0
