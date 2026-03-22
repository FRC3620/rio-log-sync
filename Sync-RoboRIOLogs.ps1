# ============================================================
#  Sync-RoboRIOLogs.ps1
#  Downloads /home/lvuser/logs from a RoboRIO to a local folder.
#  Verifies all files transferred successfully, then optionally
#  deletes the source files on the RoboRIO.
#
#  Requirements:
#    - OpenSSH for Windows (built-in on Windows 10/11 1809+)
#      OR WinSCP CLI (winscp.com) on PATH
#    - SSH key OR password auth configured for lvuser@roborio
#
#  Usage:
#    .\Sync-RoboRIOLogs.ps1
#    .\Sync-RoboRIOLogs.ps1 -RoboRIOHost "10.TE.AM.2" -LocalDir "C:\Logs\Robot"
#    .\Sync-RoboRIOLogs.ps1 -DeleteAfterCopy -NoPrompt
# ============================================================

param(
    [string]$RoboRIOHost   = "roborio-XXXX-frc.local",   # Change XXXX to your team number
    [string]$RemoteUser    = "lvuser",
    [string]$RemoteLogDir  = "/home/lvuser/logs",
    [string]$LocalDir      = "C:\RobotLogs",
    [string]$SshKeyPath    = "",                          # Optional: path to private key (.pem or OpenSSH)
    [switch]$DeleteAfterCopy,                             # Skip delete prompt and delete automatically
    [switch]$NoPrompt,                                    # Run fully unattended (use with -DeleteAfterCopy)
    [switch]$DryRun                                       # Show what would happen without doing it
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# ── Colour helpers ───────────────────────────────────────────
function Write-Header  { param($m) Write-Host "`n$m" -ForegroundColor Cyan }
function Write-Ok      { param($m) Write-Host "  [OK] $m" -ForegroundColor Green }
function Write-Warn    { param($m) Write-Host "  [!!] $m" -ForegroundColor Yellow }
function Write-Fail    { param($m) Write-Host "  [FAIL] $m" -ForegroundColor Red }
function Write-Info    { param($m) Write-Host "  [-] $m" -ForegroundColor Gray }

$Timestamp  = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
$RunLogFile = Join-Path $LocalDir "sync_log_$Timestamp.txt"

# Tee output to a log file as well
function Log { param($msg, $color = "White")
    $line = "$(Get-Date -Format 'HH:mm:ss')  $msg"
    Write-Host $line -ForegroundColor $color
    if (-not $DryRun) { $line | Out-File -Append -FilePath $RunLogFile -Encoding UTF8 }
}

# ── Resolve SSH binary ────────────────────────────────────────
function Get-SshBin {
    $candidates = @(
        (Get-Command ssh   -ErrorAction SilentlyContinue)?.Source,
        "$env:SystemRoot\System32\OpenSSH\ssh.exe",
        "$env:ProgramFiles\OpenSSH\ssh.exe"
    ) | Where-Object { $_ -and (Test-Path $_) }
    if (-not $candidates) { throw "ssh.exe not found. Install OpenSSH for Windows." }
    return $candidates[0]
}

function Get-ScpBin {
    $candidates = @(
        (Get-Command scp   -ErrorAction SilentlyContinue)?.Source,
        "$env:SystemRoot\System32\OpenSSH\scp.exe",
        "$env:ProgramFiles\OpenSSH\scp.exe"
    ) | Where-Object { $_ -and (Test-Path $_) }
    if (-not $candidates) { throw "scp.exe not found. Install OpenSSH for Windows." }
    return $candidates[0]
}

# ── Build common SSH options ──────────────────────────────────
function Get-SshOpts {
    $opts = @(
        "-o", "StrictHostKeyChecking=no",
        "-o", "ConnectTimeout=10",
        "-o", "BatchMode=yes"          # fail fast if no key/agent
    )
    if ($SshKeyPath) { $opts += @("-i", $SshKeyPath) }
    return $opts
}

# ── Run a remote command, return stdout as string ─────────────
function Invoke-SSH { param([string[]]$Args)
    $ssh = Get-SshBin
    $opts = Get-SshOpts
    $all  = $opts + @("$RemoteUser@$RoboRIOHost") + $Args
    $out  = & $ssh @all 2>&1
    if ($LASTEXITCODE -ne 0) { throw "SSH command failed (exit $LASTEXITCODE): $($out -join ' ')" }
    return $out
}

# ── Main ──────────────────────────────────────────────────────
Clear-Host
Write-Host "═══════════════════════════════════════════════════" -ForegroundColor DarkCyan
Write-Host "   RoboRIO Log Sync  |  $(Get-Date -Format 'yyyy-MM-dd HH:mm')" -ForegroundColor Cyan
Write-Host "═══════════════════════════════════════════════════" -ForegroundColor DarkCyan
if ($DryRun) { Write-Warn "DRY-RUN MODE — no files will be transferred or deleted" }

# ── Step 1: Ensure local directory exists ─────────────────────
Write-Header "Step 1: Prepare local directory"
$DestDir = Join-Path $LocalDir $Timestamp
if (-not $DryRun) {
    New-Item -ItemType Directory -Path $DestDir -Force | Out-Null
    New-Item -ItemType Directory -Path $LocalDir -Force | Out-Null   # ensure parent
}
Log "Destination: $DestDir"

# ── Step 2: Ping / connectivity check ────────────────────────
Write-Header "Step 2: Check connectivity to $RoboRIOHost"
try {
    $ping = Test-Connection -ComputerName $RoboRIOHost -Count 1 -Quiet -ErrorAction Stop
    if ($ping) { Log "Host reachable via ICMP" "Green" }
    else        { Log "ICMP ping failed — attempting SSH anyway..." "Yellow" }
} catch {
    Log "Ping error: $_  — attempting SSH anyway..." "Yellow"
}

# ── Step 3: List remote files ─────────────────────────────────
Write-Header "Step 3: List remote files in $RemoteLogDir"
try {
    $remoteList = Invoke-SSH "ls -1 $RemoteLogDir 2>/dev/null || echo __EMPTY__"
} catch {
    Write-Fail "Cannot connect to RoboRIO: $_"
    exit 1
}

$remoteFiles = $remoteList | Where-Object { $_ -and $_ -ne "__EMPTY__" }
if (-not $remoteFiles) {
    Log "No files found in $RemoteLogDir — nothing to do." "Yellow"
    exit 0
}

Log "Found $($remoteFiles.Count) file(s) on RoboRIO:"
$remoteFiles | ForEach-Object { Log "  $_" "Gray" }

# ── Step 4: Transfer via SCP ──────────────────────────────────
Write-Header "Step 4: Transfer files (SCP)"
$scp    = Get-ScpBin
$opts   = Get-SshOpts
$remote = "$RemoteUser@${RoboRIOHost}:${RemoteLogDir}/*"

if ($DryRun) {
    Log "[DRY-RUN] Would run: scp $($opts -join ' ') -r $remote $DestDir" "DarkGray"
} else {
    Log "Running SCP transfer..."
    $scpArgs = $opts + @("-r", $remote, $DestDir)
    & $scp @scpArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Fail "SCP transfer failed (exit $LASTEXITCODE)."
        exit 1
    }
    Log "SCP completed." "Green"
}

