# Stage 2.5 — Configurable-GS mode-merge + M1 decay economy

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

> **NO SUB-STAGES.** This is ONE sub-stage. The three parts below
> (A mode switch, B M1 decay economy, C M1 time limit) are **phase
> groups in this single doc**, not `2.5a/2.5b/2.5c` files. Do not
> split.

> **SCOPE MERGE (2026-06-26).** The original 2.5 row was the mode-
> merge spike only (territory-transition switch). The **M1 decay-
> economy laws S2-0a + S2-0b** (locked 2026-06-21/24) are **folded
> in** per user direction — proving the mode *switch* without the
> economy that makes `decay` actually *play* is half a deliverable.

---

## STANDING REQUIREMENTS (apply to every phase — do not skip)

These two are called out because they have been silently dropped
before (version-discipline failures across 2.3/2.4):

1. **`mod/gs/info.nut` MUST be updated as part of this sub-stage.**
   - Bump the human-readable stage label in `GetName()` /
     `GetShortName()` description to reflect **Stage 2.5** so a
     tester can see at a glance which build is loaded (a stale
     cached GS must never be mistaken for the new one).
   - The sync script's auto-stamp (`~/scripts/sync-openttd-battle`,
     "BUILD NUMBER" block) bumps the unified build number + date
     into `info.nut` + the GRF on content change — **verify it
     actually fires** for this work (check `info.nut` version line
     changed + the log line), do not assume.
   - **Do NOT change `GetShortName()`'s unique key** (`OPGS`) — that
     is the BaNaNaS lineage key, reserved for the 2.7 rename
     (concept §11 "Quartermaster rename"). Only the human-readable
     label/description changes here.

2. **The sync scripts MUST be maintained — but NO mode switching
   in the Windows scripts.** Mode selection is a **GS setting**
   (see Phase A1): the player picks `persist`/`decay` in the Game
   Script configuration dialog when they select the GS at game
   start. There is **no `-Mode` deploy flag**, no per-deploy
   `config.nut` rewrite. The Windows scripts just deploy the GS;
   the tester flips the mode in-game like any other GS setting.
   - If 2.5 introduces any new file / dir / NewGRF or GS-tar
     artifact, extend `~/scripts/sync-openttd-battle` so Unraid +
     VM + the Windows pull location all receive it, and verify a
     sync run (log). That is the only sync-maintenance obligation
     here.

---

> **Read first:**
> - `CLAUDE.md` §13, §14, §11a (soak rig), §12 (sync + release area)
> - `design/concept.md` §S2-0 (the `undefended_tile` knob —
>   **immutable spec**), §S2-0a (M1 decay-rate law), §S2-0b (M1
>   time-limit law)
> - `design/concept.md` §S2-2 (M2 transition matrix), §S2-5
>   (foreign-infra sweep — runs under `persist` only)
> - `design/concept.md` §11 "Dual-cargo restoration" D-1..D-10 —
>   the decay law drains **Materiel** (S2-0a is dual-cargo
>   reconciled; `R` = gross Materiel-equiv production)
> - `mod/gs/territory.nut`, `combat.nut`, `lifecycle.nut`,
>   `sweep.nut`, `config.nut`, `main.nut`
> - `design/stage2.4_notes.md` (dual cargo now live — the law
>   drains Materiel)
>
> **Spike framing (carried from the plan):** the deliverable is a
> SINGLE configurable GS that serves BOTH modes from ONE build,
> with **no per-mode code fork**. Both modes must pass the scripted
> suite from the same GS tar. A per-mode `if (Config.undefended_tile
> == ...)` branch at the few decision points is fine; a forked file
> tree is not.

---

## Locked decisions (from concept — immutable)

