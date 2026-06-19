/*
 * config.nut — Stage 1 tunables for the Battle mod GS.
 *
 * Edit values in this file. If running from a loose folder (the
 * recommended setup for testing), the changes apply next launch.
 *
 * If running from a tar, rebuild and reinstall first:
 *     cd mod/gs && tar -cf ../build/warworks_gs.tar .
 *     cp mod/build/warworks_gs.tar ~/Documents/OpenTTD/game/
 *
 * NOTE: Use `.` not `*.nut` — globbing only `*.nut` excludes the
 * lang/ subdirectory, so GSText(GSText.STR_WARWORKS_BRIEFING, ...)
 * fails at runtime with "STR_WARWORKS_BRIEFING does not exist".
 * This bit the 1.10 Bananas upload.
 *
 * OpenTTD must be fully restarted to pick up changes. New values
 * apply at the next new game.
 *
 * --- What is tunable here ---
 * Anything in this table is runtime / GS-controlled. Values that
 * live in the NewGRF (compile-time) are noted below for reference
 * but cannot be edited here — see mod/newgrf/warworks.nml.
 *
 * --- What lives in warworks.nml (recompile-only) ---
 *   fund_cost_multiplier  : Outpost fund price. Currently 0 (free).
 *   substitute            : Industry visual template (Factory).
 *   life_type             : IND_LIFE_TYPE_PROCESSING (no auto-close).
 *   map_colour            : Minimap colour (194 = red).
 *   produce_256_ticks     : Consumes 1 MATE per ~256 ticks (~8/month).
 */

