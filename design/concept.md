# OTTD Military — Concept

> Working design doc. Source of truth for game mechanics. Update in
> place as decisions land. Open questions stay at bottom under "Open
> questions" rather than littering the body.

## 1. One-line pitch

Military-logistics rail game built as OpenTTD mod. Produce supplies,
move them by train to front-line depots, claim territory by keeping
those depots fed. Lose supply → lose ground. Win = 75% map, or most
territory at time-limit.

## 2. Why OpenTTD as the base

- Rail logistics simulation is already world-class — no need to rebuild
  pathfinding, signalling, train physics, economics.
- Mod tooling exists at three power tiers (NewGRF, Squirrel scripts,
  source patch). This project ships **strictly as a mod** — NewGRF
  + Game Script (+ optional AI script) only, no engine patches. See
  §11 "PROJECT SCOPE" for the binding constraint. Note: CLAUDE.md
  §13 currently argues a battle mod "must be done as Tier D" — that
  verdict is contradicted by the locked scope and is on the list to
  re-evaluate. Every mechanic must be achievable with public NewGRF
  / Squirrel surfaces.
- Two-player adversarial logistics is a genre gap. Foxhole is closest
  but action-FPS, not strategy. HoI4 has supply but abstracted. Niche
  is real.

## 3. Stage order (build & test sequence)

Stages ordered by **risk-first**, not conceptual difficulty. Prove the
core loop in single-player before touching multiplayer demolition;
validate the highest-risk mechanic before asset work; layer demand last;
polish last of all.

1. Single-player territory loop (placeholder art, default cargo)
2. Two-player + AI, ownership flip — **highest technical risk**
3. Custom industry chain (Food/Petrol/Weps/Ammo → Supplies)
4. Dual cargo (Materiel stockpile + Troops throughput)
5. Polish: animations, fog of war

## 4. Core mechanic: dual cargo, logistics-as-combat (LOCKED)

Original "build more depots to apply more pressure" model turned the
core decision into busy-work. Planting buildings is not fun; choosing
where to commit force is.

Every Outpost interacts with two front-line cargoes:

- **Materiel** (stockpiled, capped per Outpost). Drained each month by
  incoming pressure from adjacent enemy Outposts. Defends territory.
- **Troops** (unstockpiled, consumed monthly). Every unit delivered
  to an Outpost during the month contributes to that Outpost's
  end-of-month offensive pulse against a chosen enemy. Excess is
  wasted. Projects pressure.
- **No player-set tier or operational knob.** Combat strength is
  directly proportional to how much Troops the player's rail
  network can land at the right Outpost. There is no button to
  click — only trains to dispatch.

**Radius of influence is dynamic** and computed from the Outpost's
current Materiel stockpile, monthly Troops delivered, and footprint
altitude (full formula locked in §11). Where you build = what you
claim; what you ship = how hard you push. Geography decides what
you can reach; logistics decides how hard you press.

How opponent feels pressure: trains of Troops arriving at one of my
Outposts fire a monthly pulse at a targeted enemy Outpost, draining
its Materiel stockpile. If the defender cannot keep their stockpile
above the supply curve, their radius shrinks and territory reverts to
neutral. Not direct damage — pressure expressed as cargo flows.

Anti-exploit: every Outpost pays its own Materiel cost against
incoming pressure, so spamming Outposts in a contested sector
increases total drain rather than diluting it. Each new Outpost is a
new logistical burden to feed.

### Cross-stage implications

- S1: Outposts have a Materiel cap and a monthly stockpile decrement
  from day one. No tier mechanic — Stage 1 uses placeholder Goods as
  the single front-line cargo while the dual-cargo split lands in S4.
- S2: AI must understand monthly Troops throughput allocation and
  targeting-mode selection as strategic levers — not just "build
  more Outposts."
- S4: implements the actual dual-cargo consumption rules per §11
  (Materiel stockpile drain + Troops end-of-month pulse + targeting
  modes + altitude multipliers).

## 5. Stage 1 — Single-player territory control

### Entity: Outpost

- Industry-like building. No tier mechanic.
- Accepts Supplies (Stage 1: placeholder Goods, single cargo; the
  dual-cargo Materiel/Troops split lands in S4).
- Has a Materiel-style stockpile with a fixed cap, reduced each month
  by a placeholder consumption rate (full §11 pressure formula
  arrives in S4 alongside the dual cargo).
- Claims a radius derived from its current stockpile. Stage 1 uses a
  simplified single-cargo radius rule; the full §11 formula
  (`defensive_component + offensive_component + altitude_level`)
  lands in S4. Altitude bonuses also defer to S4 (or earlier if the
  altitude system is prototyped against the placeholder cargo).

### Territory system

- Player HQ marks starting area.
- Each supplied Outpost extends border within its radius.
- Empty depot → border shrinks, player infra inside lost area is
  demolished.
- Victory: 75% map under player territory.

### Why first

Entire game in miniature. Placeholder art, default Goods cargo. If the
supply → territory → victory loop isn't fun here, no later stage saves
it.

## 6. Stage 2 — Two-player + AI

### Rules

- All territory starts neutral.
- HQ is starting point. Supplied depot extends border.
- Tile owned by one player until that depot is depleted, then neutral
  again.
- Property of player A inside player B's territory: auto-destroyed (or
  ownership transferred — to be decided in spike).
- Game ends at 75% captured, or time limit. Most territory wins.

### AI requirements

- Build new industries.
- Motivated to capture territory.
- Enable/disable vehicles to prioritise low-stockpile depots.

### AI implementation approach (LOCKED)

- **Base AI: AAAHogEx** (Rei Ishibashi, GPL v3, v115 of 2026-03-18 at
  fork time). Selected on four criteria: actively maintained, on the
  current AI API (14), multi-modal (rail + road + tram + ship + air),
  and the only active AI in the ecosystem that builds true double-
  tracked rail mainlines (`buildedPath1` / `buildedPath2` pattern,
  ~32 references in `railbuilder.nut`). AdmiralAI and NoNoCab were
  evaluated and rejected — both are on ancient API versions and
  neither builds double track.
- **Fork name: QuartermasterAI.** Logistics-themed; signals the
  fork's purpose without locking us into the original AdmiralAI naming
  pun (which assumed a different base).
- **Two-layer architecture:**
  - *Economy/transport layer* (inherited from AdmiralAI): unchanged
    responsibilities — network building, vehicle dispatch, cargo
    routing, finances.
  - *Battle-strategy layer* (new code we write): Outpost siting,
    capture target selection, monthly Troops throughput allocation
    across owned Outposts, targeting-mode selection per Outpost,
    vehicle gating by stockpile, pressure response, surrender.
    Drives the economy layer by setting goals (build here, target
    this flow rate to that Outpost, stop these vehicles) — does
    not replace its decision loop.
- Battle layer must consume the same GS-exposed Outpost state that
  human players see (stockpile, radius, projected pressure) — no
  privileged peeking past what the script API exposes.

Detailed seam map, strategy-layer interface sketch, required GS/C++
API reads, and task order live in `design/stage2_ai.md`. **NOTE:** the
seam map in that file is currently against AdmiralAI and is stale
following the pivot to AAAHogEx. To be re-done.

### GS ↔ AI communication channel (LOCKED)

- **Mechanism: signs.** The GS writes structured signs that the AI
  reads via `AISignList` / `AISign.GetName`. No engine patch, no new
  `ScriptOutpost` class. Stays inside Tier A+B+C; vanilla binary
  remains usable; BaNaNaS distribution remains possible.
- **Format:** `OUTPOST|<industry_id>|<owner>|<radius>|<stock>|<mode>`.
  Long prefix to survive collisions with player-authored signs; AI
  ignores malformed entries silently. Schema version bump = new prefix
  (`OUTPOST2|...`) so old and new can coexist during transition.
- **Refresh cadence:** GS rewrites the sign set on the monthly
  boundary update (same tick as territory recompute) and on Outpost
  state changes (founded, depleted, demolished, mode-change). AI
  re-parses on every `DoStep` case 3 (place scan).
- **Direction:** One-way GS→AI for v1. If the AI later needs to
  signal intent back (e.g. "I want to found here"), it writes its own
  prefix (`AI_INTENT|...`) which the GS may poll. Out of scope for
  Stage 2 entry.
- **Visibility:** Signs sit on the Outpost tile. Hiding from the
  player is not pursued — they double as a debug surface during
  development. Polish pass (Stage 5) can suppress display if desired.
- **Rationale for choosing this over a `ScriptOutpost` C++ class:**
  Stage 2 is a behavioural experiment — we do not yet know whether
  QuartermasterAI's ROI-driven brain can be steered toward territory
  goals at all. Signs prove (or disprove) the concept in ~3 days of
  work vs ~2 weeks for the typed API. If the experiment succeeds,
  Stage 4 promotes the channel to a real `ScriptOutpost` class at the
  same time as introducing combat commands (which require a Tier D
  fork anyway). If the experiment fails, we have not paid for the
  fork machinery.
