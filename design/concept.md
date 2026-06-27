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

**SCOPE CUT 2026-06-04.** Stages 3 (custom industry chain) and 4
(dual-cargo consumption) **dropped**. Vanilla familiarity is the
"easy-pickup" feel target — Food/Petrol/Weps/Ammo and the
Materiel/Troops split add complexity without proportional
gameplay gain. Single-cargo model carries forward. Polish
renumbers from old Stage 5. See §11 "Stage 2 scope reduction
(2026-06-04)" for the lock-set.

Active stages:

1. Single-player territory loop (Stage 1 — shipped, single
   cargo, single Outpost size, no targeting UI).
2. Two-player **mechanics, human-tested** (Stage 2 — single
   cargo, single `nearest` targeting, single Outpost size, both
   territory modes [`persist`/M2 + `decay`/M1], ownership flip,
   minimum combat, sweep, win conditions). **AI removed from
   this stage** — see the 2026-06-21 split below. Exit gate is
   **human playtest validates the loop**, not soak-green. Covers
   sub-stages 2.0–2.3 (sandbox, cross-co spike, territory+win,
   sweep+vehicles). See `design/stage2_plan.md`.
3. **AI (Stage 3 — NEW, split out 2026-06-21).** QMTR fork +
   GS→AI sign channel + battle-strategy layer + utility function
   + soak. Was sub-stages 2.4–2.8. All the AI design locked
   2026-06-18 (§6) is banked and executes here. Exit gate is
   soak-green (AI-vs-AI + replay). This is the riskiest,
   heaviest block — deferred behind human testing so the AI is
   designed against observed real play, not assumed play.
4. Polish + feature-adds (Stage 4 — was Stage 3 / old Stage 5) —
   animations, multi-target UI, optional fog of war (parked per
   §11), any features deferred from Stages 2–3. **Artillery
   train** (promoted from §13 / `concept.artillerytrain.md`) sits
   here by default but may be pulled before Stage 3 on tester
   appetite (no AI design dependency — decision 2026-06-24, opt D).

**MOVED 2026-06-24 (opt D): Outpost size tiers → Stage 2, before
the AI.** Three sizes (Small 1×1 / Medium 3×3 / Large 5×5) reshape
the AI's core decision surface (siting radius + spacing + per-size
cap = §6 #2/#4 locks, all written Medium-only). Building the AI
first then adding sizes would stale those locks. Moving sizes into
human-tested Stage 2 means the AI's siting/allocator re-lock
(needed anyway for dual cargo, §D-6) absorbs sizes too — re-lock
AI design ONCE, after all human-tested mechanics settle. Sizes =
Stage 2 sub-stage 2.6, before the rename boundary.

