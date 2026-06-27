# scan-warworks.ps1
#
# Report-only hunt for stray Warworks artefacts across EVERY OpenTTD
# data location on this PC — the real Documents, a OneDrive-redirected
# Documents, the portable / install dir next to openttd.exe, %APPDATA%,
# %LOCALAPPDATA%, and Steam — plus any Bananas content_download under
# them. Matches GRFs by their EMBEDDED strings (not filename), so it
# catches a Bananas copy stored under a hashed/legacy name that
# overrides your fresh deploy by GRFID and "can't be removed in-game".
#
# This does NOT delete anything — it only prints what it finds and
# where. To actually purge, run a deploy (Deploy latest Stage 2.bat);
# the deploy wipes all of these before laying down the fresh build.
# For protected locations (Program Files) run from an admin terminal.
#
# Usage:  double-click "Scan for stale Warworks.bat"
#     or  powershell -ExecutionPolicy Bypass -File scan-warworks.ps1

. (Join-Path $PSScriptRoot "_warworks-common.ps1")

Write-Host "=== Warworks artefact scan (report only) ==="
$found = Invoke-WarworksDeepScan   # no -Remove: report only

Write-Host ""
if ($found -gt 0) {
    Write-Host ("Found {0} Warworks artefact(s) above." -f $found)
    Write-Host "Any copy OUTSIDE your intended deploy target can override the"
    Write-Host "fresh build by GRFID. Run 'Deploy latest Stage 2.bat' to purge"
    Write-Host "them all and lay down the current build (use an ADMIN terminal"
    Write-Host "if any sit under Program Files / Steam)."
} else {
    Write-Host "No Warworks artefacts found anywhere — a clean slate."
    Write-Host "If OpenTTD still shows an old version, it is reading a data dir"
    Write-Host "this scan does not know about — tell me the path OpenTTD uses"
    Write-Host "(NewGRF window -> Add opens it) and I'll add it to the scan."
}
