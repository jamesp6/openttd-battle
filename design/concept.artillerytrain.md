# Concept — Rail-Mounted Artillery ("Artillery Train")

> Feature concept doc. Captures locked feasibility-study decisions for
> a generic rail-mounted heavy artillery unit (Schwere Gustav as
> inspiration, not as historical recreation). Open questions stay at
> bottom under "Open questions" rather than littering the body.
>
> Companion to `design/concept.md`. References the existing Outpost
> mechanic from §4 of that doc. This feature does not replace the
> core territory loop — it sits on top as a stalemate-breaker.

## 1. One-line pitch

A very powerful, mod-only rail-mounted artillery unit that exists to
break stalemates. Slow, geometrically constrained, logistically
demanding. Player invests heavily in track and supply, gets a window
of devastating ranged effect, then becomes a high-value target.

## 2. Scope (LOCKED)

- **Strictly mod-only.** NewGRF + Game Script. No C++ patches. This
  aligns with the binding project scope in `design/concept.md` §11.
- **Generic, not historical.** "Schwere Gustav" is design
  inspiration; the in-game unit is a generic siege artillery train,
  reskinnable.
- **Stalemate-breaker, not a core unit.** Expensive, situational,
  not the default offensive tool.

## 3. Movement constraint (LOCKED in shape, open in tuning)

The artillery train should strongly prefer **straight, level track**.
A hard "refuses to enter curved/sloped tile" prohibition requires
C++ patching of pathfinding or tile-entry validation — out of scope.
Mod-only mechanism:

- **Curve speed multiplier set to near-zero.** OpenTTD already slows
  trains through curves; NewGRF can set this per engine. Tune it so
  the artillery crawls through any curve at ~1 km/h — technically
  possible, practically useless.
- **High weight + low tractive effort on slopes.** Existing engine
  slope penalty already bites heavy/low-TE trains. Tune so any slope
  stalls the artillery outright.
- **Net effect.** Player must lay straight, level rail to deploy the
  gun anywhere useful. Curves and slopes are not banned, just
  punitive enough to be a planning constraint.

Open: whether bridges and tunnels count as "level" (they're flat in
the middle but sloped at the approaches). To resolve later.

## 4. Ammo & reload model (LOCKED)

Game Script API cannot write to vehicle cargo on another company's
vehicles. So the design uses the engine's natural cargo mechanics
and lets the GS observe rather than mutate.

- **Custom cargo: Heavy Artillery Shells.** Defined via NewGRF.
- **Shell source: Shell Foundry industry (LOCKED — option A).**
  Dedicated NewGRF industry. Consumes a military-supplies input
  cargo, outputs Heavy Artillery Shells. No baseline free
  production — shells only exist if the player runs the upstream
  supply chain into the plant. Logistics depth is required, not
  optional. **Input cargo: the same Supplies cargo that feeds
  frontline Outposts (`concept.md` §4) — LOCKED, option C.** No
  separate artillery economy. Every Supplies train routed to the
  Shell Foundry is one not defending territory. This is the
  core strategic tension: arming the gun directly weakens the
  front. Zero new cargo types.
- **Supply Outpost.** Player-built station serving the Shell
  Foundry. The artillery train loads finished shells here as a
  normal cargo run. Fast loading speed — refill is quick. (Shape
  mirrors the existing `outpost.nml` industry+station pattern.)
- **Firing Position.** Player parks the artillery train on a
  station whose catchment overlaps a **Forward Bunker industry**
  that sinks the shells. NewGRF stations cannot advertise cargo
  acceptance themselves (proof in
  `testing/station_accept_grf/FINDINGS.md`), so a colocated
  accepting industry is mandatory for delivered shells to be
  consumed rather than pile up in the station's waiting list.
