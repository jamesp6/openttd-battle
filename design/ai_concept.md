# QuartermasterAI — concept-level design

> **Concept-level AI decisions for openttd-battle.** Split out of
> `design/concept.md` on 2026-06-24 (was concept §6 "AI implementation
> approach" + §14 GS-data exposure questions). The AI subsystem doc
> grows large enough to warrant its own file.
>
> **Scope of this doc:** the *strategy-layer* design — what the battle
> layer decides and why. NOT the task plan (see `design/stage3_plan.md`,
> where AI sub-stages 3.0–3.4 live after the 2026-06-21 AI-split-out)
> and NOT the implementation seam map (see `design/stage2_ai.md`, stale,
> to be rewritten against AAAHogEx).
>
> **Cross-refs:**
> - Base-AI choice, two-layer architecture, GS↔AI sign-channel mechanism
>   stay in `design/concept.md` §6 (tightly woven with §11 mechanics).
> - Combat / territory mechanics: `concept.md` §11 + §S2 lock set.
> - Session conventions (caveman off, one-decision-at-a-time, mod-scope-
>   only): `CLAUDE.md` §14 + `concept.md` §11 top.
>
> **Session-type rule:** concept sessions resolving AI decisions write
> HERE, not to `concept.md`. Planning sessions read this as locked
> input. Implementation sessions read the matching `stage3_*` task file.

---

## 1. Strategy-layer locks (the 14 decisions, LOCKED 2026-06-18)

> Decision-session output, 2026-06-18. These steer AAAHogEx's inherited
> economy/transport layer toward the territory goal. Numbering #1–#14
> is referenced throughout (and from `stage3_plan.md`). AAAHogEx base +
> override layer is LOCKED (`concept.md` §6 "Base AI") — these 14 are
> the override layer's design.

- **#1 Utility function shape (LOCKED 2026-06-18) — pure
  territory-maximise.** Battle-layer scalar score for any candidate
  action (build here, route MATE there, fire pulse at X) is the
  *projected own tile count at next monthly tick*. No explicit
  weight on damage. Pulses are instrumental: a pulse only scores
  positively when the resulting enemy-radius reduction is projected
  to free tiles the AI's own claim ring will actually occupy that
  month. A pulse that drains a stockpile out of reach of any of the
  AI's own claim rings scores zero. Damage-only behaviour is
  rejected — it farms stockpiles without converting to territory.
  Tile-share-relative (FFA-aware) is also rejected for v1 — under
  M2 sticky territory, absolute claim still matters more than
  relative; FFA-awareness can be revisited in playtest if QMTR is
  observed losing FFAs by ignoring the leader.
- Downstream implications:
  - Event taxonomy thresholds (#8) should fire reactions only
    when own projected tiles change, not on absolute damage.
  - MATE allocator (#4) leans defensive / frontier — pulses
    without a follow-up siting score zero by construction.
  - Targeting in FFA: AI ignores the score leader unless their
    claim ring is adjacent to own border.
- **#2 Outpost siting score (LOCKED 2026-06-18) — frontier-greedy
  proxy with contiguity gate.** `PickNextOutpostTile` walks
  candidate tiles and scores:
  ```
  score(T) = new_claim_tiles(T)
           − overlap_penalty(T) · α
           − logistics_cost(T) · β
  ```
  - `new_claim_tiles(T)` — count of currently-neutral tiles inside
    a hypothetical radius-20 ring centred at T (radius 20 = the
    defensive-component plateau, used as the steady-state ring size
    a fed Outpost will project).
  - `overlap_penalty(T)` — count of tiles in that hypothetical ring
    already inside the AI's own territory (already mine; redundant
    coverage).
  - `logistics_cost(T)` — straight-line tile distance from T to the
    nearest existing own MATE source (Munitions Works output, or
    nearest own Outpost serving as a relay if intermediate routing
    proves needed). Cheap proxy for rail build cost.
  - Defaults: `α = 1.0`, `β = 0.05`. Both knobs in `config.nut`.
  - **Hard candidate gate — contiguity required.** A tile T is
    only a candidate if the hypothetical radius-20 ring at T
    overlaps ≥ 1 tile of existing own territory (own claim ring
    of any existing own Outpost, or own HQ aura if defined).
    Stops exclaves, denial markers in unsupplied corners, and
    isolated land-grabs the AI cannot actually hold. The very
    first Outpost is exempt — its contiguity reference is the HQ
    placement zone (§11 L2 `first_outpost_max_distance`).
  - Altitude bonus and enemy-pulse threat are deliberately **not**
    in the v1 score — kept for Stage 3 polish or playtest-driven
    tuning if siting proves blind to them.
  - ROI-first (reuse of AAAHogEx's native site scorer) and pure
    claim-tile maximiser were rejected: the former picks
    profitable but territory-blind sites; the latter spam-stacks
    Outposts and ignores logistics.
- **#3 Minimum spacing between own Outposts (LOCKED 2026-06-18) —
  inherit the NewGRF floor.** No AI-specific spacing knob. QMTR's
  candidate filter replicates the NewGRF placement check
  `industry_distance(outpost) >= 10` (Manhattan distance, applies
  to every existing Outpost regardless of owner — see
  `mod/newgrf/warworks.nml` line referencing
  `sw_outpost_location_ok`). Two consequences:
  - Replicate, don't bypass: scoring a candidate the NewGRF will
    refuse just wastes ticks. The siting loop short-circuits any
    candidate within 10 Manhattan tiles of any known Outpost.
  - If the NewGRF spacing knob is ever tuned (currently 10), the
    AI inherits the change for free — the lookup is dynamic, not
    a hard-coded constant in QMTR.
  - 10 Manhattan ≈ 7 Chebyshev: at full radius 20 the rings
    overlap heavily. The siting score's `overlap_penalty` term
    (with α = 1.0) is what discourages clustering above and
    beyond the engine floor; the NewGRF gate is only the hard
    no-go boundary.
- **#4 MATE allocator policy (LOCKED 2026-06-18) — frontier-first.**
  When monthly MATE production is less than total demand across
  own Outposts, the battle layer allocates as:
  1. **Frontier Outposts first.** An Outpost is *frontier* if any
     tile in its current claim ring is adjacent to (Chebyshev-1)
     a neutral or enemy-owned tile. Fill these to cap in order of
     `new_claim_tiles` projected next month (highest first — same
     proxy as siting score, recycled).
  2. **Interior Outposts second.** Any MATE left over after every
     frontier Outpost is at cap spills to interior Outposts, again
     filled to cap in priority order (here: lowest current
     stockpile first, so interior starvation is at least
     distributed rather than concentrated).
  3. **Above-cap MATE is wasted** at delivery time (engine drops
     it). The allocator must therefore stop routing MATE to any
     Outpost already at cap.
  - **No defensive override.** An interior Outpost being drained
    by enemy pulses gets no priority bump — under M2 sticky, the
    tiles inside its collapsing ring stay own until an enemy
    claim ring physically reaches them. Defensive starvation is
    intentionally cheaper than the naive intuition suggests, and
    that asymmetry is what makes frontier-first coherent with the
    pure-territory-maximise utility (#1).
  - **Tile-conversion gate on pulses.** The same allocator is the
    source for offensive-pulse MATE (pulse magnitude scales with
    MATE delivered same month per §S2-3). A pulse only earns
    "frontier" priority if the AI's own claim ring is adjacent to
    the projected enemy-radius-loss tile — otherwise the pulse
    drains a stockpile but converts to zero own tiles. Pulses
    that fail the conversion gate are dropped (don't allocate
    MATE for them).
  - Pro-rata, threatened-first, and threshold-tiered allocators
    were considered and rejected. Pro-rata over-feeds saturated
    Outposts. Threatened-first contradicts #1 by defending
    territory M2 already keeps. Threshold-tiered approximates
    frontier-first but adds complexity for marginal gain at v1.
- **#5 Cargo-prioritisation override (LOCKED 2026-06-18) —
  cash-gated hybrid.** AAAHogEx's native profit-driven cargo
  selection is suppressed (MATE-first plus the raw inputs feeding
  Munitions Works) *while* `GetBankBalance() > cash_floor`; below
  that threshold the native loop runs unmodified until cash
  recovers above the floor again.
  - **`cash_floor` (knob, default £200,000).** Lives in
    `ai/quartermaster-ai/config.nut` (new file) alongside other
    battle-layer knobs. Tunable per playtest. Floor accounts for
    the no-loans lock (§11) — AI cannot borrow to bootstrap a
    new rail line, so it must keep enough cash on hand for at
    least one route's worth of construction.
  - **MATE-first regime (cash > floor):** the battle layer
    publishes a cargo whitelist `{MATE, COAL, OIL, IORE, GRAI,
    LIVE, LOM, STEL, GOOD, VALU}` to the mode managers. Only
    cargoes on the list are considered when building new routes.
    MATE itself outranks all others when multiple are viable
    from the same source (so coal that *could* go either to
    MunWorks or to a power station goes to MunWorks first).
  - **Cash-recovery regime (cash ≤ floor):** whitelist drops;
    AAAHogEx picks any profitable cargo on any route. Existing
    MATE routes keep running (their vehicles aren't paused). The
    AI consciously stops *opening new* territorial routes until
    it has earned its way back above the floor.
  - **Hysteresis to prevent flapping:** regime switches require
    cash to cross the floor by ≥ 10 % (so the AI doesn't toggle
    each tick at exactly the floor). Default exit-low = £200k,
    re-entry-high = £220k.
  - Global suppression was rejected — under 25 %-rate front-line
    cargoes plus no loans, the AI runs out of cash and stalls.
    Pure route-scoping needs persistent route-tagging in save
    state that's not yet implemented; revisit if cash-gated
    hybrid proves too coarse in playtest.
- **#6 Vehicle gating mechanism (LOCKED 2026-06-18) — hybrid
  pause-then-sell.** When the battle layer marks a vehicle's
  route as no longer worth running (target Outpost dropped from
  frontier, or Outpost is at cap with no projected demand, or
  Outpost lost), the vehicle is:
  1. **Paused** — moved to a per-company `battle_paused` AIGroup
     and `AIVehicle.StartStopVehicle`'d. AAAHogEx's `CheckRoutes`
     gates out members of this group so it doesn't sell or
     reroute them. Battle layer records `paused_since_month` per
     vehicle in save state.
  2. **Promoted to sell** once `current_month − paused_since_month
     ≥ grace_pause_months`. Promotion path reuses AAAHogEx's
     existing `sell_vehicles` AIList + `SendVehicleToSellToDepot`
     machinery. No new sell logic.
  3. **Reactivated** if the route's target Outpost re-enters
     frontier status within the grace window. Reactivation =
     `StartStopVehicle` to resume + `MoveVehicle` back to the
     original AAAHogEx-managed group. Clears `paused_since_month`.
  - **`grace_pause_months` (knob, default 3).** In
     `ai/quartermaster-ai/config.nut`. Tunable per playtest.
     Caps idle running cost; treats short-term gating as
     reversible and long-term gating as a structural change that
     should free the capital.
  - **Save schema additions:** `battle_paused` group id per
     company plus a per-vehicle `paused_since_month` integer.
     Survives save/load and pre-existing save migration is a
     no-op (absent group / field = "not paused").
  - Pure-pause was rejected because idle running cost is
    unbounded over a 30-month match. Pure-sell was rejected as
    too slow to recover when Outposts oscillate frontier ↔
    interior under M2 sticky transitions. Sell-with-rebuild-
    metadata was rejected as save-schema heavy for marginal gain
    over the simple grace window.
- **#7 Construction-site protection policy (LOCKED 2026-06-18) —
  no bespoke policy; fall through to the score-driven layer.**
  A freshly-funded Outpost being pulsed faster than the AI can
  supply it gets *no special reinforcement, no eager abandon, no
  threat-aware siting hook*. The interactions already in place
  handle the case:
  - **Frontier-first allocator (#4)** keeps routing MATE to the
    new Outpost while its `new_claim_tiles` projection is still
    positive (i.e. while there's any reasonable hope of breaking
    through to claimable ground). When projected next-month
    claim drops to 0, the Outpost stops attracting MATE
    automatically.
  - **Cargo whitelist (#5)** keeps the route serviceable for the
    moment the threat eases — vehicles aren't sold from under it
    just because deliveries aren't landing.
  - **Pause-then-sell gating (#6)** retires the route's vehicles
    on the standard 3-month grace if the Outpost stays score-zero.
  - **No demolish path.** §11 locks Outposts indestructible.
    A starved site sits inert as a sprite; the AI funds new
    Outposts elsewhere when the siting score warrants. The £500k
    sunk cost is paid; no recovery, no reverse decision.
  - Sunk-cost reinforce, eager abandon, and threat-aware siting
    (adding an `enemy_pulse_threat` term to the siting score)
    were all rejected. Reinforce contradicts #1 by spending MATE
    on tiles already projected to score 0. Eager abandon is
    redundant with the pause-then-sell gating. Threat-aware
    siting would re-add the term we deliberately deferred at
    #2; revisit only if playtest shows the AI repeatedly funding
    obviously-doomed forward sites.
- **#8 Event taxonomy (LOCKED 2026-06-18) — no discrete event
  layer for v1.** `BattleStrategy.HandleBattleEvent` is **not
  implemented** at Stage 2 v1. The three events
  `BE_OWN_STOCKPILE_CRITICAL`, `BE_OWN_OUTPOST_CAPTURED`, and
  `BE_ENEMY_ADVANCE` are not emitted and not handled.
  - **Sole reactive point: monthly `BattleScan`.** All reactions
    — frontier-set recompute, MATE reallocation, siting-loop
    kick, vehicle pause/sell gating — happen at the end-of-month
    tick, after the GS has finished its own monthly sequence
    (§S2-4) and republished the OUTPOST2 signs. The AI's
    `DoStep` place-scan reads the refreshed signs and the
    battle layer recomputes from scratch each month.
  - **Latency budget: up to one month.** A lost own Outpost, a
    sudden enemy advance, or a stockpile crash will not
    provoke an in-month reaction. The next BattleScan picks it
    up. Accepted because every reaction the events were going
    to drive is already absorbed by the frontier-first
    allocator + cargo whitelist + pause-then-sell gating. The
    events would only have *shortened* a latency the design
    can tolerate.
  - **Revisit triggers.** Add the event layer back if any of:
    (a) playtest shows the AI repeatedly losing Outposts to
    within-month surprise pulses; (b) match-length post-mortem
    shows the 1-month reaction lag is the AI's single largest
    losing failure mode; (c) Stage 3 polish work introduces a
    mechanic (e.g. specific-ID targeting) that needs sub-monthly
    AI response.
  - This decision supersedes `stage2_plan.md` 2.7d's reference to
    BE_OWN_STOCKPILE_CRITICAL / BE_OWN_OUTPOST_CAPTURED /
    BE_ENEMY_ADVANCE. That sub-stage's deliverable now ends at
    "profit-fights-territory gone; MATE focus measurable"; the
    "events drive reactions" clause is removed.
- **#9 Endgame phases (LOCKED 2026-06-18) — none.** No phase
  system; aggression profile is static across the whole match.
  - Cash floor (#5), grace pause window (#6), siting score
    weights (#2), allocator policy (#4) — all constant from
    match start to end. No "AI lunges in the last N months"
    behaviour.
  - Rationale: every other lock today collapsed reactive
    complexity into the monthly `BattleScan` recompute. Phase
    scaling would re-introduce piecewise logic for marginal
    end-game benefit. Static profile is testable, soak-able, and
    diagnostic when behaviour goes wrong.
  - Knock-on: **#10 loan-override for IMMINENT is moot** — no
    IMMINENT phase exists, so the conflict between
    `stage2_plan.md` 2.7e and the `concept.md` §11 "no loans"
    lock dissolves. The no-loans lock holds unmodified for the
    AI as it does for human players.
  - Revisit trigger: if soak shows the AI consistently sitting
    on cash at month 28 of a 30-month match with positive-ROI
    builds available, a single late-game knob (e.g. cash floor
    drops to 0 in the last 6 months) is the smallest possible
    re-introduction. Do not re-add the four-phase taxonomy
    without evidence each phase earns its complexity.
- **#11 Surrender policy (LOCKED 2026-06-18) — cash floor + zero
  Outposts.** QMTR calls the voluntary-surrender path (same path
  as the disconnect grace-timeout in §11) when:
  ```
  GSCompany.GetBankBalance(self) < surrender_cash_floor
    AND owned_outpost_count == 0
  ```
  - **`surrender_cash_floor` (knob, default £0).** In
    `ai/quartermaster-ai/config.nut`. Tunable per playtest.
  - **`owned_outpost_count`** is read each `BattleScan` from the
    parsed OUTPOST2 sign feed, filtered to `owner == self`.
  - **Reachability caveat — depends on #12 (overrun Outpost
    fate).** Under §11 Outposts are engine-indestructible
    (no GS close path) AND every player starts with a
    GS-trickle-fed first Outpost. So `owned_outpost_count == 0`
    is only reachable if (a) the AI never funded its first
    Outpost (lost before placement), or (b) an overrunning
    enemy claims ownership of the AI's existing Outposts via
    the mechanism resolved at #12. Until #12 lands, the
    surrender gate may be effectively unreachable for most
    games — accepted for v1 because the alternative
    (never-surrender) leaves stalled AIs eating CPU for the
    full 30 months.
  - **Vanilla bankruptcy is not relied on.** AAAHogEx's native
    cost discipline plus the no-loans lock (§11) make bankruptcy
    rare; an AI can sit at £-some-thousand indefinitely with
    paused fleet. Explicit surrender on the cash+Outpost
    condition gives a deterministic exit.
  - "Zero own tiles for N months" was rejected because radius
    collapse → 0 tiles is a recoverable state under M2 sticky if
    even one Outpost re-acquires MATE, and surrendering mid-
    recovery hands the match away.
- **#12 Overrun-Outpost fate (LOCKED 2026-06-18) — conqueror captures
  and can use it.** Resolves the §14 "Overrun Outpost fate" knot.
  Outposts remain engine-indestructible, but logical ownership
  transfers under enemy territory advance.
  - **Trigger condition.** An Outpost is considered overrun and
    its logical ownership transfers at end-of-month tick when its
    **center (tower) tile** — offset (1,1) of the 3×3 footprint
    per §11 `outpost_footprint_w/h` — is inside another company's
    M2 territory. New logical owner = owner of that tile.
    Single-tile check is simpler than majority / all-9 footprint
    rules and matches the existing tower-tile anchor convention.
  - **Ownership representation — shadow ownership in GS state.**
    GS tracks a per-Outpost `logical_owner` field in save state.
    The engine's industry-owner field is ignored by the battle
    layer. Sign channel `OUTPOST2|<industry_id>|<owner>|<mode>`
    publishes `logical_owner`, so the AI's sign-feed (concept §6
    "GS ↔ AI communication channel") sees the updated owner
    without new wiring.
  - **Cargo acceptance — stays ON, but deliveries credited
    only to logical_owner.** Engine cargo acceptance never gets
    flipped. Each month the GS reads
    `GSCargoMonitor.GetIndustryDeliveryAmount(company,
    industry_id, MATE)` *for the logical owner only*; all other
    companies' deliveries are **dropped on arrival** — they don't
    refill the stockpile, don't feed pulses, don't earn revenue
    for the deliverer. (Cargo payment is still collected by the
    engine at unload time per vanilla; the *gameplay effect* of
    the cargo is dropped. Optional polish: zero out the revenue
    too via a NewGRF callback. Out of scope for v1.)
    - Consequence: a slow human who doesn't redirect their
      trains keeps paying running costs for trains that achieve
      nothing. Penalises slow reactions symmetrically across AI
      and human players.
    - The AI's `BattleScan` (#8) sees the changed `OUTPOST2`
      owner field within one month and pauses (#6) the route's
      vehicles automatically.
  - **Pulses fire from the logical owner.** The pulse mechanic
    (§S2-3) operates on the captured Outpost as if it were any
    other of the new owner's Outposts. Targeting recomputes with
    new owner — "nearest enemy" is now nearest to the
    *conqueror's* perspective. The captured stockpile is
    inherited at the moment of capture (whatever MATE was in it
    becomes the conqueror's reserve).
  - **Footprint still blocks placement.** The engine-level
    `industry_distance(outpost) >= 10` check is owner-agnostic
    (#3 above). A captured Outpost continues to block both
    companies from funding new Outposts within 10 Manhattan
    tiles. Standard rule, no special case.
  - **Re-capture is symmetric.** If the center tile flips to a
    third party (or back to the original owner), logical
    ownership transfers again on the next end-of-month tick.
    Same mechanism; stockpile inherits each time.
  - **Sign / label behaviour.** On capture the sign rewrites to
    `<NewOwnerColor>-CAP-<original_label>` — e.g. Red-3 captured
    by Blue becomes `Blue-CAP-Red-3`. Conveys provenance and
    flags it as captured so players see it's not a fresh fund.
    The new owner's per-company label counter (§11 "Outpost
    labels") does **not** increment for captures; only fresh
    funds increment.
  - **`owned_outpost_count` (for #11 surrender) reads
    logical_owner**, so a fully-overrun company can hit
    `owned_outpost_count == 0` and surrender once its cash is
    also below `surrender_cash_floor`. This is the path that
    makes #11's surrender condition actually reachable.
  - **Save schema additions:** `logical_owner` per Outpost
    (CompanyID, defaults to founder on first save load).
    Pre-#12 save loads default `logical_owner = engine_owner`
    so existing saves migrate as no-op.
  - **§S2-1 ("Outpost ownership is derived, not stored")
    interaction.** §S2-1 derives ownership from territory
    tile-ownership at read time. #12 makes that *the same
    thing* the GS persists — `logical_owner` is computed each
    month from the center-tile owner. So §S2-1's "derived" rule
    still holds; the GS just caches the derivation in save state
    and on the sign channel for the AI to consume.
  - Inert-derelict and pocket-supply options were rejected.
    Inert-derelict makes overrun pure denial — a low-utility
    action under #1. Pocket-supply introduces overlapping claim
    rings on the same Outpost and a guerrilla mechanic the
    scoped Stage 2 doesn't have headroom for. The "conqueror
    captures" model gives overrun strong positive utility
    (frees the conqueror's MATE allocator to feed it for further
    expansion, per #4) which makes territory-game pressure
    legible to QMTR's score function.
- **#13 Paused-vehicle reactivation rule (LOCKED 2026-06-18) —
  any priority bump.** At each monthly `BattleScan`, for every
  vehicle in the `battle_paused` AIGroup:
  - If the route's target Outpost is allocated MATE by the
    frontier-first allocator (#4) this month — regardless of
    frontier/cap state, regardless of `paused_since_month` age
    — the vehicle is reactivated: `AIVehicle.StartStopVehicle`
    to resume, `AIGroup.MoveVehicle` back to the original
    AAAHogEx-managed group, clear `paused_since_month`.
  - If the route's target Outpost has `logical_owner != self`
    (captured per #12), the vehicle is promoted to sell
    immediately, bypassing the remaining grace window. Routes
    feeding enemy-owned Outposts are not reversible — sell
    frees the capital sooner.
  - Otherwise (target unallocated this month, still
    self-owned): vehicle stays paused. Sell promotes when
    `current_month − paused_since_month ≥ grace_pause_months`
    per #6.
  - **Oscillation risk acknowledged.** If the allocator flips a
    target on/off month-to-month, the vehicle pauses /
    reactivates repeatedly. Cost is one `StartStopVehicle` +
    one `MoveVehicle` per flip — cheap but real. Add hysteresis
    (require 2 consecutive months of reallocation before
    reactivation) only if soak shows measurable flap.
  - Symmetric-inverse-only and any-priority-bump-without-
    capture-check were rejected because they leave the AI
    paying running costs to feed enemy-owned Outposts. Never-
    reactivate was rejected as collapsing pause-then-sell
    back to pure sell.
- **#14 Tile-share target (LOCKED 2026-06-18) — stop at 75 %,
  otherwise greedy.** QMTR plays pure-territory-maximise (#1)
  until `own_tile_share >= victory_tile_ratio` (currently 0.75,
  knob in GS `config.nut`). At that point the battle layer:
  - Halts the siting loop (no new Outpost funds).
  - Halts the MATE allocator's frontier-expansion priority (#4);
    allocator falls through to interior fill only, maintaining
    stockpiles at cap.
  - Allows AAAHogEx's native cargo loop to resume normal
    operation (cargo whitelist #5 lifts).
  - The GS triggers the victory transition the same tick; the
    halt is a safeguard against the AI wasting moves between
    threshold-crossing and engine match-end.
  - **No FFA / leader-denial awareness.** AI does not target the
    leader, does not adjust priority by share-gap. Pure #1 score
    throughout. Re-evaluate only if soak shows QMTR consistently
    losing FFAs by ignoring the leader through to a runaway
    third-party engulf.
  - **No share-relative target.** Win is absolute 75 %, not
    `0.75 / N_companies`. AI keeps pushing toward absolute
    threshold even in a 4-FFA where realistic per-company share
    is bounded around 25–30 %. Means the AI may keep expanding
    past the point of feasible win and still play to maximise
    share — which is the correct fallback under the "most
    territory at time limit" tiebreaker (§11).

---

## 2. GS-data exposure questions (OPEN — for a concept session)

> The 14 strategy-layer locks above are settled. They imply GS must
> publish more than the current `OUTPOST2|id|owner|mode` sign carries.
> These sub-questions need locking before the Stage 3 sign-channel task
> spec (`stage3_plan.md`) is finalised. AAAHogEx base + override layer
> is LOCKED — not re-opened. A concept session resolving these treats
> the 14 locks as immutable inputs.

- **(a) Tile-ownership map publish mechanism.** AI needs
  `frontier_flag` + `new_claim_tiles_projection` per Outpost
  (#2 siting, #4 allocator) and some view of own-vs-enemy
  tiles (#14 share). Full 256×256 map too big for sign
  channel. Options: (i) GS publishes Outpost centres + radii,
  AI reconstructs approximate map (loses M2 sticky fidelity);
  (ii) GS publishes frontier tiles as separate `FRONTIER|x|y|
  owner` signs (hundreds/month); (iii) GS publishes only
  per-Outpost aggregates, AI never sees raw tiles. Trade-off:
  AI fidelity vs sign-channel weight vs M2 drift.
- **(b) Radius-formula home.** GS computes radius from §11
  formula and publishes per-Outpost `radius`, OR AI replicates
  formula from stockpile + last-month MATE. Drift risk vs
  payload weight. Same question for
  `new_claim_tiles_projection`.
- **(c) Enemy-pressure visibility.** Publish
  `last_month_pulse_magnitude` per Outpost so AI sees incoming
  pressure? Under #1 (pure territory-maximise) AI doesn't
  strictly need it, but can't otherwise tell why stockpiles
  drop. Information-symmetry question: human sees pulse news;
  AI sees signs only. AI parity, more, or less?
- **(d) Global tile-share `STATE` sign.** #14 (halt at 75 %)
  needs `own_tiles` + `total_claimable`. GS already computes
  these for the victory check. Publish as global sign, or AI
  estimates from own Outpost radii (estimation error near
  threshold → early/late halt)?
- **(e) Sign-channel schema versioning.** This work plausibly
  bumps `OUTPOST2` → `OUTPOST3`. Bump per field-addition, or
  move to flexible encoding (TLV / JSON-in-sign-name) that
  survives further iteration without bumps?
- **(f) Mod economic-rule exposure (raised 2026-06-24).** AI
  can build industries (`AIIndustryType.BuildIndustry`,
  confirmed) but **cannot read mod economic rules** — they
  live GS-side in `mod/gs/config.nut` + GS code, not engine
  settings. `AIGameSettings` exposes engine settings only
  (disasters / breakdowns / inflation), NOT mod config. So
  these are invisible to AI except by side-effect (cash drop,
  refund-demolish, news):
  - Free-first Munitions Works / Barracks count remaining,
    then £500k per subsequent (charged GS-side on
    industry-open; NewGRF dialog cost is separate / £0).
  - Outpost surcharge model (free count, then production cost).
  - HQ-must-be-placed-first gate + the
    `first_outpost_max_distance` window.
  - Starting-industry refund rules.
  Consequence if unpublished: AI funds blind — engine accepts
  the build (dialog free) then GS docks an unexpected £500k,
  breaking the cash-floor logic (#5) and siting cost term
  (#2 `logistics_cost`); AI may trip the HQ-gate and lose the
  build to refund-demolish without knowing why. Option: GS
  publishes a `RULES|...` sign (or extends the channel) with
  remaining-free counts, per-facility surcharge, HQ-gate
  status, distance window. Lock the mechanism alongside
  (a)–(e).
- Out of scope for the concept session: implementation choice
  (NewGRF callback vs `SetProductionLevel` for delivery-drop),
  sign rewrite cadence, save-schema migration, Stage-numbering —
  all belong to a later planning session.
- **Opener prompt:** "Concept session. Read `CLAUDE.md` §14 and
  `design/ai_concept.md` §1 (AI decisions #1–#14 dated 2026-06-18 —
  locked inputs, do not revisit). Lock GS-data exposure questions
  (a)–(f) in §2 of `ai_concept.md`. No task files."
