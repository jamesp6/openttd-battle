# deploy-latest.ps1
# Browse the Unraid release area, find the HIGHEST sub-stage folder for a
# given major stage, deploy its mod artifacts, launch OpenTTD.
#
# The release area holds one folder per sub-stage, named `stage-<label>`
# (e.g. stage-1.13, stage-2.3c). Both the blessed-release publisher and
# the live auto-publish (repo STAGE file) write there. "Latest for major
# stage N" = the highest-versioned `stage-N.*` folder, which for the
# in-progress major stage is the current build.
#
# Source on the Unraid share:
#   \\192.168.178.101\documents\code\openttd-battle-releases\stage-<label>\
#     <something>.grf
#     <something>_gs.tar
#     <something>_ai.tar        (optional; stage >= 2)
#     SHA256SUMS                (optional; verified if present)
#     README.txt / RELEASE-NOTES.md / RELEASE.txt  (informational)
#
# Usage:
#   .\deploy-latest.ps1 -Stage 1            # latest stage-1.* (e.g. stage-1.13)
#   .\deploy-latest.ps1 -Stage 2            # latest stage-2.* (current build)
#   .\deploy-latest.ps1 -Stage 3            # latest stage-3.* (once it exists)
#   .\deploy-latest.ps1 -Stage 2 -Tar       # drop the GS .tar in place as-is
#                                           # (BaNaNaS shape) instead of extract
#   .\deploy-latest.ps1 -Stage 2 -NoLaunch  # deploy only, don't launch
#   .\deploy-latest.ps1 -Stage 2 -Capture   # launch with -d script=4

param(
    [Parameter(Mandatory = $true)]
    [int]$Stage,
    [switch]$Tar,
    [switch]$NoLaunch,
    [switch]$Capture
)

. (Join-Path $PSScriptRoot "_warworks-common.ps1")

Assert-WarworksShareReachable

$releasesRoot = $Global:WarworksShareReleases
if (-not (Test-Path $releasesRoot)) {
    Write-Error "Release area not found on share: $releasesRoot"
}

# --- Find the highest sub-stage folder for this major stage -------------
# Folder names: stage-<major>.<minor>[<letter...>][-<word>]
#   stage-1.13            -> major 1, minor 13, letter ''
#   stage-2.3c            -> major 2, minor 3,  letter 'c'
#   stage-1.10-finished   -> major 1, minor 10, letter '' (trailing word ignored)
# Sort key: (minor, letterRank). letterRank: '' = 0, a = 1, b = 2, ...
$pattern = "^stage-$Stage\.(\d+)([a-z]*)"
$candidates =
    Get-ChildItem $releasesRoot -Directory -ErrorAction SilentlyContinue |
    ForEach-Object {
        if ($_.Name -match $pattern) {
            $minor  = [int]$Matches[1]
            $letter = $Matches[2]
            $letterRank = if ([string]::IsNullOrEmpty($letter)) { 0 }
                          else { [int][char]$letter[0] - [int][char]'a' + 1 }
            [pscustomobject]@{
                Dir        = $_
                Name       = $_.Name
                Minor      = $minor
                LetterRank = $letterRank
            }
        }
    }

if (-not $candidates) {
    Write-Error "No release folders found for major stage $Stage (looked for stage-$Stage.* under $releasesRoot)."
}

$chosen =
    $candidates |
    Sort-Object Minor, LetterRank |
    Select-Object -Last 1

$releaseDir = $chosen.Dir.FullName

Write-Host ("Profile: latest Stage-{0} release" -f $Stage)
Write-Host ("Chosen:  {0}" -f $chosen.Name)
if ($candidates.Count -gt 1) {
    $others = ($candidates | Where-Object { $_.Name -ne $chosen.Name } | ForEach-Object { $_.Name }) -join ', '
    Write-Host ("Other stage-{0}.* folders present: {1}" -f $Stage, $others)
}
Write-Host ("Source:  {0}" -f $releaseDir)
Write-Host ("User dir: {0}" -f $Global:WarworksUserDir)
Write-Host ""