- **Forward Bunker = "industry-with-channel" (CANDIDATE, source-
  verified).** Instead of a separate adjacent bunker, shape the
  FP industry with a buildable **channel down the middle** and
  give each industry tile **1/8 shell acceptance**. A station
  needs **8/8 total** to accept (verified: `station_cmd.cpp:652`,
  `amt >= 8`), so it must cover **8 of the 1/8 tiles** — achieved
  by building the station *in the channel*, covering accepting
  tiles on both flanks. This merges Firing Position + Forward
  Bunker into one industry that both forces central placement and
  sinks shells. Same accumulation towns use for passengers.
  Verified facts:
  - Accept threshold = 8/8 (`station_cmd.cpp:652`).
  - Per-tile acceptance floor = 1/8 (property in eighths) → max
    8 tiles forced.
  - Rail station catchment radius = **4, setting-independent**
    (`CA_TRAIN == CA_UNMODIFIED == 4`, `station_type.h:117,120`).
    The `modified_catchment` setting does NOT change rail
    catchment — so this trick is NOT hostage to that setting
    (unlike the `gradual_loading` risk). Good.
  - Residual limit: radius-4 catchment is generous; a station
    placed *adjacent* can still reach 8 tiles unless accepting
    tiles are spread sparsely / footprint is large. Forcing
    strictly "inside" is tunable, not airtight. **GS backstop:**
    GS verifies the firing station actually overlaps the FP
    industry before allowing fires. See §11.
- **Firing == slow unload at the Firing Position.** Engine drains
  cargo from train into FP industry per `loading_speed` cycle.
  Cycle cadence engine-fixed. Each cargo decrement → muzzle flash
  (NewGRF) + GS damage (CargoMonitor delta).
- **Rate of fire & capacity — source-verified (LOCKED, revised
  2026-06-17).**
  - **Drain is parallel per articulated part** (verified
    `economy.cpp:1655, 1664, 1293-1296`). Each part with
    `cargo_cap > 0` transfers up to its own `load_amount` per
    cycle. Forces single-capacity-wagon design to control rate.
  - **Single-source path (B locked).** ONE numbered wagon (the
    first wagon, capacity 40 shells, `load_amount` = 1). All
    other wagons cosmetic: `cargo_cap = 0`, donor boxcar sprite.
  - **Cargo:shell ratio = 1:1.** Direct `cargo_count` → numeral
    mapping on the numbered wagon. Removes ambiguity.
  - **Load cycle = 40 ticks for trains** (`economy.cpp:1845`,
    `gradual_loading_wait_time[VEH_TRAIN]=40`). ≈ 2.5–3s wall
    clock at default game speed.
  - **Result: 1 shell per ~3s.** Beats ≥2s floor.
  - **Capacity = 40 shells.** Total firing window =
    40 × ~3s ≈ **120s per reload**.
  - **Sync automatic.** Train held until cargo=0. First cycle
    = first shot. Last cycle = last shot. Depart per order list.
    No GS↔GRF handshake.
  - **Visual = numeric counter (LOCKED).** Numbered wagon shows
    plain numeral (0..40) overlaid on donor boxcar sprite. See §5.
- **DEPENDENCY / RISK: `gradual_loading` game setting.**
  `loading_speed` only paces transfer when `gradual_loading` is
  ON (default). OFF → train dumps all cargo in 1 tick → all
  damage applied at once → instant nuke + broken animation +
  zero vulnerability window. NewGRF cannot force the setting.
  **Mitigation (LOCKED, path b): GS rate cap.** GS maintains
  per-Forward-Bunker last-fire timestamp. CargoMonitor delta
  delivers N shells → queue them, apply 1 per 2s real time
  regardless. `loading_speed` drives visual + GRF animation only.
  GS clock is authoritative for damage. Belt and braces — visual
  breaks under `gradual_loading=off` but mechanic stays bounded.
- **GS detects shots via `ScriptCargoMonitor`, not vehicle cargo
  reads (LOCKED).** GS polls delivery-delta of shells into the
  Forward Bunker industry each GS loop. Delta = shells consumed
  = shots fired since last poll. Also yields the delivering
  company (= the attacker). Replaces the earlier "GS reads train
  cargo tick-by-tick" assumption, which had no confirmed API.
- **Range origin = gustav location (LOCKED, mandatory).** Range
  circle centred on the firing train's tile, NOT the Firing
  Position industry tile. Requires GS to locate the specific
  gustav (see §10.4).
