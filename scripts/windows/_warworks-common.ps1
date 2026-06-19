# _warworks-common.ps1
# Shared helpers for the three Warworks deploy launchers:
#   deploy-stage1.ps1   - released Stage-1.x tarball + grf
#   deploy-stage2.ps1   - active feature branch (Stage 2.x loose .nut)
#   deploy-spike.ps1    - Stage-2.1 spike GS + idle AI
#
# Each launcher dot-sources this file ( . $PSScriptRoot\_warworks-common.ps1 )
# then calls Reset-WarworksUserDir + the profile-specific copy block +
# Start-OpenTTDOrCapture.
#
# Why: keeping the cleanup, share-check, and launch logic in one place
# means the three profiles cannot drift on "which legacy files do we
# delete?" Adding a new artefact = one edit, all three launchers pick
# it up.

# ---------------- CONFIG -----------------
$Global:WarworksShareCodeRoot = "\\192.168.178.101\documents\code"
$Global:WarworksShareRepo     = Join-Path $Global:WarworksShareCodeRoot "openttd-battle"
$Global:WarworksShareReleases = Join-Path $Global:WarworksShareCodeRoot "openttd-battle-releases"
$Global:WarworksUserDir       = Join-Path $env:USERPROFILE "Documents\OpenTTD"
$Global:WarworksOpenTTDExe    = "C:\Program Files\OpenTTD\openttd.exe"
# -----------------------------------------

$ErrorActionPreference = "Stop"

function Assert-WarworksShareReachable {
    $root = $Global:WarworksShareCodeRoot

    if (Test-Path -LiteralPath $root -ErrorAction SilentlyContinue) { return }

    # 2026-06-19: Explorer can be authenticated to the share while a
    # fresh PowerShell session is NOT (UNC auth is per-session).
    # Try once to attach via `net use` using cached credentials, then
    # retry Test-Path. Keep the recovery surface tiny — no extra
    # diagnostics that themselves can throw.
    Write-Host "Share probe failed for $root; trying 'net use' ..."
    & cmd.exe /c "net use \\192.168.178.101\documents" 2>&1 | Out-Host
    Start-Sleep -Milliseconds 500

    if (Test-Path -LiteralPath $root -ErrorAction SilentlyContinue) {
        Write-Host "Share reachable after net use."
        return
    }

    Write-Error "Cannot reach the Unraid share: $root`nOpen \\192.168.178.101\documents in File Explorer (enter creds if prompted) then re-run this .bat."
}

