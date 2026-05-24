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
- **Firing Position.** Distinct player-built station type
  (NewGRF-defined) **paired with an adjacent Forward Bunker
  industry** that actually sinks the shells. The station is the
  parking tile + visual gun emplacement; the bunker is the cargo
  consumer. The pairing is forced by the engine: NewGRF stations
  cannot advertise cargo acceptance themselves (proof in
  `testing/station_accept_grf/FINDINGS.md`), so a colocated
  accepting industry is the only way for delivered shells to be
  consumed rather than piling up in the station's waiting list. The
  artillery train must be parked at the Firing Position station to
  fire.
- **Firing == slow unload at the Firing Position.** `loading_speed`
  on the artillery train is set very low for this cargo (e.g. one
  shell per N ticks). On arrival at a Firing Position, the engine
  begins draining shells from the train into the station stockpile,
  one at a time, over real game time. Each unloaded shell is one
  shot.
- **Rate of fire is `loading_speed`.** Tuning knob for balance.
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
- **Reload loop.** Drive empty back to a Supply Outpost; engine
  loads to capacity; return to a Firing Position.

Consequence: the artillery train alternates between two visible
states — full (outbound, dangerous) and empty (returning,
vulnerable). Intermediate "3 of 5 fired" states are visible *while
parked at the Firing Position*, because cargo is draining live there.

## 5. Visible ammo state on the vehicle (LOCKED in shape)

NewGRF can read cargo amount on the vehicle and pick sprites
accordingly. Combined with the slow-unload firing model in §4:

- **Per-shell sprite swap.** NewGRF defines distinct sprites for
  N, N-1, N-2, … 0 shells. Player sees the train visibly deplete
  while parked at a Firing Position.
- **No mid-track visible firing.** The train cannot fire while
  moving; it must be parked at a Firing Position. Visual state
  while in transit is "however much you had when you left the
  last station."

## 6. Firing animation (LOCKED, mandatory)

The gun must visibly fire. Mechanism: the same "create effect
vehicle" NewGRF callback that steam locomotives use to puff smoke.

- **Trigger condition.** Vehicle is stationary at a Firing
  Position AND currently unloading shell cargo (i.e. mid-fire).
- **Effect spawned.** Muzzle flash + smoke effect vehicle at the
  barrel tip, per shot. Possibly multiple effect entities for
  recoil dust, ejected casing, etc.
- **GS role in animation: none.** Animation is purely
  engine-side, triggered by engine state the NewGRF can observe.
  The GS and the NewGRF stay decoupled.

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

- Range: 30 tiles from the **gustav's tile** (LOCKED origin; 30
  is tuning value, not final).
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
- **Exploitation ruleset (blocking).** §10.5 vectors (station
  spread, multi-vehicle relay, catchment abuse, wandering origin)
  each need an explicit closed rule. Required design pass before
  implementation, not playtest tuning.
- **Mode 1 tuning.** 30-tile range and 75% damage are placeholders.
  Settle once playtested.
- **Mode interaction.** Do modes 1 and 2 fire on the same shot,
  alternate, or is mode 2 a separate firing setting? Default
  assumption: Mode 1 always; Mode 2 is a flavour effect applied
  to "wasted" shots (no enemy Outpost in range).
- **Range decay.** Flat 30-tile cutoff or distance-based falloff?
- **Counter-battery balance.** If Mode 3 counter-battery ships,
  how many shots to destroy an enemy Gustav? Should it require
  the attacker to choose between Outpost damage and counter-fire?
- **Cost.** Artillery train purchase + running cost (Shell
  Foundry fund cost LOCKED at 100k). Not balance-critical.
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
  **100k** (cost not balance-critical). Restricted to **player's
  own territory, solid ground**. No distance limit, no per-town
  cap. Sibling of the `outpost.nml` industry pattern.
- **Animation budget.** How elaborate is the firing visual?
  Single flash + smoke, or recoil + ejected casing + dust?
  Tuning knob, low priority.