Config <- {

    // ---------------------------------------------------------------
    // Player economy
    // ---------------------------------------------------------------

    // Stage 1.10 (revised 2026-06-03, Option 1) — pre-HQ cash is
    // intentionally minimal: enough to cover the engine's HQ build
    // fee plus a small buffer for retries, too small to fund any
    // meaningful infrastructure or industry. The real budget unlocks
    // when the player places their HQ inside the corner radius —
    // see `hq_placement_reward` below.
    //
    // Pre-HQ industry funding is GS-refunded (HandleIndustryOpen
    // gate); pre-HQ relocation fees are also refunded by the GS
    // until the HQ-corner-validity check passes, so a misplaced
    // HQ doesn't self-bankrupt the player.
    // 2026-06-13: bumped from £10k to £9,999,999 — autopilot human-rig
    // builder was removed, player builds their own infrastructure.
    starting_cash = 9999999,

    // Stage 1.10 — borrowing ceiling, in pounds. Written into the
    // engine's `difficulty.max_loan` setting at GS start. 0 disables
    // loans entirely (current model). Note: starting_cash +
    // max_loan_amount is the player's total opening spend capacity.
    max_loan_amount = 0,

    // Stage 1.10 — one-shot reward credited to the company the first
    // time the GS sees a HQ inside the corner radius
    // (PollHQRelocationFor). Replaces the previous "set balance to
    // £1M up front" approach: now the player has to place their HQ
    // CORRECTLY to unlock the real budget. Idempotent via
    // hq_reward_paid flag.
    // Stage 2.2B (backlog #120, 2026-06-15) — bumped 500_000 → 600_000
    // to compensate for the engine fund cost the player now sees on the
    // Outpost dialog (see #90). Mirrors V1.12 polish bundle.
    hq_placement_reward = 600000,

    // RETIRED (Stage 1.10 L6) — kept defined at 0 so old save data
    // that still references `bonus_pending` does not blow up. The
    // RegisterCompany hook no longer reads this; the £1M target is
    // ApplyStartingFinances above. Delete after a couple of stages
    // if no straggler save files reference it.
    starter_cash_bonus = 0,

    // Stage 1.10 L2 — Chebyshev-tile radius around the nearest map
    // corner within which the HQ must be placed. The GS validates on
    // first HQ sighting and on every relocation; an invalid target is
    // snapped to the nearest corner-area land tile via
    // BuildCompanyHQ + a news entry.
    hq_corner_max_distance = 10,

    // Stage 1.10 — match length in in-game months, used to compute the
    // "victory decided on the first day of year ####" wording in the
    // welcome briefing. Concept §11 "(c) Time limit fallback" sets the
    // baseline at 30 months. The actual end-of-match enforcement still
    // lives in CheckVictory / time-limit logic (Stage 2+); this knob
    // is currently only consumed by the briefing text builder.
    match_months = 30,

    // Stage 1.10 — number of Outposts each company funds for free.
    // The cost charged at industry-open is refunded for the first N.
    // After the count exceeds N, the player pays `outpost_build_cost_
    // production` each time. Pairs with the welcome briefing rule #2.
    outpost_free_count = 5,

    // ---------------------------------------------------------------
    // Post-gen starter setup (Stage 1.5 Phase 5)
    // ---------------------------------------------------------------
    //
    // At match start the GS runs a one-shot pass at each of the four
    // map corners (where companies begin) and:
    //   1. guarantees raw-resource coverage — at least one producer of
    //      each of the six Munitions Works inputs (Coal, Oil, Iron Ore,
    //      Grain, Livestock, Wood) within resource_radius tiles of the
    //      corner, funding missing vanilla industries via
    //      GSIndustryType.BuildIndustry;
    //   2. pre-places one Munitions Works and one Barracks near the
    //      corner so each company has a working chain end-point.
    //
    // Anchored on map corners rather than the HQ because no HQ exists
    // at match start (concept §11 "HQ in their corner" — the corner is
    // the anchor).
    resource_radius       = 40,   // Chebyshev tiles from the corner (40-tile square)

    // Stage 2.2B (backlog #121, 2026-06-16, ported from V1.12) — run
    // DryTheMap at game start: for each of the four corner zones
    // (each 2 * resource_radius half-side around the CornerAnchor),
    // raise every water tile so coastline / lakes don't block raw-
    // resource placement. Player wallet snapshotted + restored.
    // Set to false to skip (e.g. for water-heavy thematic maps).
    dry_map_terraform     = true,
    // V1.13 §3 (Stage 2.2B, 2026-06-18): side length (tiles) of each
    // per-corner terraform box. Box is anchored at the literal map
    // corner and extends `dry_map_side` tiles inward along each
    // axis. Default 5 → four 5×5 patches at NW/NE/SW/SE, just
    // enough for a 2×2 HQ + 3×3 Outpost per corner. V1.12's larger
    // 80/40-half-side approach over-terraformed and defaced
    // coastlines / shipping lanes.
    dry_map_side          = 5,
    // (Retired in Stage 1.7.) The Munitions Works / Barracks cost is
    // now solely whatever the engine charges via the NewGRF
    // fund_cost_multiplier (~£500,976 at game start). The GS no longer
    // trues the price up to a round design value — the small
    // integer-floor remainder is left on the player's bill. The only
    // GS-side adjustment that remains is the concept §11 "first of each
    // type is free" refund. No `facility_build_cost` knob is needed.
    // Corner anchor inset from the map edge, in tiles. 0 = the literal
    // map-corner tile (0,0) etc.; NearestLand then slides off the void/
    // water rim to the closest land by that corner. Raise to pull the
    // start zones further inland.
    starter_corner_margin = 0,
    // Vanilla cargo labels the Munitions Works consumes and the GS
    // guarantees coverage for. Wood = vanilla "Lumber"/timber.
    munitions_raw_labels  = ["COAL", "OIL_", "IORE", "GRAI", "LVST", "WOOD"],

    // Stage 1.9 / backlog #79 — raw-output pinning. RETIRED in Stage
    // 2.0C (2026-06-14) — the engine's CmdIndustrySetProduction asserts
    // (indspec->UsesOriginalEconomy()), which is false for vanilla raws
    // under the default smooth economy → crash on every call. Knobs
    // retained at their old defaults so old saves loading via
    // lifecycle.nut Load do not trip on a missing key; PinRawProduction
    // is now a no-op. See mod/gs/industries.nut for the full reasoning.
    raw_production_pin   = true,
    raw_production_level = 16,

    // ---------------------------------------------------------------
    // Outpost build cost (Stage 1.3)
    // ---------------------------------------------------------------
    //
    // The NewGRF keeps fund_cost_multiplier = 0 (the vanilla "Fund new
    // industry" dialog is free). The GS charges the real build cost on
    // ScriptEventIndustryOpen instead, so cost + 50% demolition refund
    // share a single source of truth here.
    //
    //   outpost_cost_mode:
    //     "production" — charge outpost_build_cost_production (£100k).
    //     "testing"    — charge nothing. Used during 1.x feature work.
    //
    // STAGE 1.5 AUDIT GATE: flipped to "production" by Stage 1.10
    // (2026-06-01) as part of the £50k starter + £1M HQ-reward +
    // £500k Outpost economy. Stage 1.5 Phase 8 verification stands.
    outpost_cost_mode = "production",

    // Production-mode Outpost build cost, in pounds. Bumped 2026-06-01
    // from £100,000 to £500,000 to match the Stage 1.10 economy
    // (post-HQ-reward budget = £1.05M; first 5 Outposts free; further
    // ones cost £500k each). Demolition refund is floor(0.5 * this).
    outpost_build_cost_production = 500000,

    // ---------------------------------------------------------------
    // ---------------------------------------------------------------
    // Stage 2.2B (backlog #134, 2026-06-17) — central register for
    // GS-side Money literals.
    //
    // POLICY: every literal Money value the GS charges, refunds, or
    // pre-credits MUST live here in base units. The engine applies
    // CurrencySpec.rate at display time so a single base value
    // renders correctly across GBP / USD / EUR / JPY. Any cost
    // available from the engine (industry build, vehicle build,
    // station tile, etc.) should be read live via the matching GS
    // API (GSIndustryType.GetConstructionCost etc.) so it tracks
    // inflation; only true magic numbers (refund approximations,
    // pre-credit headroom) live here.
    // ---------------------------------------------------------------

    // HQ-relocation refund approximation. Used by
    // mod/gs/hq.nut::_RefundEngineHQFee when a player is still
    // fixing their initial HQ placement (reward not yet paid). The
    // engine HQ build cost is _price[PR_BUILD_COMPANY_HQ] *
    // build_object_size (=4 for the 2x2 HQ) but no GS API exposes
    // the live value; this approximation lands close enough at
    // game start. If a future engine API exposes the real price,
    // wire it in there.
    hq_relocation_refund_approx = 8000,

    // DryTheMap pre-credit headroom. Wrapped between balance
    // snapshot + restore so the puppet company's wallet is unaffected
    // — only matters that it's >> any plausible map-wide terraform
    // bill. 1 billion base units covers worst-case 256×256 / 8-pass
    // raise on a heavily-watered map.
    dry_map_credit_buffer       = 1000000000,

    // Terraform rate-limit (Stage 1.3 Phase 3)
    // ---------------------------------------------------------------
    //
    // Written into the engine's native per-company terraform limiter
    // (Company::terraform_limit) at match start via
    // GSGameSettings.SetValue. All terraform draws — explicit toolbar
    // AND implicit track/road/station/etc. placement — share this pool.
    //
    //   terraform_frame_burst     : max tiles a company can hold at
    //                               once (the reservoir cap).
    //   terraform_per_64k_frames  : regen rate. One game month ≈ 30
    //                               days × 74 ticks ≈ 2220 frames;
    //                               12 × (65536 / 2220) ≈ 354 yields
    //                               ~12 tiles regenerated per month.
    //                               Refine in Phase 6/7 playtest.
    terraform_frame_burst    = 12,
    terraform_per_64k_frames = 354,

    // ---------------------------------------------------------------
    // Defense (Stage 1.2)
    // ---------------------------------------------------------------

    // Stockpile cap per Outpost, in units of MATE (Materiel).
    // Deliveries above this are wasted (drained by the production
    // callback). v1 baseline for the Medium 3×3 Outpost is 1000 —
    // matches concept §11 "Defense cap per Outpost".
    //
    // The GS reads this for the continuous radius formula
    //     defensive_component = 20 * min(1, stockpile / (P * cap))
    // even though the NewGRF physically enforces the absolute ceiling
    // — keep the two in sync if you tune.
    defense_cap_units = 1000,

    // Plateau threshold P for the radius formula. At stockpile = P *
    // cap the defensive component reaches its max of 20. Lower P =
    // defenders reach full radius cheaper (more headroom before the
    // spiral starts). 0.25 = 25% of cap, the concept-doc starting
    // value. Tune in Phase 5 playtest.
    radius_plateau_P = 0.25,

    // ---------------------------------------------------------------
    // Offense — Troops (Stage 1.4)
    // ---------------------------------------------------------------
    //
    // Troops (cargo label TRPS) are the Offense cargo. They are NOT
    // stockpiled in the Outpost — the NewGRF drains the incoming
    // buffer to zero on every arrival. The monthly delivered total is
    // counted by GSCargoMonitor.GetIndustryDeliveryAmount, polled once
    // per month in GatherOutposts.
    //
    // The offensive radius component uses a sqrt curve so each extra
    // tile of radius costs progressively more Troops:
    //     offensive_component = floor(k * sqrt(troops_delivered))
    // Troops delivered in month N extend the radius in month N+1
    // (one-month delay; Materiel acts immediately).
    //
    //   k=0.1  →  100 troops = +1 tile, 400 = +2, 900 = +3, 2500 = +5.
    // Offensive component also REQUIRES Materiel stockpile > 0 (a live
    // garrison) — same gate as the altitude bonus.
    //
    // NOTE: this k is duplicated as a sqrt-free threshold ladder in
    // mod/newgrf/warworks.nml (sw_outpost_more_text). Change both.
    radius_offense_k = 0.1,

    // Altitude multiplier coefficients (Stage 1.4 Phase 4). Both
    // helpers land as live GS code but are applied DORMANT in Stage
    // 1.4 — the values they scale (pressure absorption, enemy-targeted
    // pulse magnitude) are zero until Stage 2 wires the inputs. Gate
    // for BOTH is Materiel stockpile > 0 (the §11 "alive" threshold).
    //
    //   defense_alt_coef : Materiel absorption ×(1 + coef * altitude).
    //   offense_alt_coef : Troops pulse        ×(1 + coef * altitude).
    defense_alt_coef = 0.05,
    offense_alt_coef = 0.10,

    // ---------------------------------------------------------------
    // Territory
    // ---------------------------------------------------------------

    // [LEGACY — Stage 1.0/1.1] Fixed Chebyshev radius. Stage 1.2
    // replaces this with the continuous formula above; left here as
    // a fallback constant for the Phase 3 transition and as the
    // hard upper bound on the defensive component. Do not raise
    // without updating the formula.
    territory_radius = 20,

    // Outpost footprint dimensions (tiles), used to centre the
    // territory claim square on the visible watch tower rather than
    // the NW anchor tile that GSIndustry.GetLocation returns. The
    // claim centre is anchor + (floor(w/2), floor(h/2)). Stage 1's
    // Medium Outpost is 3×3 → offset (1,1) = the tower tile. When the
    // 5×5 Outpost lands, bump these to 5/5 (offset 2,2) — no code
    // change needed (backlog #67).
    outpost_footprint_w = 3,
    outpost_footprint_h = 3,

    // Character (or short string) used for the body of a perimeter
    // sign. The actual sign text is prefixed with an SCC colour
    // code (e.g. SCC_RED) so the dot inherits the owning company's
    // primary livery colour.
    sign_character = ".",

    // Maximum decay TTL, in weeks, for a perimeter sign that is no
    // longer on the boundary of the controlled territory. Each
    // obsolete sign is assigned a random TTL between 1 and this
    // value; one tick (= 1 game week) later that TTL counts down,
    // and the sign vanishes when it hits zero. Gives the border a
    // "fading out" feel when an Outpost depletes or changes hands
    // instead of all the signs disappearing at once. Default 8 ≈ a
    // two-month soft fade.
    border_sign_decay_weeks_max = 8,

    // Stage 1.8 (#59) — Auz Fences border-marker integration.
    //
    // When the AuzObjects Fences NewGRF is loaded, the GS places a
    // real fence object on each perimeter tile (via
    // GSObjectType.BuildObject + GSObjectType.ResolveNewGRFID) instead
    // of dropping a coloured dot-sign. If the pack is not installed,
    // the GS silently falls back to the sign-based perimeter so the
    // mod still runs end-to-end.
    //
    //   border_fence_grfid             : 4-byte GRF ID of the source
    //                                    NewGRF (Auz Fences = 0x47477002).
    //   border_fence_object_local_id   : object index local to that
    //                                    GRF. 0x24 = "Wire Mesh" — a
    //                                    chain-link panel that reads
    //                                    as a "fenced frontier".
    //   border_fence_view              : view index passed to
    //                                    BuildObject. 0 picks the
    //                                    canonical orientation.
    //
    // To swap fence type (e.g. to Picket = 0x08, Brick = 0x0D),
    // change `border_fence_object_local_id`. To depend on a different
    // pack (e.g. AuzObjects Military's "Fences (4)" object), change
    // `border_fence_grfid` to that pack's GRF ID and the local id to
    // the matching object index. The mod's LICENSES.md must be
    // updated whenever a new soft-dependency pack is introduced.
    /* Stage 1.8 v2 — perimeter marker swapped from Auz Fences
     * (GRF 0x47477002 object 0x24 = Wire Mesh) to our own
     * warworks.grf border_flag object (GRF 0x4A500101 object 3).
     * The flag is 2CC-tinted to the owning company's primary
     * colour (replacing the per-company SCC dot signs) and
     * OBJ_FLAG_IRREMOVABLE, so the player cannot bulldoze the
     * border. The GS still removes flags from the perimeter as
     * territory shifts — see RemoveBoundaryMarker. */
    border_fence_grfid           = 0x4A500101,
    border_fence_object_local_id = 3,
    border_fence_view            = 0,

    // ---------------------------------------------------------------
    // Stage 2.0 — pulse damage system (combat sandbox)
    // ---------------------------------------------------------------
    //
    // Concept §S2-3 pulse formula:
    //   damage = min(int(MATE_delivered * pulse_constant_k / d),
    //                MATE_delivered / 2)
    // with d = Chebyshev distance between attacker and target Outpost
    // claim_centres.
    //
    //   pulse_constant_k   : proximity-leverage constant (numerator).
    //                        At k=10 the cap T_alloc/2 is hit at d <= 20.
    //                        Raising k flattens the cap further out
    //                        (more damage at longer range); lowering it
    //                        pulls the cap closer. Soak-rig Phase 7
    //                        sweep is k in {5, 10, 15, 20}.
    //   pulse_auto_range   : Chebyshev range cap for the auto-targeting
    //                        modes. Enemy Outposts outside this radius
    //                        are skipped (no target). Phase 7 sweep is
    //                        range in {20, 40, 60}.
    pulse_constant_k = 10,
    pulse_auto_range = 40,

    // Stage 2.0 §S2-3a — NewGRF-callback drain mechanism.
    //
    // Pulse damage is applied by the GS encoding the damage amount
    // into the engine's production_level field via
    // GSIndustry.SetProductionLevel. The Outpost NewGRF's periodic
    // production callback detects the prod_level change and
    // subtracts (level - 4) * drain_quantum_mate MATE from the
    // accepted-cargo buffer; idempotent via the perm-register signal
    // tracker (mod/newgrf/warworks.nml sw_outpost_periodic).
    //
    //   drain_quantum_mate  : MATE units subtracted per prod_level
    //                         step above the baseline of 4. 9 MATE
    //                         per step gives a workable encoding
    //                         range of 9..1116 MATE per pulse
    //                         (signal values 5..128).
    //   drain_sleep_ticks   : how long the GS waits between setting
    //                         the drain signal and resetting to 4.
    //                         Must be > 256 (one full produce_256_ticks
    //                         period) so the NewGRF callback is
    //                         guaranteed to see and act on the signal.
    //                         300 ticks ≈ 4 seconds at default speed.
    drain_quantum_mate = 9,
    drain_sleep_ticks  = 300,

    // ---------------------------------------------------------------
    // Stage 2.0 — manual combat test / "training dummy" opponent
    // ---------------------------------------------------------------
    //
    // When training_dummy_enabled = true, the GS auto-spawns one
    // enemy Outpost at the opposite map corner from the human's
    // starter, tags it with a sentinel owner id (training_dummy_owner),
    // and tops up its MATE stockpile to training_dummy_topup every
    // month so it stays alive as a stable attack target. The player
    // can then build a supply line + their own Outpost in range and
    // attack the dummy through the pulse pipeline.
    //
    // The dummy NEVER fires back — it has no MATE delivered (the
    // monthly top-up bypasses GSCargoMonitor) so its mate_delivered
    // is always 0, so RunPulsePipeline skips it as an attacker. Pure
    // target practice.
    //
    // No second AI / second human is required. The sentinel owner id
    // is just a number that doesn't match the human's company id,
    // which is enough to satisfy FindNearestEligibleEnemy's
    // "tgt_owner != attacker_owner" filter.
    //
    //   training_dummy_enabled   : master switch. Default false so
    //                              normal play is unaffected.
    //   training_dummy_owner     : sentinel company id for the dummy.
    //                              99 = far outside any real
    //                              ScriptCompany id range.
    //   training_dummy_topup     : MATE units re-applied every month.
    //                              1000 matches defense_cap_units so
    //                              the dummy starts at 100% radius.
    training_dummy_enabled = true,
    training_dummy_owner   = 99,

    // Stage 2.0 — dummy train size. The Outpost's NewGRF periodic
    // drain (produce_outpost_periodic) consumes ~10 MATE per 256-tick
    // fire, ~8 fires/month = ~80 MATE/month natural decay. To keep
    // the dummy a stable target rather than a saturated one, the
    // train should deliver slightly MORE than that: ~85-100/month.
    //
    // 2 MATE-refitted wagons + OF_FULL_LOAD lands roughly there
    // depending on the railtype's wagon capacity. Bump up if the
    // dummy's stockpile is observed retreating during a playtest;
    // bump down if it stays saturated at 1000.
    training_dummy_wagons  = 5,

    // autopilot_human + the autopilot_* sizing knobs were removed
    // 2026-06-13. Player now starts with Config.starting_cash and
    // builds their own infrastructure. The MaybeAutopilotHuman /
    // BuildAutopilotHumanRig methods are deleted from testharness.nut.

    // Stage 2.0 — name of the bundled AI we look for to identify
    // the dummy's company slot. The AI sets its company name to
    // exactly this string in mod/ai/warworks_dummy/main.nut; the GS
    // matches on that string in RegisterCompany. If the player loads
    // a different AI (e.g. AAAHogEx or a custom one), the GS won't
    // detect a dummy and the rig won't build.
    //
    // To use a different AI, change BOTH the string the AI sets via
    // AICompany.SetName(...) AND this knob.
    training_dummy_ai_name = "Warworks Dummy",

    // Stage 2.0 — rig placement. The GS searches for a flat 14x7
    // region within `training_dummy_search_radius` Chebyshev tiles
    // of map center, then builds the s1.7-style rig (depot + 2
    // stations + track + train) on it. Smaller radius = closer to
    // exact center but may fail on hilly maps; larger = more chance
    // of finding flat land.
    training_dummy_search_radius = 90,

    // ---------------------------------------------------------------
    // Stage 1 enforcement
    // ---------------------------------------------------------------

    // Number of in-game months from company founding during which no
    // enforcement runs (no demolition, no depletion checks). Lets the
    // player set up an Outpost and supply line without being killed
    // by the rules before they understand them.
    grace_months = 9,

    // ---------------------------------------------------------------
    // Victory
    // ---------------------------------------------------------------

    // Fraction of buildable map tiles a company must claim (cover
    // with stocked Outpost territory) to trigger sudden-death
    // victory. 0.75 = 75% (raised 2026-06-02 from 0.5). The threshold
    // is also rendered into the welcome briefing intro paragraph
    // (BuildWelcomeBody) so the player always sees the live number.
    // Stage 2+ keeps the same knob but evaluates per company.
    victory_tile_ratio = 0.75,

    // ---------------------------------------------------------------
    // HQ relocation (Stage 1.6)
    // ---------------------------------------------------------------
    //
    // Concept §11 "HQ relocation (LOCKED — native button trigger,
    // snap-back)". The player triggers a relocation with the vanilla
    // company-window "Relocate HQ" button. The GS detects it on the
    // daily poll, snaps the real HQ back to its old tile, spawns the
    // HQConstructionSite NewGRF object at the chosen target, and runs
    // this countdown. At the end the real HQ moves to the target.
    //
    //   hq_relocation_months : length of the construction window, in
    //                          in-game months. Concept §11 baseline =
    //                          18 (~54 real minutes at default speed).
    //                          The countdown is date-based (target =
    //                          start date + this many months) so
    //                          calendar-length variance does not drift
    //                          the timer.
    hq_relocation_months = 18,

    // ---------------------------------------------------------------
    // Stage 2.3a — foreign-infrastructure sweep refund
    // ---------------------------------------------------------------
    //
    // Concept §S2-5 calls for a "full refund of tile build cost" when
    // the monthly sweep clears foreign infrastructure. The GS API
    // exposes no retrospective build-cost lookup, so the sweep
    // captures the engine-charged demolition cost via GSAccounting
    // and refunds (demo_cost × this multiplier). Default 5 is a
    // working approximation — build cost is typically 4-6× demolish
    // cost for the affected classes (rail, signals, stations,
    // depots, airports, bridges, tunnels). Tunable via the soak-rig
    // config matrix:
    //
    //   sweep_refund_multiplier = 0   → no refund (owner eats demo cost)
    //   sweep_refund_multiplier = 1   → demo-cost-zero-out (sweep is
    //                                   free, no build-cost recovery)
    //   sweep_refund_multiplier = 5   → ~build-cost refund (default)
    //   sweep_refund_multiplier > 10  → over-refund (sweep profitable)
    //
    sweep_refund_multiplier = 5,

    // ---------------------------------------------------------------
    // Logging
    // ---------------------------------------------------------------

    // Set true for per-tile / per-Outpost log lines, false for terse.
    verbose_logging = true,

};
