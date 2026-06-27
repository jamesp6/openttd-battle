# deploy-artillery.ps1
# Wipe any prior artillery_train.grf and copy the freshly-built one
# from the Unraid share. Optional OpenTTD launch.
#
# This profile is independent of the three Warworks Stage profiles.
# artillery_train.grf is the standalone development GRF for the
# rail-mounted artillery unit (Gustav). Gameplay code (cargo, range,
# GS hooks) is not in this GRF yet -- it's a visual + consist proof.
#
# Source on the Unraid share (kept in sync from the Mac every 5 min):
#   \\192.168.178.101\documents\code\openttd-battle\
#     mod\newgrf\artillery_train\artillery_train.grf
#
# Usage:
#   .\deploy-artillery.ps1                 # copy + launch
#   .\deploy-artillery.ps1 -NoLaunch       # copy only
#   .\deploy-artillery.ps1 -Capture        # launch with -d script=4
#   .\deploy-artillery.ps1 -KeepWarworks   # do NOT wipe other Warworks
#                                            artefacts (default behaviour
#                                            -- this profile never touches
#                                            warworks.grf / GS / AI)

param(
    [switch]$NoLaunch,
    [switch]$Capture,
    [switch]$KeepWarworks   # accepted for parity with the other launchers;
                            # this script never touches Warworks files
                            # regardless.
)

. (Join-Path $PSScriptRoot "_warworks-common.ps1")

Assert-WarworksShareReachable

$repo    = $Global:WarworksShareRepo
$grfSrc  = Join-Path $repo "mod\newgrf\artillery_train\artillery_train.grf"
$grfDst  = Join-Path $Global:WarworksUserDir "newgrf\artillery_train.grf"

if (-not (Test-Path $grfSrc)) {
    Write-Error "Missing source: $grfSrc`nHas the Mac sync (~/scripts/sync-openttd-battle) run and produced the GRF?"
}

Write-Host "Profile: Artillery Train (standalone dev GRF)"
Write-Host "Source:  $grfSrc"
Write-Host "User dir: $Global:WarworksUserDir"
Write-Host ""

# Targeted wipe -- only the artillery GRF, NEVER warworks.*
if (Test-Path $grfDst) {
    Remove-Item $grfDst -Force
    Write-Host ("  REMOVED  {0}" -f $grfDst)
}

# Bananas-cached copies (unlikely for a dev GRF that's never been
# published, but kept symmetric with deploy-stage1/2 behaviour).
$cdGrfDir = Join-Path $Global:WarworksUserDir "content_download\newgrf"
if (Test-Path $cdGrfDir) {
    $hits = @(Get-ChildItem $cdGrfDir -Recurse -ErrorAction SilentlyContinue |
              Where-Object { $_.Name -match '^artillery_train' })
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

New-Item -ItemType Directory -Force -Path (Split-Path $grfDst) | Out-Null

Write-Host "Deploying artillery_train.grf"
Copy-Reported $grfSrc $grfDst

Write-Host ""
Start-OpenTTDOrCapture $NoLaunch.IsPresent $Capture.IsPresent