- **Soak rig implication:** No change to the rig. Objectives must
  reference observable behaviour ("AI builds 0 Outposts despite
  >£500k cash") rather than internal state, since the LLM judge sees
  logs + stats only.

### Critical spike (do this first)

Two test depots on throwaway map. Prove "flip an opponent's tile and
disable their stuff" end-to-end. If engine cannot do it cleanly, fall
back to "change owner instead of destroy" (close industry via
`GSIndustry.SetControlFlags` + revoke land ownership) before any
further design depends on physical demolition.

This stage's biggest risk: GS API has documented gaps around
cross-company demolition. Project scope is **strictly a mod** (§11
top-of-section), so the previously-contemplated `CMD_TERRITORY_FLIP_TILE`
patch is off the table. The spike must therefore prove the
pure-script path works end-to-end: `GSCompanyMode(victim)` +
existing destructive APIs to demolish the loser's tile, plus the
already-noted fallback of `GSIndustry.SetControlFlags` and revoked
land ownership for industries. If pure-script proves unable to
demolish a specific tile class cross-company, the affected mechanic
must be redesigned around the gap — not patched.

## 7. Stage 3 — Military industry chain

> **SUPERSEDED** by the §11 "Munitions Works — milsup production
> chain" lock. The two-level Food/Petrol/Weps/Ammo → Materiel /
> Troops chain below is replaced by a single Munitions Works
> converting many inputs → single `Materiel` cargo, immediate
> per-delivery conversion. Section kept for history only. Do not
> implement from here — see §11.

Replace default chains with custom two-level chain.

### Level 1 — intermediate end products

| Cargo  | Source raw | Processor      |
|--------|-----------|----------------|
| Food   | corn      | food processor |
| Petrol | oil       | refinery       |
| Weps   | copper    | factory        |
| Ammo   | coal      | munitions      |

### Level 2a — Materiel Factory (produces Materiel / Munitions)

- Inputs: Food + Petrol + Weps + Ammo.
- Output: Materiel cargo.
- ALL four required. Any one runs dry → Materiel output stops → every
  fed Outpost stops being able to refill its Materiel stockpile.

### Level 2b — Troops Factory (produces Troops / Troops)

- Inputs: Materiel (Munitions) + Passengers (people from towns).
- Output: Troops cargo.
- Requires both. No people → no Troops. No Munitions → no Troops.
- Towns become a strategic resource; their passenger output is now a
  war input. Carries the intended moral weight: every offensive
  pulse is built on people delivered out of a town.

### Front-line consumption

Outposts consume two cargoes:
- **Materiel:** stockpiled, capped, drained by enemy pressure.
- **Troops:** consumed in-month, drives outgoing offensive pressure,
  excess wasted.

Multiple factories of each type allowed. Each needs its full input
set independently. Strategic choice: one mega-factory of each in a
safe rear vs. several smaller plants near different fronts.
Factories sit in-territory — can be lost if border collapses far
back. Captured by the conqueror under the persist-on-territory-shift
rule (§11). Real consequence for defending the rear.

### Why third

Industry-chain modding is well-trodden ground (FIRS, AIRS, Wasteland).
Two-cargo front-line consumption mirrors HoI4 (Equipment / Manpower),
Foxhole (Bmats / Garrison), Creeper World 3 (Energy / Packets). Pure
NewGRF asset + balance pass; game logic mostly unchanged from S1
placeholder. Doing this earlier risks burning art time on a game that
doesn't yet exist.

## 8. Stage 4 — Two-cargo consumption model

Implements the locked core mechanic (§4 and §11).

- **Materiel flow:** GS each month reads each Outpost's Materiel
  stockpile (capped). Computes enemy offensive pressure projected
  onto this Outpost from neighbours' last-month offensive pulses.
  Drains the stockpile by that pressure. Stockpile floor is 0;
  if pressure exceeds available stockpile the excess pressure is
  wasted that month — there is no cliff event, no depletion flag.
  The Outpost's radius simply recomputes to whatever the current
  (now-zero) stockpile plus Troops + altitude yield, and any
  claimed territory outside the new radius reverts to neutral on
  the next tick. Continuous slope, no discrete depletion event.
- **Troops flow:** GS each month sums Troops delivered to each
  Outpost during the previous month. Calls `GSIndustry.SetProductionLevel`
  on the Outpost to encode that month's offensive output (using the
  ProdMultiHandling NewGRF-level scaling path verified in CLAUDE.md
  feasibility audit). Resets the Troops waiting to zero at month-end
  via the production callback's `subtract_input = full_waiting` path.
- Radius is dynamic per the §11 formula
  (`defensive_component + offensive_component + altitude_level`
  with stockpile-gated altitude bonus). Stockpile, monthly Troops
  delivered, and altitude_level are the inputs the GS reads each
  month to recompute it.
- No player UI for combat strength — players express commitment by
  routing trains. See §11.

### Why fourth

Piggybacks on Stage 2 territory data. GS already knows every Outpost
and owner. Cheap to add once S2 + S3 exist; expensive before.

### Engine validation needed

Both cargo flows depend on:
- `GSIndustry.SetProductionLevel` modulating consumption via the
  `IndustryBehaviour::ProdMultiHandling` flag baked into the Outpost
  NewGRF spec (verified feasible — see CLAUDE.md §13 risk audit).
- NewGRF production callback configured to drain the Troops waiting
  field to zero each month, so excess truly is wasted.

## 9. Stage 5 — Polish & deferred features

- **Animation:** explosion rolling across landscape as border retreats.
  NewGRF animation triggers or `effectvehicle.cpp` precedent.
- **Fog of war:** enemy territory & Outposts not fully visible until
  scouted. Adds recon; hides enemy Troops flow until pulses land on
  your side of the line. OpenTTD has no native fog-of-war and the
  mod-only constraint (§11) rules out a Tier D patch — so this is
  **permanently parked** unless the project scope is widened to
  allow engine work. Listed here for design completeness; not on
  the v1 critical path either way.

Pure polish or significant research. Both depend on lower stages being
solid. No investment here until everything underneath works.

## 10. Implementation order (TL;DR)

1. Outpost entity (industry, accepts Goods, monthly stockpile decrement).
2. Territory GS (border draw, build-block, demolish on shrink).
3. Stage 2 spike — DO NOT skip. Validate cross-company flip before
   committing to S2 design.
4. Swap in custom Food/Petrol/Weps/Ammo industry chain (S3).
5. Layer threat-based dual demand (S4).
6. Animation polish (S5a).
7. Fog of war research (S5b).

## 11. Locked design parameters

- **PROJECT SCOPE — strictly a mod (no engine patches).** This
  project ships as NewGRF + Game Script (and optionally AI script)
  only. No Tier D source-code patches to OpenTTD. Every mechanic in
  this section must be achievable with the public NewGRF / Squirrel
  / `GSGameSettings` / `GSCompanyMode` surfaces. Decisions that
  previously contemplated a small C++ patch as a fallback or
  optimisation are now hard-rejected. CLAUDE.md §13 currently
  argues that a battle mod "must be done as Tier D" — that verdict
  is contradicted by this constraint and must be re-evaluated in a
  future planning session. Anything that genuinely cannot be done
  without engine work either gets a pure-script fallback or is
  parked in §13.
- **Player count:** PVP final product. Up to **four companies** per
  match. Each company can have multiple human players sharing it
  (OpenTTD's native multi-player-per-company model — co-op within a
  side comes free, no custom team mechanic needed). AI =
  filler/practice only.
- **Match shapes supported:** 1v1, 1v1v1, 1v1v1v1 free-for-all, and
  any team configuration that happens because humans choose to share
  a company (e.g., 2v2 = four humans across two companies).
  Alliances between separate companies are informal/social, not
  game-enforced.
- **Game speed:**
  - **Online multiplayer matches:** game speed is locked to the
    OpenTTD default. Players cannot speed up or slow down. Enforced
    by the Game Script. Standardises balance and removes "speed up
    to wait out a stalemate" or "slow down to micro" tactics.
  - **Offline / solo matches (AI practice mode):** speed changes are
    allowed at the player's discretion. Vanilla behaviour.
- **Player disconnect handling:** if a human player loses connection,
  the Game Script starts a **10-minute real-time grace timer** for
  that company. During the grace period the company persists idle
  (no human input, no GS intervention) — the player may reconnect
  and resume. If 10 minutes elapse with no reconnection, the GS
  auto-surrenders the company via the same path as voluntary
  surrender. Match continues with one fewer side.
  - In a company shared by multiple humans (co-op), the grace timer
    only starts if ALL humans in that company are disconnected.
    A single remaining co-op player keeps the company alive
    indefinitely.
- **Match start trigger:** the match auto-starts the instant the
  lobby has exactly **N companies** registered, where N is the
  intended player-count for that map (1v1 = 2, FFA = configured
  count, etc.). Before that moment the game is paused. As soon as
  the Nth company joins, the GS unpauses, starts the monthly tick,
  and the 30-month clock begins. No host go-ahead, no countdown,
  no scouting phase. Players join, see the map, the war starts.
- **Game pace:** monthly tick (~3 min real-time @ default speed).
- **Dominant activity:** transport logistics (rail building, routing).
  Combat = monthly Troops throughput allocation and per-Outpost
  targeting-mode choice; no units, no projectiles, no real-time
  combat.
