# Stage 2 — AI design (QuartermasterAI)

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

Design notes for the practice-mode AI introduced in Stage 2. Locked
top-level decisions live in `concept.md` §6 ("AI implementation
approach"); this file is the detailed sibling.

> **STATUS — partially stale.** §1 below is current. §2 (the seam
> map) and §§3–7 below describe AdmiralAI internals and are stale
> after the pivot to AAAHogEx (see `concept.md` §6). They are kept
> for reference and will be rewritten against AAAHogEx in the next
> work pass.

## 1. Lineage

- **Fork base:** AAAHogEx by Rei Ishibashi (GPL v3). Upstream:
  <https://github.com/rei-artist/AAAHogEx>. Forked from v115 (2026-03-18).
- **Local clone of upstream:** `~/openttd-battle/.refs/AAAHogEx/`
  (read-only reference; do not edit in place).
- **Local working copy:** `~/openttd-battle/ai/quartermaster-ai/`.
- **Fork name:** QuartermasterAI. Short name: `QMTR`.
- **Previously considered and rejected:** AdmiralAI (Yexo) — dead
  since 2010, on API 1.10, no double-track building. NoNoCab
  (Wormnest) — active but on API 1.2, no double-track. JalAI — heavy
  refactor, single author, no double-track. trAIns — rail-only.

## 2. ~~AdmiralAI structural read (decision seams)~~ — STALE after pivot

The structural read below was done against AdmiralAI before the
pivot. AAAHogEx has a different file layout (flat 16 top-level
`.nut` files: `main`, `air`, `road`, `rail` is `railbuilder` +
`trainroute`, `water`, `route`, `station`, `place`, `tile`,
`pathfinder`, `roadpathfinder`, `aystar`, `estimator`, `utils`,
plus `info`). The seam map needs redoing against this layout.

The general pattern (top loop, periodic upkeep, event dispatch,
cargo prioritisation, per-mode build, vehicle gating, save/load)
will recur with different file names. Don't re-design the strategy
layer; just re-find where each seam lives.

### Original AdmiralAI seam map (kept for reference only)


AdmiralAI is 28 `.nut` files; clean modular layout. The relevant seams
for our battle-strategy layer are all in `main.nut` (or trivially
reached from it).

| Seam | File / location | What it does today | Battle-layer hook |
|---|---|---|---|
| Top loop | `main.nut` `Start()` L622+ | `while(1)`: maintenance → cash-tiered build decisions → sleep | Insert `_battle.Tick()` at top; rewrite cash-tiered build block to consult battle priorities first, fall back to profit-driven picks |
| Periodic upkeep | `main.nut` `DoMaintenance()` L525 | Timer-driven (90d cash log, 200d busline tune, 11d route check) | Add monthly "BattleScan" timer alongside; reads Outpost state, computes threat map |
| Event dispatch | `main.nut` `HandleEvents()` L464 | Handles `ET_INDUSTRY_OPEN/CLOSE` only | Extend with battle events (Outpost captured/lost, construction complete, territory flipped). Source: poll GS state or new `AIEvent` types if patched in C++ |
| Cargo prioritisation | `main.nut` `GetSortedCargoList()` + `CargoValuator()` L284 | Sorts cargos by profit | Override with tactical valuator: Defense to threatened Outpost > profit-optimal cargo |
| Per-mode build | per-manager `BuildNewRoute()` / `BuildNewLine()` / `NewLineExistingRoad()` L690–750 | Picks src→dst by profit | Inject `target_outpost` parameter or pre-filter: "find route serving Outpost X" |
| Cargo→industry pinning | `main.nut` `TransportCargo(cargo, ind)` L501 | Prevents two modes claiming the same source | Add complementary `RouteCargoToOutpost(cargo, src_ind, dst_outpost)` |
| Vehicle disable | `sell_vehicles` AIList L77, `SendVehicleToSellToDepot()` L482 | Slates vehicles for sale | Hijack: starved-Outpost servers go here. Or add parallel `pause_vehicles` (group-stop) — pause-vs-sell is its own decision (see §6) |
| Per-station tracking | `StationManager` (`stationmanager.nut`, factory in `main.nut` L274), `station_table` | Per-station bookkeeping | "Vehicles serving Outpost X" lookup; battle layer queries this for vehicle-gating |
| Per-town bookkeeping | `TownManager` (constructed L112 per town) | Per-town state | Template for new `OutpostManager` |
| Save state | `Save()` / `Load()` / `CallLoad()` L305 | Each manager contributes a save key | Battle layer adds `data.rawset("battle", this._battle.Save())` — trivial |

### Headlines

- Top loop is non-invasive to extend; no global rewrite needed.
- Per-mode managers are uniformly shaped (`BuildNewRoute`,
  `CheckRoutes`, `TransportCargo`, `Save/Load/AfterLoad`); modify one
  as the template, copy through to the others.
- **API version is `1.10`** (info.nut). OpenTTD is on 14/15. The fork
  must bump API version and chase whatever the `bin/ai/compat_*.nut`
  shims indicate has changed. Finite, known job — not research.
- **Every battle decision depends on GS-exposed Outpost reads**
  (stockpile, radius, projected pressure, threat). Those reads do
  not exist in vanilla AI API. The C++ patch in Stage 2 must add
  them before strategy-layer code can be written.

## 3. Strategy-layer interface (sketch)

New Squirrel class `BattleStrategy` constructed in `AdmiralAI::Init()`
alongside the four mode managers. Drives the existing managers by
setting goals, not by replacing their loops.

```
class BattleStrategy {
    // Called from Start() while(1) loop, ahead of build decisions.
    function Tick();

    // Called from a monthly timer added to DoMaintenance().
    // Reads GS-exposed Outpost state, refreshes the threat map.
    function BattleScan();

    // Returns the Outpost (or construction-site target tile) most in
    // need of supply this tick, or null. Consumed by mode managers'
    // BuildNewRoute / TransportCargo overrides.
    function PrioritiseTarget(cargo);

    // Returns true if this vehicle should be paused (or sold,
    // per §6). Consulted from per-mode CheckRoutes.
    function ShouldGateVehicle(vehicle_id);

    // Dispatch for new battle events surfaced by GS or by patched
    // AIEvent types.
    function HandleBattleEvent(event_type, payload);

    // Tier toggle (S4 prep). Returns desired tier per owned Outpost.
    function DesiredTier(outpost_id);

    // Save / Load — single keyed entry under the main AdmiralAI save.
    function Save();
    function Load(data);
}
```

Internal state (first cut):
- `_outposts` — table of owned `OutpostID` → cached state
  (stockpile, radius, last-month-Offense-delivered, projected
  pressure, last-tier).
- `_enemy_outposts` — same shape, populated from GS-exposed
  observable enemy state. Fog-of-war (S5b) eventually narrows this.
- `_threat_map` — `OutpostID` → projected incoming pressure for
  next month. Refreshed each `BattleScan`.
- `_targets` — priority list of construction-site tiles or
  existing Outposts to push supply toward.

## 4. Wiring into AdmiralAI

Minimum invasive changes to `main.nut`:

- `Init()`: construct `this._battle = BattleStrategy()`.
- `Start()` while loop: `this._battle.Tick()` at top, before the
  cash-tiered build block.
- Build block: each `BuildNewRoute()` / `NewLineExistingRoad()` call
  preceded by `local target = this._battle.PrioritiseTarget(cargo)`;
  pass `target` through to the manager.
- `DoMaintenance()`: add monthly timer calling
  `this._battle.BattleScan()`.
- `HandleEvents()`: after the existing switch, call
  `this._battle.HandleBattleEvent(...)` for new event kinds.
- `Save()` / `CallLoad()`: add/restore the `"battle"` key.

Per-mode manager changes (one file as template, then propagate):

- Accept optional `target_outpost` in `BuildNewRoute` /
  `NewLineExistingRoad`; bias source/destination search around it.
- `CheckRoutes` consults `BattleStrategy.ShouldGateVehicle()` before
  marking vehicles healthy.

## 5. Required GS / C++ API surface (blocker before code starts)

Reads (no existing equivalents in `ScriptIndustry` / `ScriptCompany`):

- Outpost stockpile (current + cap).
- Outpost current radius + components (defensive / offensive).
- Outpost projected pressure (next month).
- Outpost tier.
- Construction-site state (% complete, expected completion).
- Owner-of-tile / territory-of-tile lookup for arbitrary tile.

Writes (likely needed; nice-to-have vs essential TBD):

- Set desired tier for owned Outpost (S4-coupled).
- Start construction site at tile.

All of the above must be exposed via the `script/api/` C++ binding
path. Probable shape: a new `ScriptBattle` (or `ScriptOutpost`) class.
This is part of the Stage 2 C++ patch, not part of QuartermasterAI's
Squirrel code.

## 6. Open questions

- **Pause vs sell vehicles when gating.** Sell is what AdmiralAI
  already does; pause (`AIGroup.MoveVehicle` to a "stopped" group +
  `AIVehicle.StartStopVehicle`) is cheaper to reverse when the
  Outpost recovers. Pause is probably right, but adds new state to
  save. Decide after the gating policy is sketched.
- **Construction-site protection policy.** When a contested
  border approaches an in-progress construction site, does the AI
  push more Defense to feed it (sunk-cost), or write it off and
  redirect to a safer site? Likely tier-dependent and threat-map
  dependent.
- **Tier discipline policy.** Crossover concern with §14 of concept
  ("How does AI use offensive tiering intelligently?"). The naive
  rule "raise tier when stockpile > threshold, lower when threatened"
  is the starting heuristic; needs playtest.
- **Enemy state visibility.** S5b fog-of-war eventually limits this.
  Pre-fog, the AI sees all enemy Outposts; post-fog, the AI's
  observability rules should match the human player's.
- **API-version bump scope.** Until we actually do the bump, the
  amount of breakage in the AdmiralAI 1.10 → 1.14+ migration is
  unknown. Could be a half-day or a week. Treat as a discrete first
  task with its own checkpoint.

## 7. Suggested task order

1. Bump AdmiralAI fork to current AI API version (1.14 or 1.15);
   confirm it still runs vanilla games end-to-end.
2. Rename to QuartermasterAI (`info.nut`, class names, save keys,
   company-name prefix). Confirm the renamed AI runs as before.
3. C++ patch: add `ScriptBattle`/`ScriptOutpost` API binding stubs
   exposing the reads listed in §5. Wire them to the underlying
   Stage 1 / Stage 2 state.
4. Skeleton `BattleStrategy` class (no-op `Tick`, `BattleScan` that
   just logs threat-map summary).
5. Wire `BattleStrategy` into `main.nut` per §4.
6. Implement `PrioritiseTarget` and feed it through one mode manager
   (probably truck — simplest pathing, fastest iteration).
7. Implement vehicle gating against one mode manager.
8. Propagate the pattern to the other modes.
9. First playtest vs human.

Steps 1–2 are pure engineering. Step 3 is the C++ patch that gates
everything else. Steps 4–8 are the actual AI work.
