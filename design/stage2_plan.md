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
> (2026-06-04)".
>
> **AI SPLIT OUT 2026-06-21.** Stage 2 = two-player **mechanics,
> human-tested** only (sub-stages 2.0–2.3d). The AI (QMTR fork +
> sign channel + battle layer + soak) moved to **Stage 3** — see
> `design/stage3_plan.md` (was sub-stages 2.4–2.8, renumbered
> 3.0–3.4). Stage 2 exit gate = **human playtest validates the
> loop**, NOT soak-green. The **Quartermaster rename + BaNaNaS
> upload** (concept §11) sits at the 2→3 boundary, before any AI
> work and before two-player BaNaNaS distribution.

## Scope reminder (from concept §11)

- **DUAL cargo (restored 2026-06-23, concept §11 "Dual-cargo
  restoration").** **Materiel (MATE)** = stockpiled / defends /
  drained by pulses. **Troops (TRPS)** = unstockpiled / consumed
  monthly / drives the offensive pulse. Sourced via the **Barracks
  chain** (Materiel + Passengers → Troops). Supersedes the
  2026-06-04 single-cargo cut.
- **Pulse formula:** `damage = min(int(Troops_delivered × 10 / d),
  Troops_delivered / 2)`, drained from target **Materiel**.
- **Single targeting mode:** `nearest` for everyone.
- **Single Outpost size:** Medium 3×3.
- **M2 hold-until-claimed** territory transitions.
- **Foreign-infra sweep** per concept §S2-5.
- **Industry-chain simplification stays** (single Munitions Works →
  Materiel; no Food/Petrol/Weps/Ammo tree). Only the dual-cargo
  front-line + Barracks-for-Troops returns (concept §D-9).

## Sub-stage table

| # | Name | Scope | Deliverable |
|---|---|---|---|
| **2.0** | Combat-mechanic sandbox | Standalone scenario harness. Single-cargo pulse mechanic implemented in GS. Two-Outpost test: A delivers MATE; pulse fires at B; B's stockpile drains (§S2-3a NewGRF-callback drain); M2 transitions observable. AI-less; manual or scripted deliveries. Soak rig: matrix test of distance values and delivery rates. | Pulse mechanic green; concept §S2-3 formula verified end-to-end in scripted tests; constants `pulse_constant_k`, `pulse_auto_range`, `drain_quantum_mate` tuneable per soak run. |
| **2.0B** | Refactor `mod/gs/main.nut` into per-domain modules | Pure refactor, no behaviour change. Split 5800-line monolith into ~10 named modules (`main.nut`, `lifecycle.nut`, `hq.nut`, `industries.nut`, `territory.nut`, `combat.nut`, `setup.nut`, `victory.nut`, `events.nut`, `testharness.nut`, `util.nut`). Extend `scripts/ottd-test` to copy multi-file `mod/gs/` into scenario rundir. Verify full scripted-test suite passes unchanged. | `main.nut` ≤ 800 lines; 2.2/2.3{a,b,c} land into the right module instead of growing a mega-file. |
| **2.0C** ✅ **COMPLETE 2026-06-14** | Fix failing scripted tests | Bugfix-only. Triage and resolve regressions accumulated across 2.0 + 2.0B. Known failures: `s1.3` (numerical drift on facility cost/refund), `s1.5_placement_coverage` (engine crash at `Industry::RecomputeProductionMultipliers` via `SetProductionLevel`), `s1.6_hq_multicompany` (multi-co setup regression; `the index '0' does not exist`), `s2.0_simultaneous` (empty log). Each fix decided per-scenario: test-vs-code based on whether the assertion conflicts with a locked Stage-2 decision. NO feature work, NO concept revision; if a fix requires either, surface to user. | Shipped: bash-3 runner `args[@]` guard, `-G "$SEED"` seed pinning (default seed=3) since cfg `generation_seed` is `SettingFlag::NotInConfig`-ignored, `s1.3` test expectations updated to the Stage 1.10 £500k/£250k lock, and `PinRawProduction` retired (engine asserts `UsesOriginalEconomy()` on vanilla raws under default Smooth economy — user-confirmed feature drop, no backlog). `s1.6_hq_multicompany` + `s2.0_simultaneous` were already PASS before triage. Final scripted-test suite: 46/46 PASS on VM, twice in a row at seed=3. Phase 6 soak skipped on user direction; see `design/stage2.0c_notes.md`. |
| **2.1** | Cross-co demolition spike | Per `design/stage2.1_spike_plan_draft.md`. Throwaway 2-co map. Probe `GSTile.DemolishTile` cross-company per tile class. Probe `BuildRailDepot` / `BuildShipDepot` under puppeted owner mode. Probe `BuildVehicle` cross-co. Probe `SendVehicleToDepot` + `SellVehicle` under puppet. | Per-tile-class verdict matrix recorded in `design/stage2.1_notes.md`. Any class that refuses across the board triggers a redesign of the §S2-5 sweep path for that class. |
| **2.2** | Two-player territory rules + win condition | Productionise the M2 transition matrix from spike findings. Implement monthly sequence per §S2-4 (Troops sum → pulses → damage → radii → claim matrix → M2 transitions). Win condition 75% (already in `Config.victory_tile_ratio`) per company. Match duration knob. | Two human players can play a complete game with a working win screen. |
| **2.2B** | Post-2.2 backlog absorption | Bug prereqs (#99, #100, #110, #111), V1.12 UX/UI port pass (#112, #113, #114, #115, #116, #117, #118, #120, #123), and news + UI visualisation (#82, #24, #89, #119, #124, #90). 2.2 closed before this work could be slotted; 2.2B sits on the closed-2.2 baseline. #125 already rejected as superseded by #90 (2026-06-15). | 19 backlog ids closed; save schema bumped; full test suite green back-to-back; territory + Goals + news polished. |
| **2.3a** | Foreign-infrastructure sweep core | §S2-5 infra-side: foreign-tile detection, per-class demolition (rail, signals, waypoints, rail bridges/tunnels, depots, airports, all station types), refund, grace-skip, ascending-id ordering, wreckage cleanup, cargo-loss news. Vehicle handling deferred to 2.3b/c. | Sweep loop cleanly each month; per-class demolition paths land. |
| **2.3b** | Train sacrificial-crash mechanism | §S2-5 train handling: depot sells, escape attempt, adjacent-buildable depot path, extension-rail fallback, bridge/tunnel-trapped fallback. Most mechanically gnarly piece in Stage 2 — isolated for context coherence. | Trapped trains crash via sacrificial mechanism; wreckage clears within 3 months. |
| **2.3c** | Ship + plane + road-vehicle handling | §S2-5 for non-train classes: ships build-depot-and-sell; planes sell-in-hangar + SendToDepot; RVs no treatment. | All three classes handled; loopholes documented. |
| **2.3d** | Overrun-Outpost capture (logical-ownership) | §6 #11 (2026-06-18). GS shadow `logical_owner` per Outpost; capture on centre-tile M2 flip at end-of-month; deliveries credited to logical_owner only (others dropped); pulses fire from logical owner; stockpile inherited; `<New>-CAP-<orig>` label; save schema. GS Squirrel only, no engine/NewGRF change. Slots after 2.3c; unblocks AI surrender (#10) + capture-gating (#6/#12). | Captures fire on centre-tile overrun; ownership coherent across save/load; AI can read logical_owner. |
| **2.4** | Dual cargo + boats + border-marker rework (MERGED) | Three coupled content/visual workstreams in one sub-stage (user merge 2026-06-23). **(A) Dual-cargo restoration** — concept §11 D-1..D-5: reactivate `TRPS` cargo + **Barracks** (Materiel+Passengers→Troops, both in `warworks.nml`); GS pulse driver = Troops_delivered; drain target Materiel; radius = `defensive(Materiel)+offensive(Troops)+altitude`; wire Barracks into supply graph; placeholder conversion ratio (§D-7). **(B) Boats carry both cargoes** — §D-8: ship types refittable to MATE + TRPS; water supply + troop-projection routes. **(C) Border-marker rework** — build-through markers (#59; tree/decorative-style or GS-remove-on-pass per §S2-9) + water demarcation (#148; buoy/sign, passable to ships). Foundational for Stage 3 AI. | Two cargoes live (Troops pulse, Materiel defend); Barracks produces Troops; ships haul both; markers don't block builds; owned water demarcated; scripted tests green. |
| **2.5** | Configurable-GS mode-merge + M1 decay economy | One GS, `undefended_tile` knob (concept S2-0): `persist`/M2 ↔ `decay`/M1 selectable from config, no code fork — switch flips both territory transition (sticky vs revert) AND infra handling (foreign sweep vs self-demolish-on-reversion). **M1 economy folded in (2026-06-26):** S2-0a auto-balanced passive Materiel drain `C·R·B/A` (C=0.5) + S2-0b time limit `T₀+k·A/P` — decay only; persist keeps placeholder drain + fixed 30-month clock. Standing reqs: bump `info.nut` stage label (NOT the `OPGS` key); add `-Mode persist\|decay` to the Windows deploy script. Tasks: `design/stage2.5_tasks.md`. | Single GS validated BOTH modes (switch + decay economy + time limit) from one build, no per-mode fork; full scripted suite green each mode; spike report. |
| **2.6** | Outpost size tiers (moved from Stage 4, 2026-06-24 opt D) | Concept §11:773-784 + §3 move note. Add **Small 1×1** + **Large 5×5** alongside Medium 3×3: three NewGRF industry types, footprint-scaled Materiel caps (100 / 1000 / 2500) + costs (£50k / £? / £500k). GS siting/cost/radius read per-size cap. Human-tested before the AI so the §6 siting (#2) + allocator (#4) re-lock absorbs sizes once (with dual-cargo §D-6). Needs 2.4 (per-size Materiel cap). | Three sizes fundable + playable; per-size cap/cost/radius correct; scripted tests green. |
| **2.7** | Quartermaster rename + BaNaNaS (boundary stage) | Concept §11 "Quartermaster rename + BaNaNaS distribution". Rename GS/GRF (Warworks → Quartermaster), class names, save keys, BaNaNaS metadata; first two-player BaNaNaS upload. Final Stage 2 sub-stage — runs after all mechanics (incl. 2.6 sizes), immediately before Stage 3 (so AI builds against the renamed mod). Distinct from backlog #38 (AI-script rename). | Renamed mod uploads to BaNaNaS; Stage 3 builds against renamed GS/GRF. |
| _(artillery train)_ | _Stage 4 by default; may pull before Stage 3 on tester appetite (2026-06-24 opt D). No AI dependency._ | | |
| _(sweep bugs)_ | _#152–155 — handled in **2.3d**, not a separate sub-stage (user, 2026-06-23)._ | | |

## Critical-path dependencies

- 2.0 blocks 2.0B (refactor only safe after the latest feature work
  lands; 2.0 lands `combat.nut`-bound code first, then 2.0B
  extracts it).
- 2.0B blocks 2.0C (run 2.0C only after the refactor has settled,
  so failures are diagnosed against the final module layout).
- 2.0C blocks every subsequent feature stage. Do NOT start 2.1 /
  2.2 / 2.4 with a red test suite — fix the red first.
- 2.0 blocks 2.2 (via 2.0B → 2.0C).
- 2.2 blocks 2.2B (post-2.2 backlog absorption sits on the closed
  2.2 baseline).
- 2.2B blocks 2.3a (territory bug prereqs + V1.12 ports stabilise
  `territory.nut` + the test runner before sweep work lands).
- 2.1 blocks 2.3a (per-tile-class verdicts).
- 2.3a blocks 2.3b + 2.3c (sweep core wraps the vehicle handling).
- 2.3b and 2.3c are independent of each other; can run in parallel.
- 2.3d (overrun-capture) needs 2.3c done (runs in the same monthly
  sequence; reads post-M2 ownership). Slots after the sweep group.
- 2.3d blocks the AI surrender (#10) + capture-gating (#6/#12)
  behaviour in 3.3 / 3.7 — those read `logical_owner`.
- **2.4 (merged dual-cargo + boats + markers)** needs 2.2
  (mechanics) + 2.0 (pulse). Foundational for Stage 3 AI. Internal
  order: dual-cargo (A) first, boats (B) after A, markers (C)
  need 2.2 territory — parallelisable with A/B.
- 2.5 (mode-merge spike) independent — can run early / parallel
  (de-risks the configurable-GS approach).
- **2.6 (Outpost size tiers)** moved from Stage 4 (2026-06-24 opt
  D). Needs 2.4 (per-size Materiel cap). Human-tested before the
  AI so the §6 siting/allocator re-lock absorbs sizes once.
- Sweep follow-up bugs (#152–155) fold into **2.3d**, not a
  separate sub-stage.
- 2.2 + 2.3{a,b,c,d} + 2.4 + 2.5 + 2.6 land Stage 2's player-facing
  mechanic. **Stage 2 exit = human playtest validates the loop.**
- **2.7 = Quartermaster rename + BaNaNaS** — final Stage 2
  sub-stage, after all mechanics, immediately before Stage 3.
- Artillery train stays Stage 4 unless tester appetite pulls it
  earlier (no AI dependency).
- Stage 3 (AI) then begins — see `design/stage3_plan.md`. Note
  Stage 3 reads 2.3d's `logical_owner` (surrender, capture-gating)
  and is gated by the §14 GS-data-exposure concept session.

**Total Stage 2 sub-stage count: 14** (2.0, **2.0B**, **2.0C**,
2.1, 2.2, **2.2B**, 2.3a, 2.3b, 2.3c, **2.3d**, **2.4** dual-cargo
+ boats + markers (merged), **2.5** mode-spike, **2.6** Outpost
size tiers, **2.7** Quartermaster rename + BaNaNaS). Sweep bugs
#152–155 handled in 2.3d. Artillery train = Stage 4 unless tester
appetite pulls it earlier. AI sub-stages (3.0–3.8) live in
`design/stage3_plan.md`. (2.4–2.7 reuse numbers the AI vacated in
the 2026-06-21 split — Stage 2 namespace, distinct from Stage 3.)

## Held over / parked

- **`design/stage2.1_spike_plan_draft.md`** — implementation plan
  from earlier session. Will resume at 2.1.
- **`design/stage2_ai.md`** — older AI design notes; banner says
  partially stale. To be rewritten during 2.4 + 2.6.
- **Scope-cut cleanup** — remove Barracks NewGRF + Munitions Works
  remnants (dropped old-Stage-3/4 artifacts). Backlog items #84/#85.
- **Hold-until-claimed prior backlog note** — fetched into the
  M2 lock-set during the 2026-06 planning session; the
  resulting transition matrix (concept §S2-2) is the
  authoritative version.

## Open questions (not resolved here)

- **Pulse `T_alloc` source under single cargo** — confirmed as
  MATE delivered this month. Stockpile growth happens
  simultaneously. Is there a cap or proportion question? Not
  currently locked; revisit if playtest shows imbalance.
- **AI utility function detailed shape — RESOLVED 2026-06-18.**
  §6 #1: pure territory-maximise (projected own tile count). NOT
  composite, NOT damage-maximise. Stage 3.3a conforms.
- **§14 GS-data exposure (a)–(e) — OPEN, blocks Stage 3.1** (the
  sign channel, was 2.5). Concept session required to lock how GS
  publishes frontier_flag / new_claim projection / own-vs-enemy
  tiles / tile-share / schema versioning. Opener prompt in §14.
  Tracked in `design/stage3_plan.md`.
- **Multiplayer pacing** — match length under M2 sticky.
  Surfaces at 2.2 (human playtest) + Stage 3.4 soak.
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
