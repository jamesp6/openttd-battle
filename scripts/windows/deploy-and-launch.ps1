# deploy-and-launch.ps1
# Syncs the Warworks mod artefacts from the Unraid share onto the
# laptop's OpenTTD user folder, then launches vanilla OpenTTD.
#
# Stage 2.0 is mod-only — no engine fork is required. The pulse
# system tracks damage in a GS-side shadow dict, so stock vanilla
# OpenTTD runs the GS without any patched API.
#
# Layout under the share root (\\192.168.178.101\documents\code\openttd-battle\):
#   mod\newgrf\*.grf      -> %USERPROFILE%\Documents\OpenTTD\newgrf\
#   mod\gs\*.nut          -> %USERPROFILE%\Documents\OpenTTD\game\warworks-gs\  (mirrored)
#   mod\ai\<folder>\*.nut -> %USERPROFILE%\Documents\OpenTTD\ai\<folder>\        (mirrored)
#
# Usage:
#   .\deploy-and-launch.ps1            # sync changed files + launch
#   .\deploy-and-launch.ps1 -NoLaunch  # sync only

param(
    [switch]$NoLaunch
)

# ---------------- CONFIG ----------------
$ShareRoot  = "\\192.168.178.101\documents\code\openttd-battle"
$UserDir    = Join-Path $env:USERPROFILE "Documents\OpenTTD"
$OpenTTDExe = "C:\Program Files\OpenTTD\openttd.exe"
# ----------------------------------------

$ErrorActionPreference = "Stop"

$grfSrc    = Join-Path $ShareRoot "mod\newgrf"
$gsSrc     = Join-Path $ShareRoot "mod\gs"
$aiSrc     = Join-Path $ShareRoot "mod\ai"
$grfDir    = Join-Path $UserDir "newgrf"
$gameDir   = Join-Path $UserDir "game"
$gsDstName = "warworks-gs"
$aiDstDir  = Join-Path $UserDir "ai"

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
# effect without rebuilding the tar.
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

if (-not $NoLaunch) {
    if (-not (Test-Path $OpenTTDExe)) { Write-Error "openttd.exe not found at: $OpenTTDExe" }
    Write-Host "Launching OpenTTD..."
    Start-Process $OpenTTDExe
}
