# Stage 2.1 — Cross-company demolition spike

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Throwaway 2-company fixture map probes every in-scope tile-class
> demolition path required by the §S2-5 foreign-infrastructure
> sweep. Each cross-co operation gets a verdict (CAN-DO,
> REFUSED, NEEDS-FALLBACK). Findings feed the 2.3 sweep
> implementation.
>
> Supersedes `design/stage2.1_spike_plan_draft.md`. That draft
> remains valid as the implementation skeleton; this task file
> formalises the phase order, exit criteria, and test surface.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §S2-5 (foreign-infra sweep), §S2-8 (spike
>   feasibility), §S2-9 (engine-blocked items)
> - `design/stage2.1_spike_plan_draft.md` — earlier implementation
>   sketch
> - `testing/soak-rig.md` — savegame-replay path
> - `mod/gs/main.nut` — existing demolition + cross-co patterns
>   (boundary placer/decay; §S2-5 references these)
>
> **Stage 2.1 scope:**
> 1. Standalone spike GS at `testing/spike_gs/`.
> 2. Builder under `IdleTestAI` puppet (HQ, supplier, Outpost, rail,
>    train per draft).
> 3. Per-tile-class demolition probe matrix.
> 4. Cross-co `BuildRailDepot`, `BuildShipDepot`, `BuildVehicle`
>    feasibility probes.
> 5. `SendVehicleToDepot` + `SellVehicle` under puppet probes.
> 6. Verdict matrix recorded in `design/stage2.1_notes.md`.

---

## Locked decisions

- **Spike GS is standalone**, not the production `MainGS`.
- **`IdleTestAI` holds the AI slot.** GS puppets via `GSCompanyMode`.
- **Canonical seed pinned in `@seed:N` annotation** on each scenario.
- **64×64 map** (`@map:6`).
- **Fixture geometry** = Outpost at (32, 34); supplier 8 W;
  rail row y=30; station A at (24, 30); station B at (32, 30);
  depot at (23, 30). All within Chebyshev 10 of Outpost.
  HQ explicitly NOT in the shared fixture (2026-06-14 amendment):
  the canonical "4 NW of Outpost" tile (28, 30) is occupied by the
  rail row. HQ is not a Phase 1 dependency; Phase 2's HQ-refused
  probe builds an HQ on demand under the second company.
- **Train** = 1 engine + 5 MATE-refit wagons. Orders: A = load,
  B = unload + no-load.

---

## Phase 0 — Prerequisites

- `scripts/ottd-test` patched to honour `@seed:N`, `@map:N`,
  `@requires-spike-builder`.
- `~/scripts/sync-openttd-battle` extended to tar `testing/spike_gs/`
  → `~/Documents/OpenTTD/game/warworks_spike_gs.tar`; deploy
  `testing/scenarios/_runner/idle-ai/` → `~/Documents/OpenTTD/ai/`;
  mirror `testing/saves/*.sav` → `~/Documents/OpenTTD/save/`.
- Both patches were reverted at end of an earlier session per user
  decision; redo cleanly at the start of 2.1.

---

## Phase 1 — Build the fixture

- Create `testing/spike_gs/{info,main,builder}.nut` per draft.
- Create `testing/scenarios/s2.1_spike_fixture.nut` per draft.
- Run `ottd-test s2.1_spike_fixture` on the VM headless.
- Iterate seed until scenario greens (HQ + industries + rail +
  station + train all place; train completes ≥ 1 orbit).
- Commit working seed to concept §11 sub-section or to
  `design/stage2.1_notes.md`.

**Exit:** `s2.1_spike_fixture` PASS in `ottd-test`.

---

## Phase 2 — Per-tile-class demolition probe matrix

For each tile class, write a scenario that:
1. Loads the fixture (post-build state from Phase 1).
2. Joins second company via `@requires-company:2`.
3. Puppets victim company (company 0, the builder).
4. Attempts `GSTile.DemolishTile(victim_tile)` from second-company
   ownership context.
5. Records verdict.

Tile classes to probe:
- Rail track tile.
- Rail signal tile (existing rail with signal).
- Rail waypoint tile.
- Rail bridge head tile.
- Rail tunnel head tile.
- Rail depot tile.
- Rail station tile.
- Bus station tile.
- Truck station tile.
- Dock station tile.
- Ship depot tile.
- Airport tile (and sub-tile types: hangar, runway, taxi).
- Road depot tile.
- HQ 2×2 tile (expected REFUSED per Stage 1.10 outcomes:47).
- Industry tile (Outpost, supplier — expected REFUSED).

**Exit:** verdict matrix `(tile_class, demolish_path) → verdict`
filed in `design/stage2.1_notes.md`.

---

## Phase 3 — Cross-co construction probes

For each construction primitive needed by §S2-5:

- `BuildRailDepot(tile, front)` under `GSCompanyMode(victim)` on
  conqueror's territory.
- `BuildRailDepot(tile, front)` under `GSCompanyMode(victim)` with
  rail extension via `BuildRail(from, tile, to)` outward from
  trapped train (sacrificial-loco mechanism per §S2-5).
- `BuildShipDepot(tile, front)` under puppet on foreign water.
- `BuildVehicle(depot, engine_id)` under puppet (sacrificial loco).
- `SendVehicleToDepot(vid)` under puppet.
- `SellVehicle(vid)` under puppet.

**Exit:** verdict matrix updated; any class that REFUSES gets a
fallback proposal documented inline.

