# deploy-spike.ps1
# Wipe the Warworks bits, mirror the Stage-2.1 spike GS + the
# IdleTestAI puppet, launch OpenTTD. NewGRF still goes in (the spike
# uses the Warworks industries).
#
# The spike does NOT auto-load - pick it from the in-game GS dialog
# ("Warworks Spike (2.1)") so the regular Stage-2 GS doesn't fire
# alongside it.
#
# Source on the Unraid share:
#   \\192.168.178.101\documents\code\openttd-battle\
#     mod\newgrf\warworks.grf
#     testing\spike_gs\                       (main.nut, info.nut, builder.nut)
#     testing\scenarios\_runner\idle-ai\      (idle AI puppet)
#
# Usage:
#   .\deploy-spike.ps1                    # mirror + launch
#   .\deploy-spike.ps1 -NoLaunch          # mirror only
#   .\deploy-spike.ps1 -Capture           # launch with -d script=4

param(
    [switch]$NoLaunch,
    [switch]$Capture
)

. (Join-Path $PSScriptRoot "_warworks-common.ps1")

Assert-WarworksShareReachable

$repo       = $Global:WarworksShareRepo
$grfSrc     = Join-Path $repo "mod\newgrf"
$spikeGsSrc = Join-Path $repo "testing\spike_gs"
$idleAiSrc  = Join-Path $repo "testing\scenarios\_runner\idle-ai"

if (-not (Test-Path $grfSrc))     { Write-Error "Missing: $grfSrc" }
if (-not (Test-Path $spikeGsSrc)) { Write-Error "Missing: $spikeGsSrc" }
if (-not (Test-Path $idleAiSrc))  { Write-Error "Missing: $idleAiSrc" }

Write-Host "Profile: Stage-2.1 spike GS + IdleTestAI"
Write-Host "Source:  $repo"
Write-Host "User dir: $Global:WarworksUserDir"
Write-Host ""

Reset-WarworksUserDir

# NewGRF.
$grfDst = Join-Path $Global:WarworksUserDir "newgrf"
Write-Host "Deploying NewGRF (mod\newgrf\*.grf)"
$grfs = Get-ChildItem $grfSrc -Filter *.grf -File -ErrorAction SilentlyContinue
if (-not $grfs) {
    Write-Host "  (none found - has the Mac sync + VM nmlc step run yet?)"
}
foreach ($f in $grfs) {
    Copy-Reported $f.FullName (Join-Path $grfDst $f.Name)
}

# Spike GS - explicitly NOT mirrored as warworks-gs, so the regular
# Stage-2 GS won't auto-pick. Operator selects from the GS dialog.
$spikeDst = Join-Path $Global:WarworksUserDir "game\warworks-spike-gs"
Write-Host ""
Write-Host "Mirroring spike Game Script (testing\spike_gs)"
Mirror-Reported $spikeGsSrc $spikeDst "warworks-spike-gs"

$spikeExpected = @('main.nut', 'info.nut', 'builder.nut')
$spikeMissing = @()
foreach ($name in $spikeExpected) {
    if (-not (Test-Path (Join-Path $spikeDst $name))) { $spikeMissing += $name }
}
if ($spikeMissing.Count -gt 0) {
    Write-Host ("  WARN: Spike GS missing file(s): {0}" -f ([string]::Join(', ', $spikeMissing)))
}

# IdleTestAI puppet so the spike has a second company to probe against.
$idleDst = Join-Path $Global:WarworksUserDir "ai\idle-ai"
Write-Host ""
Write-Host "Mirroring IdleTestAI (testing\scenarios\_runner\idle-ai)"
Mirror-Reported $idleAiSrc $idleDst "idle-ai"

Write-Host ""
Write-Host "Remember: the spike does NOT auto-load. In the OpenTTD GS"
Write-Host "selector, pick 'Warworks Spike (2.1)' and start a new game."
Write-Host ""
Start-OpenTTDOrCapture $NoLaunch.IsPresent $Capture.IsPresent
