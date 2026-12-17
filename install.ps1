# Ollama GPU Setup - Windows Installer
#
# Runs the whole stack inside a dedicated WSL2 distro ("OllamaStack") with its own
# Docker Engine: no Docker Desktop, no Ubuntu user to create, and nothing mixed
# into any WSL distro you already use. Requires Windows 11 22H2 or later.
#
# Run it through install.cmd (double-click), which handles admin rights and the
# PowerShell execution policy. Safe to re-run: it keeps settings and data.

#Requires -RunAsAdministrator

$ErrorActionPreference = "Stop"
$env:WSL_UTF8 = "1"   # make wsl.exe print UTF-8 so its output can be parsed

$Distro     = "OllamaStack"
$DistroImg  = "Ubuntu-24.04"
$DistroDir  = Join-Path $env:LOCALAPPDATA "OllamaStack"
$StateDir   = Join-Path $env:LOCALAPPDATA "OllamaStack-setup"   # what we changed, for uninstall.cmd
$TaskName   = "OllamaStack"
$WslVmId    = "{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}"   # Hyper-V firewall ID for WSL
$scriptDir  = Split-Path -Parent $MyInvocation.MyCommand.Path
$envFile    = Join-Path $scriptDir ".env"

function Write-Step($msg) { Write-Host $msg -ForegroundColor Yellow }
function Write-Ok($msg)   { Write-Host $msg -ForegroundColor Green }
function Write-Fail($msg) { Write-Host $msg -ForegroundColor Red }

