# Stage 1.10 — Implementation outcomes

What actually shipped, where the implementation diverged from
`design/stage1.10_tasks.md`, and the design decisions taken
mid-implementation. Stage 1.11+ should read this before assuming
the original task list represents current behaviour.

---

## Phases delivered

All six phases of `stage1.10_tasks.md` are complete, with the
deviations + revisions listed below.

| Phase | Item | Status |
|---|---|---|
| 1 | Rename mod artifacts to "Warworks (V1.10)" | ✅ Shipped. GRF version 9 → 10, GS name string + `min_compatible_version` bumped, lang `STR_GRF_NAME` updated. |
| 2 | HQ-first hard-block gate | ✅ Shipped, **revised**: drop demolish attempts (engine refuses), keep refund + one-shot news. Cash-clamp + reward gate is the real enforcement. |
| 3 | HQ-sustained first Outpost | ❌ Abandoned, replaced with HQ-from-corner placement gate. See "Revisions" below. |
| 4 | Welcome briefing (modal + Story Book) | ✅ Shipped, **revised**: triggered at `RegisterCompany` (game start) instead of first HQ sighting. Two Story Book pages (global + per-company) sharing one body. Modal uses GS lang file + `{}` line breaks per BTPro pattern. |
| 5 | Raw-producer fund-list removal | ✅ Shipped. GS-side intercept (Route B), one-shot news per company. Engine refuses demolition; raw industries placed by mistake stay standing but cash is refunded. |
| 6 | £1M cash, no loans | ✅ Shipped, **revised twice**: final shape £10k starter + £500k HQ-placement reward + no loans. Cash supply itself is the gate on pre-HQ infrastructure. |
| 7 | Concept doc + hand-off | ✅ Concept §11 updated to record locks L1-L6 + win/loss pop-up wiring. Tag + this outcomes doc — current activity. |

## Revisions made during implementation

Stage 1.10 was iterative — multiple knobs and mechanisms were
tried, tested, and replaced. Concept and task docs reflect the
final state; this section is the changelog.

### L1: HQ MATE supply mechanism (abandoned)

- Originally proposed: HQ produces a small monthly MATE trickle to
  sustain one Outpost.
- Tried: GS-side `SetCargoStockpile` injection into the player's
  first Outpost. Discovered the public `GSIndustry` API has no
  cargo-stockpile setter; only `GetStockpiledCargo`.
- Fallback considered: spawn an attached small industry next to
  the HQ; respawn on relocation. Operator rejected because
  spawn-and-cut-on-HQ-move interacted badly with the existing
  Stage 1.6 relocation flow.
- **Final**: feature dropped. Player must run a real Munitions
  Works chain from day one. The first Outpost is funded normally
  and must be fed via cargo just like every subsequent one.
- Knob `Config.hq_supply_mate_per_month` removed.

### L2: 10-tile proximity rule (re-aimed)

- Originally: "first Outpost within 10 tiles of HQ" (paired with L1).
- Re-aimed after L1 abandoned: "HQ within 10 tiles of a corner"
  (Stage 1.10 corner-radius placement gate).
- Initial enforcement attempt: undo invalid HQ placement via
  `GSTile.DemolishTile` on the 4 HQ tiles. Engine refuses GS
  demolition of the HQ object — confirmed empirically + via test
  failure on first VM run.
- **Final** (Option 1, operator-picked 2026-06-03): pre-HQ cash
  clamp prevents infrastructure spam; HQ stays wherever placed
  even if outside corner radius; reward is gated on corner-valid
  placement; one-shot news tells the player to relocate. Free
  fix-up relocation refunded until reward claimed.

### L3: Supply-cut conditions (removed)

- Existed only to service L1. Gone with L1.

### L4: HQ-first industry gate (kept, demolish dropped)

- Original: refund + demolish + news for any industry funded
  pre-HQ.
- **Final**: refund + one-shot news per company. Demolition
  attempts dropped (engine refuses on industry tiles). The
  "DECOMMISSIONED" `SetText` label also dropped because it just
  left ugly text on the building.

### L4a: Pre-HQ infrastructure gate (tried two mechanisms)

- Tried 2026-06-01: per-Tick map sweep
  (`SweepPreHQPlayerTiles`) demolishing every player-owned tile
  while no HQ. Reverted same day on operator request — O(map_area)
  per pre-HQ Tick was deemed too costly.
- **Final** (operator request 2026-06-02): cash clamp. £10k
  starter is too small to fund meaningful infrastructure or any
  £500k Outpost. The HQ-first gate handles industries via
  HandleIndustryOpen. Pure-infrastructure builds (rail, road,
  signals, terraform) are NOT actively blocked, but the cash
  ceiling makes the spend self-limiting.

### L5: Welcome surface (revised three times)

- v1: modal on first HQ sighting, single Story Book page (per
  company).
- v2 (2026-06-02): modal moved to fire on `RegisterCompany` first
  sight (player sees briefing immediately, not after building HQ).
- v3 (2026-06-04): split story page rendering into per-line
  `SPET_TEXT` elements + dual global+per-company pages.
- v4 (2026-06-04, final): modal switched from raw multi-line text
  to `GSText(GSText.STR_WARWORKS_BRIEFING, …)` with a GS lang file
  carrying `{}` line breaks + `{ORANGE}/{GOLD}/{BLACK}` colour
  codes. Pattern lifted from AphidGit/CityBuilder via BTPro
  community. Raw multi-line text was rendering `\n` as `?`
  because `StrMakeValid` strips newlines from GS RawText without
  the `AllowNewline` flag (verified in `src/script/api/
  script_text.cpp:67`).

