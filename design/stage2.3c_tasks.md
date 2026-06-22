# Stage 2.3c — Ship + plane + road-vehicle handling

> **STATUS: DONE (2026-06-22).** All seven phases implemented, 9
> scenarios green (152 cases) on the openttd-test VM; 2.3a/2.3b
> regression re-run green. See `design/stage2.3c_notes.md`. New code:
> `mod/gs/sweep_ships.nut`, `mod/gs/sweep_planes.nut`, hooks in
> `sweep.nut`, requires in `main.nut`. One concept finding flagged
> (§S2-5 Phase 5 airport-bound-plane footnote, Open Questions).

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Implements §S2-5 for the three non-train vehicle classes.
> All cleaner than 2.3b (no rail-removal-refused-on-occupied
> problem). Single sub-stage covers all three because patterns
> mostly align (puppet owner, sell or send-to-depot).
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §S2-5 ship / RV / plane handling
> - `design/stage2.1_notes.md` — spike verdicts on cross-co
>   `BuildShipDepot`, `SendVehicleToDepot`, `SellVehicle`
> - `design/stage2.3a_tasks.md` — sweep core
> - `mod/gs/main.nut` — sweep-loop hook point
>
> **Stage 2.3c scope:**
> 1. Ship: depot sell + dock build-depot-and-sell + in-transit
>    untouched.
> 2. Plane: hangar sell + airport-tile SendToDepot + in-flight
>    untouched.
> 3. RV: no sweep-side treatment; engine refusal accepted.
> 4. Edge cases: no-reachable-own-hangar planes become
>    vanilla "lost".

---

## Locked decisions (carried)

- Ships: puppet + build transient depot + send + sell. In-transit
  on water untouched.
- Planes: puppet + sell-in-hangar; for airport-occupants,
  SendVehicleToDepot. In-flight untouched.
- RVs: no treatment; engine refuses occupied tiles; revisit next
  pass. Loophole accepted.

---

## Phase 0 — Prerequisites

- 2.3a sweep core green.
- 2.1 spike verdicts on cross-co `BuildShipDepot`,
  `SendVehicleToDepot`, `SellVehicle` published.

---

## Phase 1 — Ship: foreign ship-depot

- Iterate foreign ship depots; for each ship inside: puppet
  owner, `SellVehicle`, refund.
- Demolish depot after empty.

**Tests:**
- `s2.3c_ship_depot.nut` — ship in foreign ship depot; assert
  sold + depot demolished + refund correct.

**Exit:** depot-bound ships evacuated.

---

## Phase 2 — Ship: foreign dock

- For each foreign dock with a ship parked:
  - Puppet owner.
  - Build transient `GSMarine.BuildShipDepot` on nearest
    available water tile.
  - Refund build cost.
  - `SendVehicleToDepot(vid)`.
  - Wait for arrival; `SellVehicle`.
- Demolish dock after empty.

**Tests:**
- `s2.3c_ship_dock.nut` — ship at foreign dock; assert transient
  depot built + ship sent + sold + dock demolished.
- `s2.3c_ship_transit.nut` — ship in transit on water; assert
  untouched.

**Exit:** dock-bound ships evacuated; in-transit unaffected.

---

## Phase 3 — Plane: foreign hangar

- Iterate foreign airport hangars; for each plane inside: puppet
  owner, `SellVehicle`, refund.

**Tests:**
- `s2.3c_plane_hangar.nut` — plane in foreign hangar; sold.

**Exit:** hangar-parked planes evacuated.

---

## Phase 4 — Plane: airport-tile occupants

- Attempt airport demolition (per 2.3a). Engine refuses tiles
  occupied by planes (taxiing, loading, runway).
- For each plane still on foreign airport tile after airport-demo
  attempt:
  - Puppet owner.
  - `SendVehicleToDepot(vid)` — engine routes to nearest
    reachable own hangar.
- Next monthly pass: 2.3a demolishes now-empty airport.

**Tests:**
- `s2.3c_plane_taxi.nut` — plane mid-taxi; SendToDepot routes
  home.
- `s2.3c_plane_no_own_hangar.nut` — no reachable own hangar;
  plane becomes vanilla "lost"; no further refund handling.

**Exit:** planes evacuated via own hangars where possible; "lost"
state accepted otherwise.

---

## Phase 5 — Plane: in-flight

- No sweep action.
- Vanilla "lost orders" / auto-redirect handles future arrivals
  at demolished airports.

**Tests:**
- `s2.3c_plane_inflight.nut` — plane en route to foreign airport;
  airport demolished mid-flight; assert vanilla lost-orders fires
  on arrival; no GS-side action needed.

**Exit:** vanilla path observable.

---

## Phase 6 — RV: no treatment

- Sweep attempts demolition on foreign road depots + bus / truck
  stations per 2.3a.
- Engine refuses occupied tiles.
- Blocked tiles revisit next pass.
- In-transit RVs on foreign roads untouched (roads exempt per
  §S2-5).

**Tests:**
- `s2.3c_rv_blocking.nut` — RV in foreign road depot blocks
  demolition; move RV; next pass succeeds.
- `s2.3c_rv_transit.nut` — RV in transit on foreign road;
  untouched.

**Exit:** loophole present + documented; no GS-side workaround
attempted.

---

## Phase 7 — Concept doc updates + handoff

- Write `design/stage2.3c_notes.md`.
- Update concept §S2-5 if any class's path proves unworkable
  (unlikely; 2.1 already verified the cross-co APIs).
- Stage 2.3 (a + b + c) complete. Hand off to **2.3d** (overrun
  capture). After 2.3d, Stage 2 reaches its human-playtest exit
  gate; then the **2→3 boundary** (Quartermaster rename + BaNaNaS)
  precedes **Stage 3.0** (QMTR fork prep, `design/stage3_plan.md`).

---

## Reference index

- `mod/gs/main.nut` — sweep-loop integration.
- `design/stage2.1_notes.md` — cross-co API verdicts.
- `design/stage2.3a_tasks.md` — sweep core.
- `design/stage2.3b_tasks.md` — train handling.
- Concept §S2-5 ship / plane / RV.

---

## Out of scope for 2.3c

- Train handling — 2.3b.
- AI reaction to vehicle evictions — 2.6+.
- Sign-channel updates — 2.5.
