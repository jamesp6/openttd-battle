# Stage 2.4 — Dual cargo + boats + border-marker rework (MERGED)

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

> **NO SUB-STAGES.** This is ONE sub-stage. The three workstreams
> below (A dual-cargo, B boats, C markers) are **phase groups in
> this single doc**, not `2.4a/2.4b/2.4c` files. Do not split.
> Merged per user direction 2026-06-23.

---

> Three coupled content/visual workstreams, merged:
> - **A — Dual-cargo restoration** (Troops + Materiel + Barracks).
>   Concept §11 "Dual-cargo restoration (2026-06-23)" D-1..D-5.
>   Foundational; do FIRST.
> - **B — Boats carry both cargoes.** Concept §D-8. Needs A.
> - **C — Border-marker rework** (build-through + water). Backlog
>   #59 + #148. Needs 2.2 territory; parallelisable with A/B.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §11 "Dual-cargo restoration (2026-06-23)"
>   D-1..D-9 — **immutable spec**
> - `design/concept.md` §S2-3 (pulse, now Troops-driven), §S2-3a
>   (drain), §11 radius formula (`defensive_component +
>   offensive_component + altitude`)
> - `mod/newgrf/warworks.nml` — `TRPS` cargo + **Barracks**
>   industry (already defined; never removed)
> - `mod/gs/combat.nut`, `territory.nut`, `industries.nut`,
>   `lifecycle.nut` (module layout: `design/stage2.0b_notes.md`)
> - `design/stage2.2_tasks.md` — territory / claim matrix (for C)
>
> **Scope:**
> A1. Reactivate `TRPS` cargo + Barracks chain in GS supply graph.
> A2. Pulse driver → Troops_delivered; drain target Materiel.
> A3. Radius → `defensive(Materiel) + offensive(Troops) + altitude`.
> A4. Barracks conversion ratio (placeholder knob).
> B1. Ship vehicle types refittable to MATE + TRPS.
> B2. Water supply + troop-projection routes valid.
> C1. Build-through markers (non-blocking).
> C2. Water territory demarcation (ship-passable).

---

## Locked decisions

**From concept (immutable):**
- §11 D-1: Materiel stockpiled/defends/drained; Troops
  unstockpiled/consumed-monthly/drives pulse.
- §11 D-2: sourcing = **Barracks chain** (Materiel + Passengers →
  Troops). Materiel from Munitions Works / supplier.
- §11 D-3: pulse `damage = min(int(Troops_alloc × 10 / d),
  Troops_alloc / 2)`, drained from target Materiel; eligibility =
  target Materiel stockpile > 0.
- §11 D-4: radius un-collapsed to its two-cargo original.
- §11 D-9: industry-chain simplification stays (single Munitions
  Works → Materiel; no Food/Petrol/Weps/Ammo tree).
- §S2-3a drain mechanism unchanged (drains Materiel acceptance).

**Defaults set here (tunable; confirm in playtest/soak):**
- **Barracks ratio (§D-7):** placeholder **1 Materiel + 1
  Passengers → 1 Troops** per production cycle. Knob
  `Config.barracks_mate_per_troop` + `Config.barracks_pass_per_troop`
  (both default 1). Tooth-to-tail realism (1:3–10) is a later
  tuning pass, NOT v1.
- **Passengers naming:** keep vanilla "Passengers" for v1 (the
  "Personnel" relabel from §D-7 is deferred — cosmetic).
