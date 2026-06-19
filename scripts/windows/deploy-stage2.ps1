# deploy-stage2.ps1
# Wipe the Warworks bits, mirror the active dev branch's loose GS +
# NewGRF + AI from the Unraid share, launch OpenTTD.
#
# This is the profile you use to test in-progress Stage-2.x combat
# work. The GS comes as loose .nut files (not a .tar) so config.nut
# edits on the Mac propagate to Windows via the next launchd sync,
# without rebuilding any tarball.
#
# Source on the Unraid share (kept in sync from the Mac every 5 min):
#   \\192.168.178.101\documents\code\openttd-battle\
#     mod\newgrf\warworks.grf
#     mod\gs\                  (13 .nut files + lang\english.txt)
#     mod\ai\<folder>\         (e.g. warworks_dummy)
#
# Usage:
#   .\deploy-stage2.ps1                    # mirror + launch
#   .\deploy-stage2.ps1 -NoLaunch          # mirror only
#   .\deploy-stage2.ps1 -Capture           # launch with -d script=4

param(
    [switch]$NoLaunch,
    [switch]$Capture
)

. (Join-Path $PSScriptRoot "_warworks-common.ps1")

Assert-WarworksShareReachable

$repo    = $Global:WarworksShareRepo
$grfSrc  = Join-Path $repo "mod\newgrf"
$gsSrc   = Join-Path $repo "mod\gs"
$aiSrc   = Join-Path $repo "mod\ai"

if (-not (Test-Path $grfSrc)) { Write-Error "Missing: $grfSrc" }
if (-not (Test-Path $gsSrc))  { Write-Error "Missing: $gsSrc" }

Write-Host "Profile: Stage-2 dev (active feature branch via Unraid mirror)"
Write-Host "Source:  $repo"
Write-Host "User dir: $Global:WarworksUserDir"
Write-Host ""

Reset-WarworksUserDir

# NewGRF: any warworks.grf (and friends) under mod\newgrf\ - the Mac
# sync runs nmlc on the VM and writes the compiled .grf back to the
# share, so the latest build is always there.
$grfDst = Join-Path $Global:WarworksUserDir "newgrf"
Write-Host "Deploying NewGRF (mod\newgrf\*.grf)"
$grfs = Get-ChildItem $grfSrc -Filter *.grf -File -ErrorAction SilentlyContinue
if (-not $grfs) {
    Write-Host "  (none found - has the Mac sync + VM nmlc step run yet?)"
}
foreach ($f in $grfs) {
    Copy-Reported $f.FullName (Join-Path $grfDst $f.Name)
}

# Game Script: loose mirror into game\warworks-gs\ so OpenTTD picks
# it up as an unpacked GS package (matches what loose .nut testing
# expects). Verifies the Stage-2 module set is present.
$gsDst = Join-Path $Global:WarworksUserDir "game\warworks-gs"
Write-Host ""
Write-Host "Mirroring Game Script (mod\gs)"
Mirror-Reported $gsSrc $gsDst "warworks-gs"

$expected = @(
    'main.nut', 'info.nut', 'config.nut',
    'util.nut', 'events.nut', 'victory.nut',
    'hq.nut', 'industries.nut', 'territory.nut',
    'setup.nut', 'testharness.nut',
    'combat.nut', 'lifecycle.nut',
    'sweep.nut'
)
$missing = @()
foreach ($name in $expected) {
    if (-not (Test-Path (Join-Path $gsDst $name))) { $missing += $name }
}
if ($missing.Count -gt 0) {
    Write-Error ("Missing GS module(s): {0}. The mod will fail to load. Re-run the Mac sync (~/scripts/sync-openttd-battle) and retry." -f ([string]::Join(', ', $missing)))
}
$langDst = Join-Path $gsDst 'lang'
if (-not (Test-Path $langDst)) {
    Write-Host "  WARN: warworks-gs\lang missing - welcome briefing will fall back to plain text."
}

# AI folders (e.g. mod\ai\warworks_dummy) - Stage 2.0 training-dummy
# auto-spawn detects this AI by company name.
if (Test-Path $aiSrc) {
    Write-Host ""
    Write-Host "Mirroring AI folders (mod\ai)"
    $aiFolders = Get-ChildItem $aiSrc -Directory -ErrorAction SilentlyContinue
    if (-not $aiFolders) {
        Write-Host "  (no AI folders found)"
    }
    foreach ($d in $aiFolders) {
        $dst = Join-Path $Global:WarworksUserDir ("ai\" + $d.Name)
        Mirror-Reported $d.FullName $dst $d.Name
    }
}

Write-Host ""
Start-OpenTTDOrCapture $NoLaunch.IsPresent $Capture.IsPresent
