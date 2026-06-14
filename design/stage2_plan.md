# Stage 2 — implementation plan (2.x sub-stages)

**Session conventions (READ BEFORE STARTING any 2.x implementation):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Source of truth for Stage 2 execution. References:
> `design/concept.md` §6 (Stage 2 prose), §11 "Stage 2 territory
> + combat locks (2026-06-04)", §11 "Stage 2 scope reduction
> (2026-06-04)". The latter trimmed Stage 2 from "full mechanic"
> to "minimum combat + AI". This plan implements the trimmed scope.

## Scope reminder (from concept §11)

- **Single cargo:** MATE. Deliveries top up stockpile AND fuel
  end-of-month pulse. No Troops cargo.
- **Single targeting mode:** `nearest` for everyone (player + AI).
- **Single Outpost size:** Medium 3×3.
- **M2 hold-until-claimed** territory transitions.
- **Pulse formula:** `damage = min(int(MATE_delivered × 10 / d), MATE_delivered / 2)`.
- **Foreign-infra sweep** per concept §S2-5.
- **Stage 3 + 4 dropped.** No custom industry chain, no
  dual-cargo split.

## Sub-stage table

| # | Name | Scope | Deliverable |
|---|---|---|---|
| **2.0** | Combat-mechanic sandbox | Standalone scenario harness. Single-cargo pulse mechanic implemented in GS. Two-Outpost test: A delivers MATE; pulse fires at B; B's stockpile drains (§S2-3a NewGRF-callback drain); M2 transitions observable. AI-less; manual or scripted deliveries. Soak rig: matrix test of distance values and delivery rates. | Pulse mechanic green; concept §S2-3 formula verified end-to-end in scripted tests; constants `pulse_constant_k`, `pulse_auto_range`, `drain_quantum_mate` tuneable per soak run. |
| **2.0B** | Refactor `mod/gs/main.nut` into per-domain modules | Pure refactor, no behaviour change. Split 5800-line monolith into ~10 named modules (`main.nut`, `lifecycle.nut`, `hq.nut`, `industries.nut`, `territory.nut`, `combat.nut`, `setup.nut`, `victory.nut`, `events.nut`, `testharness.nut`, `util.nut`). Extend `scripts/ottd-test` to copy multi-file `mod/gs/` into scenario rundir. Verify full scripted-test suite passes unchanged. | `main.nut` ≤ 800 lines; 2.2/2.3{a,b,c} land into the right module instead of growing a mega-file. |
| **2.0C** ✅ **COMPLETE 2026-06-14** | Fix failing scripted tests | Bugfix-only. Triage and resolve regressions accumulated across 2.0 + 2.0B. Known failures: `s1.3` (numerical drift on facility cost/refund), `s1.5_placement_coverage` (engine crash at `Industry::RecomputeProductionMultipliers` via `SetProductionLevel`), `s1.6_hq_multicompany` (multi-co setup regression; `the index '0' does not exist`), `s2.0_simultaneous` (empty log). Each fix decided per-scenario: test-vs-code based on whether the assertion conflicts with a locked Stage-2 decision. NO feature work, NO concept revision; if a fix requires either, surface to user. | Shipped: bash-3 runner `args[@]` guard, `-G "$SEED"` seed pinning (default seed=3) since cfg `generation_seed` is `SettingFlag::NotInConfig`-ignored, `s1.3` test expectations updated to the Stage 1.10 £500k/£250k lock, and `PinRawProduction` retired (engine asserts `UsesOriginalEconomy()` on vanilla raws under default Smooth economy — user-confirmed feature drop, no backlog). `s1.6_hq_multicompany` + `s2.0_simultaneous` were already PASS before triage. Final scripted-test suite: 46/46 PASS on VM, twice in a row at seed=3. Phase 6 soak skipped on user direction; see `design/stage2.0c_notes.md`. |
| **2.1** | Cross-co demolition spike | Per `design/stage2.1_spike_plan_draft.md`. Throwaway 2-co map. Probe `GSTile.DemolishTile` cross-company per tile class. Probe `BuildRailDepot` / `BuildShipDepot` under puppeted owner mode. Probe `BuildVehicle` cross-co. Probe `SendVehicleToDepot` + `SellVehicle` under puppet. | Per-tile-class verdict matrix recorded in `design/stage2.1_notes.md`. Any class that refuses across the board triggers a redesign of the §S2-5 sweep path for that class. |
| **2.2** | Two-player territory rules + win condition | Productionise the M2 transition matrix from spike findings. Implement monthly sequence per §S2-4 (Troops sum → pulses → damage → radii → claim matrix → M2 transitions). Win condition 75% (already in `Config.victory_tile_ratio`) per company. Match duration knob. | Two human players can play a complete game with a working win screen. |
| **2.3a** | Foreign-infrastructure sweep core | §S2-5 infra-side: foreign-tile detection, per-class demolition (rail, signals, waypoints, rail bridges/tunnels, depots, airports, all station types), refund, grace-skip, ascending-id ordering, wreckage cleanup, cargo-loss news. Vehicle handling deferred to 2.3b/c. | Sweep loop cleanly each month; per-class demolition paths land. |
| **2.3b** | Train sacrificial-crash mechanism | §S2-5 train handling: depot sells, escape attempt, adjacent-buildable depot path, extension-rail fallback, bridge/tunnel-trapped fallback. Most mechanically gnarly piece in Stage 2 — isolated for context coherence. | Trapped trains crash via sacrificial mechanism; wreckage clears within 3 months. |
| **2.3c** | Ship + plane + road-vehicle handling | §S2-5 for non-train classes: ships build-depot-and-sell; planes sell-in-hangar + SendToDepot; RVs no treatment. | All three classes handled; loopholes documented. |
| **2.4** | QuartermasterAI fork prep | Clone AAAHogEx into `ai/quartermaster-ai/` (already partially done — verify rename complete). Run vanilla soak to baseline. Re-map seams against AAAHogEx flat-16-file layout — replaces stale `design/stage2_ai.md §2`. | Renamed AI passes soak unchanged; new seam map committed in place of stale one. |
| **2.5** | GS→AI sign channel (read-only) | GS emits `OUTPOST2\|industry_id\|owner\|mode` signs at monthly tick + on Outpost state changes. QMTR reads via `AISignList` / `AISign.GetName` in its `DoStep` place-scan. QMTR builds internal Outpost view from parsed signs. | GS writes signs; QMTR logs a parsed Outpost view that matches GS state. End-to-end without engine work. AI side does NOT write back signs in v1. |
| **2.6** | Battle-strategy skeleton in QMTR | New `BattleStrategy` class in QMTR. No-op `Tick`, logging-only `BattleScan`. Wire into AAAHogEx `main.nut` top loop, monthly maintenance, event dispatch, save/load. No AI behaviour change yet. | Integration passes baseline soak unchanged; `BattleScan` log surfaces parsed Outpost view monthly. |
| **2.7a** | AI utility primitives | `UtilityScore`, `PrioritiseTarget(cargo)`, `ShouldGateVehicle(vehicle)` with pause path. Per-company `battle_paused` AIGroup. Save/load. Unit-style tests only — no mode-manager hooks yet. | Algorithm primitives green; pause/unpause cycle works. |
| **2.7b** | Outpost siting + truck-mode apply | Greedy `PickNextOutpostTile` siting algorithm. Hook 2.7a primitives into truck (road) mode manager — fastest iteration cycle. Manual playtest + soak vs vanilla AAAHogEx (truck-only). | Truck-mode AI uses BattleStrategy; A/B shows non-regression. |
| **2.7c** | Propagation rail / ship / air | Same hook pattern across `railbuilder.nut`, `water.nut`, `air.nut`. Per-mode soak baseline. | All four modes use BattleStrategy; baseline established for 2.7d work. |
| **2.7d** | AAAHogEx neuter + cargo focus + event response | Gate inherited profit-driven decisions behind `battle_active` flag. Force MATE-first cargo selection. Suppress vehicle sells on territorial routes. Override cash gating for territorial builds. Wire 3 event types (`BE_OWN_STOCKPILE_CRITICAL`, `BE_OWN_OUTPOST_CAPTURED`, `BE_ENEMY_ADVANCE`) into `HandleBattleEvent`. A/B soak vs 2.7c. | Profit-fights-territory gone; events drive reactions; MATE focus measurable. |
| **2.7e** | Endgame + cash-deficit override + multi-Outpost coordination | Endgame detection (NORMAL/NEAR/CLOSE/IMMINENT phases). Push-aggression weight scaling per phase. Loan-override for IMMINENT emergency builds. Single-pass MATE allocator across all own Outposts (replaces independent per-route allocation). Final A/B vs vanilla AAAHogEx. | Full QMTR stack wins ≥ 60% vs vanilla; endgame play visibly distinct. |
| **2.8** | Soak coverage + Stage 2 exit | Stage 2 soak objectives: matrix runs over `pulse_constant_k`, `pulse_auto_range`, `victory_tile_ratio`, grace duration. Filter for desync, AI deadlock, runaway expansion. Stage 2 exit-criteria check: AI completes 60-month matches at expected rate; player can beat AI on default settings; soak detects no recurring anomaly types. | Stage 2 done gate signed off; Stage 3 (polish) unblocked. |

