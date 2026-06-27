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

# All plausible OpenTTD data roots on a Windows box. OpenTTD loads
# content from its personal dir AND the install/baseset dir AND any
# Bananas content_download under those - and the personal dir can be
# the real Documents, a OneDrive-redirected Documents, a portable dir
# next to the .exe, or %APPDATA%. A stale GRF in ANY of them (esp. a
# Bananas download) overrides a freshly deployed one by GRFID and
# can't be removed from inside the game. We scan them all.
function Get-OpenTTDDataRoots {
    $cands = New-Object System.Collections.Generic.List[string]
    try { $cands.Add((Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'OpenTTD')) } catch {}
    $cands.Add((Join-Path $env:USERPROFILE 'Documents\OpenTTD'))
    $cands.Add((Join-Path $env:USERPROFILE 'OneDrive\Documents\OpenTTD'))
    if ($env:OneDrive)     { $cands.Add((Join-Path $env:OneDrive 'Documents\OpenTTD')) }
    if ($env:APPDATA)      { $cands.Add((Join-Path $env:APPDATA 'OpenTTD')) }
    if ($env:LOCALAPPDATA) { $cands.Add((Join-Path $env:LOCALAPPDATA 'OpenTTD')) }
    if ($Global:WarworksOpenTTDExe) { try { $cands.Add((Split-Path $Global:WarworksOpenTTDExe -Parent)) } catch {} }
    $cands.Add('C:\Program Files\OpenTTD')
    $cands.Add('C:\Program Files (x86)\OpenTTD')
    $cands.Add('C:\Program Files (x86)\Steam\steamapps\common\OpenTTD')
    $seen = @{}; $out = @()
    foreach ($c in $cands) {
        if (-not $c) { continue }
        $k = $c.TrimEnd('\').ToLower()
        if ($seen.ContainsKey($k)) { continue }
        $seen[$k] = $true
        if (Test-Path -LiteralPath $c -ErrorAction SilentlyContinue) { $out += $c }
    }
    return $out
}

# True if a .grf embeds one of our GRF's own strings. Matching on
# CONTENT (not filename) catches Bananas copies stored under a hashed
# or legacy name. Reads up to 4 MB (our GRF is ~60 KB; base-set GRFs
# are larger but never contain these strings).
function Test-IsWarworksGrf([string]$path) {
    try {
        $fs = [IO.File]::OpenRead($path)
        try {
            $len = [int][Math]::Min($fs.Length, 4MB)
            $buf = New-Object byte[] $len
            [void]$fs.Read($buf, 0, $len)
        } finally { $fs.Dispose() }
    } catch { return $false }
    $ascii = [Text.Encoding]::ASCII.GetString($buf)
    return ($ascii -match 'Warworks' -or $ascii -match 'Border Flag' -or $ascii -match 'Outpost radius')
}

# Deep, content-based hunt for stray Warworks artefacts across every
# OpenTTD data root. Reports every hit (path / size / timestamp); with
# -Remove, deletes them (skips what it can't, e.g. Program Files without
# admin, and says so). Returns the number of artefacts found.
function Invoke-WarworksDeepScan {
    param([switch]$Remove, [string]$KeepPath)

    $roots = Get-OpenTTDDataRoots
    Write-Host ""
    Write-Host ("Deep scan for stray Warworks artefacts ({0} data root(s)):" -f $roots.Count)
    foreach ($r in $roots) { Write-Host ("  root  {0}" -f $r) }

    $grfHits = @(); $gsHits = @()
    foreach ($r in $roots) {
        Get-ChildItem -LiteralPath $r -Recurse -File -Filter *.grf -ErrorAction SilentlyContinue |
            ForEach-Object { if (Test-IsWarworksGrf $_.FullName) { $grfHits += $_ } }
        Get-ChildItem -LiteralPath $r -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^(warworks|outpost).*_gs\.tar$' } |
            ForEach-Object { $gsHits += $_ }
        Get-ChildItem -LiteralPath $r -Recurse -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^(warworks|outpost)(-gs|-spike-gs)?$' -and (Test-Path (Join-Path $_.FullName 'info.nut')) } |
            ForEach-Object { $gsHits += $_ }
    }

    $total = $grfHits.Count + $gsHits.Count
    if ($total -eq 0) { Write-Host "  (none found)"; return 0 }

    $keepNorm = if ($KeepPath) { (Resolve-Path -LiteralPath $KeepPath -ErrorAction SilentlyContinue).Path } else { $null }
    foreach ($h in $grfHits) {
        $tag = if ($keepNorm -and $h.FullName -eq $keepNorm) { "  [keep]" } else { "" }
        Write-Host ("  GRF   {0}  ({1:N0} B  {2:yyyy-MM-dd HH:mm}){3}" -f $h.FullName, $h.Length, $h.LastWriteTime, $tag)
    }
    foreach ($h in $gsHits) { Write-Host ("  GS    {0}" -f $h.FullName) }

    if (-not $Remove) {
        Write-Host "  (report only - run a deploy to purge these, or pass -Remove)"
        return $total
    }

    $purged = 0; $failed = 0
    foreach ($h in @($grfHits + $gsHits)) {
        if ($keepNorm -and $h.FullName -eq $keepNorm) { continue }
        try {
            if ($h.PSIsContainer) { Remove-Item -LiteralPath $h.FullName -Recurse -Force -ErrorAction Stop }
            else { Remove-Item -LiteralPath $h.FullName -Force -ErrorAction Stop }
            Write-Host ("  PURGED   {0}" -f $h.FullName); $purged++
        } catch {
            Write-Host ("  !! COULD NOT REMOVE  {0}" -f $h.FullName)
            Write-Host ("     {0}" -f $_.Exception.Message)
            $failed++
        }
    }
    Write-Host ("  purged {0}, failed {1}" -f $purged, $failed)
    if ($failed -gt 0) { Write-Host "  (re-run this .bat from an ADMIN terminal to remove protected copies)" }
    return $total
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

    # Deep, content-based purge across EVERY OpenTTD data root (Bananas
    # downloads, OneDrive Documents, portable / install dirs, %APPDATA%).
    # This is what catches the "old GRF I can't override" case: a same-
    # GRFID copy stored under a non-warworks filename that the targeted
    # wipe above misses. Runs before the fresh copy lands.
    [void](Invoke-WarworksDeepScan -Remove)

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