- **Water demarcation (C2):** **perimeter buoy chain** using the
  real ship-waypoint buoy primitive (passable to ships), NOT a
  solid water object. Fallback to `GSSign` on the frontier water
  tile if buoy placement refuses cross-co / on owned water.
  (Mirrors the land "abutting-tile" rule, #89.)
- **Build-through markers (C1):** land markers stay **`GSSign`**
  (never block construction — guaranteed non-blocking, already in
  use) UNLESS the Phase C1 spike finds a NewGRF object flag that
  truly permits build-over. No build-intent event exists (§S2-9),
  so a tile-object marker cannot be reactively cleared on the
  player's build attempt — only reconciled on the monthly
  territory pass. Sign-based avoids the problem entirely.

---

## Phase 0 — Prerequisites

- 2.2 territory + claim matrix live (for C).
- 2.0 pulse pipeline live (A2 rewires its driver cargo).
- `warworks.nml` `TRPS` + Barracks confirmed present + compiling
  (`nmlc`). If either was actually stripped, restore from git
  history before starting.

**Exit:** TRPS + Barracks compile; territory + pulse baselines green.

---

## Part A — Dual-cargo restoration

### Phase A1 — Reactivate TRPS + Barracks in the supply graph

- Confirm `TRPS` cargo + Barracks industry active in `warworks.nml`
  (accept Materiel + Passengers, produce Troops).
- GS: resolve `TRPS` cargo id alongside `MATE`
  (`CargoIdByLabel("TRPS")`); resolve Barracks industry type.
- Outpost accepts BOTH MATE (defend) and TRPS (project) — verify
  acceptance flags in `warworks.nml`.
- Barracks production gated on BOTH inputs (min of waiting
  Materiel / Passengers), ratio per `Config.barracks_*`.

**Tests:**
- `s2.4_trps_cargo_resolves.nut` — assert TRPS id + Barracks type
  resolve.
- `s2.4_barracks_both_inputs.nut` — deliver only Materiel → 0
  Troops; deliver both → Troops produced at ratio.

**Exit:** Barracks produces Troops from both inputs.

### Phase A2 — Pulse driver = Troops; drain Materiel

- In `combat.nut` pulse pipeline: monthly offensive input per
  Outpost = **Troops delivered this month** (was MATE).
- Pulse formula unchanged shape (§D-3); `T_alloc` = Troops.
- Drain target's **Materiel** stockpile via the §S2-3a
  `SetProductionLevel` signal (drains Materiel acceptance, not
  Troops).
- Eligibility: target Materiel stockpile > 0.
- Monthly tally now tracks BOTH: Materiel-in (stockpile refill) +
  Troops-in (pulse fuel).

**Tests:**
- `s2.4_pulse_from_troops.nut` — deliver Troops to attacker; assert
  pulse drains target Materiel by formula.
- `s2.4_no_troops_no_pulse.nut` — Materiel-only attacker delivers
  no pulse.
- `s2.4_materiel_eligibility.nut` — target with 0 Materiel is not a
  valid pulse target.

**Exit:** Troops drive pulses; Materiel is the drained stockpile.

### Phase A3 — Radius dual-component

- `territory.nut` radius: restore
  `defensive_component(Materiel stockpile) +
  offensive_component(Troops delivered) + altitude_level`.
- Un-collapse the single-cargo simplification (both components had
  been reading one cargo).
- Existing §11 component formulas reused
  (`defensive = 20 × min(1, stockpile/(P×cap))`,
  `offensive = k × sqrt(Troops_delivered)`).

**Tests:**
- `s2.4_radius_dual.nut` — Materiel-only Outpost = defensive radius
  only; +Troops grows offensive component; both → sum.

**Exit:** radius reads each cargo for its own component.

### Phase A4 — Barracks ratio knob

- `Config.barracks_mate_per_troop` + `barracks_pass_per_troop`
  (default 1/1).
- Wire into Barracks production callback / GS production gate.

**Tests:**
- `s2.4_barracks_ratio.nut` — set ratio 2/1; assert Troops output
  scales.

**Exit:** ratio tunable; placeholder 1/1 shipped.

---

## Part B — Boats carry both cargoes

### Phase B1 — Ship refit to MATE + TRPS

- Ensure ship vehicle types are refittable to both cargoes (NewGRF
  cargo class / refit mask — verify `MATE` + `TRPS` cargo classes
  allow ship refit; adjust cargo class bits in `warworks.nml` if
  ships are excluded).

**Tests:**
- `s2.4_ship_refit_both.nut` — build ship, refit MATE → ok; refit
  TRPS → ok.

**Exit:** ships carry either cargo.

### Phase B2 — Water routes valid

- Verify a dock-served Outpost / Barracks can be supplied by ship
  (Materiel to Outpost; Materiel + Passengers to Barracks; Troops
  out of Barracks to Outpost).
- No GS change expected — vanilla routing. Confirm catchment +
  acceptance over water.

**Tests:**
- `s2.4_water_supply_route.nut` — ship delivers Materiel to a
  coastal Outpost; stockpile rises.
- `s2.4_water_troops_route.nut` — ship delivers Troops to an
  Outpost; pulse fires.

**Exit:** sea supply + projection work end-to-end.

---

## Part C — Border-marker rework

### Phase C1 — Build-through (non-blocking) markers

- **Spike first:** probe whether any NewGRF object flag permits
  build-over (player lays rail/road/station on a marker tile
  without manual clear). If a flag works, use a marker object with
  it. If not (expected), **markers stay `GSSign`** — signs never
  block construction.
- Reconcile path (either way): on the monthly territory pass, the
  GS removes a marker from any tile that now carries player infra
  (no build-intent event exists, §S2-9 — reconcile after the fact).

**Tests:**
- `s2.4_marker_no_block.nut` — place marker on a tile; build rail
  there; assert build succeeds (sign) OR marker auto-clears
  (object-flag path).
- `s2.4_marker_reconcile.nut` — infra appears on a marker tile;
  next monthly pass removes the marker.

**Exit:** markers never block player construction.

### Phase C2 — Water territory demarcation

- On the monthly territory pass, for owned **water** frontier
  tiles (water tile abutting neutral/enemy, mirror of the land
  #89 rule): place a **buoy** (real ship-waypoint primitive,
  passable) under `GSCompanyMode(owner)`.
- Fallback: if buoy placement refuses (cross-co / owned-water),
  use `GSSign` on the tile.
- Remove stale water markers when the frontier moves (same
  lifecycle as land markers).

**Tests:**
- `s2.4_water_marker_placed.nut` — owned coastal/lake territory;
  assert buoy/sign on the water frontier.
- `s2.4_water_marker_passable.nut` — assert a ship routes through
  the marked water tile unobstructed.
- `s2.4_water_marker_cleanup.nut` — frontier recedes; stale water
  markers removed.

**Exit:** owned water demarcated; ship passage unaffected.

---

## Phase Z — Concept doc updates + handoff

- Write `design/stage2.4_notes.md`: shipped ratio, marker
  approach taken (sign vs object), buoy-vs-sign water verdict,
  any §D-7 findings.
- Update concept §D-7 if the Barracks ratio default changes.
- Flag for Stage 3: the §6 AI locks need the dual-cargo re-lock
  (§D-6) before 3.6/3.7 — note in `design/stage3_plan.md` open
  questions (already tracked).
- Hand off to 2.5 (mode-merge spike) / 2.6 (rename) — Stage 2
  mechanics now dual-cargo complete.

---

## Reference index

- `mod/newgrf/warworks.nml` — TRPS, Barracks, ship cargo classes,
  marker object (if C1 object path).
- `mod/gs/combat.nut` — pulse driver (A2).
- `mod/gs/territory.nut` — radius (A3) + marker placement (C).
- `mod/gs/industries.nut` — Barracks chain (A1/A4).
- Concept §11 "Dual-cargo restoration" D-1..D-9; §S2-3, §S2-3a.
- Backlog: #156 (A), #158 (B), #59 + #148 (C).

---

## Out of scope for 2.4

- Configurable-GS mode-merge spike — 2.5.
- Quartermaster rename — 2.6.
- Stage 3 AI dual-cargo re-lock (§D-6) — concept touch-up + Stage 3.
- Full multi-input industry chain (Food/Petrol/Weps/Ammo) — NOT
  reopened (§D-9).
- Tooth-to-tail realistic Barracks ratio tuning — later pass.
- Bespoke marker sprites / AuzMilitaryObjects art (#81) — Stage 4
  polish.
- Outpost size tiers, artillery train — Stage 4.
