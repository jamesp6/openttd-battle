# deploy-and-launch.ps1
# Syncs the Warworks mod artefacts from the Unraid share onto the
# laptop's OpenTTD user folder, then launches vanilla OpenTTD.
#
# Stage 2.0 is mod-only — no engine fork is required. The pulse
# system tracks damage in a GS-side shadow dict, so stock vanilla
# OpenTTD runs the GS without any patched API.
#
# Stage 2.0B (2026-06-11) split the GS monolith into 11 per-domain
# modules. main.nut is now the require-root; the other modules
# (util / events / victory / hq / industries / territory / setup /
# testharness / combat / lifecycle) attach methods onto MainGS at
# require time. robocopy /MIR picks up all of them automatically —
# no per-file enumeration needed — but the post-sync sanity check
# below explicitly verifies the expected module set so a future
# missing-file regression is caught BEFORE the player launches.
#
# Layout under the share root (\\192.168.178.101\documents\code\openttd-battle\):
#   mod\newgrf\*.grf            -> %USERPROFILE%\Documents\OpenTTD\newgrf\
#   mod\gs\*.nut                -> %USERPROFILE%\Documents\OpenTTD\game\warworks-gs\        (mirrored)
#   mod\gs\lang\*.txt           -> %USERPROFILE%\Documents\OpenTTD\game\warworks-gs\lang\
#   mod\ai\<folder>\*.nut       -> %USERPROFILE%\Documents\OpenTTD\ai\<folder>\             (mirrored)
#   testing\spike_gs\*.nut      -> %USERPROFILE%\Documents\OpenTTD\game\warworks-spike-gs\  (mirrored, Stage 2.1)
#   testing\scenarios\_runner\idle-ai\*.nut -> %USERPROFILE%\Documents\OpenTTD\ai\idle-ai\  (mirrored, Stage 2.1)
#
# Usage:
#   .\deploy-and-launch.ps1            # sync changed files + launch
#   .\deploy-and-launch.ps1 -NoLaunch  # sync only
#   .\deploy-and-launch.ps1 -Capture   # launch with -d script=4 and capture
#                                      # stderr/stdout to a timestamped log
#                                      # on the Unraid share so the dev box
#                                      # can read it without copying files.

param(
    [switch]$NoLaunch,
    [switch]$Capture
)

# ---------------- CONFIG ----------------
$ShareRoot  = "\\192.168.178.101\documents\code\openttd-battle"
$UserDir    = Join-Path $env:USERPROFILE "Documents\OpenTTD"
$OpenTTDExe = "C:\Program Files\OpenTTD\openttd.exe"
# ----------------------------------------

$ErrorActionPreference = "Stop"

$grfSrc       = Join-Path $ShareRoot "mod\newgrf"
$gsSrc        = Join-Path $ShareRoot "mod\gs"
$aiSrc        = Join-Path $ShareRoot "mod\ai"
$spikeGsSrc   = Join-Path $ShareRoot "testing\spike_gs"
$idleAiSrc    = Join-Path $ShareRoot "testing\scenarios\_runner\idle-ai"
$grfDir       = Join-Path $UserDir "newgrf"
$gameDir      = Join-Path $UserDir "game"
$gsDstName    = "warworks-gs"
$spikeDstName = "warworks-spike-gs"
$aiDstDir     = Join-Path $UserDir "ai"

if (-not (Test-Path $ShareRoot)) {
    Write-Error "Cannot reach the Unraid share: $ShareRoot`nIs the network up / mapped?"
}
if (-not (Test-Path $grfSrc)) { Write-Error "Missing on share: $grfSrc" }

Write-Host "OpenTTD user dir: $UserDir"
Write-Host ""

function Sync-File($src, $dst) {
    New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
    $s = Get-Item $src
    $copy = $true
    if (Test-Path $dst) {
        $d = Get-Item $dst
        if ($s.LastWriteTime -le $d.LastWriteTime -and $s.Length -eq $d.Length) { $copy = $false }
    }
    if ($copy) {
        Copy-Item $src $dst -Force
        Write-Host ("  COPIED   {0}  ({1:yyyy-MM-dd HH:mm:ss})" -f $s.Name, $s.LastWriteTime)
    } else {
        Write-Host ("  skipped  {0}  (up to date)" -f $s.Name)
    }
}

