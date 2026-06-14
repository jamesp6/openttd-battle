# deploy-stage1.ps1
# Wipe the Warworks bits from the OpenTTD user dir, drop the released
# Stage-1.x tarball + grf in place, launch OpenTTD.
#
# This is the profile you use to test what would be uploaded to
# BaNaNaS - it pulls from the release directory (a .tar package, the
# same shape players will get from the Content Downloader), not from
# the active dev branch. Stage-2.x combat code is intentionally NOT
# included.
#
# Source on the Unraid share:
#   \\192.168.178.101\documents\code\openttd-battle-releases\<release>\
#     warworks.grf
#     warworks_gs.tar
#     SHA256SUMS, RELEASE-NOTES.md, git-ref.txt   (informational)
#
# Usage:
#   .\deploy-stage1.ps1                    # default release (stage-1.11),
#                                          # loose-extract (Bananas tar is
#                                          # mirrored as a loose dir so the
#                                          # GS scanner picks it up under
#                                          # game\warworks-gs\)
#   .\deploy-stage1.ps1 -Release stage-1.12
#   .\deploy-stage1.ps1 -Tar               # drop the .tar in place as-is
#                                          # instead of extracting. This is
#                                          # how Bananas hosts it. Use to
#                                          # smoke-test the upload package
#                                          # itself, NOT just the code.
#   .\deploy-stage1.ps1 -NoLaunch          # deploy only, don't launch
#   .\deploy-stage1.ps1 -Capture           # launch with -d script=4

param(
    [string]$Release = "stage-1.11",
    [switch]$Tar,
    [switch]$NoLaunch,
    [switch]$Capture
)

. (Join-Path $PSScriptRoot "_warworks-common.ps1")

Assert-WarworksShareReachable

$releaseDir = Join-Path $Global:WarworksShareReleases $Release
if (-not (Test-Path $releaseDir)) {
    Write-Error "Release dir not found on share: $releaseDir"
}

$grfSrc = Join-Path $releaseDir "warworks.grf"
$tarSrc = Join-Path $releaseDir "warworks_gs.tar"
foreach ($p in @($grfSrc, $tarSrc)) {
    if (-not (Test-Path $p)) { Write-Error "Missing in release: $p" }
}

Write-Host "Profile: Stage-1 release ($Release)"
Write-Host "Source:  $releaseDir"
Write-Host "User dir: $Global:WarworksUserDir"
Write-Host ""

Reset-WarworksUserDir

$grfDst = Join-Path $Global:WarworksUserDir "newgrf\warworks.grf"
$tarDst = Join-Path $Global:WarworksUserDir "game\warworks_gs.tar"
$looseDst = Join-Path $Global:WarworksUserDir "game\warworks-gs"

Write-Host "Deploying Stage-1 artefacts ($Release)"
Copy-Reported $grfSrc $grfDst

if ($Tar) {
    Write-Host "[-Tar] dropping the release tarball in place (Bananas-shape test)"
    Copy-Reported $tarSrc $tarDst
} else {
    # Default: extract the release tar into a loose game\warworks-gs\
    # directory. Avoids a Windows-side tar-scanner edge case where a
    # `./info.nut`-rooted Bananas-shape tar isn't picked up from the
    # local game\ dir. Bananas itself hosts the .tar form fine because
    # the Content Downloader normalises it on install.
    Write-Host "Extracting release tar -> $looseDst"
    if (Test-Path $looseDst) { Remove-Item $looseDst -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $looseDst | Out-Null
    # tar.exe is bundled with Windows 10 1803+ (bsdtar). -x extract,
    # -f file, -C target dir. --strip-components 1 drops the leading
    # `./` so the loose dir doesn't get a useless top-level dot dir.
    tar.exe -xf $tarSrc -C $looseDst
    if ($LASTEXITCODE -ne 0) {
        Write-Error "tar.exe failed extracting $tarSrc -> $looseDst (code $LASTEXITCODE). Need Windows 10 1803+ for bundled bsdtar, or use -Tar to skip extraction."
    }
    $entries = @(Get-ChildItem $looseDst -Recurse -File | ForEach-Object { $_.FullName.Substring($looseDst.Length + 1) })
    Write-Host ("  EXTRACTED warworks-gs\           ({0} file(s): {1})" -f $entries.Count, ([string]::Join(', ', $entries)))
    # Sanity check: the required entry points must exist after extract.
    $required = @('info.nut', 'main.nut')
    foreach ($name in $required) {
        $p = Join-Path $looseDst $name
        if (-not (Test-Path $p)) {
            Write-Error "Required file missing after extract: $p. The release tar may be malformed."
        }
    }
    $langP = Join-Path $looseDst 'lang\english.txt'
    if (-not (Test-Path $langP)) {
        Write-Host "  WARN: lang\english.txt missing - welcome briefing will fall back to plain text."
    }
}

# If the release ships SHA256SUMS, verify both source artefacts
# against the manifest so the player notices a corrupt or partial
# share copy BEFORE launching. Always verifies the .tar source even
# when we extract it locally, so the integrity of the upload package
# itself is confirmed.
$sumsSrc = Join-Path $releaseDir "SHA256SUMS"
if (Test-Path $sumsSrc) {
    Write-Host ""
    Write-Host "Verifying SHA-256 against release manifest"
    foreach ($line in Get-Content $sumsSrc) {
        if ($line -match '^([0-9a-fA-F]{64})\s+(\S+)$') {
            $expected = $Matches[1].ToLower()
            $name     = $Matches[2]
            $src      = Join-Path $releaseDir $name
            if (-not (Test-Path $src)) { continue }
            $actual = (Get-FileHash $src -Algorithm SHA256).Hash.ToLower()
            if ($actual -eq $expected) {
                Write-Host ("  OK   {0}" -f $name)
            } else {
                Write-Error ("Checksum mismatch for {0}`n  expected {1}`n  got      {2}" -f $name, $expected, $actual)
            }
        }
    }
}

Write-Host ""
Start-OpenTTDOrCapture $NoLaunch.IsPresent $Capture.IsPresent