### L6: Economy knobs (three revisions)

- v1: £1M cash up front, loans disabled.
- v2 (2026-06-02): £250k cash + £250k loan ceiling = £500k
  combined. Reverted same day — loan adds clicks for experienced
  players, no strategic depth.
- v3 (2026-06-02): £500k cash, no loans. Simpler.
- **Final** (2026-06-03): £10k cash starter, £500k HQ-placement
  reward gated on corner-valid placement, no loans. Reward
  decouples real budget from raw game-start; player must place HQ
  correctly to unlock spend.

## New mechanisms shipped (non-task-file)

- **75% sudden-death tile-ratio victory**. `Config.victory_tile_
  ratio` 0.5 → 0.75. `CheckVictory` already triggers on the knob;
  welcome briefing rule-text renders the live threshold.
- **Win + loss pop-up infrastructure**. `ShowVictoryPopup` +
  `ShowLossPopup` primitives, plus orchestrators for every
  concept §11 condition: tile-ratio (live), HQ engulfment
  (wired into `TriggerCompanyLoss` stub), voluntary surrender,
  last standing, time-limit. (b)-(d) wait for Stage 2.x triggers.
- **Goals window split**. Per-company goal shows "Your territory:
  N%". Global goal (`COMPANY_INVALID`) shows "Sudden-death
  victory at 75% map coverage. Current leader: N%."
- **Mod build artifacts on Unraid**. Sync script builds
  `warworks.grf` + `warworks_gs.tar` into `mod/build/` BEFORE the
  Unraid rsync. Laptop pulls from the documents share.
- **Pre-flight Squirrel syntax check**. Sync script invokes
  `sq -c` on every `.nut` in `mod/gs/` (strict, aborts) and
  `testing/scenarios/` (warning). Caught two real parse errors
  during the stage.
- **GS test runner enhancements**. Deterministic
  `generation_seed = 1` + flat-terrain knobs in the runner's
  `openttd.cfg`. Runner now stages `mod/gs/lang/*.txt` so GS
  STR_xxx codes resolve in scenarios.

## Test coverage

Eight scripted GS scenarios, 102 assertions total, all green on
the VM via `scripts/ottd-test`:

| Scenario | Covers |
|---|---|
| `s1.10_hq_placement_rules` | Corner-radius placement gate: HQ stays at chosen tile, reward only on corner-valid, one-shot warning. |
| `s1.10_welcome_briefing` | Welcome modal + both story pages fire at company registration; idempotent on re-scan. |
| `s1.10_financial_adjustments` | Starter £10k clamp, loan cleared, £500k reward via `PayHQPlacementReward`, 5 Outposts free, 6th charged. |
| `s1.6_hq_relocation` (repaired) | Stage 1.6 happy-path snap-back + construction-site window. Force-pays reward to take Option 1 post-reward fork. |
| `s1.6_hq_via_tick` (repaired) | Same, via full `gs.Tick()` body. |
| `s1.6_hq_territory_rule` (repaired) | Territory rule in `BeginRelocation`: post-grace outside-territory rejected, inside accepted. |
| `s1.6_hq_multicompany` (repaired) | Two-company relocation windows independent. |
| `s1.6_facility_cost` (repaired) | First MW/Barracks free, second engine-charged. Now pre-places HQ to satisfy Stage 1.10 gate. |

Five pre-existing Stage 1.6 tests broke when Stage 1.10's
corner gate landed (placed initial HQ at map centre → would have
been "demolished" by the original undo path). Repaired during
this stage to either anchor HQ near a corner OR pre-pay the
reward via `gs.PayHQPlacementReward(c)` to take the standard
Stage 1.6 detect-move path.

## Engine-refusal limits documented

These are GS API restrictions that shape the design and can't be
worked around without a C++ patch:

- `GSTile.DemolishTile` is refused on industry tiles AND on the
  company HQ object's 2x2.
- `GSIndustry` has `GetStockpiledCargo` but no setter — no
  pushing cargo into industry buffers from a GS.
- `GSGameSettings.SetValue` on `difficulty.max_loan` is silently
  refused mid-game (only takes effect pre-game-creation).
- `StrMakeValid` on the GS RawText path strips `\n` to `?` (no
  `AllowNewline` flag) — multi-line popup text needs a GS lang
  file + `{}` codes.

## Followups (not in scope, recorded for later)

- **Backlog item: "News when a company is eliminated"**. Was
  recorded in `stage1.10_notes.md` because `cam-backlog.camjam.org`
  returned 404 during the stage. Refile via
  `./scripts/backlog add` when the service is back.
- **`last_popup` test-assertion refactor**. Currently popup body
  text isn't asserted by tests (engine API is write-only). A small
  refactor exposing the last-fired popup as a state field would let
  the welcome/victory/loss tests assert content.
- **Pre-HQ infrastructure hard-block** (rail, road, etc.) — no
  clean GS hook exists. Cash clamp is the soft enforcement. A C++
  patch (Tier D) would be the only path to a hard block; out of
  mod-only scope.
- **Stage 2.x triggers for win/loss pop-ups**: HQ engulfment
  bankruptcy (`TriggerCompanyLoss` real path), last-standing
  detector, voluntary surrender Story Page button, time-limit
  handler. Pop-up primitives + orchestrators ready; only the
  detectors are missing.
