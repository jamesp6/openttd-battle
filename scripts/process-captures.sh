#!/usr/bin/env bash
#
# process-captures.sh — batch-extract every screenshot in
# `captures/` into `mod/newgrf/sprites/auz_<name>.png`, ready for
# NML spritesets.
#
# Run from anywhere:
#     scripts/process-captures.sh
#
# Per file:
#   captures/tower.png        ->  mod/newgrf/sprites/auz_tower.png
#   captures/soldiers.png     ->  mod/newgrf/sprites/auz_soldiers.png
#   captures/shed_empty.png   ->  mod/newgrf/sprites/auz_shed_empty.png
#   ...
#
# Skips files that already have a corresponding auz_*.png unless
# the screenshot is newer (so re-running is idempotent).

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CAP_DIR="$ROOT/captures"
OUT_DIR="$ROOT/mod/newgrf/sprites"
EXTRACT="$ROOT/scripts/chroma-extract.py"

[[ -d "$CAP_DIR" ]] || { echo "no captures/ dir at $CAP_DIR"; exit 0; }
[[ -x "$EXTRACT" ]] || { echo "missing $EXTRACT"; exit 2; }

shopt -s nullglob
processed=0
skipped=0
for src in "$CAP_DIR"/*.png; do
    name=$(basename "$src" .png)
    out="$OUT_DIR/auz_${name}.png"
    if [[ -f "$out" ]]; then
        src_t=$(stat -f %m "$src" 2>/dev/null || stat -c %Y "$src")
        out_t=$(stat -f %m "$out" 2>/dev/null || stat -c %Y "$out")
        if (( out_t >= src_t )); then
            echo "skip: $name (auz_${name}.png already up to date)"
            skipped=$((skipped + 1))
            continue
        fi
    fi
    echo "extract: $name"
    python3 "$EXTRACT" "$src" "$out"
    processed=$((processed + 1))
done

echo ""
echo "done — $processed extracted, $skipped skipped"
if (( processed > 0 )); then
    echo "Wire NML spritesets for each new sprite in mod/newgrf/warworks.nml."
fi