**Post-Stage-2 sequence (locked 2026-06-21, amended 2026-06-24):**
Stage 2 (mechanics, human-tested — now incl. Outpost size tiers) →
**Quartermaster rename** (at the 2→3 boundary; §11 "Quartermaster
rename + BaNaNaS distribution") → Stage 3 (AI) → Stage 4
(feature-adds: artillery train [unless pulled earlier], polish).
The rename sits between Stage 2 and Stage 3 so the AI is built
against the renamed GS/GRF, and so it precedes any two-player
BaNaNaS upload.

**Stage 2 ↔ 3 split rationale (2026-06-21).** Human volunteers
for gameplay testing arrived, replacing the AI's near-term role
as the PvP-loop stand-in (§11 "AI = filler/practice only").
Pulling the experimental AI work (your own §6 note: "we do not
yet know whether QMTR can be steered toward territory at all")
out of Stage 2 de-risks and shortens it, gets combat mechanics
in front of real humans sooner, and lets the AI be designed
after watching real play. Soak doesn't fully go dark during
Stage 2: savegame-replay mode (CLAUDE.md §11a) runs on
human-generated saves. No cheap "dumb AI for soak" exists —
stock AAAHogEx won't found Outposts (not profitable), so the AI
moves as one block.

Old §7 (industry chain) and §8 (dual cargo) retained below as
deprecated reference for design archaeology only — do not
implement from them. (These were the pre-2026-06-04 Stages 3/4;
the current Stage 3 = AI, Stage 4 = polish are unrelated to
those dropped sections.)

## 4. Core mechanic: single-cargo logistics-as-combat (LOCKED 2026-06-04)

> ⚠️ **SUPERSEDED 2026-06-23 — dual cargo restored.** The single-cargo
> simplification below is REVERSED. Troops + Materiel are both
> front-line cargoes again (user call: "Troops are DEFINITELY
> supposed to be in the mod at this stage. Critical for combat
> mechanics."). Authoritative spec = §11 "Dual-cargo restoration
> (2026-06-23)". Read that, not this section, for the cargo model.
> Section kept for history.

Original "build more depots to apply more pressure" model turned the
core decision into busy-work. Planting buildings is not fun; choosing
where to commit force is.

Every Outpost handles **a single front-line cargo, `MATE`** (Materiel —
name retained from Stage 1; functionally just "supplies"):

- **MATE** (stockpiled, capped per Outpost). Drained each month by
  incoming enemy pulses (and a small placeholder passive monthly
  consumption — §11:99 knob). Defends territory.
- **The same MATE flow projects offensive pressure.** Every unit of
  MATE delivered to an Outpost during the month tops up the
  stockpile AND counts toward that Outpost's end-of-month offensive
  pulse against the nearest eligible enemy Outpost. Single cargo,
  single flow, double duty. Excess delivered is wasted (above cap).
- **No player-set tier or operational knob.** Combat strength is
  proportional to MATE delivered. Only trains to dispatch.
- **No player-chosen targeting in Stage 2 v1.** Every Outpost's
  pulse fires at the **nearest eligible enemy Outpost** within
  range 40 (§S2-3). Five-mode targeting UI deferred to polish.
- **Single Outpost size in Stage 2 v1.** Medium 3×3 only.
  Small/Large size tiers deferred to polish.

**Radius of influence is dynamic** — formula in §11 unchanged
(`defensive_component + offensive_component + altitude_level`); under
the single-cargo model both components read off MATE deliveries +
stockpile. Where you build = what you claim; what you ship = how
hard you push.

How opponent feels pressure: trains of MATE arriving at one of my
Outposts fuel a monthly pulse at the nearest enemy Outpost in range,
draining its MATE stockpile. M2 hold-until-claimed (§S2-2) decides
territory; pulses suppress enemy radii by draining their stockpile.

Anti-exploit: every Outpost pays its own MATE cost against incoming
pressure (and against the passive drain), so spamming Outposts in
a contested sector increases total drain rather than diluting it.

### Cross-stage implications

- S1: Outposts have a MATE cap and a monthly placeholder passive
  drain from day one. No tier mechanic. Shipped.
- S2: minimum combat + AI. Single cargo, single targeting mode,
  single Outpost size, M2 sticky territory. See §S2 lock set.
- S3 (polish): multi-mode targeting UI, size tiers, animations,
  any features deferred from S2.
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

## 6. Stage 2 — Two-player mechanics (human-tested) + Stage 3 AI

> **STAGE SPLIT 2026-06-21.** This section originally bundled
> two-player mechanics AND the AI into one "Stage 2." They are
> now split: **Stage 2** = the two-player mechanics + territory
> modes + sweep + win conditions, validated by **human
> playtest**. **Stage 3** = everything in the "AI ..." subsections
> below (base-AI choice, two-layer architecture, all the
> 2026-06-18 utility/allocator/siting/gating/surrender locks, the
> GS↔AI sign channel, soak). The AI design is fully locked and
> banked here; it simply *executes* in Stage 3, not Stage 2. See
> §3 "Active stages" for the split rationale. Everything under
> "### Rules" is Stage 2; everything from "### AI requirements"
> onward is Stage 3.

### Rules (Stage 2 — mechanics)

- All territory starts neutral.
- HQ is starting point. Supplied depot extends border.
- Tile fate when undefended follows the `undefended_tile` mode
  (§S2-0): `persist`/M2 holds previous owner; `decay`/M1 reverts
  to neutral.
- Property of player A inside player B's territory: auto-destroyed
  (the §S2-5 sweep under `persist`; self-demolish-on-reversion
  under `decay`).
- Game ends at 75% captured, or time limit. Most territory wins.

### AI requirements (Stage 3)

- Build new industries.
- Motivated to capture territory.
- Enable/disable vehicles to prioritise low-stockpile depots.

### AI implementation approach (LOCKED)

> **DUAL-CARGO RE-LOCK — DIRECTION ONLY (K2, LOCKED 2026-06-24).**
> The locks below were written under the single-cargo collapse
> (everything reads `MATE`). The §11 "Dual-cargo restoration"
> (Materiel defends + Troops project, via the Barracks chain)
> makes three of them stale; this banner sets the *direction*,
> detailed parameters deferred to the Stage-3 AI concept session +
> soak (premature to fix blind before human playtest — same logic
> as the AI→Stage-3 split).
>
> **Keystone = K2 (balanced dual frontier-first).** The AI
> allocates BOTH flows — Materiel→Outpost (defend) and
> Troops→Outpost (project) — as parallel frontier-first
> allocations, co-ranked by the SAME projected-own-tile-gain
> metric as the #1 utility. No hard defence-first priority.
> Rejected: K1 (defence-first, offence from surplus — would re-add
> the defensive override #4 explicitly bans) and K3 (offence-
> leaning — fights territory-maximise).
>
> **Why K2 fits the existing locks:**
> - Reproduces #4's "no defensive override" instead of overriding
>   it — a drained Outpost gets MATE only if its projected tile
>   gain warrants, not because it's threatened.
> - Directly applies the #1 territory-maximise utility to both
>   cargoes (rank every candidate delivery by Δ own tiles).
> - **Mode-sensitive for free:** under `persist`/M2 defence's
>   marginal tile-value is low (sticky holds tiles) so the AI
>   leans offensive; under `decay`/M1 losing Materiel reverts
>   tiles immediately so defence's tile-value rises and the AI
>   leans defensive — no mode branch needed. Partially self-
>   handles backlog #147 (QMTR decay tuning).
>
> **Stale locks needing a dual-cargo detail pass (Stage 3):**
> - **#4 MATE allocator** → dual-cargo frontier allocator: ranks
>   deliveries of EITHER cargo by Δ tile gain; must also price the
>   deeper Troops chain (Materiel + Passengers → Barracks → Troops)
>   against shallower Materiel-to-Outpost.
> - **#5 cargo whitelist** → add `TRPS` + Passengers (`PASS`) +
>   keep Barracks inputs; both front-line cargoes prioritised.
> - **#6 vehicle gating** → consider BOTH cargoes' caps/demand
>   when pausing/selling a route. (Light touch.)
> - Unaffected (cargo-agnostic): utility #1, siting #2, spacing
>   #3, construction-protection, events, phases, surrender.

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
- **AI strategy-layer decisions (the 14 locks, 2026-06-18) — moved
  to `design/ai_concept.md` §1.** Utility function (#1
  territory-maximise), Outpost siting (#2), spacing (#3), MATE
  allocator (#4), cargo override (#5), vehicle gating (#6),
  construction-site policy (#7), event taxonomy (#8), endgame
  phases (#9 — none), loan-override (#10 — moot), surrender (#11),
  overrun-Outpost fate (#12 — conqueror captures), paused-vehicle
  reactivation (#13), tile-share target (#14). All LOCKED. See
  `ai_concept.md` for the full text + rejected alternatives. The
  base-AI choice, two-layer architecture, and sign-channel
  mechanism stay in this section (above + below); only the
  strategy-layer behaviour moved.

Detailed seam map, strategy-layer interface sketch, required GS/C++
API reads, and task order live in `design/stage2_ai.md`. **NOTE:** the
seam map in that file is currently against AdmiralAI and is stale
following the pivot to AAAHogEx. To be re-done.

### GS ↔ AI communication channel (LOCKED)

- **Mechanism: signs.** The GS writes structured signs that the AI
  reads via `AISignList` / `AISign.GetName`. No engine patch, no new
  `ScriptOutpost` class. Stays inside Tier A+B+C; vanilla binary
  remains usable; BaNaNaS distribution remains possible.
- **Format (locked 2026-06-04):** `OUTPOST2|<industry_id>|<owner>|<mode>`.
  Trimmed from the earlier `OUTPOST|id|owner|radius|stock|mode` shape;
  `stock` is readable directly via `GSIndustry.GetStockpiledCargo` and
  `radius` is derivable from `§11` formula inputs, so neither needs to
  ride the sign channel. Long prefix to survive collisions with player-
  authored signs; AI ignores malformed entries silently. Schema bumped
  to `OUTPOST2|...` for the trim; older `OUTPOST|...` parsers and signs
  are ignored — no coexistence period needed because the channel is not
  yet in production. Future bumps follow the same `OUTPOSTn|...` pattern.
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

## 7. Stage 3 — Military industry chain — DROPPED 2026-06-04

> **DROPPED.** Stage 3 removed entirely per 2026-06-04 scope cut
> (§3 + §11 "Stage 2 scope reduction (2026-06-04)"). Vanilla
> cargo familiarity carries the early-pickup feel; custom chain
> is deferred indefinitely. Section kept below for design
> archaeology only — do NOT implement from here.
>
> Earlier note: this section had already been SUPERSEDED by the
> §11 "Munitions Works — milsup production chain" lock; that
> lock too is now obsolete under the single-cargo scope cut.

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

## 8. Stage 4 — Two-cargo consumption model — DROPPED 2026-06-04

> **DROPPED.** Stage 4 removed per 2026-06-04 scope cut. The
> Materiel/Troops split is replaced by single-cargo `MATE` that
> simultaneously stockpiles AND fuels pulses. See §4 (rewritten)
> and §11 "Stage 2 scope reduction (2026-06-04)". Section kept
> below for design archaeology only — do NOT implement from here.

Implements the locked core mechanic (§4 and §11).

- **Materiel flow:** GS each month reads each Outpost's Materiel
  stockpile (capped). Computes enemy offensive pressure projected
  onto this Outpost from neighbours' last-month offensive pulses.
  Drains the stockpile by that pressure. Stockpile floor is 0;
  if pressure exceeds available stockpile the excess pressure is
  wasted that month — there is no cliff event, no depletion flag.
  The Outpost's radius simply recomputes to whatever the current
  (now-zero) stockpile plus Troops + altitude yield. Continuous
  slope, no discrete depletion event. **Territory persistence:**
  shrunken radius does NOT revert previously-claimed tiles to
  neutral — the M2 (hold-until-claimed) transition rules in
  §11 "Stage 2 territory + combat locks (2026-06-04)" keep
  tiles owned by their previous owner unless another player's
  claim ring reaches in.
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

## 9. Stage 4 (Polish & deferred features) — was Stage 3, orig. Stage 5

> **Renumbered 2026-06-21 from "Stage 3" to "Stage 4"** when the
> AI was split out of Stage 2 into a new Stage 3 (§3). Previously
> renumbered 2026-06-04 from "Stage 5" to "Stage 3" after the drop
> of old §7/§8. Heading numbering retained as "§9" for stable
> section anchors. So: this is the **polish** stage = Stage 4;
> Stage 3 = the AI (its design lives in §6 under "### AI ...").

- **Multi-mode targeting UI.** Five modes (nearest/furthest/newest/
  distributed/specific) + Story Page console per §11:728-742.
  Deferred from Stage 2 v1; v1 ships single mode = `nearest`.
- **Outpost size tiers.** Small 1×1 + Large 5×5 per §11:773-784.
  **MOVED to Stage 2 (sub-stage 2.6) on 2026-06-24 (opt D)** — see
  §3. Human-tested before the AI so the §6 siting/allocator
  re-lock absorbs sizes once. NO LONGER a Stage 4 item.
- **Artillery train (rail-mounted heavy artillery).** Promoted
  2026-06-21 from the §13 parked "Schwere Gustav" idea to a
  scheduled **Stage 4** feature. Full feasibility study + locked
  decisions live in `design/concept.artillerytrain.md` (companion
  doc) — a mod-only, slow, geometrically-constrained
  stalemate-breaker that sits on top of the core territory loop.
  Scheduled after Stage 3 (AI) per the user's roadmap call.
  **Brings a third cargo, Shells** (2026-06-25) — its dedicated
  ammunition, separate from Troops, via its own deeper supply
  chain. Shells feed ONLY the artillery train, not the normal
  Outpost pulse. See the §11 dual-cargo "Third cargo incoming"
  note + `concept.artillerytrain.md`.
- **Animation:** explosion rolling across landscape as border
  retreats. NewGRF animation triggers or `effectvehicle.cpp`
  precedent.
- **Fog of war:** enemy territory & Outposts not fully visible
  until scouted. OpenTTD has no native fog-of-war and the
  mod-only constraint (§11) rules out a Tier D patch — so this is
  **permanently parked** unless the project scope is widened.
- **AI targeting-mode write-back** (sign channel `AI_INTENT|...`)
  per §S2 deferred locks. v1 AI Outposts permanent `nearest`.

Pure polish or significant research. All depend on Stages 2–3
being solid.

## 10. Implementation order (TL;DR)

1. **Stage 1** — Outpost entity + territory GS (shipped).
2. **Stage 2** — two-player **mechanics, human-tested**: both
   territory modes (`persist`/M2 + `decay`/M1), ownership flip,
   single-cargo pulse, sweep, win conditions. **No AI.** Exit on
   human playtest. Sub-stages 2.0–2.3 in `design/stage2_plan.md`.
3. **Stage 3** — **AI** (split from Stage 2 on 2026-06-21): QMTR
   fork, GS→AI sign channel, battle-strategy layer, utility
   function, soak. Was sub-stages 2.4–2.8. Design locked in §6.
4. **Stage 4** — polish (targeting UI, size tiers, animations,
   anything deferred from Stages 2–3).

Old order had S3 (industry chain) and S4 (dual cargo); both
DROPPED 2026-06-04. The current S3 (AI) / S4 (polish) are
unrelated to those dropped sections.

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
      has radius 0. Outpost building persists. **Territory
      persistence:** previously-claimed tiles do NOT revert to
      neutral — the M2 (hold-until-claimed) transition rules in
      §11 "Stage 2 territory + combat locks (2026-06-04)" keep
      those tiles owned by their previous owner until another
      player's claim ring reaches in. (Supersedes the older
      "territory dies on supply loss" rule that was here.)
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
- **Troops → Materiel pressure conversion (distance-attenuated,
  capped, targeted):** the per-pulse damage formula was relocated
  out of this paragraph in 2026-06-04 — see §11 "Stage 2 territory
  + combat locks (2026-06-04)" §S2-3 for the authoritative
  `damage = min(int(T_alloc × 10 / d), T_alloc / 2)` formula and
  for the eligibility filter (target must have Materiel stockpile
  > 0). The five targeting modes below still apply; they choose
  WHICH eligible enemy Outpost(s) receive the pulse.
  - **Targeting modes per Outpost (player-configurable):**
    - **nearest** *(default)* — pulse hits the closest eligible
      enemy Outpost within range 40.
    - **furthest** — pulse hits the most distant eligible enemy
      Outpost within range 40.
    - **newest** — pulse hits the most-recently-built eligible
      enemy Outpost within range 40.
    - **distributed** — Troops split equally across all eligible
      enemy Outposts within range 40; each fragment attenuates
      independently per the §S2-3 formula.
    - **specific ID** — player names an exact enemy Outpost. **No
      range cap for specific mode** (player may name a target at
      any distance; formula's natural attenuation does the work).
      If the named Outpost is destroyed OR has stockpile = 0 this
      month, mode falls back to **nearest** for the month.
  - **Targeting eligibility:** a target Outpost is eligible only
    if its Materiel stockpile is strictly > 0 (pre-pulse). All
    five modes filter against this. If no eligible target exists
    for the chosen mode, the pulse is wasted. **nearest** remains
    the universal fallback when a specific target loses validity.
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
  - **All industries no-closure (LOCKED).** Every industry in the
    mod — Outposts, Munitions Works, Barracks, raw producers, and
    any other custom industry — carries the NewGRF "do not close
    down" property. The engine's random-closure logic is fully
    suppressed. Rationale: captured industries must persist for
    the "conqueror exploits them" rule (§11 Territory-loss
    handling); a raw producer that randomly closes mid-match
    creates an unrecoverable supply-chain crater no player
    deserved. Vanilla industries reused as raw resources inherit
    no-closure via per-industry NewGRF override at match start.
  - **Disasters: OFF (LOCKED).** GS sets `difficulty.disasters =
    Off` at match start via `GSGameSettings.SetValue`. No UFOs,
    no zeppelin attacks, no coal-mine collapse, no submarines.
    Removes RNG damage to the war economy.
  - **Vehicle breakdowns: OFF (LOCKED).** GS sets
    `difficulty.vehicle_breakdowns = None` at match start. Trains,
    road vehicles, ships, aircraft never break down. Deterministic
    logistics — no RNG service-interruption.
  - **Inflation: OFF (LOCKED).** GS sets `economy.inflation = false`
    at match start. Not an interesting mechanic at 30-month scale;
    cash hoards stay nominally valuable through the match. Removes
    one layer of late-game balance creep.
  - **Industry production fluctuations: OFF (LOCKED).** GS sets
    `economy.smooth_economy = false` and disables monthly random
    production swings so raw producers output a stable rate. War
    economy needs predictable inputs.
  - **Climate: no restriction (LOCKED).** All four vanilla climates
    (temperate / arctic / sub-tropical / toyland) are valid match
    settings. Map-makers choose per scenario. Snow line / desert
    interaction with altitude system is vanilla (no special rules).
  - **All other engine settings: vanilla** (knobs, breakdowns,
    disasters, inflation, climate as above; everything else
    untouched in v1). Document any additional locks as they land.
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
  - Each player gets their HQ in their corner — but the HQ is
    **player-placed**, not GS-placed. See Stage 1.10 L4 below.
  - The HQ has no inherent territory radius. It is just a building.
    All player territory comes from supplied Outposts.
  - **Opening loop (UPDATED Stage 1.10):** the GS no longer
    auto-places a starter Outpost. Instead the player follows a
    strict opening sequence:
      1. Place the HQ (vanilla "Build company HQ" button). Until
         this is done, every other industry-funding attempt is
         demolished and refunded with a news entry (L4).
      2. Fund the FIRST Outpost within `first_outpost_max_distance`
         Chebyshev tiles of the HQ (L2; default 10). Funding
         outside the radius is demolished and refunded.
      3. The HQ then injects a small monthly trickle of Materiel
         directly into that first Outpost — "just enough to sustain
         one Outpost on its own" (L1). The player can survive
         without any external supply chain, but only with that one
         Outpost. Every additional Outpost needs a real chain.
      4. The free supply is permanently cut on ANY of: the first
         Outpost being lost / leaving the player's own territory /
         the HQ being relocated (L3). Relocation is a one-way
         trade — the trickle does not resume.
  - **Player-built Outposts start at zero Materiel stockpile.**
    Every Outpost the player funds during the match spawns with
    empty storage (the first Outpost gets its Materiel from the GS
    injection, not from a pre-stock). Under the
    continuous-evolution model this means the new Outpost projects
    radius 0 (no defensive_component, no altitude bonus per the
    "alive" gate) until Materiel arrives. "Fund, then feed before
    pressure arrives" is a real opening puzzle for every new
    Outpost. Spam-build to soak pressure is toothless (empty
    Outposts claim nothing and have nothing to drain). Open-texture
    caveat: an over-grief player could fund many empty Outposts
    across the map as cheap denial-of-tiles markers; however, since
    empty Outposts project no radius they don't actually deny
    anything — they just sit as inert buildings on tiles. The £100k
    baseline cost discourages casual spam.
  - **Altitude inheritance.** Whatever ground the player chooses
    for the first Outpost determines its altitude bonus permanently
    (engine constraint — see "Altitude is locked at placement"
    above). Map-gen variance plus player choice combine to set
    the opening altitude. Accepted asymmetry — players read the
    map at match start and adapt.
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
    (whoever wins the centre wins the Civilian supply that drives
    Troops, accelerating their lead).
  - **Town permissiveness — Permissive authority (LOCKED).** GS sets
    `economy.town_council_tolerance = Permissive` at match start via
    `GSGameSettings.SetValue`. Rationale: removes rating-block
    obstacle for rail/terraform near towns; removes accidental
    rating-crash from territory-shift mass-clearing of demolished
    rail/road/station/depot tiles (which still happens under
    `GSCompanyMode(victim)`). Players free to demolish what they
    need without grovelling for local authority approval.
  - **Town growth: vanilla** (cargo-service driven). Each player's
    logistics drives the towns they serve. Meritocratic. GS can
    freeze growth via `ScriptTown.SetGrowthRate(town, 0)` if
    growth-snowball proves an issue in playtest — knob, not default.
  - **Civilians extraction: vanilla** (any station picks up at the
    town's spawn rate). No "town ownership" — any company that
    builds a station within town influence extracts Civilians from
    the shared pool. Town size is the cap. Competition expressed
    through station placement + service quality. No GS gating.
  - **Cash-pay town actions** (advertise small/medium/large, statue,
    fund buildings, buy rights, bribe, road rebuild) stay
    **enabled** in v1. Flagged knob: a rich player can pump town
    growth via these. Revisit if playtest shows "buy the war via
    advertising" exploits. Disable via the relevant `economy.*`
    settings at match start if needed.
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
  - **(c) Sudden-death tile ratio.** Any company that claims
    `Config.victory_tile_ratio` (Stage 1.10 = **0.75** = 75%) of the
    buildable map area wins immediately. The GS evaluates this on
    every month-end (`CheckVictory` against the freshly recomputed
    `claim_matrix`). Threshold is rendered into the welcome briefing
    intro paragraph so the player always knows the live number.
  - **(d) Time limit fallback.** If the 30-month timer expires
    before a single winner emerges, the company with the **largest
    territory** at that moment wins. Most-territory is the single
    deciding metric — no secondary criteria layered on top. In the
    near-impossible edge case of an exact tile-count tie between
    two or more surviving companies, the GS resolves by the
    deterministic fallback of **lowest company ID** (i.e. the
    company that joined the match earliest). No extra state needed,
    no coin flip drama, reproducible across replays.
  - **Pop-ups, win + loss.** Every condition fires a `GSGoal.
    Question` modal (QT_INFORMATION, OK button) per affected company,
    falling back to a `GSNews` ticker if Question refuses. Two
    primitives: `MainGS::ShowVictoryPopup(cid, label, body)` and
    `MainGS::ShowLossPopup(cid, label, body)`. Q-ID ranges are
    distinct (welcome 1000+cid, victory 2000+cid, loss 3000+cid)
    so event-correlation stays simple.
    Per-condition orchestrators wire winner + loser surfaces:
    - (a) Sudden-death tile ratio →
      `AnnounceTileRatioVictory(winner, pct)` — winner gets victory,
      every other live company gets a loss popup naming the threshold.
    - (b) HQ engulfed → `AnnounceHQEngulfment(loser)` — loser only;
      the survivors will be notified by (d) if the engulfment
      reduces the field to one.
    - (b2) Voluntary surrender →
      `AnnounceVoluntarySurrender(cid)` — surrenderer only.
    - (c) Last standing → `AnnounceLastStanding(winner)` — winner
      only; the eliminated company already saw its own loss popup
      when it fell.
    - (d) Time-limit fallback → `AnnounceTimeLimit(winner)` —
      winner gets victory, every other live company gets a loss
      popup naming the metric.
    Stage 1.10 only wires (a) through `CheckVictory`. (b)'s
    announcement is wired ahead of the still-stubbed bankruptcy
    in `TriggerCompanyLoss` so the popup reaches the player even
    in the engine-side stub path. (b2) / (c) / (d) are
    infrastructure ready for Stage 2.x to wire when those triggers
    land.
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
      T ("new/old" label) and starts the 18-month timer. Object is
      a plain object, not a second real HQ — vanilla HQ machinery +
      save format untouched. **Sprite: militaristic
      construction-site / scaffolding** matching the HQ sprite-swap
      (see Sprite override below). Same scaffolding sprite reused
      for Outpost build-phase visuals.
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
  - **HQ sprite override — militaristic (LOCKED).** Vanilla company
    HQ sprite (civilian office tower) is replaced via NewGRF
    `OBJECT_HQ` override with a militaristic building — fortress /
    bunker / military-base aesthetic — to match the war-game
    framing. Matching **scaffolding / construction-site sprite**
    drives both the HQ relocation construction object AND the
    Outpost build-phase visuals. One scaffolding sprite, two uses.
    Pure visual swap; engine machinery, HQ tile shape, and save
    format untouched. Source GRF TBD via backlog #136; candidates
    Wasteland, Town Walls Objects, AuzObjects Industry Add-Ons,
    Fridaemon's Objects (all GPL-verify before lift per
    sprite-policy Plan A).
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

### Stage 1.10 — single-player opening locks (2026-06-01)

Locked during the Stage 1.10 planning + implementation session.
These supersede the older "starter Outpost adjacent to HQ,
pre-stocked" model captured in the Stage 1 opening paragraphs
above.

- **L1 — Player places the HQ; no GS pre-place.** The Game Script
  does NOT auto-place a company HQ at game start. The player must
  click the vanilla "Build company HQ" toolbar button. Until they
  do, every other industry-funding attempt is blocked (L4).
- **L1a — HQ does NOT produce / supply Materiel.** An earlier
  Stage-1.10 lock had the HQ injecting a small monthly MATE trickle
  into the first Outpost. ABANDONED 2026-06-01. The supply-cut
  interaction with HQ relocation was clumsy, the public
  `GSIndustry` API has no setter for incoming stockpile, and the
  realistic implementation (a new "HQ Supply Depot" industry plus
  a spawn-and-respawn-on-relocate dance) would not survive HQ
  moves cleanly. The opening Outpost has to be supplied via the
  normal Munitions Works chain like every subsequent one.
- **L2 — HQ within 10 tiles of a corner (INITIAL placement only).**
  Replaces the abandoned "first Outpost within 10 of HQ" rule. The
  GS validates the first HQ placement against
  `Config.hq_corner_max_distance` (default 10) Chebyshev tiles to
  the nearest of the four `CornerAnchors`. Invalid placement on
  first sighting is UNDONE: the 2x2 HQ object is demolished under
  owner-mode and a news warning fires; the player must click
  "Build company HQ" again. No snap.
  **Relocation is NOT subject to the corner rule.** Relocation
  enforcement falls back to the existing Stage 1.6 territory rule
  (in `BeginRelocation`): during the founding grace period the HQ
  may move anywhere neutral; after grace it may only relocate into
  the company's own territory (the monthly `claim_matrix`). The
  Stage 1.10 corner check on `BeginRelocation` was tried and
  removed 2026-06-02 — the territory rule alone is what governs
  relocation. Tested by `s1.6_hq_territory_rule.nut`.
- **L3 — (removed)**. The L3 supply-cut conditions only existed to
  service the abandoned L1a supply mechanic. Gone.
- **L4 — HQ-first gate strictness.** Hard block. Any Outpost or
  facility funded while `GetCompanyHQ() == TILE_INVALID` is
  best-effort razed + refunded on the next industry-open event.
  (Engine refuses `GSTile.DemolishTile` on industry tiles, so the
  practical effect is refund + production zeroed + INDCTL_NO_CLOSURE
  cleared + "DECOMMISSIONED" label; the engine reclaims the building
  after ~5 years. Recorded as the honest fallback in
  `design/stage1.10_notes.md`.)
- **L5 — Welcome surface.** Three layers, sharing one canonical
  body text (user-composed; see `BuildWelcomeBody`).
  - Pre-HQ: a `GSNews` nudge on `RegisterCompany` first sight —
    "Build your headquarters within 10 tiles of a map corner to
    begin."
  - Post-HQ: a modal `GSGoal.Question` (QT_INFORMATION, OK button)
    rendering the full briefing copy. Falls back to a `GSNews`
    pointer at the Story Book toolbar if Question is refused.
  - Persistent: a `GSStoryPage` titled "Warworks Briefing" with
    the same body, openable any time from the Story Book toolbar.
  - The body text includes runtime substitutions for the version
    string ("V1.10") and the end-of-match year (founding date +
    `Config.match_months`, default 30).
- **L6 — Economy: £500k starting cash, no loans, £1M HQ reward,
  £500k Outposts (5 free).** Revised twice on 2026-06-02; final
  shape: £500k liquid from the start, loan mechanic disabled
  (UX-driven — the loan was just extra clicks for any experienced
  player). Knobs:
  - `Config.starting_cash` = £500,000. `ApplyStartingFinances`
    forces the bank balance to this on first sighting and clears
    any vanilla starting loan.
  - `Config.max_loan_amount` = £0. Written into the engine's
    `difficulty.max_loan` setting at GS start by
    `ConfigureMaxLoan`. Player cannot borrow.
  - `Config.hq_placement_reward` = £1,000,000. One-shot, credited
    by `PayHQPlacementReward` on first valid HQ sighting via
    `PollWelcomeBriefing`. Invalid placements that get undone pay
    nothing.
  - `Config.outpost_build_cost_production` = £500,000 (was £100k),
    with `outpost_cost_mode = "production"`.
  - `Config.outpost_free_count` = 5. The GS tracks an
    `outpost_count` per company and skips the cost charge for the
    first N. After N, every additional Outpost costs the full
    £500k.
  Net effect: opening spend bounded at £500k cash until the HQ is
  placed; the £1M reward unlocks once HQ goes down (combined
  £1.5M); first five Outposts come free; subsequent Outposts must
  be earned via cargo revenue.
- **Raw-producer fund-list removal.** Vanilla raw producers (Coal
  Mine, Oil Wells, Oil Rig, Iron Ore Mine, Farm, Forest, Power
  Station) cannot be player-funded — the GS refuses the fund event
  with refund + best-effort raze + news. World gen and
  `EnsureResourceCoverage` still spawn them; only the player's
  Fund-Industry dialog path is blocked.

### Stage 2 territory + combat locks (2026-06-04)

Locked during the 2026-06 planning session that pulled combat
mechanics forward so the Stage 2 AI's utility function could be
designed against a settled spec. Bundle of ten sub-locks
(S2-0..S2-9). Every prior §11 / §4 / §8 line saying "territory
reverts to neutral on supply loss" is superseded by S2-2 — and
gated by S2-0 (default `persist` selects the new sticky rule;
`decay` re-selects the old Stage 1.x supply-revert rule).

#### S2-0. Match mode — `undefended_tile` knob (LOCKED 2026-06-19)

Single bundled knob controlling the fate of any tile with zero
claimants this month. **Exposed as a GS setting** (declared in
`mod/gs/info.nut` via `AddSetting` + `AddLabels`) so the player
picks it in the **Game Script configuration dialog when they
select the GS at game start** — NOT a `config.nut` constant, NOT
a deploy-time flag. Read once at match start via
`GSController.GetSetting("undefended_tile")`, frozen for the
match's lifetime. No mid-game flipping (mark start-only). The
soak rig sets it per run via the same GS-setting mechanism.

```
undefended_tile (GS setting)  0 = persist (default) | 1 = decay
```

(Decision refined 2026-06-26: originally specced as a `config.nut`
constant; moved to a player-facing GS setting per user direction
— mode selection belongs in the GS settings dialog, not in the
mod files or the Windows deploy scripts.)

- **`persist`** (default) — undefended tile holds previous owner.
  §S2-2 M2 hold-until-claimed runs. §S2-5 foreign-infra sweep
  runs. Competitive Stage 2 ruleset. The real game.
- **`decay`** — undefended tile reverts to neutral. The Stage 1.x
  supply-revert rule. §S2-5 foreign-infra sweep does NOT run; in
  its place a **self-demolish-on-reversion** sweep removes the
  previous owner's own rail / road / station / depot on any tile
  that flipped owned→neutral this month, under `GSCompanyMode(X)`
  with full refund (reuses §S2-5 demolition machinery, different
  trigger condition + always self-puppet). Sandbox / solo-practice
  ruleset.

Knob bundles two rules (territory transition + infra handling)
because they are causally coupled — reversion drives self-
demolish; retention creates foreign tiles to sweep. Independent
knobbing (option B2) rejected: produces invalid combinations.

**Sub-rules affected by the knob:**
- §S2-2 territory transitions — the "owned + 0 claimants" matrix
  row resolves per knob value.
- §S2-5 foreign-infra sweep — runs under `persist` only. Under
  `decay`, the self-demolish-on-reversion sweep above replaces it.

**Sub-rules unchanged by the knob (run regardless):**
- §S2-1 derived ownership + audit row.
- §S2-3 pulse damage formula (no-ops naturally in a no-opponent
  match; behaviour under `decay` against AI resolved P1 — see
  lock below).
- §S2-3a damage application via `SetProductionLevel`.
- §S2-4 monthly sequence (steps 6 + 7 branch internally).
- §S2-6 Chebyshev distance.
- §S2-7 foreign-Outpost fine (F1, LOCKED 2026-06-19 — reviewed,
  not just assumed). Event-time read of ownership matrix at
  `ScriptEventIndustryOpen` footprint centre is mode-agnostic.
  Fine punishes trespass-at-funding; true in both modes. Under
  `decay`, enemy territory is more transient so the fine fires
  LESS often — correct emergent behaviour, not patched. F2 (waive
  under decay) rejected: rewards opportunistic grabs into
  collapsing enemy radii. F3 (per-mode multiplier) rejected:
  knob without evidence.
- §S2-8 cross-co demolition feasibility findings.
- §S2-9 engine-blocked items.

**Pulse mechanic under `decay` (P1, LOCKED 2026-06-19).** §S2-3
pulses run in BOTH modes, same formula, same `Config.pulse_*`
constants. No `decay`-specific multiplier. Under `decay` a pulse
naturally hits harder: drain enemy MATE → enemy radius shrinks →
enemy's now-undefended tiles revert neutral THIS tick → enemy
infra in lost zone self-demolishes. Cascade is a feature
(decisive matches, sharp feedback), not a bug. If playtest shows
too brutal, a `Config.decay_pulse_mult` (option P3) is one knob
away — not added pre-evidence. No-opponent solo run no-ops via
§S2-3 eligibility (no eligible targets).

**AI under `decay` (A2, LOCKED 2026-06-19).** `decay` supports AI
opponents AND multi-human, same as `persist`. QMTR runs in both
modes — `decay` is a competitive ruleset variant, not a
no-opponent sandbox. Rejected: A1 (decay = single-player only,
QMTR never runs) and A3 (AI present but territory-blind). Cost:
QMTR needs per-mode tuning awareness — see "QMTR siting +
allocator under decay" open question (§14).

Replaces the implicit Stage 1.x ↔ Stage 2.x codebase split. Single
unified mod from here on; mode is a `config.nut` value, not a
build artefact. Soak rig run records must declare the value used.

Naming axis: the knob names the input (undefended tile); values
describe the rule (`persist` or `decay`). Earlier candidates
`territory_mode = "sticky" | "decay"` and `match_mode =
"multiplayer" | "solo"` rejected — `undefended_tile = persist |
decay` reads literally and decouples the rule from any
assumption about player count.

#### S2-0a. Decay-mode (M1) balance law (LOCKED 2026-06-21)

Sets the per-Outpost passive MATE drain (the §4/§11 "placeholder
monthly consumption" knob) as a **derived value**, not a hand-set
constant, so M1 single-player difficulty auto-balances to the
map's own generosity. "Decay rate" = R1 (per-Outpost MATE
stockpile drain per month). In M1 there are no enemy pulses, so
this passive drain is the sole stockpile pressure — the core
difficulty dial.

**Derivation — equilibrium condition.** Set total map-wide drain
equal to a fraction of total raw production:

```
N · decayrate = C · R
  R = total raw production reachable at match start (MATE-equiv units/month)
  A = buildable map area (tiles)
  B = one fed Outpost's coverage area (tiles, ≈ radius-20 footprint; const knob)
  N = A / B   (Outposts needed to blanket the map)
  C = difficulty fraction (knob), default 0.5

⇒ decayrate = C · R · B / A      (per-Outpost, MATE units/month)
```

**Proportionalities that fall out:**
- **∝ R** — richer map ⇒ higher per-Outpost drain. Self-balances:
  the map's own resource generosity sets its own challenge.
- **∝ 1/A** — bigger map ⇒ *lower* per-Outpost drain. Inverse,
  NOT direct. Resolves the earlier "decay ∝ map size" question:
  a bigger map already needs more Outposts (N=A/B), so each must
  drain *less* to keep total upkeep pinned at C·R.
- **Net:** if resource density is ~constant (R ∝ A), per-Outpost
  drain ≈ `C·B·density` = flat per Outpost; total map drain = C·R
  ∝ map size. Both original intuitions ("∝ resources", "total ∝
  map") hold — delivered through R, not through a map term in the
  per-Outpost rate. The only dropped idea was *per-Outpost* ∝
  map size (would give map_size³ total — over-punishing).

**C knob (LOCKED default 0.5, was 0.6 — revised 2026-06-24 under
dual-cargo).** At C=1 supply just meets upkeep — survivable
(Steel ×4 / Goods ×2 conversions yield >1:1 MATE per raw ton) but
zero margin for offense or expansion to the 75% win. **C=0.5
leaves a clean 50/50 split**: half of Materiel production is owed
to defence (covering decay), half is free for aggression /
over-stock. Tune in soak.

**Dual-cargo reconciliation (amended 2026-06-24).** This law was
first written under the single-cargo collapse (§4, since reversed
by the §11 "Dual-cargo restoration"). Under dual-cargo it governs
**Materiel specifically** — the *defended* stockpile. Reconciled,
NO formula change, four clarifications:

1. **`R` = gross Materiel-equivalent raw production** (Munitions
   Works output potential). The law sets total Outpost passive
   Materiel drain = `C · R`.
2. **`(1 − C) · R` = the offensive Materiel headroom** — Materiel
   NOT owed to defence, free to divert into the **Barracks**
   (Materiel + Passengers → Troops) or to over-stock. At C=0.5
   that is half of production. *This headroom IS the "room for
   offence" the C<1 choice buys* — the dual-cargo offence budget
   on the Materiel side, made explicit.
3. **Troops also need Passengers**, a town output **not in `R`**.
   So offensive capacity ≈ the bottleneck of (the `(1−C)·R`
   Materiel headroom *via Barracks*) and (Passenger throughput).
   The decay law sizes only the Materiel side; town logistics is
   a separate parallel gate.
4. **Enemy pulses stack on top.** In M1-vs-AI (A2) enemy pulses
   also drain Materiel — *above* the passive decay this law
   calibrates. S2-0a sets the **passive baseline** survival
   pressure; combat is additional. M1 solo (no opponents) = pure
   passive law.

Re-tune C in soak to confirm the (1−C) headroom survives
realistic Barracks draw + Passenger gating.

**Wrinkle.** R is *theoretical* production. Player can't ship
100% to Outposts (rail distance, losses, civilian economy
competing for the same raws). Real achievable supply < R; the C
knob absorbs the slack. Re-tune once soak shows real
ship-through fraction.

**Measurement (impl detail, resolve at build).** R = sum of
start-of-match raw-producer output across the buildable map,
converted to MATE-equivalent via the Munitions Works ratios
(Raw ×1, Goods ×2, Steel ×4). A = buildable tile count. Both
read once at match start; decayrate frozen for the match (knob
re-read only on new match). B default = radius-20 coverage
constant. All four (C, B, and the R/A measurement method) are
`config.nut` knobs.

**Persist (M2) mode unaffected.** This law governs M1 only. M2
keeps its own drain model (enemy pulses dominate; passive drain
stays the existing placeholder constant unless a later lock says
otherwise).

#### S2-0b. Decay-mode (M1) time-limit law (LOCKED 2026-06-21)

Replaces the fixed 30-month match clock (§11) for M1 only. M2
(persist) keeps the fixed 30-month competitive shape. Time scales
with each player's share of the map to carve:

```
T = T₀ + k · (A / P)        (months)
  A  = buildable map area (tiles)
  P  = company count at match start (the "intended N", §11/§14;
       team play sharing one company counts as 1, NOT headcount)
  T₀ = economy-bootstrap floor (months; map-independent spin-up)
  k  = months per per-player-tile (knob)
```

**Derivation.** Expansion is supply-limited (per S2-0a, supply is
the binding constraint), so a player adds Outposts at a roughly
constant rate, each covering fixed area B ⇒ claimed area ∝ t
(linear, NOT radial ∝ t²). Time to carve a share ∝ that share =
`A/P`. The earlier √A (radial, area∝t²) model is rejected: it
assumed unconstrained perimeter feeding, which S2-0a forbids.

**Calibration** to the prototype (256², 1v1 ⇒ P=2, 30 months),
with T₀ ≈ 6:
```
30 = 6 + k·(65536/2)  ⇒  k ≈ 7.3e-4
512² P=2: T = 6 + 7.3e-4·131072 ≈ 102 months
512² P=4: T = 6 + 7.3e-4·65536  ≈ 54 months
```

**÷P keeps big maps bounded.** If maps are sized to player count
(bigger map ⇒ more players, §11 "scale up for more players"),
`A/P` ≈ constant ⇒ T ≈ constant. A big map chosen for few players
*intentionally* yields a long match (more empty land to fill).
The map-area-vs-player-count convention is the §14 open question;
this law consumes whatever that resolves to.

**Knobs (all `config.nut`):** `T₀` (bootstrap floor, default 6),
`k` (months per per-player-tile, default 7.3e-4 from the
calibration above). Tune in soak. T₀ kept (not pure-proportional)
so tiny maps don't yield sub-bootstrap match lengths.

#### S2-1. Outpost ownership is derived, not stored

- The owner of an Outpost at any moment is whichever player's
  claim matrix currently covers the tile at the Outpost's
  footprint centre. Neutral if no claim covers it.
- No explicit `owner` field on the Outpost. Reads are cheap (one
  matrix lookup) and there is no cache to invalidate.
- **Founder-identity audit row** stored alongside each Outpost:
  `{ founder_company_id, last_capture_tick, capture_count }`.
  Founder is set at construction and never changes. The other
  two fields update whenever the derived current owner moves
  from one player to a different player.
- Powers Outpost labels — "Blue-3" stays "Blue-3" through every
  capture; labels are by founder, not current owner. Powers
  capture news ("Red captured Blue-3").

#### S2-2. Territory transitions — M2 hold-until-claimed

Monthly territory recompute. The matrix overlay rules:

| Previous owner | This-month claimants on tile | New owner |
|---|---|---|
| neutral | 0 | neutral |
| neutral | 1 | that claimant |
| neutral | > 1 | uniform-random claimant (seeded `Random()`) |
| owned by X | 1 (any player Y, including X) | Y |
| owned by X | 0 | X (sticky — hold-until-claimed) |
| owned by X | > 1 | uniform-random claimant |

- **Hold-until-claimed half** is the rule "owned + 0 claimants →
  previous owner". A player keeps territory until some other
  player's Outpost radius reaches in and claims it. Supersedes
  the older "reverts to neutral on supply loss" rule.
- **Read order** to avoid circularity: the current-owner read at
  the start of the month uses the PREVIOUS month's resolved
  ownership matrix. Eligibility checks (S2-3) also use the
  previous month's stockpile values.
- **Random tiebreak** under multi-claimant contest is uniform
  across claimants. Use the seeded `Random()` for replay safety
  (multiplayer lockstep + soak-rig determinism).
- **Outpost footprint NOT auto-claimed.** Bootstrap covered by
  the existing `Config.grace_months` window during which radius
  is pinned at max (Stage 1.2 implementation), so footprint
  tiles always belong to the founder while the company is in
  grace. After grace, the §11 radius formula governs whether
  the footprint stays claimed (radius ≥ 1 covers it).
- **Overrun-persist falls out for free.** An Outpost stripped
  of supply has radius 0, claims nothing, but the sticky rule
  keeps its previously-claimed land — including its own footprint
  — owned by the previous owner until another player's radius
  reaches in. No special-case code needed.

#### S2-3. Pulse damage formula

> ⚠️ **AMENDED 2026-06-23 (dual cargo).** `MATE_delivered` as the
> pulse driver is replaced by **`Troops_delivered`**; the drained
> stockpile is the target's **Materiel**. Formula shape + cap +
> `T_alloc` semantics are otherwise unchanged — just read "Troops"
> for the offensive input and "Materiel" for the defended stockpile.
> See §11 "Dual-cargo restoration (2026-06-23)" §D-3.

For each pulse fired by an attacking Outpost at a single target
Outpost:

```
damage = min(int(T_alloc × 10 / d), T_alloc / 2)
```

- `T_alloc` = Troops allocated to this target this month.
  - For single-target modes (nearest, furthest, newest,
    specific): `T_alloc = T_delivered_to_attacker_this_month`.
  - For **distributed** mode: `T_alloc = T_delivered / N_eligible`,
    where `N_eligible` = count of eligible enemy Outposts in
    range. Each fragment runs the formula with its own `d`.
- `d` = tile distance attacker-Outpost-centre ↔ target-Outpost-
  centre. **Chebyshev** distance recommended (cheapest;
  matches the existing radius helpers). Spike may revisit.
- `10` is the proximity-leverage constant (config knob,
  `Config.pulse_constant_k = 10` default).
- `T_alloc / 2` cap flattens the proximity cliff at break-even
  `d = 20`. Closer than that, all pulses do `T_alloc / 2`.
  Further, the formula attenuates.
- Damage capped at the defender's CURRENT (pre-pulse) Materiel
  stockpile — excess wasted.
- No hard range cutoff in the math; at large `d`, `int(.)`
  truncates to 0 naturally.

**Range cap = 40 tiles** for the auto-targeting modes' "in
range" scan (nearest, furthest, newest, distributed all ignore
enemies > 40 away). **specific** mode bypasses the cap — players
may name a target at any distance and rely on the formula's
natural attenuation. `Config.pulse_auto_range = 40` default.

**Targeting eligibility:** an enemy Outpost is a valid target
in any mode only if its Materiel stockpile is strictly > 0
(pre-pulse). Specific mode targeting an ineligible Outpost (out
of stock OR destroyed) falls back to nearest-eligible for that
month, per the §11:697 extension.

**Damage application (S2-3a, mod-scope, LOCKED 2026-06-05).**
`GSIndustry` has no setter for accepted-cargo waiting (Stage 1.10
outcomes:32-45). To stay within mod scope, damage is applied via
the Outpost NewGRF's production callback, signalled by GS through
`GSIndustry.SetProductionLevel`. Outposts produce nothing in the
single-cargo design, so `prod_level` is repurposed as a 124-value
signalling lane.

Encoding:

```
signal = 4 + min(124, ceil(D_total / DRAIN_QUANTUM))
```

- `D_total` = sum of all inbound pulse damages to this defender
  this month (computed against pre-pulse stockpiles).
- `DRAIN_QUANTUM = 9` MATE per `prod_level` step (config knob
  `Config.drain_quantum_mate = 9`).
- `signal` ∈ [4, 128] (engine's legal `prod_level` range per
  Stage 1.9:79-92).
- `signal = 4` means "no drain this month".
- Max encodable damage = `124 × 9 = 1116` MATE per defender per
  month — saturates above v1 stockpile cap (1000).
- Quantum loss: damage rounds up to nearest 9 MATE. Acceptable.

Application protocol, atomic per monthly tick:

1. GS sums all inbound damages per defender against PRE-pulse
   stockpiles (preserves §S2-4 simultaneity).
2. For each defender with damage > 0: `SetProductionLevel(iid, signal)`.
3. GS sleeps `Config.drain_sleep_ticks = 300` ticks. NewGRF
   production callback cadence is ~256 ticks vanilla, so ≥ 1
   callback fires per defender during this window.
4. For each defender that had damage this month:
   `SetProductionLevel(iid, 4)` resets the signal back to the
   no-drain baseline.

Outpost NewGRF production callback (idempotent within a signal
cycle, using a 1-byte persistent variable `last_drain_signal`,
default 0):

```
on production_callback:
  cur = prod_level
  if cur == 4 OR cur == last_drain_signal:
    last_drain_signal = cur
    return                                   # no drain
  drain = (cur - 4) * DRAIN_QUANTUM
  subtract_input(MATE) = min(drain, accepted_MATE_waiting)
  last_drain_signal = cur
```

- Multiple callbacks during the same signal transient drain only
  once (idempotent guard).
- `subtract_input` is engine-floored at 0, so stockpile clamp
  needs no GS-side handling.
- The next monthly drain's signal differs from the prior month's
  reset value (4), so the comparison always triggers a fresh
  drain on a new month's signal even when consecutive months
  encode the same damage.

NewGRF impact: the Outpost industry definition in
`mod/newgrf/warworks.nml` requires the production callback above.
This is the only NewGRF change required by Stage 2 combat
mechanics. No engine work.

**Sanity at v1 stockpile cap 1000:**
- T=200, d=5: `min(400, 100) = 100`.
- T=200, d=20: `min(100, 100) = 100` (break-even).
- T=200, d=40: `min(50, 100) = 50`.
- T=200, d=100: `min(20, 100) = 20`.
- Distributed N=4, T=200, d=[5,10,20,40] all stocked:
  per-target `T_alloc = 50`; per-target damages 25, 25, 25, 12;
  total = 87.

Focused beats distributed in most geometries; distributed pays
only when forced by cluster geometry.

#### S2-4. Monthly sequence of operations

1. Sum MATE delivered to each Outpost during this month (read
   via `GSCargoMonitor.GetIndustryDeliveryAmount`).
2. Compute all pulses using pre-pulse stockpiles for eligibility
   AND targeting AND distance, against last-month's resolved
   ownership matrix.
3. Apply all pulse damages **simultaneously** via the §S2-3a
   drain mechanism: GS sums incoming damage per defender (against
   pre-pulse stockpiles), encodes the total as a `prod_level`
   signal, calls `SetProductionLevel(iid, signal)`, sleeps
   `Config.drain_sleep_ticks = 300` so the Outpost NewGRF
   production callback fires and applies `subtract_input(MATE)`,
   then resets each affected defender to `SetProductionLevel(iid, 4)`.
   Stockpile floor at 0 is engine-enforced by `subtract_input`.
4. Recompute every Outpost's radius from its updated stockpile,
   this month's MATE, and altitude per the §11 formula (unchanged
   by this lock-set; reads stockpile post-drain).
5. Build the per-tile claim matrix from the new radii.
6. Apply the S2-2 transition rules to update the ownership
   matrix.
7. Run the S2-5 foreign-infrastructure sweep.

Pulse damage and territorial effect both surface IN the same
month (no one-month lag). Simultaneous resolution in step 3 — GS
sums all damages BEFORE writing any `prod_level` signal — avoids
first-mover advantage when two Outposts fire at each other.

#### S2-5. Foreign-infrastructure sweep

Monthly. For each company A, for each company-A-owned tile that
sits on any other company B's territory under the current
ownership matrix:

**In scope:**
- Rail tiles, signals, waypoints.
- Rail bridges, rail tunnels.
- All depots (rail, ship, road, air hangars).
- Airports (all tiles).
- Rail stations, bus/truck stations, dock stations.

**Out of scope (co-optable infrastructure):**
- Road tiles, road bridges, road tunnels.
- Waterway tiles (canals, locks, rivers), aqueduct bridges.
- Industries — handled by §11 overrun-persist (Outposts
  indestructible per engine constraints; non-Outpost industries
  follow vanilla closure).
- **HQ 2×2 tiles** — engine refuses `GSTile.DemolishTile` on HQ
  tiles per Stage 1.10 outcomes:47, 166. HQ on foreign territory
  stays put. Practically: HQ has no radius (§11:944) and pays no
  production, so this is mostly cosmetic — a stranded HQ in
  enemy land.

**Mechanics:**
- Full sweep every month — every foreign tile attempted; no
  per-tile budget.
- Sweep skips infra owned by any company still within
  `Config.grace_months` of founding (consistent with the
  existing "no enforcement during grace" convention,
  `config.nut:320–324`).
- Tile demolition under `GSCompanyMode(A)` (owner-mode);
  bridge/tunnel-span demolition similar. Full refund of tile
  build cost to A via `ChangeBankBalance(EXPENSES_CONSTRUCTION)`.

**Train handling — sacrificial-crash mechanism.**

1. Trains in foreign rail depots → puppet A, `SellVehicle(vid)`,
   full refund.
2. Attempt rail removal across all foreign rail tiles. Vanilla
   refuses occupied tiles; empty tiles refunded.
3. Trains still on foreign rail after 1–2 → puppet A, build a
   rail depot adjacent to the train's tile. If no adjacent
   buildable site exists, lay extension rail outward from the
   train's track to a buildable location and build the depot
   there. Build the cheapest available locomotive in the new
   depot. Refund all build costs to A.
4. Sacrificial loco exits the depot. **Block-reservation defeat
   via signal-place-then-remove (Stage 2.1 spike finding,
   2026-06-14):** the signal-free rail row is one block reserved
   end-to-end by whichever train entered first. Without
   intervention the two trains alternate perfectly across the
   block, never co-occupying any tile. To force collision the
   sweep:
   - Places a `SIGNALTYPE_NORMAL_TWOWAY` signal on a rail tile
     between the sacrificial depot and the trapped train. Splits
     the block in two — block A (sacrificial side) and block B
     (trapped side).
   - Sacrificial loco physically advances within block A toward
     the signal (block A is empty, reservation succeeds).
   - As soon as sacrificial leaves its depot tile, sweep
     `GSRail.RemoveSignal` removes the signal under owner's mode.
     Blocks merge. Engine sees one block with two reserved trains
     → collision logic fires immediately. `ET_VEHICLE_CRASHED`
     events for both vehicles.
   - Verified by `testing/scenarios/s2.1_phase4_sacrificial_crash.nut`.
5. Crashed vehicles do not refund (vanilla collision = total
   loss).
6. Wreckage and remaining tiles cleaned up by subsequent monthly
   passes.

Trains at foreign stations follow the same sacrificial-crash
path (only depot-parked trains get the clean sell-and-refund).

**Spike unknowns** (RESOLVED by Stage 2.1, 2026-06-14):
- Cross-co rail extension on foreign territory — engine doesn't
  enforce mod-territory; victim's `BuildRailDepot` /
  `BuildRailTrack` CAN-DO on any flat buildable tile.
- Signal blocking on residual foreign rail between sacrificial
  depot and trapped train — see signal-place-then-remove hack in
  step 4 above.
- Bridge / tunnel-only-trapped trains — bridge head with train on
  span REFUSES demolish under owner with err=265
  `ERR_VEHICLE_IN_THE_WAY` (verdict in `stage2.1_phase2b3`); sweep
  retries on next pass; persistently trapped trains route through
  the sacrificial-crash mechanism via the signal hack.
- Whether any pure-script path forces a vehicle to ignore signals
  on depot exit — NO direct flag exists in `GSOrder` / `GSVehicle`
  / `GSGameSettings`. The signal-place-then-remove hack above is
  the workaround.

**Ship handling — build-depot-and-sell.**

1. Ships in foreign ship depots → puppet A, `SellVehicle`, full
   refund.
2. Ships at foreign docks → puppet A, build a transient ship
   depot on the nearest available water tile (cross-co build on
   foreign water — spike-verifies), `SendVehicleToDepot(vid)`,
   `SellVehicle` on arrival, refund all costs.
3. Ships in transit on water (water exempt) — untouched. They
   will be processed on a later sweep when they next dock at a
   foreign facility.

**Road-vehicle handling — no sweep treatment.**

Sweep attempts to demolish foreign road depots and bus/truck
stations as normal. Engine refuses tiles occupied by vehicles;
blocked tiles revisit next pass. RVs in transit on foreign
roads are untouched (roads exempt). Vanilla lost-orders behaviour
handles in-transit RVs whose destination station was demolished.
**Known low-leverage loophole:** parking an RV in a foreign road
depot blocks that tile until the RV is moved. Accepted at RV
cost.

**Plane handling — sell-in-hangar then send-to-depot.**

1. Planes in foreign airport hangars → puppet A, `SellVehicle`,
   full refund.
2. Attempt to demolish all foreign airport tiles. Engine refuses
   tiles occupied by planes (taxiing, loading, runway).
3. Planes still on foreign airport tiles after step 2 → puppet
   A, `SendVehicleToDepot(vid)`. Engine routes to nearest
   reachable own hangar.
4. Planes in flight: no sweep action. Vanilla lost-orders /
   auto-redirect handles future arrivals at demolished airports.
   **2.3c empirical footnote (2026-06-22, flagged in Open Questions):**
   an airport cannot actually be removed while ANY aircraft is bound to
   it (order destination / home base) — `RemoveAirport` refuses err=265
   `ERR_VEHICLE_IN_THE_WAY` even for an airborne plane. So the airport
   demolition DEFERS rather than firing mid-flight; the plane lands, the
   hangar pre-pass (step 1) sells it and removes the binding, and the
   next monthly pass clears the now-unbound airport. The literal
   "demolished mid-flight" path does not occur; the outcome (airport
   eventually gone, plane handled) is the same, one pass later.
5. Edge case: plane sent to depot in step 3 with no reachable
   own hangar becomes vanilla "lost". No additional refund
   handling.

#### S2-6. Distance metric

Distance used in S2-3 pulse formula and for nearest / furthest
mode resolution: **Chebyshev tile distance between attacker
Outpost's footprint centre and target Outpost's footprint
centre**, recommended for cheapness and consistency with the
radius helpers. The 2.1 spike may flip to Euclidean if Chebyshev
produces unintuitive UX (e.g. diagonal hits feel "wrong").

#### S2-7. Founding an Outpost on foreign territory

OpenTTD has no pre-placement gate; the engine builds and
charges before any GS event fires. On `ScriptEventIndustryOpen`
for a new Outpost the GS reads territory at the footprint centre:

- Owner = founder OR neutral: pass. Charge normal fund cost.
  Record the audit row (S2-1). Outpost lives.
- Owner = enemy: charge a **fine equal to 1× the standard
  purchase price** via `ChangeBankBalance` (founder total out-
  of-pocket = 2× cost). News.
  - **No decommissioning attempt** — `SetProductionLevel(0)`
    is outside the engine's legal `prod_level` range
    (MIN=4=25%, per Stage 1.9 finding); the "DECOMMISSIONED"
    SetText was dropped in Stage 1.10 outcomes as visually
    ugly; `GSTile.DemolishTile` refuses industry tiles per
    Stage 1.10 outcomes:47.
  - Outpost stands. Current owner is territory-derived (=
    enemy). Founder recorded in the audit row.
  - Enemy may choose to develop the Outpost; usually it sits
    unused on their land.
- `Config.foreign_outpost_fine_mult = 1` (knob; multiplier on
  standard purchase price).

#### S2-8. Cross-company demolition feasibility (RESOLVED 2026-06-14)

Stage 2.1 spike landed 10 scripted-test scenarios (203 cases, all
PASS). Full verdict matrix and per-mechanic notes in
`design/stage2.1_notes.md`. Headline findings the 2.3 sweep code
needs:

1. **"Puppet = conqueror" is universally REFUSED** with err=261
   `ERR_OWNED_BY_ANOTHER_COMPANY` on every foreign rail / station /
   depot / road / airport tile. No pure-script direct-attack path
   exists. The sweep MUST puppet the foreign infrastructure OWNER
   (the victim of conquest) and use the GS's omniscient privilege
   to drive the cleanup.

2. **"Puppet = victim" CAN-DO** on the in-scope tile classes
   (rail track, signal, waypoint, rail bridge head, rail tunnel
   head, rail station, road station, road depot, ship depot,
   airport hangar/non-hangar). Same mechanic for all.

3. **Industry tiles (Outpost, supplier) REFUSE under both puppets**
   with err=1 `ERR_UNKNOWN`. §S2-9 lock confirmed by direct probe.

4. **HQ tile REFUSES under both puppets** — conqueror with err=261,
   own-puppet with **err=260 `ERR_AREA_NOT_CLEAR`** (engine treats
   HQ as universally indestructible, not just foreign-protected).

5. **Occupied tiles refuse with err=265 `ERR_VEHICLE_IN_THE_WAY`**
   under the victim puppet:
   - rail depot with train inside
   - rail bridge head with train on the span
   - airport hangar with plane parked
   - road depot with RV inside
   Tunnel-head with train inside is INFERRED to match (same engine
   code path).

6. **API verdicts under victim mode** all CAN-DO:
   `SendVehicleToDepot`, `SellVehicle` (parked vehicle),
   `BuildVehicle` (all VTs), `BuildRailDepot` at arbitrary location,
   `BuildShipDepot` / `BuildWaterDepot`, `BuildCanal`,
   `BuildAirport`, `BuildRoadDepot`, `BuildRoadStation`, `BuildRoad`.

7. **`GSMarine.BuildDock` requires sloped coastline** — flat land
   adjacent to flat canal water refuses with err=266
   `ERR_SITE_UNSUITABLE`. Sweep does NOT need dock construction (only
   needs to demolish foreign ones); the 2.3 sweep code can rely on
   the standard demolition path for dock tiles. Dock-tile demolition
   verdict INFERRED from the ship-depot pattern (REFUSED conqueror,
   CAN-DO victim); direct probe deferred to a follow-on.

8. **API gotchas for the 2.3 sweep code:**
   - `GSAirport.GetHangarOfAirport(station_id)` returns -1 in
     practice. Scan footprint via `GSAirport.IsHangarTile(tile)`
     instead.
   - `GSStation.GetStationID(tile)` returns invalid id on non-marker
     airport tiles. Scan footprint until the first
     non-`STATION_INVALID` value.
   - `GSVehicle.GetNumWagons(loco)` counts the loco part. A "loco
     + N wagons" train reports `N+1`.

**Tier-D-territory items still impossible** (matches §S2-9): no API
to flip ownership matrix from script, no event for foreign builds.

**Sacrificial-crash mechanism update for §S2-5 step 3** documented
in the §S2-5 amendment below.

#### S2-9. Engine-blocked items (consolidated)

Items confirmed impossible within the mod-only scope (§11
constraint at top of section):

- Outposts indestructible — no engine path. (`GSTile.DemolishTile`
  refused on industry tiles; `SetProductionLevel(0)` outside
  legal range.)
- HQ 2×2 tiles undemolishable by GS — engine refuses.
- No GS API to push cargo INTO an industry's stockpile (no
  Materiel-seed primitive). **There is also no GS setter to
  WRITE/SUBTRACT industry stockpile** — `GSIndustry` exposes
  `GetStockpiledCargo` (read) but no setter. The combat-damage
  drain mechanism in §S2-3a works around this for the Outpost
  specifically by routing damage through the NewGRF production
  callback via `SetProductionLevel` signalling. The general
  constraint stays — no GS-side write of any other industry's
  cargo waiting.
- No GS event for "rail built / road built / station built /
  terraform performed" — no event-driven foreign-build intercept;
  the monthly sweep is the only enforcement opportunity.

These are accepted constraints, not open questions. Any future
mechanic that would require any of them needs either a Tier D
patch (out of current scope per §11 top) or a redesign.

### Stage 2 scope reduction (2026-06-04)

> ⚠️ **PARTIALLY REVERSED 2026-06-23.** The dual-cargo half of this
> cut is undone — Troops + Materiel restored (§11 "Dual-cargo
> restoration (2026-06-23)"). The Barracks chain + TRPS cargo come
> back; backlog #85 (remove Barracks) is voided. The *industry-chain
> simplification* (single Munitions Works, no Food/Petrol/Weps/Ammo
> tree) still stands unless the restoration block says otherwise.

Mid-flight scope cut. Earlier roadmap envisioned five stages
(S1 territory, S2 two-player+AI, S3 custom industry chain, S4
dual-cargo consumption, S5 polish). After settling combat
mechanics in detail during the 2026-06 planning session the
user concluded that vanilla cargo familiarity already supports
"exciting gameplay that is easy to pick up", and the custom
industry chain + dual-cargo split add complexity without
proportional gain. Stages 3 + 4 dropped. Polish renumbers to
Stage 3 (heading anchors preserved).

#### What carries forward

- **§4 core mechanic** rewritten to single-cargo. `MATE` is the
  one front-line cargo; deliveries simultaneously top up
  stockpile AND fuel that month's offensive pulse. No separate
  Troops cargo. No Munitions Works chain. No Barracks.
- **§11 Outpost territory radius formula** stays:
  `defensive_component + offensive_component + altitude_level`,
  but both components read off the single MATE flow.
  `defensive_component` = `f(stockpile)` per existing formula.
  `offensive_component` = `f(MATE delivered this month)` —
  same shape as the existing offensive formula, just sourced
  from MATE instead of a separate Troops cargo.
- **§S2 Stage 2 territory + combat locks** (the big block
  immediately above this sub-section) all stay. M2 hold-until-
  claimed, pulse formula, sweep, foreign-Outpost fine, audit
  row, monthly sequence — all unchanged.

#### What is deferred to Stage 3 (polish)

- **Targeting modes UI.** §11:728-742 Story-Page-based mode
  picker is deferred. Stage 2 v1 every Outpost (player and AI)
  fires at the **nearest eligible enemy Outpost within range
  40** automatically. `specific`, `furthest`, `newest`,
  `distributed` and the tile-pick UI all wait for polish.
- **Outpost size tiers.** §11:773-784 Small + Large variants.
  **MOVED into Stage 2 sub-stage 2.6 on 2026-06-24 (opt D)** — no
  longer deferred. Stage 2 early v1 ships Medium 3×3; 2.6 adds
  Small + Large before the AI / rename boundary.
- **AI sign write-back** (`AI_INTENT|...`) for mode change.
  Deferred. v1 AI Outposts permanently `nearest`.
- **News fan-out beyond vanilla.** Deferred — vanilla news
  only in Stage 2 v1.

#### What is permanently dropped

- **Custom industry chain (old §7 / S3).** Food, Petrol, Weps,
  Ammo, Munitions Works, supplier hierarchy — DROPPED.
  Section §7 retained as deprecation reference only.
- **Dual-cargo consumption model (old §8 / S4).** Materiel
  stockpile + Troops throughput as separate cargoes — DROPPED.
  Section §8 retained as deprecation reference only.
- **Barracks industry.** Was the Troops producer in the dropped
  chain. Gone.

#### Status of mid-Stage-1 / Stage 1.x build artefacts

Some Stage 1.x sessions built NewGRF + GS for the dropped
chain (Munitions Works, Barracks, supplier chains) before the
scope cut. These ARE retained in tree for now — they don't
hurt anything, and ripping them out is its own bounded sub-task.
A future cleanup pass should:

- Decide whether to keep `military_supplies_plant` as a generic
  MATE supplier (renamed) or fully remove.
- Remove the Barracks industry definition + sprites (§11
  references to Troops production).
- Update `mod/gs/main.nut` to drop Troops-flow code paths.
- Update NewGRF cargo definitions — keep MATE only; remove
  TRPS.
- Update the welcome-briefing text and Story Page copy
  references to "Troops" / "Materiel + Troops" → just "MATE"
  or just "supplies".

This cleanup is **not on the Stage 2 critical path** — the
single-cargo model can be implemented over the existing
NewGRF + GS by ignoring the TRPS cargo and Barracks where
they appear. File the cleanup as a backlog item.

#### Stage 2 sub-stage plan

See `design/stage2_plan.md` for the 2.x sub-stage breakdown:
2.0 sandbox, 2.1 cross-co demolition spike, 2.2 territory rules
+ win condition, 2.3 sweep + vehicle handling, 2.4 QMTR fork,
2.5 GS→AI sign channel (read-only), 2.6 battle-strategy
skeleton, 2.7 AI utility function, 2.8 soak + exit.

> **STAGE SPLIT 2026-06-21 (see §3).** Sub-stages **2.0–2.3**
> remain Stage 2 (mechanics, human-tested; exit on human
> playtest). Sub-stages **2.4–2.8** (QMTR fork, sign channel,
> battle-strategy skeleton, utility function, soak) move to the
> new **Stage 3 (AI)**. The numbering above is retained for
> traceability against `stage2_plan.md`; a planning session
> should re-file 2.4–2.8 as Stage 3 task files when AI work
> begins. This concept note does not rewrite `stage2_plan.md`.

### Quartermaster rename + BaNaNaS distribution (LOCKED 2026-06-21)

The mod is renamed Warworks → **Quartermaster**, executed as a
discrete step at the **Stage 2 → Stage 3 boundary** (after the
two-player mechanics are human-validated, before Stage 3 AI work
begins). Doing it before Stage 3 means the AI is built against
the already-renamed GS/GRF (no later reference churn).

- **One BaNaNaS lineage, renamed — not a fork.** Stage 1.13
  "Warworks" is live on BaNaNaS (single-player). BaNaNaS content
  cannot be author-deleted (permanent for save/server
  determinism). So rather than publish a second listing, the
  EXISTING lineage is renamed on the next upload — BaNaNaS lets
  you edit the display name per version while keeping the opaque
  unique key. One evolving product, Warworks → Quartermaster; the
  single-player experience lives inside it via `decay`/M1 mode
  (§S2-0).
- **Keep opaque keys (lineage continuity):** GRF grfid
  `JP\01\01`; GS `GetShortName()` = `OPGS` (players never see it;
  BaNaNaS keys on it). Reversal of the brief "new grfid for a
  separate product" idea — single lineage wins.
- **Rename displays (player-visible):** GRF `STR_GRF_NAME` →
  `QuartermasterGRF`, file `warworks.nml`/`.grf` →
  `quartermaster.*`; GS `GetName()` + code class `OutpostGS` →
  `QuartermasterGS`; AI already `QuartermasterAI` / `QMTR` (fresh
  — no 1.13 listing, Stage 1 had no AI). Display style is the
  no-space form, matching the existing AI.
- **Save-compat:** changing GS `GetName()` severs old-save → GS
  auto-upgrade (documented OTTD script-ID bug), but no
  long-lived saves to preserve, so accepted. GRF grfid kept →
  old GRF saves load fine.
- **First two-player BaNaNaS upload happens at or after this
  rename** — the rename always PRECEDES any two-player publish
  (hard constraint; the old name is permanent once re-published).
- **Cost:** coordinated reference sweep (CLAUDE.md, soak-rig.md,
  Windmill, sync scripts, build scripts) + regenerating soak
  replay `.sav` fixtures (they embed the GS short name). Must
  land between soak runs, never mid-match.
- Sources: wiki Script Identification, bananas.openttd.org.

### Dual-cargo restoration (2026-06-23)

Reverses the single-cargo collapse of §4 (2026-06-04). User
directive: "Troops are DEFINITELY supposed to be in the mod at
this stage. Critical for combat mechanics." Restores the ORIGINAL
two-cargo combat model. Authoritative over §4 + §S2-3 wherever
they say "single cargo" / "MATE drives everything".

> **HARD LOCK — dual cargo is committed absolutely (2026-06-25).**
> User: "Dual cargo I am committed to absolutely. Lock it in."
> This is NOT provisional and NOT to be re-collapsed to single
> cargo. The single-cargo model (§4 2026-06-04) is permanently
> dead. Any future doc/code that re-reads one cargo for both
> defence and offence is a regression to be fixed, not a design
> option. Materiel defends, Troops project — full stop.
>
> **Third cargo incoming — Shells (artillery train, Stage 4).**
> The rail-mounted artillery train (§9 / §13 /
> `design/concept.artillerytrain.md`) fires using its own
> dedicated **Shells** cargo — a separate offensive munition from
> Troops, produced via the artillery train's own (deeper) supply
> chain. So the cargo model is **two front-line cargoes baseline
> (Materiel + Troops) + a third (Shells) added with the Stage-4
> artillery superweapon.** Shells do NOT feed the normal Outpost
> pulse — they are the artillery train's ammunition only. Shell
> chain detail is canonical in `concept.artillerytrain.md`; noted
> here so the cargo model is complete. Not a Stage 2/3 concern.

- **D-1. Two front-line cargoes.**
  - **Materiel (`MATE`)** — stockpiled, capped per Outpost,
    drained by incoming enemy pulses (+ the §11:99 passive
    monthly decrement). **Defends** — feeds the radius
    `defensive_component`.
  - **Troops (`TRPS`)** — unstockpiled, consumed monthly. Sum
    delivered to an Outpost during the month fires that Outpost's
    end-of-month **offensive pulse**; excess wasted. **Projects**
    — feeds the radius `offensive_component` AND sets pulse
    magnitude.
- **D-2. Sourcing = Barracks chain (option A, 2026-06-23).**
  - **Barracks** industry (already defined in
    `mod/newgrf/warworks.nml`): inputs **Materiel + Passengers**,
    output **Troops**. Both inputs required (no Passengers → no
    Troops; no Materiel → no Troops).
  - Towns become a war input via Passengers — carries the
    intended moral weight (every pulse built on people moved out
    of a town).
  - **Materiel** sourced as before (Munitions Works / the
    existing supplier).
  - Both cargoes ride any transport mode (rail / road / **ship** —
    see D-8 / air).
- **D-3. Pulse formula (amends §S2-3).** Offensive input is
  **Troops delivered this month** (not MATE). The drained
  stockpile is the target's **Materiel**. Formula shape, cap,
  `T_alloc` distribution, range-40, Chebyshev distance — all
  unchanged; substitute Troops for the offensive input:
  ```
  damage = min(int(Troops_alloc × 10 / d), Troops_alloc / 2)
  ```
  drained from target Materiel. Eligibility: target **Materiel
  stockpile > 0**. The §S2-3a `SetProductionLevel`-signalled
  NewGRF drain mechanism is unchanged — it drains the Outpost's
  **Materiel** acceptance.
- **D-4. Radius formula (restores §11 original).**
  `radius = defensive_component(Materiel stockpile) +
  offensive_component(Troops delivered) + altitude_level`. The
  single-cargo collapse that made both components read one cargo
  is undone; each component reads its own cargo again.
- **D-5. Asset state — mostly already in tree.** `TRPS` cargo +
  the Barracks industry survive in `warworks.nml` (the #85
  removal was never executed). Restoration is un-collapsing GS
  logic, not new NewGRF from scratch. **Backlog #85 (remove
  Barracks/Munitions) is VOID. Backlog #84 (strip Materiel/Troops
  refs) is VOID / inverted** — those refs are correct again.
- **D-6. Stage 3 AI impact — DIRECTION LOCKED 2026-06-24 (K2),
  detail deferred.** §6 AI locks (2026-06-18) assume single-cargo
  MATE-first. With two cargoes the AI routes **both** — Materiel
  to defend, Troops to project — plus the Barracks chain (Materiel
  + Passengers → Troops). **Direction = K2** (balanced dual
  frontier-first; co-rank both flows by projected own-tile gain) —
  see the dual-cargo re-lock banner atop §6 "AI implementation
  approach". Three stale locks (#4 allocator, #5 whitelist, #6
  gating) get a detailed dual-cargo parameter pass in the Stage-3
  AI concept session + soak; the rest are cargo-agnostic and
  unaffected. K2 is also mode-sensitive by construction, partially
  self-handling backlog #147.
- **D-7. Barracks conversion ratio — LOCKED 1:1, no knob
  (2026-06-24, Stage 2.4).** 1 Materiel + 1 Passengers → 1 Troops,
  hardcoded in the NewGRF produce callback (`produce_barracks`,
  `warworks.nml`). The runtime-tunable `Config.barracks_*` knob
  proposed in stage2.4_tasks A4 was **declined** by the user: a GS
  config value cannot reach a NewGRF compile-time property (§11a)
  and NewGRF params were already rejected (0-at-runtime footgun,
  `warworks.nml` L36-42). 1:1 keeps balancing simple. Tooth-to-tail
  realism (1:3–10) is NOT pursued. Still cosmetic-open: rename
  Passengers → "Personnel" for this chain (deferred, §D-7 original).
- **D-8. Boats carry both cargoes (Stage 2 feature).** Ship
  vehicle types refittable to **Materiel AND Troops**; water
  routes are valid for both supply and troop projection. Pairs
  with water territory demarcation (backlog #148). See
  `design/stage2_plan.md`.
- **D-8a. Water demarcation = sparse company-coloured corner
  flags (LOCKED 2026-06-25, Stage 2.4 playtest).** The original
  buoy plan was dropped: the engine renders buoys neutral grey
  (no company colour) with a large waypoint nametag. The ONLY
  primitive that adopts company livery is a 2CC NewGRF object,
  but objects are solid to ships — a full water perimeter would
  wall the owner's own navy in. Resolution: a 2CC on-water flag
  object (`border_flag_water`) placed ONLY on convex frontier
  CORNERS, leaving straight runs + channels open for ship
  passage. Trade-off accepted: the water border is a dotted line
  of flags, not a solid wall. Build-through is preserved by NOT
  marking the flag irremovable (same as the land flag, whose
  `OBJ_FLAG_IRREMOVABLE` was also removed this stage to fix
  player overbuild — the `OWNER_NONE`+`CannotRemove` clear path
  was blocking construction).
- **D-9. Industry-chain simplification still stands.** The
  single Munitions Works → Materiel model (no Food/Petrol/Weps/
  Ammo tree) is NOT reopened by this. Only the **dual-cargo
  front-line + Barracks-for-Troops** half returns. If the full
  multi-input chain is wanted, that is a separate future call.
- **D-10. M1 decay law (S2-0a) reconciled (2026-06-24).** The
  S2-0a `decayrate = C·R·B/A` law was written single-cargo;
  reconciled to dual-cargo with NO formula change — see the
  "Dual-cargo reconciliation" amendment in §S2-0a. Key results:
  `R` = gross Materiel-equivalent production; `(1−C)·R` = the
  offensive Materiel headroom (Barracks budget); Passengers are a
  separate parallel offence gate; enemy pulses stack above the
  passive baseline. **C default revised 0.6 → 0.5** (clean 50/50
  defence/offence split).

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

- **Schwere Gustav — rail-mounted superweapon. PROMOTED
  2026-06-21 to a scheduled Stage 4 feature** (see §9 "Artillery
  train" + the companion doc `design/concept.artillerytrain.md`,
  which already holds locked feasibility decisions). No longer
  merely "parked" — it has a roadmap slot after Stage 3 (AI). The
  historical 80 cm Schwere Gustav was the largest gun ever fired
  in combat and was rail-mounted. Perfect thematic fit for a
  rail-logistics war game. Original loose seeds (superseded by
  the companion doc's locks where they conflict):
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

- **§S2-5 Phase 5 plane-in-flight wording (raised by 2.3c impl,
  2026-06-22).** The text says an in-flight plane's airport is
  "demolished mid-flight" and vanilla lost-orders fires. Empirically
  the engine REFUSES `RemoveAirport` while any aircraft is bound to the
  airport (even airborne) — err=265. So demolition defers one pass: the
  plane lands, the hangar pre-pass sells it (removing the binding), and
  the next pass clears the airport. Same end-state, one month later. The
  implementation handles this; the question is purely whether to re-word
  §S2-5 Phase 5 in a concept session (footnote already added inline).
  See `design/stage2.3c_notes.md` finding #1.
- **Where does the "intended company count N" come from at match
  start?** Options: GS config setting set via in-game console, baked
  per-map scenario, or encoded in the map seed. Implementation
  detail rather than design question. Punt until mod is being built.
  See backlog #56 (built-in GS parameter editor) for one candidate.
- **Pre-HQ infrastructure gate enforcement (Stage 1.10, 2026-06-01)
  — RESOLVED via cash clamp.** Initial decision was the per-Tick
  demolish sweep; reversed the same day as too costly
  (O(map_area) on every pre-HQ Tick). Replaced with the £50k
  starter cash + £1M HQ-placement reward + £500k Outpost model
  (see L6 above). Result: the player physically cannot afford
  meaningful infrastructure or any Outpost until the HQ is
  placed; once placed, the budget unlocks. No map scan, no
  demolish noise.

- **Barracks conversion ratio (Troops production).** Inputs LOCKED
  as Materiel + Passengers (§11). Open: the conversion ratio —
  how many units of each input per Troops output. Candidate: align
  to real-world troops-to-support-personnel ("tooth-to-tail") ratio
  (~1 combat : 3–10 support in modern armies). Also open: whether
  Passengers is renamed to "Personnel" for this chain. Resolve
  before Stage 4.

- **~~Overrun Outpost fate.~~ RESOLVED 2026-06-18** — see §6
  "Overrun-Outpost fate" lock. Conqueror captures and can use
  it; logical ownership transfers when center tile flips to
  another company; wrong-owner deliveries dropped on arrival;
  shadow-ownership in GS state, published via OUTPOST2 sign
  channel; footprint still blocks placement (engine-level).

- **GS-data exposure for QuartermasterAI (OPEN) — moved to
  `design/ai_concept.md` §2.** Six sub-questions (a)–(f) on what the
  GS must publish so the AI can act on the 14 strategy-layer locks:
  (a) tile-ownership map mechanism, (b) radius-formula home, (c)
  enemy-pressure visibility, (d) global tile-share sign, (e) sign
  schema versioning, (f) mod economic-rule exposure. Lock in a
  concept session before the Stage 3 sign-channel task spec. Opener
  prompt lives in `ai_concept.md` §2.

- **`undefended_tile = "decay"` follow-ups (2026-06-19).** S2-0
  lock in. Resolution status:
  1. **Pulse mechanic (§S2-3) under `decay`. RESOLVED P1** — see
     §S2-0 "Pulse mechanic under decay" lock. Pulses run both
     modes, same formula; decay cascade is a feature.
  2. **Foreign-Outpost fine (§S2-7) under `decay`. RESOLVED F1** —
     see §S2-0 unchanged-list, §S2-7 entry. Event-time read is
     mode-agnostic; fine fires on trespass-at-funding in both
     modes, just less often under decay (emergent).
  3. **QMTR siting + allocator under `decay`. DEFERRED Q3c** —
     backlog #147. Ship decay AI persist-tuned; tune after first
     decay soak. Q3a (per-mode allocator) vs Q3b (accept degraded)
     decided on soak evidence, not pre-tuned.

- **Quartermaster rename — RESOLVED + LOCKED 2026-06-21.** See
  §11 "Quartermaster rename + BaNaNaS distribution". Scheme +
  timing (Stage 2 → Stage 3 boundary) locked. No longer open.

