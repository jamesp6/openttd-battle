# concept.compressed.md
#
# Derived artifact. Verbose canonical source: design/concept.md.
# Regenerate after any lock decision lands in concept.md. Do NOT
# edit this file as the source of truth — edit concept.md and
# re-derive. YAML-style structure for fast skim; not strict YAML.
#
# Last derivation: 2026-05-21 (§7 superseded by Munitions Works milsup chain; §11 gained
#   Munitions Works/MILSUP, sprite-production policy, label-counter/mergers/sign-flex,
#   territory thesis; §14 gained MILSUP-split question).
#
# STALE since 2026-05-28 (Stage 1.7): §11 changed — Gold (VALU) added to
#   Munitions Works Goods-tier (×2); Barracks per-Troop Materiel
#   consumption now implemented via STORE_PERM. RE-DERIVE NEEDED.

# §1 Pitch
pitch:
  one_line: >
    Military-logistics rail game as OpenTTD mod. Produce supplies,
    move by train to front-line depots, claim territory by feeding
    them. Lose supply → lose ground.
  victory: 75% map OR most territory at time-limit.

# §2 Base choice
why_openttd:
  - Rail/signalling/pathfinding/economy already world-class.
  - Three mod tiers: NewGRF, Squirrel, source-patch.
  - Ships strictly as mod (NewGRF + GS + optional AI). No engine patches.
  - CLAUDE.md §13 "must be Tier D" verdict contradicts §11 scope — flagged.
  - Genre gap: 2-player adversarial logistics. Foxhole=FPS, HoI4=abstract.

# §3 Stage order (risk-first)
stages:
  - S1: single-player territory loop, placeholder art, default cargo
  - S2: two-player + AI, ownership flip (highest technical risk)
  - S3: custom industry chain (Food/Petrol/Weps/Ammo → Supplies)  # SUPERSEDED — see §11 Munitions Works
  - S4: dual cargo (Defense stockpile + Offense throughput)
  - S5: polish (animations, fog of war)