# Clean up artefacts from earlier deploys.
$legacy = @(
    (Join-Path $grfDir  "outpost.grf"),
    (Join-Path $gameDir "outpost_gs.tar"),
    (Join-Path $gameDir "warworks_gs.tar"),
    (Join-Path $aiDstDir "warworks_dummy_ai.tar")
)
$removedAny = $false
foreach ($old in $legacy) {
    if (Test-Path $old) {
        Remove-Item $old -Force
        Write-Host ("  REMOVED  {0}  (legacy)" -f (Split-Path $old -Leaf))
        $removedAny = $true
    }
}
if (-not $removedAny) { Write-Host "Cleanup: no legacy files present." }
Write-Host ""

# NewGRF: warworks.grf (compiled by nmlc on the VM and committed back).
Write-Host "Syncing NewGRF (*.grf) -> $grfDir"
$grfs = Get-ChildItem $grfSrc -Filter *.grf -File -ErrorAction SilentlyContinue
if (-not $grfs) { Write-Host "  (none found)" }
foreach ($f in $grfs) { Sync-File $f.FullName (Join-Path $grfDir $f.Name) }

# Game Script: mirror loose .nut source so config.nut edits take
# effect without rebuilding the tar. /MIR is recursive and picks
# up the Stage 2.0B per-domain modules (combat / hq / territory /
# ...) automatically, plus the lang\ subdir for the welcome
# briefing story page strings.
$gsDst = Join-Path $gameDir $gsDstName
Write-Host "Mirroring Game Script (mod\gs) -> $gsDst"
if (Test-Path $gsSrc) {
    New-Item -ItemType Directory -Force -Path $gsDst | Out-Null
    robocopy $gsSrc $gsDst /MIR /NJH /NJS /NDL /NP /NFL | Out-Null
    if ($LASTEXITCODE -ge 8) { Write-Error "robocopy failed for Game Script (code $LASTEXITCODE)." }

    # Post-sync sanity check: confirm every expected module landed.
    # If main.nut requires foo.nut and foo.nut is missing, the GS
    # will fail to load at game start with no obvious clue - catch
    # that here, BEFORE launch.
    $expected = @(
        'main.nut', 'info.nut', 'config.nut',
        'util.nut', 'events.nut', 'victory.nut',
        'hq.nut', 'industries.nut', 'territory.nut',
        'setup.nut', 'testharness.nut',
        'combat.nut', 'lifecycle.nut'
    )
    $missing = @()
    foreach ($name in $expected) {
        if (-not (Test-Path (Join-Path $gsDst $name))) { $missing += $name }
    }
    $gotFiles = @(Get-ChildItem $gsDst -Filter *.nut -File | ForEach-Object { $_.Name })
    $gotList  = [string]::Join(', ', $gotFiles)
    Write-Host "  mirrored $gsDstName ($($gotFiles.Count) .nut files: $gotList)"
    if ($missing.Count -gt 0) {
        $missList = [string]::Join(', ', $missing)
        Write-Error "Missing GS module(s) under $gsDst : $missList. The mod will fail to load. Re-check the share or re-run the Mac sync (~/scripts/sync-openttd-battle)."
    }

    # Also confirm the lang dir mirrored (welcome briefing strings).
    $langDst = Join-Path $gsDst 'lang'
    if (Test-Path $langDst) {
        $langCount = @(Get-ChildItem $langDst -Filter *.txt -File -ErrorAction SilentlyContinue).Count
        Write-Host "  mirrored $gsDstName\lang ($langCount .txt file(s))"
    } else {
        Write-Host "  WARN: $gsDstName\lang missing - welcome briefing strings may not render."
    }
} else {
    Write-Host "  (no mod\gs on share)"
}

# AI folders: include the bundled Warworks Dummy companion AI at
# mod\ai\warworks_dummy. Stage 2.0 needs this AI loaded for the
# training-dummy auto-spawn to fire (the GS detects it by company name).
Write-Host "Mirroring AI folders (mod\ai) -> $aiDstDir"
if (Test-Path $aiSrc) {
    $aiFolders = Get-ChildItem $aiSrc -Directory -ErrorAction SilentlyContinue
    if (-not $aiFolders) { Write-Host "  (none found)" }
    foreach ($d in $aiFolders) {
        $dst = Join-Path $aiDstDir $d.Name
        New-Item -ItemType Directory -Force -Path $dst | Out-Null
        robocopy $d.FullName $dst /MIR /NJH /NJS /NDL /NP /NFL | Out-Null
        if ($LASTEXITCODE -ge 8) { Write-Error "robocopy failed for AI '$($d.Name)' (code $LASTEXITCODE)." }
        Write-Host ("  mirrored {0}" -f $d.Name)
    }
} else {
    Write-Host "  (no mod\ai\ on share)"
}