- **Outpost build cost (vanilla cash via standard industry funding):**
  - Build cost is **paid in vanilla cash via the standard `Fund
    new industry` flow.** No Materiel-cargo build gate. Replaces the
    earlier "deliver one 7-tile train of Materiel" model, which is
    dropped entirely.
  - **Production-baseline cost: £100,000** for the v1 Medium
    Outpost. Set on the NewGRF industry spec. Tunable knob.
    Consistent with the Stage 5+ tiered cost rule (Medium £100k,
    Small £50k, Large £500k).
  - **Feature-testing configuration: £0.** While developing and
    playtesting individual mechanics, the Outpost build cost is set
    to zero so contributors can spawn Outposts freely without
    burning the starting budget on test instances. The testing
    config must be flipped back to the production value before any
    competitive match.
  - **The Outpost builds in the same way a vanilla factory or
    lumber mill does.** Standard industry construction: the player
    funds it, the engine plays the short build animation
    (scaffolding sprite during the animation, then the completed
    Outpost sprite), and from the moment of placement the Outpost
    is mechanically fully functional. There is no separate
    Construction Site entity — "construction site" is purely the
    name for the Outpost's scaffolding sprite state.
  - **From placement, the Outpost behaves identically to a completed
    Outpost.** It projects its full territory radius, accepts
    Materiel and Troops deliveries, drains under enemy pressure,
    fires its own Troops pulses per its targeting mode, and is a
    valid target for enemy pulses. The only difference between
    scaffolding and completed states is the sprite. Mechanically
    they are the same entity.
  - **Outpost footprint is the final size from day one.** v1
    baseline: 3×3 footprint. The player must terraform the whole
    footprint flat before placing the Outpost (NewGRF tile-slope
    check enforces this at the `Fund new industry` step). No
    surprise expansion at completion. When three-size Outposts
    ship (Stage 5+), the size is chosen at fund time.
  - **Altitude is locked at placement, permanently.** The engine
    blocks terraforming under industry-occupied tiles, so the
    Outpost's footprint corner height is fixed for its lifetime.
    Because Outposts can never be destroyed (see next entry), there
    is **no climb-or-lower path at all** — altitude chosen at
    placement is final, forever. Pick the pad height before funding.
  - **Outposts are INDESTRUCTIBLE (LOCKED — engine constraint).**
    OpenTTD's GS API has **no method to close an industry**. A GS
    cannot remove an Outpost. Therefore Outposts are never
    destroyed by any path:
    - No voluntary demolition. (Removes the old Stage-1.x voluntary-
      demolish mechanic — backlog #57 cancelled. No 50%-refund,
      no demolish-and-rebuild, no relocation-by-rebuild.)
    - No territory-loss demolition. An Outpost overrun by enemy
      territory is NOT removed.
    - No starvation self-destruct. A starved Outpost sits at zero
      Materiel stockpile indefinitely.
    - No engine auto-closure. **All Outpost industries are flagged
      no-closure in the NewGRF spec** (the "do not close down /
      industry cannot close" property) so the engine's own
      random-closure logic never removes them either.
  - **Consequence — overrun Outposts persist.** When enemy
    territory advances over a player's Outpost it stays standing.
    What happens to its ownership, stockpile, radius projection,
    and whether the conqueror can use it is **unresolved** — see
    Open Questions ("Overrun Outpost fate"). The old "pure denial,
    GS demolishes it" rule is void.
  - **The continuous radius rule still applies.** A starved Outpost
    has radius = `offensive_component + altitude_level` (collapsing
    to 0 if neither contributes, with altitude gated on stockpile
    > 0), and its claimed land reverts to neutral — but the
    building stays put forever. Territory dies; the Outpost does not.
  - **Labels and signs.** Every Outpost gets a label and sign at
    placement (e.g. "Red-3"). Label persists through the
    scaffolding → completed sprite transition. Players can target
    a specific Outpost by label in "specific ID" targeting mode
    regardless of whether it is still in scaffolding state.
  - **Targeting and pulse-receipt while in scaffolding state:**
    a scaffolding-sprite Outpost is a fully valid target. "Newest"
    targeting mode especially punishes freshly-placed Outposts.
    Building forward under enemy pressure is therefore a logistics
    race: deliver Materiel fast enough to keep the new Outpost's
    stockpile above zero against incoming pulses.
  - **Implementation:** standard vanilla industry construction via
    `Fund new industry` → `CmdBuildIndustry` → engine build
    animation. No GS polling for "build threshold reached" (no
    threshold). No demolition event handling (Outposts are
    indestructible). Industry spec carries the no-closure flag.
- **Outpost territory radius — dynamic, combined Materiel + Troops:**
  - **Formula:** `radius = defensive_component + offensive_component`
  - **Defensive component:**
    `defensive_component = 20 × min(1, stockpile / (P × Materiel_cap))`
    - **P (knob):** plateau threshold, starts at **0.25** (25% of
      Materiel cap). Tune in playtest. Lowering P (e.g. 0.10) makes
      defenders more resilient — they reach full radius with less
      stockpile, leaving more headroom before the death spiral
      starts. Raising P widens the panic zone.
    - Scales linearly from 0 to 20 as stockpile fills from 0% to P%
      of cap.
    - Plateaus at 20 above P% stockpile — additional Materiel beyond
      that point feeds resilience against incoming pressure, not
      radius.
    - A starved Outpost (empty stockpile, no Troops, no altitude)
      has radius 0. Its claimed territory reverts to neutral on the
      next tick. Outpost building persists; only its territory
      dies.
  - **Death-spiral warning (playtest watch):** the continuous radius
    rule (radius scales with stockpile-vs-cap, plateauing at P × cap)
    interacts violently with the supply chain. A defender whose
    stockpile drops below P × cap is
    simultaneously losing radius — territory shrinks, infrastructure
    inside the shrinking zone gets demolished, and the stockpile
    keeps dropping because the supply chain may be partially in the
    now-lost zone. A player can go from "comfortable defender" to
    "no territory" in 2–3 months if cut off from supply. Watch
    closely in playtest. P is the primary knob for softening this.
  - **Offensive component:**
    `offensive_component = k × sqrt(offense_delivered_this_month)`
    - Square-root curve; diminishing returns; no hard cap.
    - Practical limit comes from (a) the inverse relationship
      between Troops going to radius and Troops going to
      pressure projection, and (b) the cost of producing enough
      Troops to move the curve meaningfully.
  - **k (knob):** illustrative starting value **1**; **current
    implementation tuning is `radius_offense_k = 0.1`** (`config.nut`).
    At k=0.1: 100 Troops → +1 tile, 400 → +2, 900 → +3, 2500 → +5.
    The Troops→radius relationship is an **explicit playtest knob** —
    expected to be tweaked. It is an important part of gameplay but
    **must not be overpowered**: Troops buying radius too cheaply
    lets an attacker out-expand a defender by pure throughput. The
    sqrt curve plus a low k keep it a meaningful-but-bounded lever.
    Doc/code value divergence here is intentional, not drift; the
    knob is the point.
  - **No free baseline.** Every tile of radius must be paid for —
    by Materiel stockpile (up to 20 tiles), by Troops pulse
    (anything beyond), or both. The starter Outpost begins at full
    Materiel stockpile, giving it radius 20 at game start.
  - **Application timing:**
    - The defensive component is computed from the current stockpile
      at each monthly tick — it reflects how full your storage is
      right now.
    - The offensive component for month N+1 is computed from the
      Troops delivered during month N (same end-of-month batching
      as the pressure-projection pulse). The Outpost "deploys
      forward" the month after the supplies arrive.
  - **Industry window display:**
    - The Outpost's industry window shows: current radius,
      defensive component, offensive component, predicted radius
      for next month based on Troops delivered so far this month.
    - Implementation: `CBID_INDUSTRY_WINDOW_MORE_TEXT` (callback
      0x3A) returns text containing the numbers. Refresh cadence is
      monthly-tick or window-open. "Live" means "as of the most
      recent monthly tick or window-open" — not frame-by-frame.
- **Two front-line cargoes (names LOCKED):**
  - **Materiel** (cargo code `MATE`). Made in the **Munitions Works**.
    Stockpiled inside each Outpost. Drained by enemy offensive
    pressure. Has a fixed cap. Refilled by delivering more Materiel.
  - **Troops** (cargo code `TRPS`). Made in a **Barracks**. Not
    stockpiled. Consumed each month — every unit delivered to an
    Outpost during the month contributes to that Outpost's offensive
    output that month. Excess that arrives after the month's
    offensive batch fires is destroyed (wasted).
  - **No per-Outpost cap on monthly Troops intake.** Troops pulse
    magnitude is purely a function of monthly delivery — a player
    who can build a freight network delivering 5000 units of
    Troops to one Outpost in a month gets pressure proportional to
    that throughput (per the `pressure = delivered / 2` rule).
    Logistics is the only ceiling. Pure expression of the
    "logistics-as-combat" design principle. Footprint size affects
    Materiel cap only (see entry above); Troops scales freely with
    throughput regardless of Outpost size. A Small forward picket
    fed by a high-capacity rail line can project pulses as hard as
    a Large rear anchor — geography and rail throughput decide
    pressure, not the building itself.
  - Canonical names LOCKED: **Materiel (MATE)** and **Troops (TRPS)**.
- **Soft-decay is NOT a global design value (LOCKED).** Stage 1.1's
  1–8-week border-sign fade-out is a per-mechanic choice, not a
  precedent that binds future mechanics. Each mechanic picks its own
  pacing from what it expresses: some instant (HQ-engulf win,
  voluntary surrender, territory-loss demolition), some graduated
  (border-sign fade). No blanket "consequences must linger" rule.
  Designers choose instant vs graduated per mechanic on clarity
  grounds; soft-decay is one tool, not the default.
- **Munitions Works — Materiel production chain (LOCKED, supersedes
  §7 two-level chain):**
  - **Industry "Munitions Works."** Converts many input cargoes →
    single output cargo **Materiel (`MATE`)**. Replaces the §7
    two-level chain. §7 stale — kept for history, marked superseded.
  - **Accepted inputs + conversion ratios** (Materiel output units
    per input unit):

    | Group | Inputs | Ratio |
    |-------|--------|-------|
    | Raw   | Coal, Oil, Iron Ore, Grain, Livestock, Lumber | ×1 |
    | Goods | Goods, Gold | ×2 |
    | Steel | Steel | ×4 |

    > Stage 1.7 (#73): **Gold** (the vanilla Valuables cargo, label
    > `VALU`, relabelled "Gold" — this fork is temperate-only) is a
    > Goods-tier (×2) input. Accepted in `warworks.nml`
    > `produce_munitions` + the Munitions Works tile/industry
    > `cargo_types`; the industry window's `STR_MUNI_MORE_TEXT` line
    > reads "Goods, Gold: x2". This was already in the NML by Stage 1.7
    > start; #73 confirmed + documented it here.

  - **Ratios are NewGRF parameters** (set on the NewGRF config screen
    at game setup, NOT GS knobs — a GS cannot inject cargo into an
    industry's output stockpile, so conversion must live in-GRF):
    `mate_ratio_raw` (default 1), `mate_ratio_goods` (default 2),
    `mate_ratio_steel` (default 4). Stated values are defaults; tune
    via the parameter screen or recompile.
  - **Conversion immediate per delivery.** NewGRF production
    callback v2 fires on each cargo arrival, converts at that
    cargo's ratio, adds to Materiel output stockpile. Stateless —
    no time-window, no boost/decay, no batching.
  - **Industry window** shows per-input-cargo waiting stockpiles +
    each conversion ratio, grouped Raw / Goods / Steel.
  - **Rationale:** Steel rewards deeper logistics
    (iron→steel mill→Munitions Works) with 4× throughput; Goods
    mid-tier at 2×; raw cheap but full-volume 1×. Player trades
    logistics depth vs throughput.
- **Barracks — Troops production chain (LOCKED):**
  - **Industry "Barracks."** Produces output cargo **Troops
    (`TRPS`)**, the offensive front-line cargo.
  - **Inputs LOCKED: Materiel + Civilians.** Both required. No
    Materiel → no Troops; no Civilians → no Troops. The people
    cargo is named **Civilians** (the vanilla Passengers cargo,
    relabelled). Civilians delivered out of towns carry the moral
    weight; towns become a war resource gating offensive capability.
  - **Conversion model LOCKED (2026-05-23) — Materiel reserve:**
    - The Barracks holds a **Materiel stockpile, capped at 1000.**
      Delivered Materiel accumulates into it; Materiel delivered over
      the cap is **wasted** on arrival.
    - **Civilians are never stockpiled.** On each Civilian delivery,
      every Civilian is consumed; each one is matched against 1
      stored Materiel to make **1 Troop** (1 Civilian + 1 Materiel →
      1 Troop). Civilians beyond the available Materiel are **wasted.**
    - So Troops per delivery = `min(Civilians delivered, Materiel in
      store)`, draining that much Materiel. Materiel is the reserve
      you build up; Civilian throughput draws it down. Sending
      Civilians before stocking Materiel wastes them.
    - **IMPLEMENTATION STATUS (2026-05-28, Stage 1.7 #77):** fully
      implemented. The reserve + cap (1000) and
      `Troops = min(stored, delivered)` gating work AND the reserve now
      **depletes 1:1 per Troop**. The reserve is held in a persistent
      per-industry NewGRF register (`STORE_PERM`/`LOAD_PERM` slot 0x10),
      not the accepted-cargo buffer: the arrival callback chains through
      `sw_barracks_arrival`, which folds the delivery into the reserve
      (capped 1000, excess wasted), computes
      `Troops = min(reserve, Civilians delivered)`, then writes back
      `reserve - Troops`. The `produce_barracks` block drains both
      engine buffers to zero (reserve lives in PERM) and emits the
      Troops count. This replaces the earlier limitation where a
      matched-drain on the waiting buffer made the engine discard
      un-matched Materiel so the reserve never built up.
    - Rationale: 1:1 with both stockpiled was unsatisfying; making
      Materiel a capped reserve and Civilians instant-throughput
      creates a real "stock the reserve, then pulse Civilians"
      decision, and sharpens the Materiel fork (Outpost defence vs
      Barracks reserve).
    - Implemented in the NewGRF production callback (per-delivery,
      `warworks.nml` `produce_barracks`); the Barracks window shows
      "Materiel in store: X / 1000".
  - Two separate chains — Munitions Works → Materiel, Barracks →
    Troops — so there is no single intermediate cargo to split.
    Player builds and feeds both; Materiel forks between
    Outpost-defence delivery and Barracks input.
- **No player-set offensive tier.** Offensive output of each Outpost is
  *directly proportional* to the amount of Troops delivered to it
  that month. Logistics is the strategy: route more Troops to an
  Outpost = more pressure on adjacent enemies = the equivalent of a
  higher tier. Removing the discrete-tier knob means there is no
  button to click — only trains to dispatch. This is the cleanest
  expression of the "logistics-as-combat" design principle.
- **Troops → Materiel pressure conversion (half-rate, targeted):**
  Total pressure projected by an Outpost each month equals (Troops
  delivered that month) ÷ 2. The pressure is directed at a single
  enemy Outpost chosen by the player-set **targeting mode** (see
  below), draining that enemy's Materiel stockpile.
  - **Targeting modes per Outpost (player-configurable):**
    - **nearest** *(default)* — full pulse hits the closest enemy
      Outpost in range.
    - **furthest** — full pulse hits the most distant enemy Outpost
      in range. Useful for reaching deep into enemy territory past
      a frontline cluster.
    - **newest** — full pulse hits the most-recently-built enemy
      Outpost in range. Punishes recent enemy expansion.
    - **distributed** — half-rate pulse split equally across all
      enemy Outposts in range (the pre-targeting rule). Rewards
      pinning multiple enemies at once at reduced per-target effect.
    - **specific ID** — player names an exact enemy Outpost (by its
      label, e.g. "Blue-3"). Full pulse goes there if in range. If
      that Outpost is out of range or destroyed, mode reverts to
      **nearest** for that month.
  - **Targeting fallback:** if no valid target exists for the chosen
    mode (no enemy in range), the pulse is wasted. **nearest** is
    the universal fallback when a specific target is no longer
    valid.
  - **Outpost labels:** every Outpost has an auto-assigned ID of the
    form `<CompanyColor>-<N>` (e.g., "Red-1", "Blue-2"), where N is
    a per-company sequence. Labels are **visible to all players**
    via a sign placed above the Outpost (NW tile of the 3×3 in
    Stage 1.1 to anchor over the tower). Sign is company-owned so
    its text colour auto-follows the company's primary livery and
    survives livery changes without GS intervention.
  - **Counter scope: forever per company, per match.** The
    per-company sequence number increments monotonically for the
    full lifetime of the company in a match. A destroyed Red-3
    stays gone; the next Red is Red-4 or higher. No reset on
    bankruptcy, no reset on livery change, no number recycling. A
    fresh company in a new match starts at 1.
  - **Company mergers disabled.** Vanilla OpenTTD allows
    company-to-company buyout / merger. This is **turned off** for
    matches — no merger means the company → label-counter mapping
    stays stable and labels never need to be reassigned across
    ownership changes. Disable via the appropriate engine setting
    at match start (see Stage 1.x planning for the specific
    `economy.allow_*` / merger settings).
  - **Sign content is a flex slot.** The current `<Colour>-<N>`
    plus targeting suffix (e.g. "Red-1 | →Blue-3") is the Stage
    1.1 baseline. Additional status fragments (alert state,
    stockpile critical flag, altitude indicator, etc.) may be
    appended as the design develops. No fixed schema is locked
    yet — sign content evolves with the mechanics that need to
    surface state to players.
  - **UI pattern — Story Page as command console, signs as state.**
    The Story Page does NOT list per-Outpost rows (would not scale
    past ~10 Outposts). Instead it carries a single global "Change
    targeting" tile-button. Flow:
    1. Player clicks "Change targeting" on the Story Page.
    2. Cursor enters tile-pick mode. Player clicks one of their own
       Outposts on the map. GS verifies ownership via
       `ScriptEventStoryPageTileSelect` + lookup against the
       company's Outpost set.
    3. GS pops a `GSGoal.QuestionClient` with the five mode buttons
       (nearest / furthest / newest / distributed / specific).
    4. Player picks. For **specific**, a follow-up tile-pick selects
       the enemy Outpost to lock onto.
    5. GS updates the Outpost's stored targeting mode and rewrites
       the sign above it (e.g. "Red-1 | →Blue-3").
  - The map is the navigator. Players read current state from the
    signs over each Outpost; mini-map and `goto industry` cover
    finding specific Outposts in a large game. Scales to any
    Outpost count without UI redesign.
  - **Strategic shape this produces:**
    - "Nearest" default makes adjacent enemy Outposts the natural
      pressure dumping ground — a defender expanding aggressively
      forward eats the most pulse.
    - "Distributed" is now a deliberate spread tactic, not the
      default. Useful against clustered defenders.
    - "Furthest" lets attackers leapfrog the frontline at full
      strength but only against weakly-defended deep targets.
    - "Newest" punishes expansion timing — a defender who built
      an Outpost last month becomes the target across multiple
      enemies that all switched to "newest."
    - Geography still decides whether offense matters: pumped into a
      sector with no enemies in range, it's wasted.
  - **Note on inversion vs old half-rate-split rule:** the old rule
    (always-distributed) made defender-cluster the absorbing
    strategy. Adding targeting modes lets attackers punch through
    clusters by focusing. Re-test in playtest. Defenders may want
    to spread out under the new rule.
- **Offensive pulse timing — end-of-month batched.** Whatever Troops
  has been delivered to an Outpost during the month is summed at
  month-end and fires once as a single offensive pulse against
  adjacent enemy Outposts. Anything delivered after the pulse fires
  is wasted.
  - Parked alternative for later experimentation: immediate per-
    delivery pulse. More intense / realistic feel; sub-monthly
    cadence. Revisit after the batched model is playtested.
- **Materiel cap per Outpost (knob, footprint-scaled):**
  - **v1 baseline (Medium 3×3 only): 1000 units.** Roughly four
    fully-loaded 7-tile trains' worth at default cargo density —
    same intuition as the previous "N = 4 trains" framing, rounded
    to a clean number.
  - **Stage 5+ tiered values** (when three-size Outposts ship):
    - **Small (1×1): 100 units** — roughly one train load.
      Stockpile is meaningful but easily exhausted.
    - **Medium (3×3): 1000 units** — v1 baseline above.
    - **Large (5×5): 2500 units** — heavy fortified reserve, roughly
      ten trains' worth.
    Scaling follows footprint area (1 : 9 : 25) rounded to round
    numbers — geometry decides resilience, matching the cost-tier
    progression where Large is a real commitment, not a casual
    upgrade. All three numbers are tunable knobs.
  - Same cap for every Outpost of a given size regardless of
    position or contested-ness — players can intuit "this size
    holds this much" as a stock unit. Once at cap, excess Materiel
    delivery is wasted — encouraging the player to redirect surplus
    capacity toward Troops once a sector is saturated defensively.
- **Tier-setting UI: REMOVED.** With no player-set tier, no UI is
  needed for tier selection. Players express commitment by routing
  trains. The Outpost's industry window still uses
  `CBID_INDUSTRY_WINDOW_MORE_TEXT` to show current stockpile state
  and offensive-cargo throughput for diagnostic clarity.
- **Prototype map size:** 256 × 256 tiles. Small square, **no water**,
  HQs in opposite corners. Same size for 1v1 final-product matches.
  Scale up for more players (knob — see open question on max player
  count). Map shape revisited in playtest.
  - "No water" applies to the prototype only — keeps map-gen simple
    while iterating on the core loop. Ships are non-functional on
    this map, which is fine since the prototype tests rail/road
    behaviour. **Final-product maps enable water by default**, giving
    ships a real niche.
- **Starting conditions:**
  - **Vehicle types:** **all four allowed** — trains, road vehicles,
    ships, aircraft. Vanilla flexibility. Players choose their own
    network shape. The game's title and feel point at rail but the
    mod will not restrict the toolbox. Players who skip rail
    entirely are making a strategic choice, not breaking a rule.
  - **Game era:** start at **1980**, diesel-era. Modern non-electric
    signals and freight trains. **Electrification disabled** in
    settings — keeps the rolling stock to diesel locos and removes
    the "should I electrify" sub-game. Pragmatic for the 30-month
    timer; the thematic loss vs. a wartime steam aesthetic is
    accepted.
    - **Parked variant:** a "steam-era" mode (1950 start, all-steam
      rolling stock, possibly with boosted speeds via NewGRF so it
      doesn't drag) is a future companion ruleset. Mod architecture
      should leave room for swapping the tech-progression layer
      without redesigning the core. Era selection is a knob.
  - Each company starts with **£1,000,000 cash** (knob). Generous on
    purpose — the 30-month match has roughly 12 months of chain
    bootstrap, and the player should focus on logistics layout, not
    penny-pinching. Tune in playtest.
  - **No loans.** Vanilla loan mechanic is disabled. Cash is the
    only money. Forces conservative play; removes "borrow to push"
    as a tactic. Players who burn through starting cash must earn
    their way back via cargo revenue.
  - **Cargo payment rates (knob):**
    - Civilian cargoes (Passengers between towns, Mail, vanilla
      goods) pay at vanilla rates.
    - **Front-line cargoes (Materiel, Troops, and the four Level 1
      intermediates Food/Petrol/Weps/Ammo) pay 25% of vanilla rates.**
      Still incentivises moving them, but not as the primary income
      source. Forces players to run a civilian economy alongside the
      war for income. Tune in playtest.
    - Raw resources (corn, oil, copper, coal) pay vanilla rates —
      they are dual-purpose and one of them might also feed civilian
      industry chains.
  - Each player gets their HQ in their corner.
  - The HQ has no inherent territory radius. It is just a building.
    All player territory comes from supplied Outposts.
  - One starter Outpost is placed adjacent to the HQ, pre-stocked
    with its Materiel cap fully topped up (so it can absorb early
    enemy pressure while the player builds out their chain). No
    Troops pre-stocked. This is the only source of player territory
    at game start.
  - **Player-built Outposts start at zero Materiel stockpile.**
    Unlike the starter Outpost, every Outpost the player funds
    during the match spawns with empty storage. Under the
    continuous-evolution model this means the new Outpost projects
    radius 0 (no defensive_component, no altitude bonus per the
    "alive" gate) until the player delivers the first units of
    Materiel. "Fund, then feed before pressure arrives" is a real
    opening puzzle for every new Outpost. Spam-build to soak
    pressure is toothless (empty Outposts claim nothing and have
    nothing to drain). Open texture caveat: an over-grief player
    could fund many empty Outposts across the map as cheap
    denial-of-tiles markers; however, since empty Outposts project
    no radius they don't actually deny anything — they just sit as
    inert buildings on tiles. The £100k baseline cost discourages
    casual spam.
  - **Starter Outpost placement: closest valid tile to the HQ.**
    GS scans outward from the HQ and places the starter on the first
    flat tile that satisfies the NewGRF tile-slope check for the
    Outpost industry. Natural map altitude is inherited — a player
    whose HQ corner sits on a height-5 plateau gets a free altitude
    bonus on their opening Outpost. Map gen variance becomes a
    strategic input. Consistent with the "geography matters" frame
    locked above (natural high ground gives bonus). Accepted
    asymmetry — players read the map at match start and adapt.
    If playtest reveals starter-altitude variance is wildly
    snowballing, revisit (option: equalise across companies via a
    GS levelling pass).
  - **Processing-facility placement — player-funded (UPDATED
    2026-05-24):** the GS does **NOT** pre-place Munitions Works or
    Barracks. Players fund them via the vanilla industry dialog. The
    **first** Munitions Works and the **first** Barracks a company funds
    are **free**; every subsequent one costs **£500,000** (charged
    GS-side on industry open; the NewGRF dialog cost is 0). Earlier
    corner pre-placement of these facilities was removed — it was
    unreliable and the free-first/£500k model gives the player the
    opening for free while pricing expansion. The old §7 "four Level 1
    processors" pre-placement is also gone (Munitions Works converts
    vanilla inputs directly; no intermediate processors).
  - **New-GRF industries are hand-placed only (LOCKED).** The Munitions
    Works, Barracks, and Outpost are NewGRF-defined industries; their
    world-gen spawn probability is **zero**. They appear ONLY where the
    GS pre-places them or the player funds them. World generation never
    scatters mod industries across the map.
  - Raw-resource industries are **vanilla** (Coal Mine, Oil Well/Rig,
    Iron Ore Mine, Farm→Grain, Farm→Livestock, Forest→Lumber),
    scattered by normal world generation. The Game Script runs a
    post-gen pass that **guarantees each company has at least one of
    each of the six Munitions Works raw inputs (Coal, Oil, Iron Ore,
    Grain, Livestock, Lumber) within a configurable distance (knob,
    starting at 40 tiles) of their HQ / map corner**. Missing inputs
    are funded by the GS via `GSIndustry.BuildIndustry` at the nearest
    legal tile. Steel (×4) and Goods (×2) routes are deeper-logistics
    options the player builds toward; only the six raws are guaranteed.
  - **Towns:** vanilla OpenTTD town placement. No GS intervention.
    Towns clustered in a contested middle was considered and
    rejected: cities are large and would block combat geometry, and
    contested-middle towns would compound the snowball problem
    (whoever wins the centre wins the Passenger supply that drives
    Troops, accelerating their lead).
  - All non-HQ, non-Outpost map area starts neutral.
  - Players can build freely on neutral territory. Building inside
    the opponent's territory is forbidden by the territory rules.
    Enforcement is post-hoc — vanilla OpenTTD has no command-veto
    hook, so the GameScript demolishes any opponent-built rail, road,
    station, depot, or Outpost tile inside its territory on the next
    monthly tick. The player who tried to build forfeits the build
    cost (UX softening with refunds and a news ticker entry is a
    design option, not a hard requirement).
  - Industry funding (factories, processors, raw producers) is NOT
    restricted by territory rules. Vanilla allows industry placement
    anywhere money permits, and the persist-on-territory-shift rule
    makes this consistent: industries are world state, not player
    state. Self-griefing by funding industries in unreachable
    locations is possible but pointless; community moderation handles
    edge cases.
  - Opening clock = connect vanilla raw inputs to the pre-placed
    Munitions Works (raw ×1, Goods ×2, Steel ×4 → Materiel) and route
    Materiel to the starter Outpost before its pre-stocked Materiel is
    drained by enemy pressure. Build the Troops chain (Barracks:
    Materiel + Civilians → Troops) in parallel once Materiel is
    flowing reliably. Length of the opening clock is now a function
    of how quickly enemy pressure ramps up, not a fixed 12 months.
  - If a player loses every Outpost, territory collapses to zero. The
    enemy can advance to engulf the HQ tile, which triggers the
    HQ-capture win condition organically. Logistics failure = loss.
- **HQ territory:** the HQ does NOT project its own territory radius.
  Territory comes only from supplied Outposts. If the player loses
  every Outpost, their territory collapses to zero and the enemy can
  advance to engulf the HQ tile, triggering the HQ-capture win.
  Logistics failure equals game over by design.
- **Win conditions:**
  - **(a) HQ engulfed by enemy territory.** The instant a company's
    HQ tile falls inside any enemy company's territory, that company
    loses. The Game Script immediately bankrupts the losing company
    via `GSCompany`-impersonation + `CmdCompanyCtrl(Delete)`,
    triggering the engine's standard bankruptcy cleanup
    (`ChangeOwnershipOfCompanyItems`) which removes the loser's
    infrastructure cleanly. No "demolish the HQ" sub-step; territory
    engulfment IS the win.
  - **(b) Last company standing wins.** Match ends as soon as only
    one company remains un-bankrupted.
  - **(b2) Voluntary surrender.** Any company may surrender via a
    Story Page button. Clicking it bankrupts that company
    immediately via the same path as HQ-engulfment. Single click,
    no confirmation. Removes the "wait to be killed" trap for
    hopeless positions.
  - **(c) Time limit fallback.** If the 30-month timer expires
    before a single winner emerges, the company with the **largest
    territory** at that moment wins. Most-territory is the single
    deciding metric — no secondary criteria layered on top. In the
    near-impossible edge case of an exact tile-count tie between
    two or more surviving companies, the GS resolves by the
    deterministic fallback of **lowest company ID** (i.e. the
    company that joined the match earliest). No extra state needed,
    no coin flip drama, reproducible across replays.
- **Time limit:** 30 game months (~90 real-time minutes at default
  speed). Knob — tune in playtest. Allows roughly 12 months of chain
  bootstrap + 18 months of active warfare. Forces decisive play.
- **Territory thesis — one region, not a federation of plots
  (LOCKED in Stage 1.1).** A company's territory is conceptually a
  single shape — the union of every tile any of its alive Outposts
  claims. The frontier is the boundary of that union. Adjacent
  Outposts share territory; the shared interior never has a visible
  mark. Reads like a nation-state border on a map, not like
  overlapping claim bubbles. Per-Outpost rings are rejected as the
  player-facing visualisation. (Per-Outpost claim data still exists
  internally in the GS claim matrix — useful for debugging — and
  may surface as a designer-only diagnostic overlay later, but is
  not part of the default player view.)
- **Border visualization:** custom NewGRF object placed on every
  perimeter tile of a player's territory's union. Sprite resembles
  a fence or marker post, painted in the owning player's company
  colour. Game Script recomputes the union's perimeter each month
  from the claim matrix, removes stale markers and places new ones
  as borders shift. Tile count scales with perimeter (sqrt of area),
  not area itself. Stage 1.1 ships a dot-sign placeholder for this
  per backlog #59; bespoke "BorderPost" NewGRF object is queued for
  Stage 1.7.
  - Markers cannot be placed on tiles already occupied by rail,
    road, stations, depots, or other infrastructure (objects require
    clear ground). The border line will have visible gaps wherever
    it crosses player infrastructure. Accepted as emergent — players
    know where their own rail runs.
  - Markers project no gameplay effect. Purely visual.
- **Territory loss — infrastructure handling:**
  - **What gets demolished:** rail, road, station, depot tiles.
    These are direct player-built infrastructure. When the tile
    they occupy flips out of player A's territory, the GameScript
    enters `GSCompanyMode(A)` and demolishes them via the standard
    destructive APIs (self-demolition while impersonating, verified
    to work in vanilla). **Outposts are NOT in this list** — they
    are indestructible industries (GS cannot close industries) and
    persist when overrun. See "Outposts are INDESTRUCTIBLE" above
    and Open Questions ("Overrun Outpost fate").
  - **No salvage on demolished infrastructure.** Rail, road,
    stations, depots flip to rubble with zero benefit to the
    conqueror — no scrap cash, no captured cargo, no bounty. Pure
    denial. The defender loses everything tied to those tiles; the
    attacker gains only the territory under them.
  - **What persists:** every industry — raw resource sources,
    Munitions Works, and Outposts — **including pre-placed starter
    industries near each HQ**. Industries are world objects, not
    player infrastructure, and the GS cannot close them. When
    territory shifts, captured industries stay standing. For
    resource/Munitions industries the conqueror can route their own
    trains in and exploit them. For Outposts the captured-fate rule
    is unresolved (Open Questions). Real wartime imagery and a
    meaningful loss for the defender beyond "fewer tiles."
  - No vanilla API exists to pre-emptively scuttle one's own industry
    before the enemy captures it. Accepted limitation.
  - Cross-company ownership transfer of land tiles is NOT possible in
    vanilla; for the demolish-able classes (rail/road/station/depot)
    the rule is destroy, not transfer. Industries (incl. Outposts)
    cannot be destroyed or transferred — they persist as-is.
  - Tiles occupied by a vehicle cannot be cleared (vanilla blocks
    destructive ops on vehicle-occupied tiles). The GS demolishes
    everything else around them.
  - No vanilla API can force-crash, force-scrap, or remove a vehicle
    outside a depot. Surviving vehicles in lost territory get stranded
    because their depot paths are gone. They sit until they collide,
    age out, or never.
  - **Stranded vehicles have their orders cleared.** Pure-script
    mechanic: when a tile flips to enemy territory and a defender's
    vehicle is on it (or otherwise becomes unreachable from any of
    that company's owned depots), the GS enters
    `GSCompanyMode(defender)` and calls `ScriptOrder.RemoveOrder`
    repeatedly to wipe the vehicle's order list. Vehicle persists,
    no longer pathing anywhere, sits idle in original ownership
    until it eventually collides, ages out, or never. No salvage,
    no transfer, no force-crash. (Cross-company vehicle transfer
    and force-crash both rejected as Tier D patches because this
    project is strictly a mod — see top-of-§11 constraint.)
  - Scorched-earth is the intended texture, not a bug. Abandoned
    vehicles and orphan stations in the conqueror's territory are
    real-world wartime imagery and a genuine cost to the loser
    (vehicles can never earn again).
  - Conqueror's territory radius still extends over abandoned tiles.
    The tiles are "owned but unbuildable" — visually scarred land the
    conqueror can occupy but not exploit.
  - Building over scorched land is unblocked once vehicles eventually
    clear (rare; mostly cosmetic).
- **HQ relocation (LOCKED — native button trigger, no Story Page):**
  - **18-month relocation window.** Impractical mid-battle by design.
  - **Trigger: the vanilla company-window "Relocate HQ" button**
    (`WID_C_RELOCATE_HQ`), not a Story Page. Player clicks it and
    tile-picks the target — this is the engine's native HQ tile-pick
    UI. No `SPET_BUTTON_TILE` / Story Page machinery needed.
  - **GS drives the rest via `ScriptCompany.BuildCompanyHQ` /
    `GetCompanyHQ`.** Engine constraints + pure-script flow:
    - GS polls `GetCompanyHQ()` (daily) to detect that the player
      relocated the HQ to tile T.
    - GS immediately **snaps the real HQ back** to its old tile via
      `BuildCompanyHQ(old_tile)`. Player sees at most a one-tick
      flicker. The engine's relocate fee is the relocation cost
      (replaces the old "no money cost" rule — fee is whatever
      vanilla charges; treat as a knob/accepted).
    - GS validates T: must be **own or neutral** territory. Enemy
      territory → reject, no construction site spawned, feedback
      message. (Hard-refused, same intent as before, now post-hoc
      on the snap-back rather than at click.)
    - On valid T, GS spawns a **construction-site NewGRF object** at
      T (looks identical to HQ, "new/old" label) and starts the
      18-month timer. Object is a plain object, not a second real
      HQ — vanilla HQ machinery + save format untouched.
    - At 18 months: GS removes the construction object and calls
      `BuildCompanyHQ(T)` — the real HQ moves to T.
  - **Why snap-back works:** `BuildCompanyHQ` lets the GS move the
    HQ freely, so the native instant-relocate is intercepted and
    re-shaped into the slow 18-month mechanic without a Story Page
    and without an engine patch.
  - **Two sites during the window:** real (old) HQ + construction
    object at T. Doubled vulnerable surface is the strategic cost
    alongside the 18-month time.
  - **Countdown signs.** During the window the GS places a sign on
    **each** site, distinct text:
    - Old (real) HQ: **"Closes in X days"**.
    - New (construction) site: **"Opens in X days"**.
    Company-owned so colour auto-follows. GS updates X on its daily
    poll; removes both signs when the timer completes (HQ moves) or
    when a site is overrun. Lets all players read the relocation
    clock off the map.
  - **Loss trigger during the 18 months:** either site falling into
    **enemy territory** ends the game (HQ-engulfed win fires on
    whichever site the enemy first reaches). Neutral does not end
    the game; the site persists until built or overrun.
  - No cancellation, no refund. Relocation is a real commitment.
  - **Blocking unauthorized moves uses the same snap-back.** Any HQ
    relocation the GS has not sanctioned (no active valid window) is
    reverted by `BuildCompanyHQ(old_tile)` on the next poll. The
    relocate fee the player paid is the deterrent.
- **Supply-shortfall behaviour — continuous, no cliff event.** The
  monthly cliff rule is **dropped**. Stockpile and radius evolve
  continuously per their formulas: incoming Troops pressure drains
  the Materiel stockpile each month; the radius formula recomputes
  from the current stockpile / Troops delivered / altitude every
  monthly tick. There is no separate "depletion event" — a starved
  Outpost simply has radius = `offensive_component + altitude_level`
  (and radius 0 if neither contributes), at which point its claimed
  territory reverts to neutral on the next tick. The Outpost
  building itself persists; only its territory dies. Death spiral
  remains emergent (radius shrinks → infrastructure inside the
  shrinking zone is demolished → supply chain breaks → stockpile
  drains faster → radius shrinks further) but is not driven by a
  hard-coded month-end snapshot. Sustained partial supply is still
  not a survival strategy — pressure outpaces partial supply and
  the spiral runs — but the death is a continuous slope, not a
  single cliff.
- **At-a-glance UX:** the depot sprite always reflects current
  stockpile state (full / low / critical / about-to-collapse). NewGRF
  animation variants driven by stockpile-vs-demand ratio. Player can
  read battlefield risk across the map without opening any window.
  Newspaper fires on actual loss as a confirmation event, not as
  the primary warning channel.
- **Altitude bonus (asymmetric, per terraformed height step):**
  - **Applies to every Outpost** regardless of size.
  - **Materiel multiplier:** `1 + 0.05 × altitude_level` applied to
    effective Materiel absorption against incoming pressure. At
    altitude 5 = 1.25× effective Materiel.
  - **Materiel cap is unchanged by altitude.** The multiplier
    affects absorption efficiency, not storage size. A Medium
    Outpost at altitude 15 still has cap 1000, but each stored
    unit absorbs `1.75` units of incoming pressure — effective
    resilience climbs to 1750 pressure-units while the storage
    ceiling stays put. Players fill to the same cap; altitude
    makes that fill go further. Cleanest model and matches the
    cargo-pile mental picture (you can only put so much in the
    silo; mountain position makes the silo's contents more
    valuable).
  - **Troops multiplier:** `1 + 0.10 × altitude_level` applied to
    outgoing offensive pulse magnitude, **gated on stockpile > 0**.
    A starved Outpost (zero Materiel in storage) can still deliver
    Troops for its monthly pulse, but the altitude amplification
    is forfeited — the pulse fires at flat power as if from sea
    level. At altitude 5 with stockpile > 0 = 1.5× pulse; same
    altitude 5 with stockpile = 0 = 1.0× pulse. Steeper than the
    Materiel curve by design — the no-tier, logistics-as-combat
    frame already favours defenders (stockpiles can absorb pressure
    smoothly while attackers must deliver fresh Troops each month
    with no carry-over); altitude tilts correctively toward
    attackers willing to commit terraform budget. The stockpile
    gate ties both altitude effects (radius and pulse) to "the
    fort is alive": altitude rewards garrisoning, not engineering
    alone.
  - **Radius bonus:** `+1 tile per altitude_level` added to the
    Outpost's radius, **gated on stockpile > 0**. An Outpost with
    zero Materiel in storage receives no altitude radius bonus,
    regardless of how high it sits — an abandoned fort on a
    mountain claims nothing. Once any positive stockpile exists,
    the full altitude radius bonus applies. The formula becomes:
    `radius = defensive_component + offensive_component +
              (altitude_level if stockpile > 0 else 0)`
    Texture: altitude rewards garrisoning, not just engineering.
    A starved Outpost has no territorial reach even at maximum
    height — climbing earns radius only while the fort is alive.
  - **"Alive" threshold: stockpile strictly > 0.** A single unit
    of Materiel in storage is sufficient to unlock the full altitude
    bonus (both the radius +N tile bonus and the Troops pulse
    multiplier). No P × cap gate, no fractional ramp. Strategic
    implication: a defender can revive a high-altitude Outpost's
    full altitude effect with a single emergency delivery — the
    "one-train rescue" play is real. Logistics still has to keep
    pace with drain to sustain the bonus, but the on/off cliff is
    sharp. Tunable knob if playtest reveals exploits.
  - **All three coefficients (0.05, 0.10, 1) are knobs** flagged for
    playtest tuning.
  - **No interaction cap with Troops throughput.** The Troops
    multiplier compounds with monthly Troops delivery uncapped —
    a Small Outpost at maximum altitude fed by a high-throughput
    rail line can project very large pulses. Accepted ceiling per
    the "logistics-as-combat" frame: geography (terraform cap),
    economics (cargo chain throughput), and rail capacity are the
    natural caps. No soft cap, no diminishing returns. Revisit only
    if playtest shows a single Outpost dominating the war.
  - **Altitude definition:** the (necessarily flat) corner height of
    the Outpost's footprint tiles, measured in vanilla OpenTTD height
    units (0–15 default, configurable via `max_heightlevel`).
    `altitude_level = max(0, tile_height - 1)`. Sea level (height 0)
    and one step above (height 1) both yield `altitude_level = 0`
    because almost nothing is placed at literal sea level in OTTD —
    height 1 is the practical floor. NewGRF tile-slope check enforces
    footprint flatness as a precondition for placement. Natural high
    ground gives free altitude bonus, making mountains and ridges
    strategic terrain worth contesting.
  - **Application timing:** the multipliers and radius bonus are
    computed at the monthly tick from the footprint corner height at
    that moment. Mid-month terraforming takes effect at the next
    monthly tick, in sync with all other monthly-batched mechanics.
  - **Lifecycle — terraform-first, then permanent.** Vanilla
    OpenTTD blocks terraforming on tiles occupied by an industry, so
    an Outpost's altitude is fixed once placed. Workflow: player
    flattens and raises a pad in their own territory using the
    rolling terraform budget, then funds the Outpost on the prepared
    pad via `Fund new industry`. Altitude is baked at placement.
    Because Outposts are indestructible (no demolish path exists),
    there is **no way to change an Outpost's altitude after
    placement** — no climb, no lower, no rebuild. The pad height is
    a permanent commitment. Choose it before funding.
- **Terraforming — per-company rolling rate-limit (engine-native):**
  - **Up to 12 raise/lower tile commands per company at any moment,
    refilling continuously over ~1 game month, global pool across
    the whole map.** Not per-Outpost. Rolling reservoir, not a hard
    monthly bucket. Creates a real strategic dial: do I climb the
    front Outpost now, hold budget for next month's factory pad, or
    carve a rail cutting?
  - **Raises and lowers count equally** toward the 12-tile cap.
    Engineering capacity is a single resource — destruction and
    construction draw from the same pool.
  - **All terraforming counts the same, regardless of source.**
    Explicit terraform from the terrain toolbar and implicit
    auto-slope reshapes triggered by track / road / station / tunnel
    / bridge / object / industry placement all draw from the same
    12-tile pool. `CmdTerraformLand` (`terraform_cmd.cpp:169`) is
    the engine's only terraform command; both explicit and implicit
    calls route through it, and the engine deducts from the company's
    `terraform_limit` either way. We get this uniformly for free.
  - **Implementation: lift the engine's native per-company terraform
    rate-limit.** OpenTTD already ships a per-company terraform
    budget mechanism (`Company::terraform_limit`, `company_cmd.cpp`)
    driven by two settings in `construction` (`world_settings.ini`):
    - `terraform_frame_burst` — the max budget a company can hold at
      any moment. Set to **12** for our cap.
    - `terraform_per_64k_frames` — regeneration rate per 64K frames
      of game time. Tune so that 12 units regenerate per game month.
    `CmdTerraformLand` checks this budget and pre-emptively rejects
    the command at the engine layer when a company is out. Clean UX:
    no terrain snap-back, no post-hoc reversal, no GS polling
    required. Per-company state already persists in the savegame
    via the standard Company struct. This is the same mechanism
    BTPro and similar competitive multiplayer servers use, with
    different tuning.
  - **Match-start configuration.** The Game Script sets the two
    `construction.terraform_*` values via `GSGameSettings.SetValue`
    at match start. If a setting is locked from script access,
    fallback is to ship the match as a scenario file with the
    settings baked in. BTPro and similar production servers
    demonstrate this is achievable in vanilla — no engine work. No engine patch required either way.
  - **Sibling rate-limits available for free.** OpenTTD ships
    matching `clear_*`, `tree_*`, and `build_object_*` rate-limit
    settings. Not currently used by this mod, but available if
    playtest reveals e.g. mass-demolition exploits.
  - **Both burst (12) and regen rate are primary balance knobs**
    flagged for playtest. Likely retuned once the altitude bonus
    coefficients and Outpost rebuild costs settle. If monthly
    lumpiness or rolling smoothness turns out to be actively unfun,
    revisit the cadence choice.
  - **Vanilla cash cost retained.** Terraforming still costs money
    at engine-default rates. The cap is layered on top of pricing,
    not a replacement.
  - **Cadence: rolling, not monthly batch.** The engine refills
    `Company::terraform_limit` every game frame (~74 ms) by a
    fraction of `terraform_per_64k_frames`, capped at
    `terraform_frame_burst`. A player who spends all 12 on day 1
    sees their budget regrow smoothly over the next ~30 days,
    hitting the cap around the next month boundary. No hard reset,
    no carry-over cliff. Behaves "monthly-shaped" in practice without
    a true batch reset. Same mechanism BTPro and similar competitive
    multiplayer servers use. Strict monthly-batch was considered and
    rejected: would require a ~20–30 line Tier D patch to override
    the engine's rolling regen, for no UX gain over the rolling
    behaviour.
  - **No GS polling, no post-hoc reversal.** Engine enforces the cap
    pre-emptively at the `CmdTerraformLand` layer. Over-budget
    commands fail with a standard error message. State persists in
    the savegame via the standard `Company` struct.
  - **Budget UI: engine-default only.** Vanilla OpenTTD shows the
    `STR_ERROR_TERRAFORM_LIMIT_REACHED` popup when a company runs
    out of budget. No continuous numeric display ships in the
    engine, and we add none in v1. Players learn the feel of the
    tuned values the way BTPro regulars do — by playing. Revisit
    in playtest if opacity proves actively confusing for new
    players; a GS-managed HQ sign showing "Engineering N/12" is
    the obvious fallback addition.
- **Three-size Outposts (late-stage feature):**
  - **Drag-to-size placement is infeasible** in the NewGRF/GS path.
    `CmdBuildIndustry` (`industry_cmd.cpp`) takes a single tile + a
    fixed `layout_index` from the NewGRF spec; layouts cannot be
    runtime-sized. Drag-rectangle placement (`VpStartPlaceSizing` /
    `HT_RECT | HT_DIAGONAL`) only exists for objects, which lack the
    industry cargo/callback machinery the rest of §11 depends on.
    Achievable only via Tier D source patch.
  - **Three discrete sizes instead:** Small (1×1), Medium (3×3),
    Large (5×5). Each is a separate NewGRF industry type with its
    own Construction Site variant. Player funds the size at click
    time via the industry-fund GUI.
  - **All three sizes can be built at altitude** and earn the
    altitude bonuses above. Smaller footprints have fewer corners to
    terraform flat, so climbing a Small is intrinsically cheaper
    under the 12-tile cap — the trade-off (cheap+fragile altitude
    pad vs expensive+durable altitude pad) emerges from the cap
    without extra rules.
  - **Capability matrix locked at late-stage planning.** Tentative
    shape: Small = low build cost, low Materiel cap, possibly
    restricted targeting modes; Medium = current §11 baseline;
    Large = high build cost, high Materiel cap, full targeting modes.
  - **Build cost tiers (knobs).** Cash cost scales steeply with
    size, expressing that Large is a fortified commitment rather
    than just a bigger version:
    - **Small (1×1): £50,000**
    - **Medium (3×3): £100,000**
    - **Large (5×5): £500,000**
    All three values are tunable. Steeper-than-area pricing
    (Small : Medium : Large = 1 : 2 : 10, vs the pure-area
    1 : 9 : 25) deliberately makes Large feel like a strategic
    anchor decision, not a casual upgrade. Within the £1M starting
    budget a player can afford either two Larges or many Mediums or
    a Small frontier sprawl — a real opening choice.
  - **Schedule: Stage 5 (polish) or later.** The Medium baseline
    carries Stages 1–4. Three sizes is a depth-add, not a core-loop
    dependency.
- **Sprite production policy (LOCKED in Stage 1.1):**
  - **Plan A: lift-and-remap from existing GPL-2.0 sources.** All
    sprite slots first attempt to lift a suitable sprite from an
    existing GPL-2.0 OpenTTD asset (FIRS, openttd-military-grf, and
    other community NewGRF sets are the standard sources).
    Palette-remap (WIN→DOS) and CC1/CC2 marking happen in
    `mod/newgrf/sprites/build_sprites.py`. Source and licence are
    recorded in `mod/newgrf/sprites/_source/README.md`.
  - **Rationale:** the open-source OTTD ecosystem already ships
    high-quality, style-consistent sprites; lifted art is
    categorically better than anything authored from scratch by the
    project lead. Speed is hours rather than weeks. GPL-2.0
    propagates cleanly through the mod.
  - **No procedural, no commissioning.** Procedural sprite
    generation and commissioned bespoke art are both rejected as
    workflows. The only two paths are lift-and-remap or
    placeholder.
  - **Plan B: placeholder + backlog note.** If no satisfying
    GPL-2.0 source exists for a slot, ship a placeholder (recoloured
    primitive, reused-tile-with-tint, or whichever quick fallback
    fits) and file a backlog item naming the slot, what was tried,
    and what would be needed. Examples already in flight: backlog
    #59 (border post sprite — Stage 1.1 deferred to Stage 1.7 with
    a rail-fence placeholder documented in `design/art_notes.md`),
    backlog #60 (hut sprite revisit — temporary-vs-permanent theme
    mismatch flagged for Stage 1.7).
  - **Identity sprites are no exception.** Border posts, HQ, an
    eventual Schwere Gustav (§13) — all attempt the lift path
    first. A bespoke commission is only ever entertained if the
    placeholder phase reveals a hard identity gap no lift can fill,
    and even then would land via a separate locked decision, not
    as a default escape hatch.

## 12. Art notes

Sprite requirements gathered during design. Art is downstream of
mechanics; this list grows as decisions land.

- **Border marker object.** Barbed wire coils as base layer (neutral
  palette, no recolour). Plus a company-coloured element on top —
  flag, banner, or post — using OpenTTD's standard recolour mechanism
  so the marker reads as player X's claim. Four view angles required
  per OpenTTD object convention. Winter/snow variants optional, low
  priority.
- (more sprite needs to be added as design lands)

### Tooling / sync reference

- **Windows sync script** (for the playtest/Windows box that runs the
  built game): `\\192.168.178.101\documents\code\openttd-battle\scripts\windows`
  — the Unraid `documents` SMB share, under
  `code/openttd-battle/scripts/windows`. Mirror of the Mac→Unraid
  one-way sync (CLAUDE.md §12). Use to pull mod files onto the
  Windows playtest machine.

## 13. Parked ideas (future exploration, not in scope yet)

- **Schwere Gustav — rail-mounted superweapon.** The historical
  80 cm Schwere Gustav was the largest gun ever fired in combat
  and was rail-mounted. Perfect thematic fit for a rail-logistics
  war game. Loose implementation seeds (none locked):
  - A unique vehicle class or special rail-borne Outpost variant
    that must be transported on its own dedicated track to a firing
    position before it can deploy.
  - Once deployed, fires one enormous Troops pulse at a distant
    enemy Outpost — well beyond normal targeting range, possibly
    map-wide.
  - Long cooldown (months) reflecting historical reload time;
    one-shot or near-one-shot per match.
  - Possibly requires its own special "super-shell" cargo produced
    from a unique upgraded munitions chain — a logistical project
    in its own right.
  - Vulnerable in transit and during the multi-month deploy phase.
    Visible from far away (huge sprite).
  - Project scope is mod-only (§11), so this must be a NewGRF
    rail-vehicle plus GS orchestration. Likely shape: a custom
    NewGRF freight wagon set tagged as "Gustav" that, while
    parked at a station inside the firing company's territory and
    fully loaded with a unique "super-shell" cargo, lets the GS
    fire a one-shot massive Troops pulse against any enemy Outpost
    on the map. Pure-script enforcement of the conditions; vanilla
    cargo machinery does the logistics. Engine work is not in scope.
  - Bonus / showcase feature, not core loop. Revisit after the
    basic dual-cargo war is fun.
- **Two-type supply, offensive vs defensive.** Defensive supplies are
  just the standard Supplies cargo. Offensive supplies are Supplies
  combined with people gathered from towns. Effects:
  - Towns become a strategic resource (passenger output gates your
    offensive capability).
  - Throwing humans at the war effort carries a moral weight —
  - Offence/defence is no longer a knob flip; it's a planning and
    logistics investment with time cost.
  - Implementation hook: passenger cargo already exists in vanilla.
    Towns natively produce passengers. Could pair with existing town
    population, growth, rating mechanics. Sending population to the
    front could permanently shrink the town, which feels right.
  - Revisit after the basic dual-demand loop (Stage 4) is proven.

## 14. Open questions (not being brainstormed yet, flagged so not lost)

- **Where does the "intended company count N" come from at match
  start?** Options: GS config setting set via in-game console, baked
  per-map scenario, or encoded in the map seed. Implementation
  detail rather than design question. Punt until mod is being built.
  See backlog #56 (built-in GS parameter editor) for one candidate.

- **Barracks conversion ratio (Troops production).** Inputs LOCKED
  as Materiel + Passengers (§11). Open: the conversion ratio —
  how many units of each input per Troops output. Candidate: align
  to real-world troops-to-support-personnel ("tooth-to-tail") ratio
  (~1 combat : 3–10 support in modern armies). Also open: whether
  Passengers is renamed to "Personnel" for this chain. Resolve
  before Stage 4.

- **Overrun Outpost fate.** Outposts are indestructible (GS cannot
  close industries; all flagged no-closure). When enemy territory
  advances over an enemy Outpost, the building stays standing. Open:
  - Does control/ownership change, or does it stay the original
    owner's (a derelict enemy structure inside your land)?
  - Can the conqueror deliver cargo to it and use its radius /
    pulses, or is it inert until/unless the original owner re-supplies?
  - If the original owner re-supplies it (trains can still reach
    across enemy land), does its radius re-bloom inside enemy
    territory — a re-established pocket? Contested-tile rules (§ topic
    5, ownership channel) interact here.
  - Does a permanent inert enemy Outpost block the conqueror from
    building their own Outpost nearby (footprint / spacing)?
  Big unresolved knot. Resolve before Stage 2 territory-flip spike
  depends on it. The old "GS demolishes overrun Outpost — pure
  denial" rule is VOID.