- **§S2-0.** `undefended_tile` ∈ {`persist`, `decay`}, default
  `persist`. **Exposed as a GS setting** (info.nut `AddSetting` —
  player picks it in the Game Script config dialog at game start),
  read via `GSController.GetSetting` once at match start, frozen
  for the match. Bundles two coupled rules:
  - `persist` (M2): undefended tile (owned + 0 claimants) holds
    previous owner; §S2-5 foreign-infra sweep runs.
  - `decay` (M1): undefended tile reverts to neutral;
    self-demolish-on-reversion replaces §S2-5 (remove the previous
    owner's own rail/road/station/depot on any tile that flipped
    owned→neutral this month, `GSCompanyMode(X)`, full refund,
    reuse §S2-5 demolition machinery, always self-puppet).
- **§S2-0a (M1 decay economy).** Per-Outpost passive **Materiel**
  drain is DERIVED, not hand-set, so M1 difficulty auto-balances
  to the map:
  ```
  decayrate = C · R · B / A        (per-Outpost, Materiel units/month)
    C = difficulty fraction (knob), default 0.5
    R = gross Materiel-equivalent raw production reachable at match
        start (sum raw-producer output × Munitions Works ratios
        Raw×1 / Goods×2 / Steel×4)
    A = buildable map area (tiles)
    B = one fed Outpost's coverage area (≈ radius-20 footprint; const knob)
    N = A / B  (Outposts to blanket the map; decayrate = C·R/N)
  ```
  - `(1−C)·R` is the offensive Materiel headroom (Barracks budget);
    at C=0.5 a clean 50/50 defence/offence split.
  - **decay mode ONLY.** `persist` keeps its existing placeholder
    passive constant.
  - Read once at match start; `decayrate` frozen for the match.
- **§S2-0b (M1 time limit).** Replaces the fixed 30-month clock in
  `decay` only:
  ```
  T = T₀ + k · (A / P)             (months)
    T₀ = bootstrap floor (knob), default 6
    k  = months per per-player-tile (knob), default 7.3e-4
    P  = company count at match start (team play sharing one
         company counts as 1, NOT headcount)
  ```
  - `persist` (M2) keeps the fixed 30-month competitive clock.

**Defaults set here (tunable; confirm in soak):**
- **`undefended_tile` = GS SETTING** (info.nut `AddSetting`),
  default `persist`. The ONLY player-facing match-ruleset choice —
  selected in the GS config dialog at game start (NOT a
  `config.nut` constant, NOT a deploy flag). The tuning knobs
  below stay `config.nut` constants (soak-tuned, not player-
  facing); promote to GS settings later only if player-selectable
  difficulty is wanted.
- `Config.decay_difficulty_c = 0.5`
- `Config.outpost_coverage_b = <radius-20 coverage const>` (set to
  the same coverage constant the radius/claim code already uses)
- `Config.decay_time_t0 = 6`
- `Config.decay_time_k = 0.00073`
- R/A measurement method = sum of start-of-match raw-producer
  output across buildable tiles, converted via Munitions ratios;
  `A` = buildable tile count. Both read once at match start.

---

## Phase 0 — Prerequisites

- 2.4 complete: dual cargo live (Materiel defends / Troops project
  / Barracks chain). The decay law drains **Materiel**.
- 2.2 territory + claim matrix + §S2-2 M2 transitions live.
- 2.3a–d foreign-infra sweep (§S2-5) live (decay mode reuses its
  demolition machinery for self-demolish-on-reversion).
- `config.nut` knob plumbing exists.

**Exit:** dual-cargo + territory + sweep baselines green; new
knobs added to `config.nut` with defaults above.

---

## Part A — Configurable mode switch (S2-0)

### Phase A1 — GS setting + match-start freeze

- **`undefended_tile` is a GS SETTING, not a `config.nut`
  constant.** Declare it in `mod/gs/info.nut` via `AddSetting` +
  `AddLabels` (0 = `persist` default, 1 = `decay`), so it appears
  in the **Game Script configuration dialog** when the player
  selects the GS at game start. Mark it start-only (not in-game
  adjustable) — it defines the ruleset for the whole match.
- At match start read it via `GSController.GetSetting("undefended_tile")`,
  map to a frozen runtime flag; never re-read mid-match.