- **Consist & capacity (LOCKED, revised 2026-06-17).** Articulated
  chain, 25 parts, ~14 tiles total:
  - Pos 0 — front engine.  2cc TrainsInNML UP 4000 Big Boy,
    unmodified.  Length 8/8.  Drives forward, steam puffs.
  - Pos 1 — tender.  Big Boy tender row.  Length 7/8.
  - Pos 2 — rear engine.  Big Boy engine sprites, flipped via
    `tmpl_loco_flipped` template (direction slots rotated by 4) so
    the cab faces backwards relative to consist motion.  Length 8/8.
    Also steam puffs.
  - Pos 3 — **numbered shell magazine** (1×).  Capacity 40 shells,
    `load_amount = 1` per cycle.  Sprite picks from 41 pre-composited
    PNGs via switch on `cargo_count`.  Visible numeral 0..40 floats
    above the boxcar body in the train owner's company colour
    (PALETTE_CC_FIRST recolour on CC-band pixels in the numeral).
    Length 4/8.  See §5.
  - Pos 4..24 — **cosmetic boxcars** (21×).  2cc TrainsInNML Gen2
    Boxcar Type 1 Armoured donor.  `cargo_cap = 0` — pure decoration.
    Length 4/8 each.
  - Both wagon items hidden from the purchase menu
    (`climates_available: NO_CLIMATE`); they only appear via the
    loco's articulation callback.  This preserves "one magazine,
    capacity 40" — players cannot tack on spares.
  - Total length: 8 + 7 + 8 + 22×4 = 111/8 = **13.875 tiles**.
  - Total capacity: 40 shells (from the single numbered wagon).
  - Bundled assets:
    - `sprites/big_boy_loco.png` — loco, unmodified.
    - `sprites/loco_purchase.png` — derivative purchase thumbnail
      with American flag + trailing detail painted out (GPL v2).
    - `sprites/shell_boxcar.png` — cosmetic + numbered wagon donor.
    - `sprites/numbered_wagon_NN.png` × 41 — pre-composited boxcar
      + numeral.
    - `sprites/numeral_NN.png` × 41 — source numerals (build input).
  - Concept §4's earlier "11 flat wagons w/ crates, 33 shells total"
    plan is superseded.
- **Shells shown 1:1 (LOCKED, revised 2026-06-17).** The single
  numbered wagon renders its own `cargo_count` 0..40 as a floating
  numeral overlay (concept §5).  Cosmetic wagons have no state.
  Depletes live during firing (slow unload, §4 above), so shells
  visibly vanish
  shot by shot.
- **Reload loop.** Drive empty back to a Supply Outpost; engine
  loads to capacity; return to a Firing Position.

Consequence: the artillery train alternates between two visible
states — full (outbound, dangerous) and empty (returning,
vulnerable). Intermediate "3 of 5 fired" states are visible *while
parked at the Firing Position*, because cargo is draining live there.

## 5. Visible ammo state on the vehicle (LOCKED, revised 2026-06-17)

Single capacity wagon (the first wagon) displays remaining shell
count as **plain numeral 0..40** painted on side. Other wagons
purely decorative (donor boxcar sprites, no state).

- **Mechanism (LOCKED, billboard overlay).** NML spritelayout on
  the numbered wagon = 2 layers:
  - Layer 1: donor boxcar sprite (always shown, single state,
    no modification).
  - Layer 2: floating numeral overlay, picked by switch on the
    wagon's `cargo_count` (1:1 with shells per §4). 41 distinct
    numeral PNGs (0..40). Big, blocky, legible — not beautiful.
- **Billboard style.** Single xoffset/yoffset positions numeral
  above the wagon top. Same sprite seen from every viewing
  angle — no per-angle painting. Numeral is a visual readout,
  not boxcar livery.
- **Company-colour recolour (LOCKED).** Numeral PNGs painted in
  CC palette band (indices 198-205). Spritelayout sets
  `recolour_mode: RECOLOUR_REMAP, palette: PALETTE_CC_FIRST +
  owner_colour`. Same pattern as Outpost tower roof
  (`outpost.nml:78-87`). Engine recolours per train owner at
  render time. Friendly = blue (or whatever); enemy =
  contrasting CC. Reads at a glance who is loaded.
- **Direction visibility (LOCKED).** Always shown, all 8 angles.
  No directional gating. Billboard reads the same from every
  viewpoint.
