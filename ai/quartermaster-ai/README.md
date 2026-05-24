# QuartermasterAI

Practice-mode AI for the **openttd-battle** mod (see the parent
`design/` directory). Forked from [AAAHogEx][1] by Rei Ishibashi
(upstream v115, 2026-03-18).

Until the battle-strategy layer is wired in, this AI behaves
identically to upstream AAAHogEx: a strong, multi-modal,
double-track-capable competitive AI. The fork exists so the strategy
layer can be added in-tree alongside the engine fork, without forcing
upstream to host battle-mod logic.

## Status

Newly forked. The only changes from upstream so far are cosmetic:

- Class renames: `HogeAI` → `QuartermasterAI` (controller and info),
  `AAAHogEx` → `QuartermasterAI` (display name), `HOGE` → `QMTR`
  (short name), internal `hogeAI`/`hogeNum`/`hogeIndex` variables and
  the `ExistsOtherHoge` function renamed in kind.
- `info.nut` rewritten: new description, author line credits both
  upstream and the fork, version reset to `1` (upstream `115` recorded
  as `upstream_version` in `main.nut`).
- President name changed from "R. Ishibashi" to "Q. Master".

No behavioural changes. No battle-strategy code yet.

## License

GPL v3, inherited from upstream (see `LICENSE`).

## Build / install

This is a Squirrel AI package. To use it:

1. Build the openttd-battle engine fork as normal (`cmake --build build`).
2. Symlink or copy this directory into a location OpenTTD scans for
   AIs — typically `~/Documents/OpenTTD/ai/quartermaster-ai/` or
   `bin/ai/quartermaster-ai/` inside the engine build dir.
3. In-game, configure AI settings to use **QuartermasterAI**.

A proper packaging step (tar for BaNaNaS-style distribution) is not
set up yet.

## Upstream tracking

Upstream is single-author and active as of March 2026. Strategy for
keeping current:

- Track `rei-artist/AAAHogEx` HEAD periodically.
- Rebase non-cosmetic fork changes (the future battle-strategy layer)
  on top of upstream rather than carry them as merges.
- If the rename ever costs more than the value of upstream fixes, the
  rename can be reverted file-by-file; nothing else depends on the
  display name.

[1]: https://github.com/rei-artist/AAAHogEx