# Run a native command; return its exit code without letting stderr abort the
# script (Windows PowerShell 5.1 turns stderr output into terminating errors).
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
function Get-DefaultDistro {
    $prev = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    $line = @(wsl --list 2>$null) | ForEach-Object { ($_ -replace "`0", "") } | Where-Object { $_ -match '\(Default\)' } | Select-Object -First 1
    $ErrorActionPreference = $prev
    if ($line) { return ($line -replace '\s*\(Default\)\s*$', '').Trim() }
}
function Read-EnvFile {
    $vals = @{}
    if (Test-Path $envFile) {
        Get-Content $envFile | ForEach-Object { if ($_ -match '^([A-Za-z_]+)=(.*)$') { $vals[$matches[1]] = $matches[2].Trim('"') } }
    }
    return $vals
}
function Set-EnvValue($key, $value) {
    $lines = @()
    if (Test-Path $envFile) { $lines = @(Get-Content $envFile | Where-Object { $_ -notmatch "^$key=" }) }
    $lines += "$key=$value"
    # LF endings and no BOM: the file is also read by bash and docker compose.
    [IO.File]::WriteAllText($envFile, (($lines -join "`n") + "`n"))
}
# Set key=value inside [section] of an ini-style file, keeping everything else.
function Set-IniValue([string]$path, [string]$section, [string]$key, [string]$value) {
    $lines = New-Object System.Collections.Generic.List[string]
    if (Test-Path $path) { (Get-Content $path) | ForEach-Object { $lines.Add($_) } }
    $secIdx = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i].Trim() -ieq "[$section]") { $secIdx = $i; break } }
    if ($secIdx -lt 0) {
        if ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -ne "") { $lines.Add("") }
        $lines.Add("[$section]"); $lines.Add("$key=$value")
    } else {
        $end = $lines.Count
        for ($i = $secIdx + 1; $i -lt $lines.Count; $i++) { if ($lines[$i].Trim() -match '^\[.+\]$') { $end = $i; break } }
        $found = $false
        for ($i = $secIdx + 1; $i -lt $end; $i++) {
            if ($lines[$i] -match "^\s*$key\s*=") {
                if ($lines[$i] -match "^\s*$key\s*=\s*$([regex]::Escape($value))\s*$") { return $false }
                $lines[$i] = "$key=$value"; $found = $true; break
            }
        }
        if (-not $found) { $lines.Insert($end, "$key=$value") }
    }
    Set-Content -Path $path -Value $lines -Encoding ascii
    return $true
}

Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Ollama GPU Setup - Windows Installer" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
# Show which version is running (helps when comparing with what's on GitHub).
$headFile = Join-Path $scriptDir ".git\HEAD"
if (Test-Path $headFile) {
    $head = (Get-Content $headFile -TotalCount 1).Trim()
    if ($head -match '^ref: (.+)$') {
        $refFile = Join-Path $scriptDir (".git\" + $matches[1])
        if (Test-Path $refFile) { $head = (Get-Content $refFile -TotalCount 1).Trim() }
        else {
            $packed = Join-Path $scriptDir ".git\packed-refs"
            $line = if (Test-Path $packed) { Get-Content $packed | Where-Object { $_ -match " $([regex]::Escape($matches[1]))$" } | Select-Object -First 1 }
            $head = if ($line) { $line.Split(' ')[0] } else { "" }
        }
    }
    if ($head.Length -ge 7) { Write-Host "  Version: $($head.Substring(0, 7))" -ForegroundColor Gray }
}
Write-Host ""

if ($scriptDir -notmatch '^[A-Za-z]:\\') {
    Write-Fail "Run the installer from a local drive (e.g. C:\...), not a network path: $scriptDir"
    exit 1
}

# --- Step 1: Windows version (mirrored WSL networking needs 11 22H2+) ---
$build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuildNumber
if ($build -lt 22621) {
    Write-Fail "Windows 11 22H2 or newer is required (this is build $build)."
    exit 1
}

# --- Step 2: WSL ---
Write-Step "[WSL] Checking WSL..."
if (-not (Get-Command wsl -ErrorAction SilentlyContinue) -or (Invoke-Quiet { wsl --status }) -ne 0) {
    Write-Step "[WSL] Installing WSL..."
    New-Item -ItemType Directory -Force $StateDir | Out-Null
    Set-Content (Join-Path $StateDir "wsl-installed") "WSL was installed by olama-setup" -Encoding ascii
    wsl --install --no-distribution
    Write-Host ""
    Write-Fail "WSL has been installed. RESTART your computer, then run install.cmd again."
    exit 0
}
Write-Step "[WSL] Updating WSL (needed for mirrored networking)..."
Invoke-Quiet { wsl --update } | Out-Null
Write-Ok "[WSL] Ready."
Write-Host ""

# --- Step 3: Docker Desktop is not used and must not interfere ---
$dd = Get-Process "Docker Desktop" -ErrorAction SilentlyContinue
if ($dd) {
    Write-Step "[Docker Desktop] Docker Desktop is running. This setup uses its own Docker Engine"
    Write-Step "                 inside WSL; Docker Desktop would hook into it and clash on ports."
    $ans = Read-Host "                 Quit Docker Desktop now? (its containers stop until you start it again) [Y/n]"
    if ($ans -match '^[nN]') {
        Write-Fail "Quit Docker Desktop, then run install.cmd again."
        exit 1
    }
    Get-Process "Docker Desktop", "com.docker.backend", "com.docker.build" -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep 3
    Invoke-Quiet { wsl --terminate docker-desktop } | Out-Null
    Write-Ok "[Docker Desktop] Stopped. To keep it from coming back, turn off"
    Write-Ok "                 Settings > General > 'Start Docker Desktop when you sign in', or uninstall it."
    Write-Host ""
}

# --- Step 4: Mirrored networking, so other devices can reach the portal ---
Write-Step "[Network] Configuring WSL networking..."
$wslConfig = Join-Path $env:USERPROFILE ".wslconfig"
# Remember the original once, so uninstall.cmd can put it back.
New-Item -ItemType Directory -Force $StateDir | Out-Null
$before = Join-Path $StateDir "wslconfig.before"; $absent = Join-Path $StateDir "wslconfig.absent"
if (-not (Test-Path $before) -and -not (Test-Path $absent)) {
    if (Test-Path $wslConfig) { Copy-Item $wslConfig $before } else { Set-Content $absent "" -Encoding ascii }
}
$changed  = Set-IniValue $wslConfig "wsl2" "networkingMode" "mirrored"
$changed  = (Set-IniValue $wslConfig "experimental" "hostAddressLoopback" "true") -or $changed
if ($changed) {
    Write-Step "[Network] Switched WSL to mirrored networking; restarting WSL (other WSL windows will close)."
    wsl --shutdown
    Start-Sleep 3
}
Write-Ok "[Network] Mirrored networking on."
Write-Host ""

# --- Step 5: Dedicated distro ---
Write-Step "[WSL] Checking the '$Distro' environment..."
$previousDefault = Get-DefaultDistro
if ((Get-Distros) -notcontains $Distro) {
    Write-Step "[WSL] Creating '$Distro' from $DistroImg (one-time download)..."
    New-Item -ItemType Directory -Force $DistroDir | Out-Null
    wsl --install $DistroImg --name $Distro --location $DistroDir --no-launch
    if ((Get-Distros) -notcontains $Distro) {
        Write-Fail "Could not create the WSL environment. Check your internet connection and try again."
        exit 1
    }
}
# Don't take over as the default distro: Docker Desktop and your own WSL use rely on it.
if ($previousDefault -and $previousDefault -ne $Distro -and $previousDefault -notmatch '^docker-desktop') {
    Invoke-Quiet { wsl --set-default $previousDefault } | Out-Null
}
Write-Ok "[WSL] '$Distro' ready."
Write-Host ""

# Remove our IPv6 localhost forwards (re-added in step 9) so the port check in
# install.sh doesn't mistake them for other programs using the ports.
$oldVals = Read-EnvFile
foreach ($p in ("$($oldVals.PORTPROXY_PORTS)" -split ',' | Where-Object { $_ })) {
    Invoke-Quiet { netsh interface portproxy delete v6tov4 listenport=$p listenaddress=::1 } | Out-Null
}

# --- Step 6: Run install.sh inside the distro ---
Write-Step "[Setup] Running the installer inside '$Distro'..."
# Strip Windows line endings in case the repo was checked out before .gitattributes existed.
$extraArgs = ($args | ForEach-Object { "'" + ($_ -replace "'", "'\''") + "'" }) -join ' '
$bashCmd = "sed -i 's/\r`$//' install.sh setup.sh scripts/*.sh && bash ./install.sh $extraArgs"
wsl -d $Distro -u root --cd $scriptDir -- bash -c $bashCmd
$code = $LASTEXITCODE
Write-Host ""
if ($code -ne 0) {
    Write-Fail "Install failed (exit code $code). Scroll up for the first error."
    exit $code
}

$envVals = Read-EnvFile

# --- Step 7: Autostart ---
if (-not $envVals.ContainsKey("AUTOSTART")) {
    Write-Host ""
    Write-Host "Start automatically when this PC boots, even before anyone signs in?" -ForegroundColor White
    Write-Host "  Yes: best for a PC that serves other devices all the time." -ForegroundColor Gray
    Write-Host "  No:  it only runs when you double-click start.cmd." -ForegroundColor Gray
    $ans = Read-Host "Autostart at boot? [y/N]"
    $auto = if ($ans -match '^[yY]') { "true" } else { "false" }
    Set-EnvValue "AUTOSTART" $auto
    $envVals["AUTOSTART"] = $auto
}
# --- Step 7b: Ollama's API for other devices ---
if (-not $envVals.ContainsKey("OLLAMA_LAN")) {
    Write-Host ""
    Write-Host "Let other devices use Ollama's API directly on port $($envVals.OLLAMA_PORT)?" -ForegroundColor White
    Write-Host "  Yes: agents and apps on your network connect to http://<this-PC>:$($envVals.OLLAMA_PORT)." -ForegroundColor Gray
    Write-Host "       It has NO password: anyone on the network can use and download models." -ForegroundColor Gray
    Write-Host "  No:  only this PC can use it; other devices use https://<this-PC>/api with an API key." -ForegroundColor Gray
    $ans = Read-Host "Open the Ollama API to the network? [y/N]"
    $lan = if ($ans -match '^[yY]') { "true" } else { "false" }
    Set-EnvValue "OLLAMA_LAN" $lan
    $envVals["OLLAMA_LAN"] = $lan
}
$launcher = "-d $Distro -u root --cd `"$scriptDir`" --exec /bin/bash scripts/stack-run.sh"
Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
if ($envVals.AUTOSTART -eq "true") {
    $action    = New-ScheduledTaskAction -Execute "wsl.exe" -Argument $launcher
    $trigger   = New-ScheduledTaskTrigger -AtStartup
    $trigger.Delay = "PT30S"
    # S4U: runs as you, without you signing in, and without storing your password.
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType S4U -RunLevel Limited
    $settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
                    -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable -MultipleInstances IgnoreNew `
                    -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal `
        -Settings $settings -Description "Starts Ollama + Open WebUI (olama-setup) at boot." | Out-Null
    Write-Ok "[Autostart] On: starts at boot. Change with AUTOSTART=false in .env and re-run install.cmd."
} else {
    Write-Ok "[Autostart] Off: use start.cmd / shutdown.cmd. Change with AUTOSTART=true in .env and re-run install.cmd."
}

# --- Step 8: Let other devices in (Hyper-V firewall guards WSL; web ports only) ---
$webPorts = @($envVals.HTTPS_PORT, $envVals.HTTP_PORT, $envVals.WEBUI_PORT) | Where-Object { $_ } | Select-Object -Unique
if ($envVals.HTTPS_MODE -eq "off") { $webPorts = @($envVals.WEBUI_PORT) }
if ($envVals.OLLAMA_LAN -eq "true") { $webPorts = @($webPorts) + @($envVals.OLLAMA_PORT) | Select-Object -Unique }
Get-NetFirewallHyperVRule -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "OllamaStack-*" } |
    ForEach-Object { Remove-NetFirewallHyperVRule -Name $_.Name -ErrorAction SilentlyContinue }
New-NetFirewallHyperVRule -Name "OllamaStack-Web" -DisplayName "Ollama portal (olama-setup)" -Direction Inbound `
    -VMCreatorId $WslVmId -Protocol TCP -LocalPorts $webPorts -Action Allow | Out-Null
if ($envVals.OLLAMA_LAN -eq "true") {
    Write-Ok "[Firewall] Allowed inbound TCP $($webPorts -join ', ') to WSL, including Ollama's API (no password)."
} else {
    Write-Ok "[Firewall] Allowed inbound TCP $($webPorts -join ', ') to WSL. Ollama's API port stays closed to the network."
}

# --- Step 9: Start it now (via the task when autostart is on, so that path is tested) ---
$portSuffix = if ($envVals.HTTPS_PORT -and $envVals.HTTPS_PORT -ne "443") { ":" + $envVals.HTTPS_PORT } else { "" }
$probe = switch ($envVals.HTTPS_MODE) {
    "off"   { "http://localhost:" + $envVals.WEBUI_PORT + "/health" }
    default { "https://localhost" + $portSuffix + "/health" }
}
function Wait-Portal([int]$seconds) {
    for ($i = 0; $i -lt $seconds; $i += 3) {
        $c = curl.exe -sk -o NUL -w "%{http_code}" -m 3 $probe 2>$null
        if ($c -eq "200") { return $true }
        Start-Sleep 3
    }
    return $false
}
Write-Host ""
Write-Step "[Start] Starting the stack..."
$started = $false
if ($envVals.AUTOSTART -eq "true") {
    Invoke-Quiet { wsl --terminate $Distro } | Out-Null
    Start-ScheduledTask -TaskName $TaskName
    $started = Wait-Portal 180
    if (-not $started) {
        Write-Fail "[Autostart] The boot task could not start WSL without a signed-in user on this PC."
        Write-Step "[Autostart] Falling back to starting when you sign in."
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
        $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
        $trigger   = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal `
            -Settings $settings -Description "Starts Ollama + Open WebUI (olama-setup) at sign-in." | Out-Null
    }
}
if (-not $started) {
    Start-Process wsl.exe -ArgumentList $launcher -WindowStyle Hidden
    $started = Wait-Portal 180
}
if (-not $started) {
    Write-Fail "The portal did not come up. Check: wsl -d $Distro -u root -- docker ps"
    exit 1
}
Write-Ok "[Start] Running."

# Windows resolves "localhost" to IPv6 (::1) first, but WSL's mirrored networking
# only forwards IPv4 loopback. Without this, tools using localhost:11434 wait ~21s
# per connection. Forward [::1]:port to 127.0.0.1:port for each stack port.
$fwdPorts = @($envVals.OLLAMA_PORT, $envVals.HTTPS_PORT, $envVals.HTTP_PORT, $envVals.WEBUI_PORT) | Where-Object { $_ } | Select-Object -Unique
if ($envVals.HTTPS_MODE -eq "off") { $fwdPorts = @($envVals.OLLAMA_PORT, $envVals.WEBUI_PORT) | Where-Object { $_ } | Select-Object -Unique }
foreach ($p in $fwdPorts) {
    Invoke-Quiet { netsh interface portproxy add v6tov4 listenport=$p listenaddress=::1 connectport=$p connectaddress=127.0.0.1 } | Out-Null
}
Set-EnvValue "PORTPROXY_PORTS" ($fwdPorts -join ',')
$sw = [Diagnostics.Stopwatch]::StartNew()
$c = curl.exe -s -o NUL -w "%{http_code}" -m 10 "http://[::1]:$($envVals.OLLAMA_PORT)/api/tags" 2>$null
$sw.Stop()
if ($c -eq "200") { Write-Ok ("[Network] localhost works over IPv6 too ({0:N1}s)." -f $sw.Elapsed.TotalSeconds) }
else { Write-Step "[Network] IPv6 localhost forward not answering; use 127.0.0.1 instead of localhost for the API." }

# --- Step 10: Trust the local CA on this PC, check LAN access, summary ---
$caFile = Join-Path $scriptDir "certs\local-ca.crt"
if ((Test-Path $caFile) -and $envVals.HTTPS_MODE -ne "off") {
    $ca = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 $caFile
    if (-not (Get-ChildItem Cert:\LocalMachine\Root | Where-Object Thumbprint -eq $ca.Thumbprint)) {
        Import-Certificate -FilePath $caFile -CertStoreLocation Cert:\LocalMachine\Root | Out-Null
        Write-Ok "[HTTPS] Local CA added to this PC's trusted certificates."
    }
}

$lanIps = Get-NetIPAddress -AddressFamily IPv4 -AddressState Preferred -ErrorAction SilentlyContinue |
    Where-Object { $_.InterfaceAlias -notmatch 'vEthernet|Loopback|WSL' -and $_.IPAddress -notmatch '^169\.254' } |
    ForEach-Object { $_.IPAddress }
$scheme = if ($envVals.HTTPS_MODE -eq "off") { "http" } else { "https" }
$lanPort = if ($envVals.HTTPS_MODE -eq "off") { ":" + $envVals.WEBUI_PORT } else { $portSuffix }
$reachable = @(); $apiReachable = @()
foreach ($ip in $lanIps) {
    $c = curl.exe -sk -o NUL -w "%{http_code}" -m 4 "${scheme}://${ip}${lanPort}/health" 2>$null
    if ($c -eq "200") { $reachable += $ip }
    if ($envVals.OLLAMA_LAN -eq "true") {
        $c = curl.exe -s -o NUL -w "%{http_code}" -m 4 "http://${ip}:$($envVals.OLLAMA_PORT)/api/tags" 2>$null
        if ($c -eq "200") { $apiReachable += $ip }
    }
}

$url = switch ($envVals.HTTPS_MODE) {
    "off"         { "http://localhost:" + $envVals.WEBUI_PORT }
    "letsencrypt" { "https://" + $envVals.HTTPS_DOMAIN + $portSuffix }
    default       { "https://localhost" + $portSuffix }
}
Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Ok   "  Ready: $url"
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Create your admin account there first (the first account is the admin)." -ForegroundColor White
if ($reachable) {
    foreach ($ip in $reachable) { Write-Host "  Other devices: ${scheme}://${ip}${lanPort}" -ForegroundColor White }
} else {
    Write-Step "  Other devices: could not confirm LAN access from this PC. If they can't connect,"
    Write-Step "  check that your network is set to Private and the Windows firewall allows the ports."
}
foreach ($ip in $apiReachable) { Write-Host "  Ollama API:    http://${ip}:$($envVals.OLLAMA_PORT)  (no password)" -ForegroundColor White }
if ($envVals.OLLAMA_LAN -eq "true" -and -not $apiReachable) {
    Write-Step "  Ollama API: could not confirm access on the network from this PC."
}
if ($envVals.HTTPS_MODE -eq "self-signed") {
    Write-Host "  Install this on other devices to remove the browser warning:" -ForegroundColor White
    Write-Host "    $caFile" -ForegroundColor White
}
Write-Host ""
Write-Host "  start.cmd     start it (if autostart is off)" -ForegroundColor Gray
Write-Host "  shutdown.cmd  stop everything and free all memory" -ForegroundColor Gray
exit 0
