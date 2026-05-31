/*
 * config.nut — Stage 1 tunables for the Battle mod GS.
 *
 * Edit values in this file. If running from a loose folder (the
 * recommended setup for testing), the changes apply next launch.
 *
 * If running from a tar, rebuild and reinstall first:
 *     cd mod/gs && tar -cf ../build/warworks_gs.tar *.nut
 *     cp mod/build/warworks_gs.tar ~/Documents/OpenTTD/game/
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

    // One-off cash bonus granted to the human company at game start
    // (on ET_COMPANY_NEW). Default OpenTTD start is ~£100,000 with
    // the standard loan; 100_000_000 = £100M. Stage 1.2 raised this
    // from £10M because the new Materiel Plant + longer
    // supply chains under continuous radius eat budget faster than
    // the Stage 1.0/1.1 fixed-radius prototype.
    starter_cash_bonus = 100000000,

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

    // Stage 1.9 / backlog #79 — raw-output pinning.
    //
    // The engine random-walks vanilla raw-industry production over time
    // which can under-supply the Munitions Works during slumps. The GS
    // re-applies GSIndustry.SetProductionLevel each month on every raw
    // producer of a munitions_raw_labels cargo, holding the level near
    // `raw_production_level`. The engine still walks between our pins —
    // smooth_change=true on the call means the drift is gradual rather
    // than jumpy — but the long-term mean is anchored.
    //
    //   raw_production_pin    : master kill switch. Disable to fall back
    //                           to vanilla random-walk behaviour.
    //   raw_production_level  : engine production multiplier, 4 (=25%)
    //                           to 128 (=800%). 16 = 100% = vanilla
    //                           default — predictable without changing
    //                           absolute scale. Raise if supply at the
    //                           Outpost feels too thin.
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
    // STAGE 1.5 AUDIT GATE: this MUST be flipped to "production" before
    // any competitive match. Stage 1.5 Phase 8 verifies it. The flip
    // needs no recompile — edit this value and restart OpenTTD.
    outpost_cost_mode = "testing",

    // Production-mode Outpost build cost, in pounds. Concept §11 v1
    // baseline = £100,000. Demolition refund is floor(0.5 * this).
    outpost_build_cost_production = 100000,

    // ---------------------------------------------------------------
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
    // "fading out" feel when an Outpost depletes or is destroyed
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

    // Fraction of buildable map tiles the player must claim (cover
    // with stocked Outpost territory) to trigger Stage 1 victory.
    // 0.5 = 50%. Stage 1 has only the human company so this is
    // essentially "dominate half the map". Stage 2+ replaces this
    // with a competitive condition.
    victory_tile_ratio = 0.5,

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
    // Logging
    // ---------------------------------------------------------------

    // Set true for per-tile / per-Outpost log lines, false for terse.
    verbose_logging = true,

};