# ── Step 5: Verify every remote file is present locally ───────
Write-Header "Step 5: Verify transfer integrity"
$missingFiles  = @()
$verifiedFiles = @()

foreach ($f in $remoteFiles) {
    $localPath = Join-Path $DestDir $f
    if ($DryRun) {
        Log "[DRY-RUN] Would verify: $f" "DarkGray"
        $verifiedFiles += $f
        continue
    }
    if (Test-Path $localPath) {
        $verifiedFiles += $f
        Log "Verified: $f" "Green"
    } else {
        $missingFiles += $f
        Write-Fail "Missing locally: $f"
    }
}

if ($missingFiles.Count -gt 0) {
    Write-Fail "$($missingFiles.Count) file(s) did NOT copy successfully:"
    $missingFiles | ForEach-Object { Write-Fail "  $_" }
    Log "Aborting — will NOT delete remote files." "Red"
    exit 1
}

Log "All $($verifiedFiles.Count) file(s) verified successfully." "Green"

# ── Step 6: Optional delete ───────────────────────────────────
Write-Header "Step 6: Delete remote files?"

$shouldDelete = $false

if ($DryRun) {
    Log "[DRY-RUN] Would prompt/delete remote files here." "DarkGray"
} elseif ($DeleteAfterCopy) {
    $shouldDelete = $true
    Log "'-DeleteAfterCopy' flag set — deleting remote files." "Yellow"
} elseif (-not $NoPrompt) {
    Write-Host ""
    Write-Host "  All files verified. Delete the originals from the RoboRIO?" -ForegroundColor Yellow
    Write-Host "  Files in: $RemoteUser@${RoboRIOHost}:$RemoteLogDir" -ForegroundColor Yellow
    Write-Host ""
    $answer = Read-Host "  Type YES to delete, anything else to skip"
    $shouldDelete = ($answer.Trim().ToUpper() -eq "YES")
} else {
    Log "NoPrompt set without -DeleteAfterCopy — skipping delete." "Gray"
}

if ($shouldDelete) {
    Log "Deleting remote log files..." "Yellow"
    try {
        Invoke-SSH "rm -f ${RemoteLogDir}/*"
        Log "Remote files deleted successfully." "Green"
    } catch {
        Write-Fail "Failed to delete remote files: $_"
        exit 1
    }
} else {
    Log "Remote files preserved." "Gray"
}

# ── Done ──────────────────────────────────────────────────────
Write-Host ""
Write-Host "═══════════════════════════════════════════════════" -ForegroundColor DarkCyan
Write-Host "  Done!  Logs saved to:" -ForegroundColor Green
Write-Host "  $DestDir" -ForegroundColor White
Write-Host "  Run log: $RunLogFile" -ForegroundColor Gray
Write-Host "═══════════════════════════════════════════════════" -ForegroundColor DarkCyan