- **Sprite count: 41 numeral PNGs.** Plus 8 muzzle-flash
  sprites for the gun (§6). All other parts donor-sourced.
- **Live depletion while firing.** `cargo_count` drops 1 per
  load cycle (~3s) → numeral ticks down 40 → 39 → 38 → ... → 0.
- **Zoom limitation (open).** Legibility at 2×/4× zoom-out not
  verified. Numeral big + blocky should survive better than
  side-painted text. Accepted polish-pass item.

## 6. Firing animation (LOCKED, revised 2026-06-17)

Original plan was "create effect vehicle" via CBID_VEHICLE_SPAWN_
VISUAL_EFFECT (steam-puff path). **Killed by source check:**
`vehicle.cpp:2843-2848` ShowVisualEffect early-returns when train
enters a station to stop. Movement-coupled spawn path is
unavailable while parked unloading. No effect-vehicle spawn from
the train while firing.

**Locked path: sprite swap on vehicle variable 0x10
(`load_unload_ticks`).** Verified `newgrf_engine.cpp:776-789` —
when `current_order == OT_LOADING`, var 0x10 exposes
`load_unload_ticks` live to NewGRF. Counter runs 40→0→reset.

- **Trigger.** GRF spritelayout switch reads var 0x10. When
  `var10 == 39` (just-reset post-transfer tick) → render "muzzle
  flash + recoil" sprite. Else → render normal sprite.
- **Result.** 1-tick flash per 40-tick cycle = ~1 flash per ~3s.
  Perfect sync with shell decrement (same counter drives both).
- **Cost.** +1 sprite state on the gun-bearing engine part × 8
  angles = 8 extra sprites.
- **GS role: none.** Pure engine-state-driven sprite swap. GS
  and NewGRF stay decoupled.

**Optional future enhancement (not locked):** industry-side
animation on the Forward Bunker via
`IndustryAnimationTrigger::CargoReceived` to add smoke plume
particles offset to gun barrel position. Industry animation
path is NOT movement-gated and can spawn effect vehicles. Defer
until base path proven in-game.

## 7. GS responsibilities (LOCKED at the interface level)

- Identify artillery trains by engine type ID.
- Per tick (or per relevant event): read cargo amount on each
  artillery train; if it has decreased since last observation
  and the train is parked at a Firing Position, treat the
  decrease as N shots fired.
- Apply per-shot world effects (TBD — see Open questions §10).
- Maintain a per-train log if needed for news / story pages /
  scoring.
- Never write to vehicle state. All writes are GS-internal
  bookkeeping or world-side (news, signs, story pages,
  GS-owned cargo flows).

## 8. NewGRF responsibilities (LOCKED at the interface level)

- Define the artillery train engine, with: very low curve speed
  multiplier, very high weight, very low slope tractive effort,
  very low `loading_speed` for shell cargo, cargo capacity of N
  shells.
- Define the "Heavy Artillery Shells" cargo type.
- Define the Supply Outpost station (produces shells, paired with
  a producing industry — see `outpost.nml` for the existing pattern).
- Define the Firing Position station tile (parking + visual gun).
- Define the **Forward Bunker** industry, accepts shells, no
  output. Placed adjacent to the Firing Position by the player (or
  later, by the GS as a UX polish) so the station's catchment
  includes it. The bunker is the actual cargo sink.
- Per-shell-remaining sprite variants for the artillery train.
- Effect-vehicle spawn callback for muzzle flash + smoke,
  triggered during unload-at-Firing-Position.

## 9. Player-facing loop

1. Build a Supply Outpost somewhere safe and connected to your
   shell-producing industry chain (industry chain TBD).
2. Build a Firing Position within range of the target area.
3. Lay straight, level rail between them.
4. Purchase artillery train at a depot; load at the Supply
   Outpost; drive to the Firing Position.
5. While parked at the Firing Position, train fires slowly,
   shell by shell, with visible animation and visible depletion.
6. Once empty, drive back to the Supply Outpost to reload.
7. Reposition Firing Position over time as the front moves —
   each new Firing Position is a fresh capital investment.

## 10. Targeting & counter-play (LOCKED in shape)

Three targeting modes considered. All are GS-mediated; none require
engine writes on other-company assets.