# Remove every Warworks-adjacent artefact from the OpenTTD user dir
# so the next copy lands on a clean slate. Idempotent.
#
# Why this is its own function: the three profiles each need exactly
# this same wipe before laying their own files down. A leftover
# warworks_gs.tar would race a loose warworks-gs\ directory and
# OpenTTD picks whichever it scans first - so any deploy that doesn't
# clean both is unreliable.
function Reset-WarworksUserDir {
    $userDir = $Global:WarworksUserDir
    $grfDir  = Join-Path $userDir "newgrf"
    $gameDir = Join-Path $userDir "game"
    $aiDir   = Join-Path $userDir "ai"

    Write-Host "Cleaning Warworks artefacts under $userDir"

    # Files (tarballs + grf).
    $files = @(
        (Join-Path $grfDir  "warworks.grf"),
        (Join-Path $grfDir  "outpost.grf"),            # legacy name
        (Join-Path $gameDir "warworks_gs.tar"),
        (Join-Path $gameDir "outpost_gs.tar"),         # legacy name
        (Join-Path $gameDir "warworks_spike_gs.tar"),  # spike .tar form (if ever used)
        (Join-Path $aiDir   "warworks_dummy_ai.tar")
    )
    foreach ($f in $files) {
        if (Test-Path $f) {
            Remove-Item $f -Force
            Write-Host ("  REMOVED  {0}" -f (Resolve-Path $f -ErrorAction SilentlyContinue))
        }
    }

    # Loose-source directories.
    $dirs = @(
        (Join-Path $gameDir "warworks-gs"),
        (Join-Path $gameDir "warworks-spike-gs"),
        (Join-Path $aiDir   "warworks_dummy"),
        (Join-Path $aiDir   "idle-ai")
    )
    foreach ($d in $dirs) {
        if (Test-Path $d) {
            Remove-Item $d -Recurse -Force
            Write-Host ("  REMOVED  {0}\" -f $d)
        }
    }

    # Bananas-installed copies. The Content Downloader caches under
    # content_download\newgrf\ and content_download\game\. If the user
    # ever downloaded V1.10 from Bananas, those copies stay around AND
    # outrank the loose game\ / newgrf\ files by load order (same grfid
    # + different md5 = two variants OpenTTD presents as alternatives
    # in the NewGRF list, with the cached one often pre-enabled). So a
    # local V1.11 deploy can be silently masked by a V1.10 Bananas
    # download that's still on disk. Wipe both.
    $cdGrfDir  = Join-Path $userDir "content_download\newgrf"
    $cdGameDir = Join-Path $userDir "content_download\game"
    foreach ($base in @($cdGrfDir, $cdGameDir)) {
        if (-not (Test-Path $base)) { continue }
        # Anything matching warworks* or outpost* (legacy name).
        $hits = @(Get-ChildItem $base -Recurse -ErrorAction SilentlyContinue |
                  Where-Object { $_.Name -match '^(warworks|outpost)' })
        foreach ($h in $hits) {
            if ($h.PSIsContainer) {
                Remove-Item $h.FullName -Recurse -Force
                Write-Host ("  REMOVED  {0}\  (content_download cache)" -f $h.FullName)
            } else {
                Remove-Item $h.FullName -Force
                Write-Host ("  REMOVED  {0}     (content_download cache)" -f $h.FullName)
            }
        }
    }

    # Ensure the destination roots exist so subsequent copies don't trip.
    New-Item -ItemType Directory -Force -Path $grfDir  | Out-Null
    New-Item -ItemType Directory -Force -Path $gameDir | Out-Null
    New-Item -ItemType Directory -Force -Path $aiDir   | Out-Null

    Write-Host ""
}

# Copy a single file with a small status line. No timestamp/length
# short-circuit - we just wiped the dest, so always copy.
function Copy-Reported($src, $dst) {
    if (-not (Test-Path $src)) { Write-Error "Source missing: $src" }
    New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
    Copy-Item $src $dst -Force
    $s = Get-Item $src
    Write-Host ("  COPIED   {0,-32}  ({1:N0} B  {2:yyyy-MM-dd HH:mm:ss})" -f $s.Name, $s.Length, $s.LastWriteTime)
}

# Mirror a source directory to a destination via robocopy /MIR, with
# a one-line status. Errors at robocopy exit >= 8 (real failure).
function Mirror-Reported($src, $dst, $label) {
    if (-not (Test-Path $src)) { Write-Error "Source missing: $src" }
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    robocopy $src $dst /MIR /NJH /NJS /NDL /NP /NFL | Out-Null
    if ($LASTEXITCODE -ge 8) { Write-Error "robocopy failed for $label (code $LASTEXITCODE)." }
    $count = @(Get-ChildItem $dst -Recurse -File -ErrorAction SilentlyContinue).Count
    Write-Host ("  MIRRORED {0,-32}  ({1} file(s))" -f $label, $count)
}

# Launch OpenTTD, with optional -d script=4 capture to the Unraid share.
function Start-OpenTTDOrCapture([bool]$NoLaunch, [bool]$Capture) {
    if ($NoLaunch) {
        Write-Host "[-NoLaunch] skipping OpenTTD launch."
        return
    }
    if (-not (Test-Path $Global:WarworksOpenTTDExe)) {
        Write-Error "openttd.exe not found at: $Global:WarworksOpenTTDExe"
    }
    if (-not $Capture) {
        Write-Host "Launching OpenTTD..."
        Start-Process $Global:WarworksOpenTTDExe
        return
    }
    # Capture mode.
    $logDir = Join-Path $Global:WarworksShareRepo 'debug-logs'
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
    $stamp    = Get-Date -Format 'yyyyMMdd-HHmmss'
    $hostName = $env:COMPUTERNAME
    $logOut   = Join-Path $logDir ("openttd-{0}-{1}.log"        -f $hostName, $stamp)
    $logErr   = Join-Path $logDir ("openttd-{0}-{1}.stderr.log" -f $hostName, $stamp)
    Write-Host "Launching OpenTTD (capture mode, -d script=4)..."
    Write-Host "  stdout -> $logOut"
    Write-Host "  stderr -> $logErr"
    $proc = Start-Process -FilePath $Global:WarworksOpenTTDExe `
        -ArgumentList '-d', 'script=4' `
        -NoNewWindow `
        -RedirectStandardOutput $logOut `
        -RedirectStandardError  $logErr `
        -PassThru
    $proc.WaitForExit()
    Write-Host ""
    Write-Host "OpenTTD exited. Logs saved:"
    Write-Host ("  {0}  ({1:N0} bytes)" -f $logOut, (Get-Item $logOut).Length)
    Write-Host ("  {0}  ({1:N0} bytes)" -f $logErr, (Get-Item $logErr).Length)
}