Write-Host ""

# Stage 2.1 — Warworks Spike (2.1) GS. Throwaway 2-company fixture +
# probe matrix used to verify cross-company demolition primitives.
# Mirrored as loose .nut into Documents\OpenTTD\game\warworks-spike-gs\
# so OpenTTD's GS scanner picks it up. Operator picks the GS from the
# in-game GS dialog; it does NOT auto-load.
$spikeDst = Join-Path $gameDir $spikeDstName
Write-Host "Mirroring spike Game Script (testing\spike_gs) -> $spikeDst"
if (Test-Path $spikeGsSrc) {
    New-Item -ItemType Directory -Force -Path $spikeDst | Out-Null
    robocopy $spikeGsSrc $spikeDst /MIR /NJH /NJS /NDL /NP /NFL | Out-Null
    if ($LASTEXITCODE -ge 8) { Write-Error "robocopy failed for spike GS (code $LASTEXITCODE)." }
    $spikeFiles = @(Get-ChildItem $spikeDst -Filter *.nut -File | ForEach-Object { $_.Name })
    Write-Host "  mirrored $spikeDstName ($($spikeFiles.Count) .nut files: $([string]::Join(', ', $spikeFiles)))"
    $spikeExpected = @('main.nut', 'info.nut', 'builder.nut')
    $spikeMissing = @()
    foreach ($name in $spikeExpected) {
        if (-not (Test-Path (Join-Path $spikeDst $name))) { $spikeMissing += $name }
    }
    if ($spikeMissing.Count -gt 0) {
        $msg = [string]::Join(', ', $spikeMissing)
        Write-Host "  WARN: Spike GS missing file(s): $msg"
    }
} else {
    Write-Host "  (no testing\spike_gs on share)"
}

# Stage 2.1 — IdleTestAI puppet. Used by the spike GS so two
# companies exist (one human + one AI) and the probe matrix can fire.
# Mirrored from testing\scenarios\_runner\idle-ai\ into
# Documents\OpenTTD\ai\idle-ai\.
$idleAiDst = Join-Path $aiDstDir "idle-ai"
Write-Host "Mirroring IdleTestAI (testing\scenarios\_runner\idle-ai) -> $idleAiDst"
if (Test-Path $idleAiSrc) {
    New-Item -ItemType Directory -Force -Path $idleAiDst | Out-Null
    robocopy $idleAiSrc $idleAiDst /MIR /NJH /NJS /NDL /NP /NFL | Out-Null
    if ($LASTEXITCODE -ge 8) { Write-Error "robocopy failed for IdleTestAI (code $LASTEXITCODE)." }
    $idleFiles = @(Get-ChildItem $idleAiDst -Filter *.nut -File | ForEach-Object { $_.Name })
    Write-Host "  mirrored idle-ai ($($idleFiles.Count) .nut files: $([string]::Join(', ', $idleFiles)))"
} else {
    Write-Host "  (no testing\scenarios\_runner\idle-ai on share)"
}

Write-Host ""

if (-not $NoLaunch) {
    if (-not (Test-Path $OpenTTDExe)) { Write-Error "openttd.exe not found at: $OpenTTDExe" }
    if ($Capture) {
        # Drop the capture log on the Unraid share so the Mac dev box
        # can read it directly from
        # \\192.168.178.101\documents\code\openttd-battle\debug-logs\.
        $logDir = Join-Path $ShareRoot 'debug-logs'
        New-Item -ItemType Directory -Force -Path $logDir | Out-Null
        $stamp    = Get-Date -Format 'yyyyMMdd-HHmmss'
        $hostName = $env:COMPUTERNAME
        $logOut   = Join-Path $logDir ("openttd-{0}-{1}.log"        -f $hostName, $stamp)
        $logErr   = Join-Path $logDir ("openttd-{0}-{1}.stderr.log" -f $hostName, $stamp)
        Write-Host "Launching OpenTTD (capture mode)..."
        Write-Host "  -d script=4"
        Write-Host "  stdout -> $logOut"
        Write-Host "  stderr -> $logErr"
        Write-Host ""
        Write-Host "Reproduce the bug, then quit OpenTTD. The log will close itself."
        $proc = Start-Process -FilePath $OpenTTDExe `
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
    } else {
        Write-Host "Launching OpenTTD..."
        Start-Process $OpenTTDExe
    }
}