# §4 Core mechanic — dual cargo, logistics-as-combat (LOCKED)
core_mechanic:
  rationale_for_dropping_tiers: planting buildings is busy-work; choosing where to commit force is the real decision
  cargoes_per_outpost:
    defense: {stockpiled: true, cap: fixed per Outpost, drained_by: monthly pressure from adjacent enemy Outposts, role: defends territory}
    offense: {stockpiled: false, consumed: monthly, contribution: every unit delivered during the month adds to that Outpost's end-of-month offensive pulse against a chosen enemy, excess: wasted, role: projects pressure}
  no_player_tier_or_operational_knob: true
  combat_strength: directly proportional to Offense the rail network can land at the right Outpost
  no_button_only_trains: true
  radius_of_influence: dynamic; computed from current Defense stockpile + monthly Offense delivered + footprint altitude (formula in §11)
  principle: where you build = what you claim; what you ship = how hard you push; geography decides reach; logistics decides pressure
  opponent_pressure_path: trains of Offense arriving fire monthly pulse at targeted enemy Outpost, draining its Defense stockpile; if defender can't keep stockpile above supply curve, radius shrinks, territory reverts to neutral
  not_direct_damage: pressure expressed as cargo flows
  anti_exploit: every Outpost pays its own Defense cost; spamming Outposts in contested sector increases total drain, doesn't dilute; each new Outpost = new logistical burden
  cross_stage:
    S1: Outposts have Defense cap + monthly stockpile decrement from day one; NO tier; placeholder Goods as single front-line cargo, dual-cargo split lands S4
    S2: AI must understand monthly Offense throughput allocation + targeting-mode selection as strategic levers
    S4: implements actual dual-cargo rules per §11 (Defense drain + Offense end-of-month pulse + targeting modes + altitude multipliers)

# §5 Stage 1 — single-player territory
stage1:
  entity_outpost:
    - industry-like building; NO tier mechanic
    - accepts Supplies (S1: placeholder Goods, single cargo; dual-cargo Defense/Offense split lands S4)
    - Defense-style stockpile, fixed cap, reduced each month by placeholder consumption rate (full §11 pressure formula arrives S4)
    - claims radius derived from current stockpile; S1 simplified single-cargo rule; full §11 formula (`defensive_component + offensive_component + altitude_level`) lands S4; altitude bonuses defer S4
  territory: [player HQ marks starting area, each supplied Outpost extends border within its radius, empty depot → border shrinks + infra inside lost area demolished, victory 75% map]
  rationale: entire game in miniature; if loop isn't fun here, no later stage saves it

# §6 Stage 2 — two-player + AI
stage2:
  rules:
    - all territory starts neutral
    - HQ = starting point; supplied depot extends border
    - tile owned until depot depleted, then neutral again
    - A's property inside B's territory: auto-destroyed (or transferred — spike decides)
    - ends at 75% captured or time limit; most territory wins
  ai_requirements: [build new industries, motivated to capture territory, enable/disable vehicles to prioritise low-stockpile depots]
  ai_implementation_LOCKED:
    base: AAAHogEx
    base_author: Rei Ishibashi
    base_license: GPL v3
    base_version: v115 of 2026-03-18 at fork time
    selection_criteria: [actively maintained, on AI API 14, multi-modal rail+road+tram+ship+air, builds true double-tracked rail mainlines]
    selection_evidence: buildedPath1/buildedPath2 pattern, ~32 refs in railbuilder.nut
    rejected: [AdmiralAI, NoNoCab]  # ancient API + no double track
    fork_name: QuartermasterAI
    architecture:
      economy_layer: inherited from AdmiralAI; unchanged — network building, vehicle dispatch, cargo routing, finances
      battle_strategy_layer:
        new_responsibilities: [Outpost siting, capture target selection, monthly Offense throughput allocation across owned Outposts, targeting-mode selection per Outpost, vehicle gating by stockpile, pressure response, surrender]
        drives_economy_by: setting goals (build here, target this flow rate to that Outpost, stop these vehicles)
        does_not_replace: economy decision loop
    api_access: reads same GS-exposed Outpost state as humans (stockpile, radius, projected pressure); no privileged peeking
    detail_file: design/stage2_ai.md
    note: seam map in stage2_ai.md against AdmiralAI; stale after AAAHogEx pivot. To be re-done.
  gs_ai_channel_LOCKED:
    mechanism: signs (GS writes, AI reads via AISignList / AISign.GetName)
    no_engine_patch: true
    no_new_class: true  # no ScriptOutpost; stays Tier A+B+C
    bananas_distributable: true
    format: "OUTPOST|<industry_id>|<owner>|<radius>|<stock>|<mode>"
    long_prefix_rationale: survive collision with player-authored signs; malformed ignored silently
    schema_version_bump: new prefix (OUTPOST2|...) so old+new coexist
    refresh_cadence:
      - GS rewrites monthly tick (same as territory recompute)
      - GS rewrites on Outpost state change (founded, depleted, demolished, mode-change)
      - AI re-parses on every DoStep case 3 (place scan)
    direction: one-way GS→AI for v1
    future_back_channel: AI may write AI_INTENT|... that GS polls (out of scope S2)
    visibility: signs on Outpost tile; doubles as debug surface; suppress in S5 polish if wanted
    rationale: behavioural experiment; ~3 days vs ~2 weeks for typed API. Promote to ScriptOutpost in S4 alongside combat commands (Tier D anyway) if experiment succeeds.
    soak_rig_implication: objectives reference observable behaviour ("AI builds 0 Outposts despite >£500k cash"), not internal state
  critical_spike: prove flip-tile + disable-stuff end-to-end. Fallback: change owner via GSIndustry.SetControlFlags + revoke land ownership.
  spike_note: |
    CMD_TERRITORY_FLIP_TILE patch OFF the table (mod-only scope §11).
    Spike must prove pure-script: GSCompanyMode(victim) + destructive APIs.
    If pure-script can't demolish a tile class cross-company, redesign around the gap.

# §7 Stage 3 — military industry chain  [SUPERSEDED]
stage3:
  status: SUPERSEDED by §11 Munitions Works milsup chain. Two-level Food/Petrol/Weps/Ammo → Defense/Offense chain replaced by single Munitions Works → MILSUP. Kept for history; do NOT implement from here.
  superseded_level1: # Cargo / raw / processor — historical only
    - {cargo: Food, raw: corn, processor: food processor}
    - {cargo: Petrol, raw: oil, processor: refinery}
    - {cargo: Weps, raw: copper, processor: factory}
    - {cargo: Ammo, raw: coal, processor: munitions}
  superseded_level2a: {inputs: [Food, Petrol, Weps, Ammo], output: Defense, rule: ALL four required, any dry → Defense stops}
  superseded_level2b: {inputs: [Defense, Passengers], output: Offense, rule: both required, towns = strategic resource}
  rationale_retained: industry-chain modding well-trodden (FIRS, AIRS, Wasteland); pattern mirrors HoI4 (Equipment/Manpower), Foxhole (Bmats/Garrison), Creeper World 3 (Energy/Packets)

# §8 Stage 4 — two-cargo consumption model
stage4:
  implements: the locked core mechanic (§4 + §11)
  defense_flow:
    - GS each month reads each Outpost's Defense stockpile (capped)
    - computes enemy offensive pressure projected from neighbours' last-month pulses
    - drains stockpile by that pressure; floor 0; excess pressure wasted — no cliff event, no depletion flag
    - radius recomputes to whatever current stockpile + Offense + altitude yield; territory outside new radius reverts neutral next tick
    - continuous slope, no discrete depletion event
  offense_flow:
    - GS each month sums Offense delivered to each Outpost during previous month
    - calls GSIndustry.SetProductionLevel to encode month's offensive output (ProdMultiHandling NewGRF-level scaling path, verified CLAUDE.md feasibility audit)
    - resets Offense waiting to 0 at month-end via production callback's subtract_input = full_waiting path
  radius: dynamic per §11 (`defensive_component + offensive_component + altitude_level`, stockpile-gated altitude); GS reads stockpile + monthly Offense + altitude_level each month
  no_player_ui_for_combat_strength: players express commitment by routing trains (see §11)
  rationale: piggybacks on S2 territory data; cheap once S2 + S3 exist
  engine_validation:
    - GSIndustry.SetProductionLevel modulating consumption via IndustryBehaviour::ProdMultiHandling flag in Outpost NewGRF spec (verified — CLAUDE.md §13)
    - NewGRF production callback drains Offense waiting to 0 each month so excess truly wasted

# §9 Stage 5 — polish & deferred
stage5:
  animation: explosion rolling across landscape as border retreats; NewGRF animation triggers or effectvehicle.cpp precedent
  fog_of_war: {status: permanently parked (no native FoW; mod-only blocks Tier D), purpose: recon + hides enemy Offense flow until pulses land, revisit_only_if: scope widens to allow engine work}

# §10 Implementation order
implementation_order:
  - 1: Outpost entity (industry, accepts Goods, monthly stockpile decrement)
  - 2: Territory GS (border draw, build-block, demolish on shrink)
  - 3: Stage 2 spike — DO NOT skip
  - 4: Custom industry chain (S3 — now Munitions Works per §11)
  - 5: Threat-based dual demand (S4)
  - 6: Animation polish (S5a)
  - 7: Fog of war research (S5b)

# §11 Locked design parameters
locked:

  project_scope:
    mode: strictly a mod
    allowed: [NewGRF, Game Script, AI script]
    forbidden: [Tier D source patches]
    surfaces: [public NewGRF, Squirrel, GSGameSettings, GSCompanyMode]
    note: CLAUDE.md §13 contradicts this; flagged for re-evaluation. Mechanic that needs engine work gets pure-script fallback or is parked (§13).

  players:
    type: PVP final product
    max_companies: 4
    per_company_humans: multiple (vanilla model); co-op free
    ai_role: filler / practice only
    match_shapes: [1v1, 1v1v1, 1v1v1v1 FFA, any team via shared company]
    alliances: informal/social, not game-enforced

  game_speed:
    online_multiplayer: locked to OpenTTD default (enforced by GS)
    offline_solo: speed changes allowed (vanilla)
    rationale: standardise balance; remove speed-up-to-stall and slow-down-to-micro

  disconnect:
    grace_timer: 10 minutes real-time
    behaviour: company persists idle during grace; auto-surrender at timeout via voluntary-surrender path
    coop: timer only starts if ALL humans in company disconnected

  match_start_trigger:
    rule: auto-start instant lobby has exactly N companies (1v1=2, FFA=configured)
    before: paused
    on_Nth_join: GS unpauses, starts monthly tick, starts 30-month clock
    no: [host go-ahead, countdown, scouting phase]

  game_pace:
    tick: monthly; real_time_per_tick: ~3 min at default speed
    dominant_activity: transport logistics (rail building, routing)
    combat: monthly Offense throughput allocation + per-Outpost targeting-mode choice; no units, no projectiles, no real-time combat

  outpost_build_cost:
    payment: vanilla cash via standard `Fund new industry` flow
    no_defense_cargo_gate: true  # earlier "deliver 7-tile train of Defense" DROPPED
    production_baseline: £100,000 for v1 Medium
    feature_testing_config: £0  # MUST flip back before competitive match
    construction_model: standard vanilla industry (scaffolding sprite → completed sprite); no separate Construction Site entity
    behaviour_from_placement: identical to completed (radius, accept Defense/Offense, drain, fire pulses, valid target)
    footprint: final size from day one; v1 baseline 3×3; must terraform footprint flat before fund (NewGRF tile-slope check)
    altitude_locked: at placement; engine blocks terraforming under industry; demolish-and-rebuild to relocate altitude

  outpost_demolition_triggers:  # EXACTLY TWO
    a_tile_falls_to_enemy:
      method: GS demolishes via GSCompanyMode impersonation
      salvage_to_conqueror: NONE  # no stockpile, no cargo pile, no bounty
      defender_loses: [build cost, stockpile, territory]
      conqueror_gains: land only
    b_voluntary:
      backlog: "#57"
      stage: 1.x
      route: likely GS-mediated Story Page tile-pick (vanilla industries not player-demolishable; GS mediates under GSCompanyMode)
      refund: 50% of build cost (knob)
      stockpile: forfeit (no cargo-to-cash back-door)
      strategic_implication: demolish-and-rebuild for altitude/relocation becomes real option, cash sting halved
    no_self_destruct: starved Outpost sits at zero Defense, persistent, vulnerable; radius collapses to offensive_component + altitude_level (alive-gated)

  outpost_labels:
    assigned: at placement, e.g. "Red-3"
    persists: through scaffolding→completed
    use: targetable by label in "specific ID" mode regardless of scaffolding state

  outpost_targetable_in_scaffolding: true
  scaffolding_pulse_receipt: full; "newest" mode especially punishes fresh builds; logistics race to deliver Defense

  outpost_implementation:
    pipeline: Fund new industry → CmdBuildIndustry → engine build animation
    gs_listeners: territory-loss + voluntary-demolish events only
    no_build_threshold_polling: true

  radius_formula:
    base: "radius = defensive_component + offensive_component"
    with_altitude: "radius = defensive_component + offensive_component + (altitude_level if stockpile > 0 else 0)"

  defensive_component:
    formula: "defensive_component = 20 × min(1, stockpile / (P × Defense_cap))"
    P_knob_initial: 0.25
    P_lower_effect: defenders more resilient; full radius with less stockpile; more headroom before death spiral
    P_raise_effect: widens panic zone
    scaling: linear 0→20 as stockpile fills 0%→P% of cap
    plateau: 20 above P%; extra Defense above plateau feeds resilience, not radius
    starved: stockpile=0, no offense, no altitude → radius 0; territory reverts neutral next tick; building persists

  death_spiral_warning:
    cause: continuous radius rule × supply chain interaction
    progression: stockpile <P×cap → radius shrinks → infra inside zone demolished → supply chain partly in lost zone → stockpile drops faster → spiral
    timeline: comfortable defender → no territory in 2–3 months if cut off
    primary_knob: P (softens slope)

  offensive_component:
    formula: "offensive_component = k × sqrt(offense_delivered_this_month)"
    curve: square-root; diminishing; no hard cap
    practical_limit: [inverse trade-off radius vs pressure projection, cost of producing enough Offense]
    k_knob_initial: 1
    k_examples_at_1: [100→+10, 400→+20, 900→+30]

  no_free_baseline: every tile of radius paid for by Defense stockpile (≤20), Offense pulse (beyond), or both. Starter Outpost begins full Defense → radius 20.

  application_timing:
    defensive: from current stockpile at each monthly tick
    offensive_for_N_plus_1: from Offense delivered during month N (end-of-month batched, same as pressure pulse)
    deploy_forward: month after supplies arrive

  industry_window_display:
    shows: [current radius, defensive_component, offensive_component, predicted radius next month from Offense delivered so far]
    callback: CBID_INDUSTRY_WINDOW_MORE_TEXT (callback 0x3A)
    refresh: monthly tick or window-open; not frame-by-frame

  cargoes:
    defense: {alt_name: Munitions, stockpiled: true, drained_by: enemy offensive pressure, cap: fixed per Outpost (size-scaled), refill: deliver more Defense cargo}
    offense:
      alt_name: Troops
      stockpiled: false
      monthly_consumption: every delivered unit contributes to that month's pulse
      excess_after_pulse: destroyed (wasted)
      per_outpost_monthly_cap: NONE
      pulse_magnitude: pure function of monthly delivery
      pressure_rule: "pressure = delivered / 2"
      logistics_only_ceiling: true
      footprint_effect_on_offense: NONE (footprint affects Defense cap only); Small forward picket = Large rear anchor for pulse; geography + rail throughput decide pressure, not building
      naming: rename to Munitions/Troops if playtest shows moral hook is right framing

  munitions_works_LOCKED:  # supersedes §7 two-level chain
    industry: new "Munitions Works"; converts many input cargoes → single output `MILSUP`
    accepted_inputs_ratios:  # MILSUP output units per input unit
      - {group: Raw,   inputs: [Coal, Oil, Iron Ore, Grain, Livestock, Lumber], ratio: 1}
      - {group: Goods, inputs: [Goods], ratio: 2}
      - {group: Steel, inputs: [Steel], ratio: 4}
    gs_knobs: {milsup_ratio_raw: 1, milsup_ratio_goods: 2, milsup_ratio_steel: 4}  # defaults; tune in playtest
    conversion: immediate per delivery; NewGRF production callback v2 fires on each cargo arrival, converts at that cargo's ratio, adds to output stockpile; stateless (no time-window, boost/decay, batching)
    output: single cargo `MILSUP`; split into Defense vs Offense happens downstream; where unresolved — see §14
    industry_window: per-input-cargo waiting stockpiles + each ratio, grouped Raw / Goods / Steel
    rationale: Steel rewards deeper logistics (iron→steel mill→Munitions Works) at 4×; Goods mid-tier 2×; raw cheap full-volume 1×; trade logistics depth vs throughput

  no_player_set_offensive_tier: true
  output_proportional_to: monthly Offense delivered
  removing_tier_knob: no button — only trains to dispatch; cleanest expression of "logistics-as-combat"

  pulse_targeting:
    formula: "total pressure = monthly Offense delivered / 2"
    direction: single enemy Outpost chosen by targeting mode
    modes:
      # mode / default / effect
      - {mode: nearest,     default: true,  effect: full pulse at closest enemy Outpost in range}
      - {mode: furthest,    default: false, effect: full pulse at most distant enemy Outpost in range; reach past frontline clusters}
      - {mode: newest,      default: false, effect: full pulse at most-recently-built enemy Outpost in range; punishes recent enemy expansion}
      - {mode: distributed, default: false, effect: half-rate pulse split equally across all enemy Outposts in range (pre-targeting rule); pin multiple enemies at reduced per-target effect}
      - {mode: specific_id, default: false, effect: full pulse at named enemy (by label, e.g. "Blue-3") if in range; else revert to nearest for the month}
    fallback: no valid target → pulse wasted; nearest = universal fallback when specific no longer valid

  outpost_labels_visible:
    assigned: "<CompanyColor>-<N>" e.g. "Red-1", "Blue-2"; per-company sequence; sign on NW tile of 3×3 (S1.1, anchors over tower)
    sign: company-owned (text colour auto-follows primary livery, survives livery change without GS); visible to all players; shows targeting e.g. "Red-1 | →Blue-3"
    maintained_by: GS each monthly tick
    counter_scope: forever per company, per match; increments monotonically full company lifetime; destroyed Red-3 stays gone, next is Red-4+; no reset on bankruptcy/livery/recycling; fresh company in new match starts at 1
    mergers_disabled: vanilla company buyout/merger turned OFF for matches (keeps company→label-counter mapping stable); disable via engine setting at match start (see Stage 1.x for specific economy.allow_*/merger settings)
    sign_content_flex_slot: "<Colour>-<N>" + targeting suffix is S1.1 baseline; alert state / stockpile-critical / altitude indicator may be appended; no fixed schema locked yet

  ui_pattern:
    story_page: command console (single global "Change targeting" tile-button); NO per-Outpost rows (won't scale past ~10)
    signs: per-Outpost state display
    flow:
      - 1: player clicks "Change targeting" on Story Page
      - 2: cursor → tile-pick; player clicks own Outpost; GS verifies via ScriptEventStoryPageTileSelect + ownership lookup
      - 3: GS pops GSGoal.QuestionClient with 5 mode buttons (nearest / furthest / newest / distributed / specific)
      - 4: for "specific", follow-up tile-pick selects enemy Outpost to lock onto
      - 5: GS updates stored mode + rewrites sign (e.g. "Red-1 | →Blue-3")
    nav: map is navigator; minimap + goto industry; scales to any Outpost count without UI redesign
  strategic_shape:
    nearest: adjacent enemy = natural pressure dumping ground; aggressive forward defender eats most pulse
    distributed: deliberate spread tactic, not default; useful against clustered defenders
    furthest: leapfrog frontline at full strength but only weak deep targets
    newest: punishes expansion timing; defender who built last month becomes target across multiple "newest"-switchers
    geography: still decides; pulse into empty sector wasted
  inversion_vs_old_half_rate: {old: always-distributed → defender-cluster = absorbing, new: targeting modes let attackers punch through clusters by focusing, re_test: defenders may want to spread out}

  pulse_timing: end-of-month batched; monthly sum fires once
  parked_alternative: immediate per-delivery pulse (more intense / sub-monthly); revisit after batched playtested

  defense_cap:
    v1_baseline_medium_3x3: 1000 units  # ~four 7-tile trains at default density; "N=4 trains" rounded
    stage5_tiered:
      - {size: Small (1×1),  cap: 100,  rough: ~1 train load; meaningful but easily exhausted}
      - {size: Medium (3×3), cap: 1000, rough: v1 baseline}
      - {size: Large (5×5),  cap: 2500, rough: ~10 trains; heavy fortified reserve}
    scaling: footprint area 1:9:25 rounded; geometry decides resilience, matching cost-tier progression
    knob: all tunable
    same_cap_per_size_regardless_of_position: true  # "this size holds this much" intuition
    excess_delivery: wasted once at cap; encourages redirect to Offense once defensively saturated
  tier_setting_ui: REMOVED  # no player-set tier; players express commitment by routing trains
  industry_window: still uses CBID_INDUSTRY_WINDOW_MORE_TEXT for stockpile + offensive-cargo throughput diagnostic

  map:
    prototype_size: 256 × 256 tiles
    prototype_water: none  # ships non-functional on prototype (acceptable; tests rail/road)
    hq_placement: opposite corners
    final_product_water: enabled by default (ships get a niche)
    final_size: same as prototype for 1v1; scale up for more players (knob — §14 open question on max player count)

  starting:
    vehicle_types: [trains, road, ships, aircraft]  # all four allowed; mod won't restrict toolbox
    era: 1980 diesel  # modern non-electric signals + freight trains
    electrification: disabled (knob; settings)  # removes "should I electrify"; pragmatic for 30-month timer
    parked_variant: steam-era 1950 with possible NewGRF speed boost; era is a knob
    cash_per_company: £1,000,000 (knob)  # generous; 30-month match ~12 months bootstrap
    loans: disabled  # forces conservative play; no "borrow to push"
    cargo_payment_rates:
      civilian_passengers_mail_goods: vanilla
      frontline_defense_offense_food_petrol_weps_ammo: 25% of vanilla  # forces civilian economy alongside war
      raw_resources_corn_oil_copper_coal: vanilla (dual-purpose)
    hq: {placement: corner, territory_radius: none}
    starter_outpost:
      placement: closest valid (flat, slope-check passes) tile to HQ; natural altitude inherited; asymmetry accepted
      defense_prestock: full cap  # absorbs early enemy pressure during bootstrap
      offense_prestock: none
      revisit_if: starter-altitude variance snowballs (option: GS levelling pass)
    player_built_outposts:
      defense_at_spawn: zero
      radius_until_first_delivery: 0
      principle: "fund, then feed before pressure arrives" is real opening puzzle
      spam_build_toothless: empty Outposts claim nothing, drain nothing
    open_texture_caveat: over-grief could fund many empty Outposts as denial markers — but empty = no radius → no actual denial; £100k cost discourages spam
    factory_placement_hybrid: {pre_placed: one Defense Factory + one Offense Factory near HQ, additional: player-funded via vanilla mechanic}
    level1_processors_hybrid: {pre_placed: one of each (food processor, refinery, factory, munitions) near HQ, additional: player-funded}
    raw_resources:
      placement: vanilla world-gen (broadly random, AoE2-style)
      gs_post_gen: guarantees each company ≥1 of each (corn/oil/copper/coal) within knob distance of HQ
      knob_distance_initial: 60 tiles
      missing_resources: GS funds via GSIndustry.BuildIndustry in nearest legal tile
      scouting_still_real: nearest copper may be 50 tiles in wrong direction
    towns: {placement: vanilla; no GS intervention, rejected: clustering in contested middle (cities block combat geometry; snowballs Passenger supply → Offense)}
    neutral_default: all non-HQ, non-Outpost tiles
    build_in_enemy_territory: {forbidden_by_rule: true, enforcement: post-hoc (no command-veto hook); GS demolishes opponent-built rail/road/station/depot/Outpost inside its territory next monthly tick, cost: builder forfeits build cost; refunds/news ticker optional}
    industry_funding_not_restricted: true (industries = world state; persist-on-shift); self-grief by funding unreachable industries possible but pointless
    opening_clock: build supply chain + route Defense to starter Outpost before pre-stocked Defense drained; build Offense chain in parallel once Defense reliable; length = function of enemy pressure ramp, not fixed 12 months
    total_outpost_loss: territory collapses to 0; enemy advances to HQ tile; HQ-capture win fires organically

  hq_territory: HQ projects NO radius; only supplied Outposts do; lose all Outposts → territory 0 → enemy engulfs HQ → loss; logistics failure = game over by design

  win_conditions:
    a_hq_engulfed: {trigger: HQ tile falls inside any enemy company's territory, effect: instant loss, mechanism: GS bankrupts via GSCompany impersonation + CmdCompanyCtrl(Delete) → standard ChangeOwnershipOfCompanyItems cleanup, no_demolish_hq_substep: true}
    b_last_standing: match ends when only one un-bankrupted company remains
    b2_voluntary_surrender: {trigger: Story Page button click (single, no confirm), effect: bankrupt via same path as engulfment, purpose: remove "wait to be killed" trap}
    c_time_limit: {duration: 30 months, tiebreak: largest territory wins, no_secondary_criteria: true, exact_tile_tie: lowest company ID (earliest joiner), deterministic, replay-reproducible}
  time_limit: {months: 30, real_time: ~90 min at default speed, knob: true, allocation: ~12 months bootstrap + ~18 months active warfare}

  territory_thesis:  # LOCKED Stage 1.1
    model: one region, not a federation of plots
    shape: company territory = single union of every tile any alive Outpost claims; frontier = boundary of that union; adjacent Outposts share territory; shared interior never marked; reads like nation-state border, not overlapping claim bubbles
    rejected: per-Outpost rings as player-facing visualisation
    internal: per-Outpost claim data still in GS claim matrix (debug); may surface as designer-only diagnostic overlay later, not default view

  border_visualization:
    mechanism: custom NewGRF object on every perimeter tile of territory union
    sprite: fence/marker post in owning player's company colour
    refresh: GS recomputes union perimeter each month; removes stale, places new
    scaling: tile count = sqrt of area (perimeter), not area
    s1.1_placeholder: dot-sign per backlog #59; bespoke "BorderPost" NewGRF object queued for Stage 1.7
    constraints: cannot place on tiles occupied by rail/road/stations/depots/infra (objects need clear ground); visible gaps where border crosses player infra (accepted emergent)
    gameplay_effect: none; purely visual

  territory_loss_infra:
    demolished_classes: [rail, road, station, depot, Outpost]
    method: GS enters GSCompanyMode(loser) + demolishes via destructive APIs (self-demo while impersonating, verified vanilla-OK)
    salvage_on_demo: NONE (no scrap cash, captured cargo, bounty); pure denial
    salvage_exclusivity: industry class only (see persists below)
    persists_classes: [raw resource sources, Level 1 processors, Defense Factories, Offense Factories]  # including pre-placed starter industries
    persist_rule: industries = world objects; ownership changes hands intact; conqueror can use captured starter Defense Factory; defender funds replacement
    no_scuttle_api: accepted limitation
    no_cross_company_land_transfer: vanilla; rule for demolish-able classes = destroy, not transfer
    vehicle_occupied_tiles: cannot clear (vanilla blocks destructive ops on vehicle-occupied); GS demolishes everything around them
    no_force_crash_api: vanilla; surviving vehicles in lost territory get stranded
    stranded_vehicles: {method: pure-script; GS in GSCompanyMode(defender) calls ScriptOrder.RemoveOrder repeatedly to wipe order list, effect: vehicle persists, no path, sits idle in original ownership until collision/age-out/never, rejected: [cross-company vehicle transfer, force-crash] (Tier D)}
    texture: scorched-earth intended; abandoned vehicles + orphan stations = wartime imagery + real cost (vehicles never earn again)
    conqueror_radius: still extends over abandoned tiles ("owned but unbuildable" scarred land)
    building_over_scorched: unblocked once vehicles eventually clear (rare; cosmetic)

  hq_relocation:
    window: 18 months
    sites_during_window: 2 (real old HQ + construction site with "new/old" label)
    construction_site_engine: custom NewGRF object (not a second real HQ); keeps vanilla HQ machinery + save format untouched
    completion: at 18 months, construction object removed, real HQ teleports via single command
    cost: no money cost; strategic cost = time + doubled vulnerable surface
    placement_initiation: Story Page button (SPET_BUTTON_TILE) + tile-select; GS receives via ScriptEventStoryPageTileSelect; validates before spawn
    placement_constraint: target in own OR neutral territory; refuse on enemy with feedback (hard-refused at click time, no post-hoc demolition)
    loss_trigger: either site into enemy territory → HQ-engulfed win on whichever enemy reaches first; neutral does NOT end game; site persists until built or enemy reaches it
    no: [cancellation, refund]

  supply_shortfall:
    rule: continuous, no cliff event; monthly_cliff DROPPED
    behaviour: stockpile + radius evolve continuously per formulas; pressure drains stockpile monthly; radius recomputed from current stockpile/Offense/altitude each tick
    starved_outpost: radius = offensive_component + altitude_level (gated); radius 0 if neither contributes; territory reverts neutral next tick; building persists
    death_spiral: emergent (radius shrinks → infra demolished → supply chain breaks → stockpile drains faster → shrinks more); NOT hard-coded month-end snapshot
    sustained_partial_supply: still not a survival strategy; pressure outpaces partial supply; slope, not cliff

  at_a_glance_ux:
    depot_sprite_variants: [full, low, critical, about-to-collapse]
    driver: NewGRF animation variants from stockpile-vs-demand ratio
    map_read: battlefield risk visible without opening window
    newspaper: fires on actual loss as confirmation, not primary warning

  altitude_bonus:
    applies_to: every Outpost regardless of size
    defense_multiplier:
      formula: "1 + 0.05 × altitude_level"
      effect: applied to effective Defense absorption against incoming pressure
      example_alt5: 1.25× effective Defense
      cap_unchanged: true  # Medium @ alt15 still cap 1000; absorption per unit rises
      example_medium_alt15: cap 1000, each unit absorbs 1.75 pressure → effective resilience 1750
      texture: silo size fixed; mountain position makes contents more valuable
    offense_multiplier:
      formula: "1 + 0.10 × altitude_level"
      effect: applied to outgoing pulse magnitude
      gate: stockpile > 0  # starved Outpost loses altitude amplification on pulse
      example_alt5_stocked: 1.5× pulse
      example_alt5_starved: 1.0× pulse
      rationale: steeper than Defense by design; no-tier frame favours defenders (stockpiles absorb smoothly; attackers must deliver fresh Offense, no carry-over); altitude tilts correctively toward committed attackers
    radius_bonus: {formula: "+1 tile per altitude_level", gate: stockpile > 0, full_formula: "radius = defensive_component + offensive_component + (altitude_level if stockpile > 0 else 0)", texture: altitude rewards garrisoning not engineering; abandoned high fort claims nothing}
    alive_threshold: {rule: stockpile strictly > 0, effect: 1 unit unlocks full altitude bonus (radius +N + pulse multiplier); on/off cliff, no P×cap gate, no fractional ramp, strategic: one-train rescue real, knob: tunable if exploits}
    knobs: [0.05, 0.10, 1]  # all flagged for playtest
    interaction_cap_with_offense: NONE  # compounds uncapped with monthly delivery
    natural_caps: [terraform cap, cargo chain throughput, rail capacity]
    revisit_if: single Outpost dominates the war
    altitude_definition:
      basis: footprint corner height (must be flat) in vanilla height units (0–15 default, configurable via max_heightlevel)
      formula: "altitude_level = max(0, tile_height - 1)"
      floor: height 0 and 1 both → altitude_level 0 (height 1 practical floor)
      enforced_by: NewGRF tile-slope check (footprint flatness precondition)
      texture: natural high ground = free bonus; mountains/ridges = strategic terrain
    application_timing: computed at monthly tick from current footprint corner height
    mid_month_terraform: takes effect next monthly tick (sync with other monthly mechanics)
    lifecycle: {rule: terraform-first only, reason: vanilla blocks terraforming on industry-occupied tiles, workflow: flatten + raise pad in own territory using rolling terraform budget → fund Outpost on prepared pad, change_altitude: demolish + rebuild (lose stockpile, radius, pay build cost again) — real strategic cost}

  terraforming_engine_native:
    cap: 12 raise/lower commands per company at any moment
    refill: continuous over ~1 game month, rolling reservoir
    scope: global pool across whole map (not per-Outpost)
    purpose: strategic dial (climb front Outpost now vs hold for next pad vs carve rail cutting)
    raise_and_lower_count_equally: true
    all_terraforming_counts_equally: true  # explicit toolbar + implicit (track/road/station/tunnel/bridge/object/industry) all draw same 12-tile pool
    command: CmdTerraformLand (terraform_cmd.cpp:169)  # only terraform command; explicit + implicit both route through it; deducts from terraform_limit either way
    implementation: lift engine's native per-company rate-limit (Company::terraform_limit, company_cmd.cpp)
    settings_under_construction: {file: world_settings.ini, terraform_frame_burst: 12 (max budget hold), terraform_per_64k_frames: tune so 12 regen per game month}
    engine_behaviour: CmdTerraformLand pre-emptively rejects when out; no terrain snap-back, no post-hoc reversal, no GS polling
    persistence: vanilla Company struct (savegame native)
    reference: BTPro and similar competitive multiplayer servers use this with different tuning
    match_start_config: {method: GS sets construction.terraform_* via GSGameSettings.SetValue at match start, fallback: ship as scenario file with settings baked in, no_engine_patch_required: true}
    sibling_limits_available_for_free: [clear_*, tree_*, build_object_*]  # not used; available if exploits surface
    knobs_primary_balance: [burst (12), regen rate]
    cadence_actual: rolling (not monthly batch); engine refills terraform_limit every game frame (~74ms) by fraction of terraform_per_64k_frames, capped at terraform_frame_burst; behaves monthly-shaped without true batch reset; no hard reset, no carry-over cliff
    rejected_strict_monthly_batch: would need ~20–30 line Tier D patch for no UX gain
    over_budget_error: STR_ERROR_TERRAFORM_LIMIT_REACHED popup
    budget_ui: engine-default only; no continuous numeric display v1; revisit if opacity confuses new players (fallback: GS HQ sign "Engineering N/12")
    vanilla_cash_cost: retained at engine-default rates; cap layered on top of pricing

  three_size_outposts:
    schedule: Stage 5+ (polish or later)
    drag_to_size_placement: infeasible in NewGRF/GS path
    why_infeasible: CmdBuildIndustry (industry_cmd.cpp) takes single tile + fixed layout_index from NewGRF spec; layouts not runtime-sized; drag-rect (VpStartPlaceSizing / HT_RECT|HT_DIAGONAL) only exists for objects, which lack industry cargo/callback machinery
    achievable_only_via: Tier D patch (off-limits)
    discrete_sizes: [Small 1×1, Medium 3×3, Large 5×5]
    each: separate NewGRF industry type with own Construction Site variant; size chosen at fund-GUI click
    altitude_eligible: all three earn altitude bonuses
    altitude_cost_emergent: smaller footprints fewer corners to flatten → Small intrinsically cheaper to climb under 12-tile cap; cheap+fragile vs expensive+durable emerges without extra rules
    capability_matrix_locked_at: late-stage planning
    tentative_shape: {Small: low cost/cap, possibly restricted targeting, Medium: §11 baseline, Large: high cost/cap, full targeting}
    build_cost_tiers: {Small_1x1: £50,000, Medium_3x3: £100,000, Large_5x5: £500,000}
    cost_curve: 1 : 2 : 10 (steeper than area 1 : 9 : 25); Large is strategic-anchor, not casual upgrade
    starting_budget_implications: £1M buys two Larges OR many Mediums OR Small frontier sprawl — real opening choice
    core_loop_dependency: NONE  # Medium baseline carries S1–S4

  sprite_production_policy:  # LOCKED Stage 1.1
    plan_a: lift-and-remap from existing GPL-2.0 sources (FIRS, openttd-military-grf, other community NewGRF sets); palette-remap WIN→DOS + CC1/CC2 marking in mod/newgrf/sprites/build_sprites.py; source + licence recorded in mod/newgrf/sprites/_source/README.md
    rationale: OTTD ecosystem ships high-quality style-consistent sprites; lifted art better than scratch-authored; hours not weeks; GPL-2.0 propagates cleanly
    no_procedural_no_commissioning: true  # only two paths: lift-and-remap or placeholder
    plan_b: placeholder + backlog note (recoloured primitive / reused-tile-with-tint / quick fallback) if no satisfying GPL-2.0 source; file backlog item naming slot + what tried + what needed
    examples_in_flight: [#59 border post (S1.1→S1.7, rail-fence placeholder in design/art_notes.md), #60 hut sprite revisit (temporary-vs-permanent theme mismatch, S1.7)]
    identity_sprites_no_exception: border posts, HQ, eventual Schwere Gustav (§13) all attempt lift first; bespoke commission only if placeholder reveals hard identity gap no lift can fill, and via separate locked decision

# §12 Art notes
art:
  border_marker: {base: barbed wire coils, neutral palette, no recolour, overlay: company-coloured element (flag/banner/post) via standard OpenTTD recolour, angles: 4, winter_snow_variants: optional, low priority}
  growth: list grows as decisions land

# §13 Parked ideas
parked:
  schwere_gustav:
    inspiration: historical 80 cm Schwere Gustav (largest gun ever fired in combat, rail-mounted)
    seeds_not_locked:
      - unique vehicle class or special rail-borne Outpost variant; transported on own dedicated track to firing position before deploy
      - once deployed: fires one enormous Offense pulse at distant enemy Outpost (beyond normal range, possibly map-wide)
      - long cooldown (months); one-shot or near-one-shot per match
      - possibly requires unique "super-shell" cargo from upgraded munitions chain
      - vulnerable in transit + multi-month deploy; huge sprite visible far
    mod_only_shape: NewGRF freight wagon set tagged "Gustav" + GS orchestration; parked at station inside firing company's territory loaded with "super-shell" → GS fires one-shot massive Offense pulse at any enemy Outpost; pure-script enforcement; vanilla cargo machinery does logistics
    status: bonus/showcase, not core loop; revisit after basic dual-cargo war is fun
  two_type_supply:
    defensive: standard Supplies cargo
    offensive: Supplies + people from towns
    effects: [towns become strategic resource (passenger output gates offensive capability), moral weight, offence/defence = planning + logistics investment with time cost not knob flip]
    impl_hook: passengers exist in vanilla; towns natively produce them; pair with town pop/growth/rating; sending pop to front could permanently shrink town
    revisit: after Stage 4 dual-demand loop proven

# §14 Open questions
open_questions:
  intended_company_count_N_at_match_start:
    options: [GS config setting via in-game console, baked per-map scenario, encoded in map seed]
    classification: implementation detail, not design question; defer until mod is being built
    backlog_ref: "#56"
  milsup_split_into_defense_vs_offense:
    problem: Munitions Works (§11) outputs single MILSUP; front-line model needs two cargoes (Defense stockpiled, Offense consumed monthly)
    candidate_split_points:
      - at_outpost: Outpost accepts MILSUP, GS/NewGRF allocates delivered MILSUP to Defense-fill vs Offense-pulse by some rule (player ratio knob? auto by stockpile-vs-cap?)
      - second_industry: downstream industry converts MILSUP → Defense and/or → Offense; player routes split via separate trains
      - usage_context: MILSUP is itself the single front-line cargo; Defense/Offense become usage-context distinction, not separate cargoes
    resolve_before: Stage 4
    touches: [cargo definitions, Outpost accept rules, §11 two-cargo model]

# Conversation conventions (§14 of CLAUDE.md, project-level)
naming:
  Outpost_replaces: WepDep

# Footer
backlog_refs:
  - "#56 — built-in GS parameter editor candidate (open question: how N is set at match start)"
  - "#57 — voluntary Outpost demolition mechanic (Stage 1.x)"
  - "#59 — border post sprite (S1.1 dot-sign placeholder → bespoke BorderPost NewGRF object S1.7)"
  - "#60 — hut sprite revisit (temporary-vs-permanent theme mismatch, S1.7)"
  - "#70 — Materiel/MATE rename"
  - "#71 — spiralling-conquest offense"

last_derived_from: design/concept.md @ 2026-05-21