### 10.1 Mode 1 — Auto-target enemy Outpost (LOCKED, easiest to implement)

**This is the primary firing mode and the easiest to ship.**

- Range: from the **gustav's tile** (LOCKED origin). Distance
  **40–60 tiles, expect tinkering** (was 30; revised up). Settle
  in playtest.
- Target selection: among enemy Outposts within range, pick the one
  with the largest current Defense stockpile.
- Effect per shot: `defense_stockpile *= 0.25` on the targeted
  Outpost (75% damage; tuning value).
- Implementation: pure GS arithmetic on the GS-tracked Defense
  layer (`concept.md` §4). No engine writes needed. Read Outpost
  positions and stockpiles, compute, apply.
- Why easiest: every input is already in the GS's hands (Outpost
  list, stockpile values, train positions). The "damage" is a
  single integer assignment in a Squirrel table.

### 10.2 Mode 2 — Random terrain shelling (LOCKED in shape)

- Pick a random tile inside enemy-owned territory within range,
  expand to a 2×2 area.
- Effect: apply pressure to the territory layer (`concept.md` §4)
  on those tiles. Optional cosmetic: place a NewGRF "crater"
  object on the tile for visual residue.
- Hard limit: the GS cannot bulldoze enemy-owned track, road,
  station, or industry tiles. Physical infrastructure destruction
  is out of scope. The damage is bookkeeping on the territory
  layer, not engine-side destruction.

### 10.3 Mode 3 — Counter-play (how the Gustav itself is attacked)

GS cannot directly destroy another company's vehicle. So
"destruction" of the Gustav is soft: GS-bookkept hit points,
followed by a refuse-to-fire flag and a wrecked-sprite swap.

Three independent counter-play routes:

- **Counter-battery fire.** Opposing player builds their own
  Gustav. A Gustav firing within range of an enemy Gustav applies
  a hidden HP tally on the enemy gun in addition to its Outpost
  hit. When HP hits zero the GS refuses future fires from the
  wrecked gun, swaps to a wrecked sprite variant, posts a news
  item, and the player must sell the wreck manually.
- **Supply interdiction.** The Gustav can't fire if its Supply
  Outpost stockpile is empty or unreachable. The existing
  territory-pressure system can target the Supply Outpost and
  starve the gun. No new mechanic needed.
- **Forward Bunker destruction.** If the bunker industry at the
  Firing Position is closed (by sustained pressure / GS action),
  shells delivered there are no longer consumed and the gun stops
  firing. Cleanest "kill the position to kill the gun" route.

**Recommendation:** baseline counter-play is supply interdiction +
Forward Bunker destruction (both reuse the existing territory
layer at zero new-mechanic cost). Counter-battery is a flavour
add-on if two players both build Gustavs and worth the engineering.

### 10.4 Finding the firing gustav (LOCKED in shape)

Range origin = gustav tile (§4), so GS must resolve which
physical train fired. Pipeline:

1. `ScriptCargoMonitor` delta on the Forward Bunker → shells
   consumed + delivering company = attacker.
2. Enumerate attacker's vehicles, filter engine == artillery
   engine ID, located at the one station serving this Firing
   Position, state == unloading.
3. That train's tile = range origin. Compute targets, fire.

Two exploit/ambiguity classes and their fixes:

- **P1 — two stations feed one Firing Position.** Two gustavs
  in different stations whose catchments both reach the same
  Forward Bunker. CargoMonitor can't split them; far-apart guns
  give different range circles. **Fix — Constraint A (LOCKED):**
  each Firing Position served by exactly one delivering station.
  Small bunker catchment + GS rejects a second station landing
  in an existing Firing Position's catchment.
- **P2 — one station feeds two Firing Positions.** One gun whose
  catchment overlaps two bunkers. **Fix — Constraint B (LOCKED):**
  enforce minimum spacing between Firing Positions, greater than
  station catchment radius.
- **Harmless, not solved:** two gustavs queued at the *same*
  station feeding one bunker. Co-located → near-identical range
  circle → GS picks either, result identical.

### 10.5 Exploitation surface (OPEN — must be designed against)

Range-origin-at-gustav invites geometry gaming. Known vectors,
to be closed before implementation:

- **Station spread.** Player builds a very long station and parks
  the gun at the far tile to push the range circle deep into
  enemy land. Mitigation candidates: range measured from the
  Forward Bunker tile for the *cutoff test* but gustav tile for
  *effect origin*; or cap station length for Firing Positions; or
  measure from station centre.
- **Multi-vehicle relay.** Player chains several gustavs / dummy
  vehicles to extend or stack effective range or rate of fire.
  Mitigation candidates: one-gun-per-Firing-Position hard rule;
  GS counts at most one shot-source per bunker per poll
  regardless of vehicle count.
- **Catchment abuse.** Oversized or oddly-shaped station catchment
  reaching a bunker from unintended tiles. Tied to Constraint A;
  needs the bunker catchment deliberately tiny.
- **Wandering origin.** Gun nudged tile-by-tile between polls to
  sweep a wide area from one Firing Position. Mitigation
  candidates: lock range origin to the tile the gun occupied at
  unload-start; require the gun stationary N ticks before a shot
  counts.

These are design problems, not feasibility blockers, but the
ruleset must pin each one down explicitly. Treated as a required
pre-implementation design pass, not playtest tuning.

## 11. Open questions

- **API verification (blocking).** Two unconfirmed APIs gate the
  whole §10.4 pipeline: (1) GS cross-company vehicle enumeration —
  can a GS list the *attacker's* vehicles, not just its own? (2)
  GS read of vehicle state granularity — is "unloading at station"
  distinguishable via `GetState`/`GetLocation`? Also confirm
  `ScriptCargoMonitor` instance cap and per-industry keying.
  Verify against `script_vehicle.hpp` / `script_cargomonitor.hpp`
  before locking the firing mechanism.
- **`gradual_loading` dependency (RESOLVED 2026-06-16).** GS
  rate-cap path locked (§4). GS clock authoritative, 1 shell / 2s
  cap on damage application. `loading_speed=10` drives visual
  only. Visual breaks under `gradual_loading=off` but mechanic
  bounded. Confirm GS can read the setting (for optional warning).
- **Fire-rate verification.**
  1. **Drain order across articulated parts (RESOLVED 2026-06-17).**
     PARALLEL, per-part, simultaneous. `economy.cpp:1655` iterates
     consist; `GetLoadAmount(v)` reads each part's own engine spec
     (`economy.cpp:1664, 1293-1296`). Every part with cargo
     capacity transfers up to its own `load_amount` per cycle.
     Implication: 11 wagons × load_amount=10 = 110 cargo/cycle =
     too fast. Forced choice (see §4 config sub-options A/B/C).
     Current §4 capacity model needs review.
  2. **Firing animation trigger (RESOLVED 2026-06-17).** Vehicle
     visual-effect path (CBID_VEHICLE_SPAWN_VISUAL_EFFECT) is
     movement-coupled and does NOT fire while parked at station
     (`vehicle.cpp:2843-2848`). Replaced by sprite-swap on
     vehicle var 0x10 (`load_unload_ticks`), verified
     `newgrf_engine.cpp:776-789`. See §6.
  3. **Game tick wall-clock at default speed (blocking).** Was
     74ms in classic TTD; modern OpenTTD may differ. Affects
     "~3s/shot" claim. Check `timer_game_tick.h`.
- **Capacity distribution choice (blocking, was §4 sub-options).**
  Parallel drain forces: (A) distributed 11:1 — all wagons drop
  sprite step in lockstep every N shots; (B) single-source —
  one capacity wagon, others cosmetic; (C) single-source fine —
  one wagon with 34 sprite states, true 1:1 visual. User leans
  B. Pick before §4 capacity lock.
- **Exploitation ruleset (blocking).** §10.5 vectors (station
  spread, multi-vehicle relay, catchment abuse, wandering origin)
  each need an explicit closed rule. Required design pass before
  implementation, not playtest tuning.
- **Mode 1 tuning.** Range 40–60 tiles (expect tinkering) and
  75% damage are placeholders. Settle once playtested.
- **Costs (LOCKED placeholder).** Artillery train purchase
  **0.5M**, Shell Foundry fund cost **0.5M**. Running cost TBD.