## Critical-path dependencies

- 2.0 blocks 2.0B (refactor only safe after the latest feature work
  lands; 2.0 lands `combat.nut`-bound code first, then 2.0B
  extracts it).
- 2.0B blocks 2.0C (run 2.0C only after the refactor has settled,
  so failures are diagnosed against the final module layout).
- 2.0C blocks every subsequent feature stage. Do NOT start 2.1 /
  2.2 / 2.4 with a red test suite — fix the red first.
- 2.0 blocks 2.2 (via 2.0B → 2.0C).
- 2.1 blocks 2.3a (per-tile-class verdicts).
- 2.3a blocks 2.3b + 2.3c (sweep core wraps the vehicle handling).
- 2.3b and 2.3c are independent of each other; can run in parallel.
- 2.2 + 2.3{a,b,c} land Stage 2's player-facing mechanic. Should be
  playable by humans here.
- 2.4 is independent of 2.0–2.3; can run in parallel as a separate session.
- 2.5 needs 2.4 (AI in tree) + 2.2 (GS-side ownership matrix to emit).
- 2.6 needs 2.4 + 2.5.
- 2.7a needs 2.6.
- 2.7b needs 2.7a.
- 2.7c needs 2.7b.
- 2.7d needs 2.7c.
- 2.7e needs 2.7d.
- 2.8 last.

