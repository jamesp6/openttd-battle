#!/usr/bin/env bash
# deploy-and-launch.sh  (Chromebook / Crostini Linux)
# Syncs changed mod files from the Unraid share into OpenTTD's user folders,
# cleans up legacy artifacts, then launches the game.
#
# Mirrors the Windows scripts\windows\deploy-and-launch.ps1 logic:
#   mod/build/*.grf  -> ~/.local/share/openttd/newgrf/
#   mod/gs/          -> ~/.local/share/openttd/game/warworks-gs/   (loose .nut)
#   ai/<each folder> -> ~/.local/share/openttd/ai/<each folder>    (mirrored)
#
# One-time setup (mount the share) is in scripts/linux/SETUP-chromebook.md.
#
# Usage:
#   ./deploy-and-launch.sh            # sync changed files + launch
#   ./deploy-and-launch.sh --no-launch
set -euo pipefail

# ---------------- CONFIG ----------------
SHARE_ROOT="/mnt/unraid-documents/code/openttd-battle"   # where the Unraid share is mounted
USER_DIR="$HOME/.local/share/openttd"
OTTD_BIN="openttd"            # on PATH; or full path e.g. /usr/games/openttd
GS_DST_NAME="warworks-gs"
# ----------------------------------------

NO_LAUNCH=0
[[ "${1:-}" == "--no-launch" ]] && NO_LAUNCH=1

BUILD_SRC="$SHARE_ROOT/mod/build"
GS_SRC="$SHARE_ROOT/mod/gs"
AI_SRC="$SHARE_ROOT/ai"
GRF_DIR="$USER_DIR/newgrf"
GAME_DIR="$USER_DIR/game"
AI_DST_DIR="$USER_DIR/ai"

# --- Reachability ---
if [[ ! -d "$SHARE_ROOT" ]]; then
    echo "ERROR: share not mounted at $SHARE_ROOT" >&2
    echo "Run the mount step in scripts/linux/SETUP-chromebook.md first." >&2
    exit 1
fi
command -v rsync >/dev/null || { echo "ERROR: rsync not installed. Run: sudo apt install rsync" >&2; exit 1; }

echo "OpenTTD user dir: $USER_DIR"
echo

# --- Cleanup legacy artifacts (exact names only) ---
echo "Cleanup:"
removed=0
for old in "$GRF_DIR/outpost.grf" "$GAME_DIR/outpost_gs.tar" "$GAME_DIR/warworks_gs.tar"; do
    if [[ -f "$old" ]]; then rm -f "$old"; echo "  REMOVED  $(basename "$old") (legacy)"; removed=1; fi
done
[[ $removed -eq 0 ]] && echo "  no legacy files present"
echo

# --- NewGRF (*.grf): copy only if changed ---
echo "Syncing NewGRF (*.grf) -> $GRF_DIR"
mkdir -p "$GRF_DIR"
shopt -s nullglob
grfs=("$BUILD_SRC"/*.grf)
if [[ ${#grfs[@]} -eq 0 ]]; then echo "  (none found)"; fi
for f in "${grfs[@]}"; do
    # -u skip if dest newer/same; -c also compare checksum; --itemize prints copies
    out=$(rsync -ci "$f" "$GRF_DIR/")
    [[ -n "$out" ]] && echo "  COPIED   $(basename "$f")" || echo "  skipped  $(basename "$f")"
done
echo

# --- Game Script: mirror loose .nut folder ---
echo "Mirroring Game Script (mod/gs) -> $GAME_DIR/$GS_DST_NAME"
if [[ -d "$GS_SRC" ]]; then
    mkdir -p "$GAME_DIR/$GS_DST_NAME"
    rsync -rc --delete "$GS_SRC"/ "$GAME_DIR/$GS_DST_NAME"/
    echo "  mirrored $GS_DST_NAME (.nut source)"
else
    echo "  (no mod/gs on share)"
fi
echo

# --- AI folders: mirror each ---
echo "Mirroring AI folders -> $AI_DST_DIR"
if [[ -d "$AI_SRC" ]]; then
    found=0
    for d in "$AI_SRC"/*/; do
        [[ -d "$d" ]] || continue
        found=1
        name=$(basename "$d")
        mkdir -p "$AI_DST_DIR/$name"
        rsync -rc --delete "$d" "$AI_DST_DIR/$name"/
        echo "  mirrored $name"
    done
    [[ $found -eq 0 ]] && echo "  (none found)"
else
    echo "  (no ai/ on share)"
fi
echo

# --- Launch ---
if [[ $NO_LAUNCH -eq 0 ]]; then
    if ! command -v "$OTTD_BIN" >/dev/null && [[ ! -x "$OTTD_BIN" ]]; then
        echo "ERROR: openttd not found ('$OTTD_BIN'). Edit OTTD_BIN in this script." >&2
        exit 1
    fi
    echo "Launching OpenTTD..."
    setsid "$OTTD_BIN" >/dev/null 2>&1 < /dev/null &
fi