---

## Phase 4 — Train sacrificial-crash dry run

- Lay rail between A and B per fixture.
- Park or trap a train on rail with no escape.
- Run the §S2-5 step-3 algorithm: build depot adjacent (or via
  extension), build sacrificial loco, start it.
- Observe: does collision fire? Does it leave wreckage tiles
  that the next sweep pass can clean?

**Exit:** at least one verified pure-script train crash from the
sacrificial mechanism. **"Verified" means the scenario captured a
`GSEvent.ET_VEHICLE_CRASHED` event whose vehicle id matches either
the trapped train or the sacrificial loco** — observation that "the
trapped train no longer exists" is not sufficient, because a silent
`SellVehicle` fallback (or any other cleanup) would also satisfy that
weaker check. Hardened 2026-06-14 per implementation-session question
about how the corner case is proved. If no path works, document the
failure mode and propose alternative (e.g. just `SellVehicle`
regardless of depot reachability, with a magic-cleanup workaround).

---

## Phase 5 — Ship build-depot-and-sell dry run

- Place a ship at a foreign dock.
- Puppet owner, build ship depot on nearest water tile,
  `SendVehicleToDepot`, `SellVehicle`.
- Verify each step's API verdict.

**Exit:** verified or fallback documented.

---

## Phase 6 — Plane and RV verifications

- Plane in foreign hangar → `SellVehicle` under puppet.
- Plane on foreign airport tile → `SendVehicleToDepot`.
- RV in foreign depot → attempt sweep on the depot (expect
  REFUSED while occupied per §S2-5 lock).

**Exit:** verdicts recorded.

---

## Phase 7 — Concept doc updates + handoff (DONE 2026-06-14)

- §S2-8 rewritten in `design/concept.md` with the full verdict
  matrix summary + API gotchas. ✓
- §S2-5 step-3 train-handling mechanic amended to document the
  signal-place-then-remove hack the spike found (block-reservation
  defeat). The other §S2-5 paths (ship build-depot-and-sell, plane
  sell-in-hangar / send-to-depot) match the spec; no redesign
  needed. ✓
- `design/stage2.1_notes.md` carries the full verdict matrix +
  per-phase recipes + locked seed + API gotchas. ✓
- Stage 2.1 ships **10 scripted-test scenarios, 203 cases, all
  PASS**. Verdict matrix is the binding spec for the 2.3 sweep
  implementation. ✓

## Handoff to 2.2 + 2.3

**For 2.2 (territory rules + multi-co M2):** no new locks needed
from 2.1. §S2-1..§S2-4 + §S2-6..§S2-9 stand. The mid-flight scope
reduction (§Stage 2 scope reduction) already covered the single-
cargo MATE rewrite.

**For 2.3 (sweep impl):** the 2.3 sweep code follows the recipe
documented per phase in `design/stage2.1_notes.md`. Concrete
structure (drawn verbatim from the Phase 2a finding):

```
for each company A:
    for each A-owned tile that sits on B's territory:
        with GSCompanyMode(A):
            attempt A's cleanup primitive:
                rail tile / signal / waypoint / station / bridge head /
                tunnel head / road tile / road depot / road station /
                ship depot / airport tile  →  GSTile.DemolishTile(tile)

                vehicle in own depot                            →  SellVehicle(vid)
                vehicle in flight / mid-water / mid-rail        →  SendVehicleToDepot(vid)
                                                                   then poll for arrival,
                                                                   then SellVehicle.

                trapped train no longer reachable via depot     →  sacrificial-crash recipe
                                                                   (place TWOWAY signal,
                                                                    build sacrificial loco,
                                                                    remove signal when sac
                                                                    leaves depot, drain
                                                                    GSEventController for
                                                                    ET_VEHICLE_CRASHED).
                industry / HQ tile                              →  skip (§S2-9 lock).
                occupied depot / bridge / hangar                →  retry next monthly pass;
                                                                   if persistent, route to
                                                                   sacrificial-crash.
```

`design/stage2.1_notes.md` carries the exact API gotchas and
per-class error codes the sweep code should expect.

**Outstanding non-blocking work** (can be picked up in 2.3 or later
as polish):

- Dock-tile direct probe (Phase 5 left this inferred). Build dock
  on natural coastline (find tile via slope-detection scan), probe
  both puppets.
- Tunnel-with-train-inside direct probe (Phase 2b3 left this
  inferred). Build tunnel with a controlled hill width so exit
  position is deterministic; drive a train through; pause; probe.
- Visual demo extension (`testing/spike_gs/main.nut`) for Phases
  3-6. Standalone GS currently only renders Phase 1 fixture +
  Phase 2 verdict signs. Sacrificial-crash, ship lifecycle, plane
  lifecycle, RV-in-depot could each be added as visual sequences
  for the Windows playtest laptop.

---

## Reference index

- `design/stage2.1_spike_plan_draft.md` — implementation sketch.
- `testing/spike_gs/` — to-be-created spike GS.
- `testing/scenarios/_runner/` — existing harness.
- `testing/scenarios/_runner/idle-ai/` — puppet AI.
- Concept locks: §S2-5 (sweep), §S2-8 (spike feasibility), §S2-9
  (engine-blocked items).

---

## Out of scope for 2.1

- Productionising the demolition paths — 2.3.
- Win condition + multi-co M2 — 2.2.
- AI implementation — 2.4+.
- Any mechanic change — flag in concept, do not resolve here.