**Total sub-stage count: 17** (2.0, **2.0B**, **2.0C**, 2.1, 2.2,
2.3a, 2.3b, 2.3c, 2.4, 2.5, 2.6, 2.7a, 2.7b, 2.7c, 2.7d, 2.7e, 2.8).

## Held over / parked

- **`design/stage2.1_spike_plan_draft.md`** — implementation plan
  from earlier session. Will resume at 2.1.
- **`design/stage2_ai.md`** — older AI design notes; banner says
  partially stale. To be rewritten during 2.4 + 2.6.
- **Stage 3 cleanup** — remove Barracks NewGRF + Munitions Works
  remnants. Backlog item to file post-2.0.
- **Hold-until-claimed prior backlog note** — fetched into the
  M2 lock-set during the 2026-06 planning session; the
  resulting transition matrix (concept §S2-2) is the
  authoritative version.

## Open questions (not resolved here)

- **Pulse `T_alloc` source under single cargo** — confirmed as
  MATE delivered this month. Stockpile growth happens
  simultaneously. Is there a cap or proportion question? Not
  currently locked; revisit if playtest shows imbalance.
- **AI utility function detailed shape** — territory-maximize,
  damage-maximize, composite? Surfaces at 2.7.
- **Multiplayer pacing** — match length under M2 sticky.
  Surfaces at 2.2 + 2.8 soak.
- **Concept §11 cleanup of legacy Materiel + Troops references**
  — many lines in §11 still describe the dual-cargo model.
  Backlog item: full §11 sweep to align with single-cargo
  scope cut. Lower priority than implementing.

## File locations

- Concept locks: `design/concept.md` §6, §11 "Stage 2 territory
  + combat locks (2026-06-04)", §11 "Stage 2 scope reduction
  (2026-06-04)".
- Spike plan: `design/stage2.1_spike_plan_draft.md`.
- AI design notes (stale, to rewrite): `design/stage2_ai.md`.
- QMTR working copy: `ai/quartermaster-ai/`.
- AAAHogEx reference: `~/openttd-battle/.refs/AAAHogEx/`
  (read-only).
- Soak rig operator guide: `testing/soak-rig.md`.
- Backlog API: `./scripts/backlog`.