- Default (no player change) = `persist` (label 0).
- Surface the active mode in the welcome briefing / a startup log
  so testers + soak know which ruleset is live (soak run records
  must declare it — concept §S2-0).
- **Soak note:** the soak rig must be able to set this GS setting
  per run (it configures GS settings already). No Mac/Windows
  config-file edit — it is an in-game GS setting.

**Tests:**
- `s2.5_mode_default_persist.nut` — unset setting → persist flag.
- `s2.5_mode_set_decay.nut` — GS setting = 1 → decay flag set.
- `s2.5_mode_frozen.nut` — flag stable across the match (no
  mid-match re-read).

**Exit:** mode read once, frozen, observable.

### Phase A2 — Territory-transition branch (§S2-2 row)

- In the monthly territory recompute, the "owned + 0 claimants"
  matrix row branches on the frozen mode:
  - `persist` → previous owner (M2 sticky — existing behaviour).
  - `decay` → neutral.
- All other §S2-2 rows are mode-independent — leave untouched.
- Single branch point; **no forked transition code.**

**Tests:**
- `s2.5_persist_holds.nut` — owned tile, 0 claimants, persist → still
  owned next month.
- `s2.5_decay_reverts.nut` — same setup, decay → neutral next month.

**Exit:** the one transition row honours the mode.

### Phase A3 — Infra-handling branch (sweep vs self-demolish)

- `persist` → run the existing §S2-5 foreign-infra sweep.
- `decay` → run **self-demolish-on-reversion**: for each tile that
  flipped owned-by-X → neutral this month, demolish X's own
  rail/road/station/depot on it under `GSCompanyMode(X)`, full
  refund. Reuse the §S2-5 demolition routines (different trigger,
  always self-puppet — simpler than the cross-co sweep).
- Dispatch on the frozen mode at the top of the monthly infra pass.

**Tests:**
- `s2.5_persist_sweep_runs.nut` — persist: foreign infra on enemy
  territory demolished (existing §S2-5 path still green).
- `s2.5_decay_self_demolish.nut` — decay: a tile reverts to neutral
  with the owner's rail on it → rail demolished + refunded.
- `s2.5_decay_no_foreign_sweep.nut` — decay: the cross-co §S2-5
  sweep does NOT run (no foreign tiles to sweep — reversion is to
  neutral).

**Exit:** correct infra rule per mode; one dispatch, no fork.

---

## Part B — M1 decay economy (S2-0a)

### Phase B1 — Derive `decayrate` at match start

- At match start (decay mode only): compute `R` (sum raw-producer
  output × Munitions ratios), `A` (buildable tiles), `N = A/B`,
  then `decayrate = C · R · B / A`.
- Knobs: `Config.decay_difficulty_c`, `Config.outpost_coverage_b`,
  and the R/A measurement.
- Store the frozen `decayrate`; log the derived value + its inputs
  (R, A, N) for soak diagnostics.

**Tests:**
- `s2.5_decayrate_derives.nut` — on a fixed seed/map, assert
  `decayrate` matches `C·R·B/A` from independently-counted R + A.
- `s2.5_decayrate_persist_skip.nut` — persist mode: no derived
  decayrate (existing placeholder constant used).

**Exit:** `decayrate` derived + frozen in decay; persist untouched.

### Phase B2 — Apply per-Outpost passive Materiel drain

- decay mode, each monthly tick: drain every Outpost's **Materiel**
  stockpile by `decayrate` (floor 0). This is the M1 survival
  pressure; enemy pulses (if any AI/human opponents) stack ON TOP.
- Fits the existing monthly sequence (§S2-4) — apply alongside /
  before pulse-damage drain; both reduce the same Materiel
  stockpile. Order documented in `combat.nut`.

**Tests:**
- `s2.5_passive_drain_decay.nut` — decay: fed Outpost loses
  `decayrate` Materiel/month with no enemy action.
- `s2.5_passive_drain_floor.nut` — drain clamps at 0, no negative.
- `s2.5_passive_drain_persist_unchanged.nut` — persist: passive
  drain stays the existing placeholder constant.