- **Firing Position appearance.** Lean: **radar dish object from
  AuzObjectsMilitary** as the visual marker. Confirm license
  allows reuse; confirm object set (decorative) vs needs
  re-implementing as the FP industry/station sprite.
- **Industry-with-channel tuning (OPEN).** Per §4 the FP is one
  industry with a buildable channel + 1/8-per-tile acceptance,
  forcing central station placement. Source-verified feasible
  (threshold 8, rail catchment radius 4 setting-independent).
  Residual: radius-4 catchment is generous → must size the
  footprint / spread accepting tiles so adjacent placement falls
  short of 8/8. Prototype the geometry. **GS backstop required:**
  GS confirms the firing station overlaps the FP industry before
  allowing fires — don't trust acceptance geometry alone.
- **Mode interaction.** Do modes 1 and 2 fire on the same shot,
  alternate, or is mode 2 a separate firing setting? Default
  assumption: Mode 1 always; Mode 2 is a flavour effect applied
  to "wasted" shots (no enemy Outpost in range).
- **Range decay.** Flat 30-tile cutoff or distance-based falloff?
- **Counter-battery balance.** If Mode 3 counter-battery ships,
  how many shots to destroy an enemy Gustav? Should it require
  the attacker to choose between Outpost damage and counter-fire?
- **Cost (consolidated).** Artillery train 0.5M, Shell Foundry
  0.5M (both LOCKED placeholder); running cost TBD.
- **Availability.** One per company? Unlocked at a date / tech
  level / score? Always available?
- **Bridge / tunnel handling.** Do they count as "level" enough
  for the artillery train, or do their sloped approaches stall
  it like any other slope?
- **Interrupted unload.** If the player gives a stop / depart
  order mid-fire, what happens? Does the partially-unloaded
  shell count? Does it reset?
- **Multi-company.** Can two companies own artillery trains
  simultaneously? Multiplayer desync risk — all firing logic is
  GS-side, so should be deterministic, but verify.
- **Relationship to existing Outpost.** Is the Firing Position +
  Forward Bunker pair a new construct, or a special variant of the
  existing Outpost from `concept.md` §4? Likely distinct, but to
  confirm. (Note: the Forward Bunker and the existing Outpost are
  similar in shape — both are player-funded industries that accept
  a single cargo and produce nothing — so the bunker could
  realistically be implemented as an `outpost.nml`-style sibling.)
- **Shell Foundry conversion ratio.** LOCKED at **100 Supplies
  : 1 shell** (placeholder, tweak in playtest). Heavy front cost
  per shell by design.
- **Foundry placement.** LOCKED: **player-funded**, base fund cost
  **0.5M**. Restricted to **player's
  own territory, solid ground**. No distance limit, no per-town
  cap. Sibling of the `outpost.nml` industry pattern.
- **Animation budget.** How elaborate is the firing visual?
  Single flash + smoke, or recoil + ejected casing + dust?
  Tuning knob, low priority.

## 12. Graphics & sprite sourcing (LOCKED — revised 2026-06-14)

**Decision: defer all custom graphics work to the very end of the
project.** Implement the artillery mechanic against donor sprites
unmodified. Visual fidelity is a polish pass after gameplay locks.

### 12.1 Locked donors (placeholders for implementation)

- **Loco** = **NARS2 Big Boy**, unmodified. 1941, ~40 m
  silhouette already reads as "long heavy steam engine". GPL,
  ships on BaNaNaS. Zero sprite work.
- **Shell wagon** = **Toyland battery wagon**, unmodified for
  the first pass. Cylinder-on-flatbed silhouette reads as a
  payload. OpenGFX GPLv2. One sprite state (no shell-count
  variants) until the graphics pass.
- **Gun visual** = **none.** The gun is conceptual + behavioural:
  named "Artillery Train", muzzle-flash effect-vehicle spawned at
  the loco tile during unload (§6), GS news + range mechanics
  (§10). No permanent gun geometry. Players read the artillery
  identity from the consist + UI + fire effect, not from a barrel
  sprite.

### 12.2 What was killed and why

