# Stage 2.3b — Train sacrificial-crash mechanism

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Implements §S2-5 train handling: depot sells, escape attempts,
> sacrificial loco crashes for trapped trains, extension-rail
> fallback when adjacent buildable absent.
>
> Most mechanically gnarly piece in Stage 2. Isolated into its
> own sub-stage for context coherence and verification budget.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §S2-5 train handling (lock #16 as updated)
> - `design/stage2.1_notes.md` — spike verdicts for
>   `BuildRailDepot`, `BuildVehicle`, `BuildRail` under puppet
> - `design/stage2.3a_tasks.md` — sweep core (this stage runs
>   AFTER it inside the monthly tick)
> - `mod/gs/main.nut` — claim/ownership matrices
>
> **Stage 2.3b scope:**
> 1. Step 1 — sell trains in foreign rail depots.
> 2. Step 2 — attempt rail removal (occupied refused).
> 3. Step 3 — for trains still on foreign rail:
>    - Puppet owner.
>    - Build depot adjacent to train; if no adjacent buildable,
>      lay extension rail outward.
>    - Build cheapest loco; refund all build costs.
> 4. Step 4 — sacrificial loco exits; vanilla bounce-on-dead-end
>    eventually collides; both vehicles crash.
> 5. Step 5 — crashed vehicles do not refund; wreckage handled
>    by 2.3a sweep next pass.
> 6. Bridge/tunnel fallback — train trapped on bridge/tunnel
>    with no buildable reachable: leave + revisit next month.

---

## Locked decisions (carried)

- Depot-parked trains: sell + refund.
- Station-parked trains: same sacrificial path as rail-parked
  (per concept §S2-5 station-train lock).
- Direction of travel irrelevant (bounce mechanic).
- Refunds: tile + depot + sacrificial loco all refunded to owner.
  Crashed vehicles NOT refunded (vanilla collision).

---

## Phase 0 — Prerequisites

- 2.3a sweep core green.
- 2.1 spike verdicts on cross-co `BuildRailDepot` /
  `BuildVehicle` / `BuildRail` published.
- Vanilla rail bounce-on-dead-end behaviour confirmed empirically
  (or workaround documented).

---

## Phase 1 — Step 1: foreign-depot train sell

- Iterate foreign rail-depot tiles before sweeping them.
- For each train inside: puppet owner, `SellVehicle(vid)`, refund.
- Demolish depot after empty.

**Tests:**
- `s2.3b_depot_sell.nut` — train in foreign rail depot; assert
  sold + depot demolished + refund correct.

**Exit:** depot-parked trains evacuated cleanly.

---

## Phase 2 — Step 2: rail-removal attempt

- Attempt `_SweepRail` on all foreign rail tiles per 2.3a.
- Occupied tiles refused; left for step 3.
- Track per-tile state so step 3 knows which tiles still have
  trains.

**Tests:**
- `s2.3b_rail_refused.nut` — train parked on rail; assert removal
  refused; tile flagged for step 3.

**Exit:** state tracking correct.

---

## Phase 3 — Step 3a: adjacent-buildable depot path

- For each remaining trapped train:
  - Find buildable tile orthogonally adjacent to train's tile.
  - If found: `BuildRailDepot(adjacent_tile, train_tile)` under
    `GSCompanyMode(owner)`.
  - Build cheapest loco there: `BuildVehicle(adjacent_tile,
    cheapest_loco_engine_id)`.
  - Refund all build costs.
  - `StartStopVehicle(sacrificial_vid)`.

**Tests:**
- `s2.3b_adjacent_depot.nut` — train trapped with adjacent
  buildable tile; assert depot built + loco built + crash event
  fires within N ticks.

**Exit:** adjacent-buildable path produces crashes.

---

## Phase 4 — Step 3b: extension-rail fallback

- If no adjacent buildable tile:
  - Probe outward along the rail track direction.
  - For each candidate extension tile: try `BuildRail(prev,
    candidate, next)`.
  - Stop at first tile with an orthogonally-buildable neighbour.
  - Build depot at that neighbour; loco; refund; start.

**Tests:**
- `s2.3b_extension_path.nut` — train trapped with no adjacent
  buildable; assert extension rail laid; depot built downstream;
  collision still fires.

**Exit:** extension fallback produces crashes.

---

## Phase 5 — Bridge/tunnel fallback

- If train on bridge/tunnel-head AND no buildable reachable via
  extension within a reasonable budget (e.g. 10 tile attempts):
  - Log + skip this train this month.
  - Mark for revisit next month.
- Persists until adjacent terrain allows or train moves.

**Tests:**
- `s2.3b_bridge_trapped.nut` — train mid-bridge; assert sweep
  defers; next month with rail changes around it, mechanism
  fires.

**Exit:** documented fallback observable.

---

## Phase 6 — Wreckage handoff

- Crashed vehicles auto-clear per vanilla.
- 2.3a's next-month sweep removes now-empty rail tiles + the
  transient sacrificial depot (which is on foreign territory
  too, so it's a sweep target).

**Tests:**
- `s2.3b_wreckage_clearance.nut` — multi-month scenario; assert
  fixture reaches clean state.

**Exit:** wreckage clears within 3 months consistently.

---

## Phase 7 — Soak coverage [DEFERRED to nightly]

The nightly Windmill schedule auto-picks up sync'd changes via the
sweep_trains.nut module bundled into warworks_gs.tar. The 22:00
Europe/Berlin run will exercise the trapped-train pass naturally
once auto-orbiting trains in a multi-company match cross the
ownership boundary. Manual ad-hoc batch can be submitted via
`ottd-soak-batch submit --objective "verify 2.3b trapped-train
sacrificial-crash convergence, no exceptions, monotonic
wreckage clearance" --runs 10 --months 12` on the openttd-test
VM if a targeted exercise is needed before the next nightly.

**Exit:** scripted-test suite green (achieved 2026-06-20);
nightly soak picks up automatically.

---

## Phase 8 — Concept doc updates + handoff [DONE 2026-06-20]

- `design/stage2.3b_notes.md` written — sacrificial mechanism
  verdicts, signal-bypass behaviour, all edge cases observed.
- Concept §S2-5 — no updates needed; the signal-place-then-remove
  hack in step 4 was already locked from the spike Phase 4 verdict.
- Hand off to 2.3c (ship / RV / plane handling) — `_SweepDepot`
  already takes a `kind` parameter, 2.3c adds ship + road parallels.

---

## Reference index

- `mod/gs/main.nut` — sweep-loop integration point.
- `design/stage2.1_notes.md` — cross-co build verdicts.
- `design/stage2.3a_tasks.md` — sweep core.
- Concept §S2-5 (lock #16 updated).

---

## Out of scope for 2.3b

- Ship + plane + RV handling — 2.3c.
- Non-rail vehicle types — 2.3c.
- Sign-channel updates — 2.5.
- AI reaction to crash events — 2.6+.