# --- Locate artifacts in the chosen folder ------------------------------
# Glob by suffix so the Stage 2->3 warworks.* -> quartermaster.* rename
# needs no edit here. Exclude dev fixtures (spike GS).
function Get-OneArtifact($dir, $filter, $excludePattern) {
    $hits = @(
        Get-ChildItem $dir -Filter $filter -File -ErrorAction SilentlyContinue |
        Where-Object { -not ($excludePattern -and $_.Name -match $excludePattern) }
    )
    return $hits
}

$grfs = Get-OneArtifact $releaseDir '*.grf' $null
$gsTars = Get-OneArtifact $releaseDir '*_gs.tar' 'spike'
$aiTars = Get-OneArtifact $releaseDir '*_ai.tar' 'spike'

if ($grfs.Count -eq 0)   { Write-Error "No .grf in $releaseDir" }
if ($gsTars.Count -eq 0)  { Write-Error "No *_gs.tar in $releaseDir" }
if ($gsTars.Count -gt 1)  { Write-Error ("Ambiguous: {0} *_gs.tar files in {1}" -f $gsTars.Count, $releaseDir) }
$gsTar = $gsTars[0]

Reset-WarworksUserDir

# --- NewGRF -------------------------------------------------------------
$grfDst = Join-Path $Global:WarworksUserDir "newgrf"
Write-Host "Deploying NewGRF (*.grf)"
foreach ($f in $grfs) {
    Copy-Reported $f.FullName (Join-Path $grfDst $f.Name)
}

# --- Game Script --------------------------------------------------------
if ($Tar) {
    Write-Host ""
    Write-Host "[-Tar] dropping the GS tarball in place (BaNaNaS shape test)"
    Copy-Reported $gsTar.FullName (Join-Path $Global:WarworksUserDir ("game\" + $gsTar.Name))
} else {
    # Default: extract into a loose game\warworks-gs\ dir. Mirrors
    # deploy-stage1.ps1 (avoids a Windows tar-scanner edge case where a
    # `./info.nut`-rooted BaNaNaS tar isn't picked up from local game\).
    $looseDst = Join-Path $Global:WarworksUserDir "game\warworks-gs"
    Write-Host ""
    Write-Host ("Extracting GS tar ({0}) -> {1}" -f $gsTar.Name, $looseDst)
    if (Test-Path $looseDst) { Remove-Item $looseDst -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $looseDst | Out-Null
    tar.exe -xf $gsTar.FullName -C $looseDst
    if ($LASTEXITCODE -ne 0) {
        Write-Error ("tar.exe failed extracting {0} (code {1}). Need Windows 10 1803+ for bundled bsdtar, or use -Tar." -f $gsTar.Name, $LASTEXITCODE)
    }
    $entries = @(Get-ChildItem $looseDst -Recurse -File | ForEach-Object { $_.FullName.Substring($looseDst.Length + 1) })
    Write-Host ("  EXTRACTED warworks-gs\           ({0} file(s))" -f $entries.Count)
    foreach ($name in @('info.nut', 'main.nut')) {
        if (-not (Test-Path (Join-Path $looseDst $name))) {
            Write-Error "Required file missing after extract: $name. The GS tar may be malformed."
        }
    }
    if (-not (Test-Path (Join-Path $looseDst 'lang\english.txt'))) {
        Write-Host "  WARN: lang\english.txt missing - welcome briefing will fall back to plain text."
    }
}

# --- AI tar(s) (stage >= 2) ---------------------------------------------
if ($aiTars.Count -gt 0) {
    Write-Host ""
    Write-Host "Deploying AI package(s) (*_ai.tar)"
    $aiDst = Join-Path $Global:WarworksUserDir "ai"
    foreach ($f in $aiTars) {
        Copy-Reported $f.FullName (Join-Path $aiDst $f.Name)
    }
} else {
    Write-Host ""
    Write-Host "No *_ai.tar in this release (expected for Stage 1)."
}

# --- Integrity: verify SHA256SUMS if the release ships one --------------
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
