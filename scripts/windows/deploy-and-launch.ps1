# deploy-and-launch.ps1
# Copies any mod files that differ (newer on the Unraid share than on the
# laptop) into OpenTTD's user folders, then launches the game.
# No waiting/polling: it just syncs current state and runs.
#
# Glob-driven so renames / new files are picked up automatically:
#   mod\newgrf\*.grf -> Documents\OpenTTD\newgrf\
#   mod\gs\*.nut     -> Documents\OpenTTD\game\warworks-gs\  (mirrored)
#   ai\<each-folder> -> Documents\OpenTTD\ai\<each-folder>   (mirrored)
#
# Usage:
#   .\deploy-and-launch.ps1            # sync changed files + launch
#   .\deploy-and-launch.ps1 -NoLaunch  # sync only, don't start the game

param(
    [switch]$NoLaunch
)

# ---------------- CONFIG ----------------
$ShareRoot  = "\\192.168.178.101\documents\code\openttd-battle"
$UserDir    = Join-Path $env:USERPROFILE "Documents\OpenTTD"
$OpenTTDExe = "C:\Program Files\OpenTTD\openttd.exe"
# ----------------------------------------

$ErrorActionPreference = "Stop"

# GRF source: the committed compiled .grf lives in mod\newgrf (built on the
# VM by nmlc, then committed so it rides the Mac->NAS sync). It is NOT in
# mod\build — that dir is the CMake C++ build output and is sync-excluded.
$grfSrc   = Join-Path $ShareRoot "mod\newgrf"
$gsSrc    = Join-Path $ShareRoot "mod\gs"        # loose .nut Game Script source
$aiSrc    = Join-Path $ShareRoot "ai"
$grfDir   = Join-Path $UserDir "newgrf"
$gameDir  = Join-Path $UserDir "game"
$gsDstName = "warworks-gs"                        # folder name created under game\
$aiDstDir = Join-Path $UserDir "ai"

# Reachability
if (-not (Test-Path $ShareRoot)) {
    Write-Error "Cannot reach the Unraid share: $ShareRoot`nIs the network up / mapped?"
}
if (-not (Test-Path $grfSrc)) { Write-Error "Missing on share: $grfSrc" }

Write-Host "OpenTTD user dir: $UserDir"
Write-Host ""

# Copy a single file only if source is newer, differs in size, or dest missing.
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

# Remove stale artifacts from earlier deploys under the old "outpost" name.
# Exact-name only, so other NewGRFs/GS in those folders are never touched.
# Includes the .tar GS builds (now superseded by the loose mod\gs folder) so
# the game doesn't list two copies of the same Game Script.
$legacy = @(
    (Join-Path $grfDir  "outpost.grf"),
    (Join-Path $gameDir "outpost_gs.tar"),
    (Join-Path $gameDir "warworks_gs.tar")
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

Write-Host "Syncing NewGRF (*.grf) -> $grfDir"
$grfs = Get-ChildItem $grfSrc -Filter *.grf -File -ErrorAction SilentlyContinue
if (-not $grfs) { Write-Host "  (none found)" }
foreach ($f in $grfs) { Sync-File $f.FullName (Join-Path $grfDir $f.Name) }

# Game Script: mirror loose .nut source folder so edits take effect without
# rebuilding the .tar. Lands in game\<gsDstName>\ (OpenTTD reads it as a GS).
$gsDst = Join-Path $gameDir $gsDstName
Write-Host "Mirroring Game Script (mod\gs) -> $gsDst"
if (Test-Path $gsSrc) {
    New-Item -ItemType Directory -Force -Path $gsDst | Out-Null
    robocopy $gsSrc $gsDst /MIR /NJH /NJS /NDL /NP /NFL | Out-Null
    if ($LASTEXITCODE -ge 8) { Write-Error "robocopy failed for Game Script (code $LASTEXITCODE)." }
    Write-Host ("  mirrored {0} (.nut source)" -f $gsDstName)
} else {
    Write-Host "  (no mod\gs on share)"
}

# Each subfolder of the share's ai\ is a loose-file AI; mirror them all.
# robocopy /MIR copies only changed files (and removes ones deleted on the share).
Write-Host "Mirroring AI folders -> $aiDstDir"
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
    Write-Host "  (no ai\ on share)"
}

Write-Host ""

# Launch
if (-not $NoLaunch) {
    if (-not (Test-Path $OpenTTDExe)) { Write-Error "openttd.exe not found at: $OpenTTDExe" }
    Write-Host "Launching OpenTTD..."
    Start-Process $OpenTTDExe
}