The previous §12 (locked 2026-05-25) committed to a bespoke
Schwerer Gustav render pipeline (Milo Schnack CC-BY mesh → Blender
→ 8-angle render → DOS palette → 56 new sprites). A
later attempt (2026-06-14) explored overlay-on-Big-Boy to skip
the 3D pipeline; both the proof-of-concept sketches and the
realisation that "modify Big Boy sprites" required NARS2 extraction
+ per-angle pixel work convinced the user that **graphics is the
expensive long pole** and should not gate gameplay.

Therefore: gameplay first (commands, GS, supply chain, range,
counter-play, balance), graphics last.

### 12.3 Backlog item

The deferred graphics pass is tracked in the backlog. See the
`artillery-train graphics polish` entry filed 2026-06-14.

### 12.4 Locked sprite budget — numeric counter (revised 2026-06-17, built)

Single numbered wagon shows shell count 0..40 as plain numeral
floating above the boxcar body.  All 8 directions show the
numeral (§5 LOCKED: "Always shown, all 8 angles").  Implementation
is pre-composite (boxcar + numeral baked into one PNG per state)
because nml vehicles don't layer at sprite time — see §5
"Mechanism" note.

| Item | Bespoke PNGs | Encoded sprites | Notes |
|---|---|---|---|
| Loco (Big Boy donor) | 0 | 0 | 2cc TrainsInNML UP 4000 Big Boy, unmodified.  `sprites/big_boy_loco.png`. |
| Loco purchase thumbnail | 1 | 1 | `sprites/loco_purchase.png`.  Derivative of donor's purchase strip with American flag + trailing detail painted out. |
| Cosmetic boxcar | 0 | 8 | 2cc TrainsInNML Gen2 Boxcar Type 1 Armoured donor, unmodified.  `sprites/shell_boxcar.png`.  Used 21× per consist. |
| Numeral source digits | 41 | — | `sprites/numeral_NN.png` (16×14, CC palette band).  Build input only; not referenced from nml. |
| **Numbered wagon composites** | **41** | **328** | `sprites/numbered_wagon_NN.png` (176×42 each).  Boxcar cells + numeral billboard at top.  Each PNG = 1 spriteset of 8 direction cells. |
| Muzzle flash sprite (§6) | 0 | 0 | Deferred; not yet built. |
| **Total bespoke shipped** | **42** | **329** | Big Boy + Boxcar donors (0 bespoke) account for the rest. |

Build pipeline: `sprites/_build_numerals.py` produces the 41 source
digits; `sprites/_build_numbered_wagons.py` composites each onto
the boxcar cells.  Both scripts are idempotent and palette-correct
(they lift the donor's DOS palette so the result indexes cleanly
under nmlc).

Pre-composite is the chosen path because nml `FEAT_TRAINS` items
don't expose a runtime layering primitive analogous to industry
`spritelayout`.  The §5 LOCKED line "NML spritelayout on the
numbered wagon = 2 layers" reads idiomatically — what shipped is
two pre-composited layers per state, not two runtime-layered
sprites.  Functionally identical from the player's view.

### 12.5 If/when further graphics work resumes — open options

These remain available but are not locked. Decide at polish time:

1. **Custom gun segments** (original §12.2 plan, Schwerer Gustav
   mesh, ~24 sprites).
2. **Big Boy palette swap to military grey** (8 sprites, minimal).
3. **Effect-vehicle polish for industry-side smoke** (Forward
   Bunker cargo-received animation, §6 optional enhancement).
4. **Donor boxcar selection.** Pick which BaNaNaS train set
   provides the boxcar base sprite. Candidates: NARS2 (same set
   as Big Boy, era-matched), 2cc TrainsInNML, UKRS2. Licence
   check first.

Donor licence audit (GPL / CC, no NC) is a prerequisite for any
of the above. Sources surveyed previously:
- BaNaNaS Military Items — https://bananas.openttd.org/package/newgrf/41440101
- NUTS — https://dev.openttdcoop.org/projects/nuts
- HEQS — https://bananas.openttd.org/package/newgrf/41501202
- grfcrawler Trains/Wagons — https://grfcrawler.tt-forums.net/index.php?do=list&cid=101
- Schwerer Gustav mesh (Milo Schnack, CC-BY) — https://sketchfab.com/3d-models/schwerer-gustav-railway-gun-26f996707da64e09802469dc6fa46b90
- Rejected: CadNav K5 (non-commercial licence)