**Exit:** auto-balanced passive Materiel drain live in decay only.

---

## Part C — M1 time limit (S2-0b)

### Phase C1 — Derive `T` at match start

- decay mode: `T = T₀ + k·(A/P)`; `P` = company count at match
  start (shared company = 1). Knobs `decay_time_t0`,
  `decay_time_k`. Store frozen months-to-end; log it.
- persist mode: keep the fixed 30-month clock (existing).

**Tests:**
- `s2.5_time_decay_derives.nut` — known A + P → `T` matches formula.
- `s2.5_time_persist_fixed.nut` — persist: still 30 months.

### Phase C2 — Wire into the match clock / victory timer

- The time-limit victory check (concept §11 win condition (d):
  most territory at time limit) uses the derived `T` in decay,
  the fixed 30 in persist.

**Tests:**
- `s2.5_time_decay_ends.nut` — decay match reaches `T` → time-limit
  victory fires (most-territory winner).
- `s2.5_time_persist_ends.nut` — persist match ends at month 30.

**Exit:** match length honours the mode.

---

## Phase Z — Version stamp + Windows + concept + handoff

- **info.nut (STANDING REQ 1):** confirm `GetName()` label shows
  Stage 2.5; confirm the sync auto-stamp bumped the build number +
  date (check the `info.nut` version line + the sync log). `OPGS`
  short-name unique key UNCHANGED.
- **Sync scripts (STANDING REQ 2):** NO mode switching in the
  Windows scripts — mode is a GS setting (Phase A1). Only obligation:
  if new artifacts were introduced, extend
  `~/scripts/sync-openttd-battle` and verify a sync run. (Confirm
  the README still documents the deploy scripts accurately; no
  `-Mode` flag.)
- **Spike report:** write `design/stage2.5_notes.md` — confirm a
  SINGLE GS build passed the full scripted suite in BOTH modes
  (the spike's pass condition); record the derived `decayrate` /
  `T` sanity values from a test map; note any knob retunes.
- **Concept:** if any default changed in implementation (C, B, T₀,
  k, the R/A method), update §S2-0a / §S2-0b to match.
- **Handoff to 2.6** (Outpost size tiers) — mechanics now mode-
  complete; both rulesets validated from one build.

---

## Reference index

- `mod/gs/config.nut` — new knobs (A1, B1, C1).
- `mod/gs/territory.nut` — transition-row branch (A2), claim/radius
  coverage const reused as `B`.
- `mod/gs/sweep.nut` — infra-handling dispatch (A3); reuse demolition
  routines for self-demolish-on-reversion.
- `mod/gs/combat.nut` — passive Materiel drain in the monthly
  sequence (B2).
- `mod/gs/lifecycle.nut` / `main.nut` — match-start derivation +
  freeze of mode / decayrate / T; match clock (C2).
- `mod/gs/info.nut` — version/stage label (STANDING REQ 1) +
  `undefended_tile` GS setting (`AddSetting`/`AddLabels`, A1).
- `mod/gs/main.nut` — `GSController.GetSetting("undefended_tile")`
  at match start (A1).
- `scripts/windows/` — deploy scripts unchanged for mode (mode is
  a GS setting); touch only if new artifacts (STANDING REQ 2).
- Concept §S2-0, §S2-0a, §S2-0b, §S2-2, §S2-5; §11 Dual-cargo D-10.

---

## Out of scope for 2.5

- Outpost size tiers — 2.6.
- Quartermaster rename + BaNaNaS — 2.7 (do NOT touch the `OPGS`
  unique key here).
- Stage 3 AI dual-cargo re-lock (§D-6 / K2) — Stage 3.
- QMTR per-mode tuning (backlog #147) — Stage 3 + soak.
- `decay_pulse_mult` (the P3 decay-pulse multiplier) — NOT added;
  pulses run same-formula both modes (concept §S2-0 P1) until soak
  shows a need.
- Any tuning of C / T₀ / k beyond shipping the locked defaults —
  soak pass, later.
