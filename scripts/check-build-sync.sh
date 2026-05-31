#!/usr/bin/env bash
#
# check-build-sync.sh — sanity-check that the committed warworks.grf
# is fresh enough that the next Mac → Unraid → Windows sync will land
# the latest build on the test machine.
#
# Run from anywhere:
#     scripts/check-build-sync.sh
#
# What it checks:
#   1. mod/newgrf/warworks.grf exists.
#   2. warworks.grf is NEWER than every NML / PNG source under
#      mod/newgrf/ — if any source is newer, the GRF is stale and the
#      deploy script will copy out-of-date binaries to Windows.
#   3. Reports the GRF size + mtime so a glance confirms which build
#      is staged.
#   4. Reports the mod/gs/*.nut mtimes (loose-source GS — no compile
#      step, robocopy mirrors as-is, no staleness concern but useful
#      to see at a glance).
#
# Exits non-zero if the GRF is missing or stale.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GRF="$ROOT/mod/newgrf/warworks.grf"
NEWGRF_SRC="$ROOT/mod/newgrf"
GS_SRC="$ROOT/mod/gs"

red()    { printf '\033[31m%s\033[0m\n' "$*"; }
green()  { printf '\033[32m%s\033[0m\n' "$*"; }
yellow() { printf '\033[33m%s\033[0m\n' "$*"; }

# ── GRF exists? ───────────────────────────────────────────────────
if [[ ! -f "$GRF" ]]; then
    red "ERROR: $GRF is missing."
    red "       Compile + commit it before deploying:"
    red "         cd $ROOT/mod/newgrf"
    red "         nmlc -o warworks.grf warworks.nml"
    exit 2
fi

GRF_TIME=$(stat -f %m "$GRF" 2>/dev/null || stat -c %Y "$GRF")
GRF_SIZE=$(stat -f %z "$GRF" 2>/dev/null || stat -c %s "$GRF")
GRF_HUMAN=$(stat -f '%Sm' "$GRF" 2>/dev/null || stat -c '%y' "$GRF")

echo "warworks.grf: ${GRF_SIZE} bytes, mtime ${GRF_HUMAN}"

# ── Staleness check: any NewGRF source newer than the compiled grf? ─
stale=0
while IFS= read -r -d '' f; do
    [[ "$f" == "$GRF" ]] && continue
    F_TIME=$(stat -f %m "$f" 2>/dev/null || stat -c %Y "$f")
    if (( F_TIME > GRF_TIME )); then
        F_HUMAN=$(stat -f '%Sm' "$f" 2>/dev/null || stat -c '%y' "$f")
        REL="${f#$ROOT/}"
        red "STALE: $REL mtime $F_HUMAN is newer than warworks.grf"
        stale=$((stale + 1))
    fi
done < <(find "$NEWGRF_SRC" \( -name '*.nml' -o -name '*.png' -o -name '*.lng' \) -print0)

if (( stale > 0 )); then
    red "Found $stale source file(s) newer than warworks.grf."
    red "Recompile + recommit before deploying:"
    red "  cd $ROOT/mod/newgrf && nmlc -o warworks.grf warworks.nml"
    exit 1
fi

green "warworks.grf is up to date with all NewGRF sources."

# ── GS source snapshot ─────────────────────────────────────────────
echo ""
echo "Game Script source (loose .nut, no compile step):"
if [[ -d "$GS_SRC" ]]; then
    for f in "$GS_SRC"/*.nut; do
        [[ -e "$f" ]] || continue
        H=$(stat -f '%Sm' "$f" 2>/dev/null || stat -c '%y' "$f")
        echo "  $(basename "$f")  mtime $H"
    done
else
    yellow "  (mod/gs/ missing)"
fi

# ── LICENSES + README sanity ───────────────────────────────────────
echo ""
for sentinel in "mod/newgrf/LICENSES.md" "mod/README.md"; do
    p="$ROOT/$sentinel"
    if [[ -f "$p" ]]; then
        H=$(stat -f '%Sm' "$p" 2>/dev/null || stat -c '%y' "$p")
        echo "  $sentinel  mtime $H"
    else
        yellow "  $sentinel  (missing — soft-dep install docs not present)"
    fi
done

green "Sync source looks ready. Wait ~5 min for the Mac → Unraid launchd"
green "rsync, then run scripts/windows/deploy-and-launch.ps1 on Windows."
