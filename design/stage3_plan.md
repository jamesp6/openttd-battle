# Stage 3 — AI implementation plan (QuartermasterAI)

**Session conventions (READ BEFORE STARTING any 3.x implementation):**

- **Mod scope only — no engine fork.** NewGRF + Squirrel GS / AI only. Do NOT edit `src/*.cpp`, run `cmake`/`make`/`ninja`, or propose engine patches / Tier D changes. If a mechanic seems to need engine work, STOP and surface. See `CLAUDE.md` top + concept §11 top.
- **Caveman mode OFF.** Normal prose per `CLAUDE.md` §14.
- **One clarification at a time.** ONE decision per response, explicit A/B/C/D.
- **Write tests as you go.** Matching scripted-test scenario in `testing/scenarios/` same session; run `scripts/ottd-test`. Phase not done until its test is green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors to Unraid (`\\192.168.178.101\documents\code\openttd-battle\`), the VM, the Mac OpenTTD dir; Windows laptop pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. Extend for new artifacts; verify a run.

---

> **Split out of Stage 2 on 2026-06-21.** The AI (QMTR fork + GS→AI
> sign channel + battle-strategy layer + utility function + soak)
> was sub-stages 2.4–2.8; renumbered here as 3.0–3.8. All AI design
> locked 2026-06-18 (concept §6, 14 locks) is banked and executes
> here.
>
> **Entry preconditions:**
> 1. Stage 2 complete — **human playtest validated the loop**
>    (`design/stage2_plan.md`).
> 2. **Quartermaster rename + BaNaNaS upload** done at the 2→3
>    boundary (concept §11). AI is built against the renamed GS/GRF.
> 3. 2.3d landed — `logical_owner` shadow ownership available
>    (Stage 3 surrender + capture-gating read it).
>
> **Exit gate: soak-green** (AI-vs-AI + savegame replay). This is
> the riskiest, heaviest block — deferred behind human testing so
> the AI is designed against observed real play, not assumed play.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §6 "AI implementation approach" — the 14
>   locks (2026-06-18) are immutable inputs
> - `design/concept.md` §14 GS-data-exposure (a)–(e) — **blocks 3.1**
> - `design/stage2_plan.md` — Stage 2 (mechanics) it sits on
> - `design/stage2_ai.md` — older AI notes (seam map stale, redone
>   at 3.0)

## Sub-stage table

| # | (was) | Name | Scope | Deliverable |
|---|---|---|---|---|
| **3.0** | 2.4 | QuartermasterAI fork prep | Clone AAAHogEx into `ai/quartermaster-ai/` (verify rename complete). Vanilla soak baseline. Re-map seams against AAAHogEx flat-16-file layout → `design/stage3.0_notes.md`, replacing stale `design/stage2_ai.md §2`. | Renamed AI passes soak unchanged; new seam map committed. |
| **3.1** ⚠️ **BLOCKED** | 2.5 | GS→AI sign channel (read-only) | ⚠️ Blocked on §14 GS-data-exposure concept session (a)–(e), raised 2026-06-19. The 14 §6 locks need more than `OUTPOST2\|id\|owner\|mode`: `frontier_flag` + `new_claim_tiles` projection (#2/#4), own-vs-enemy tile view (#1/#13), `logical_owner` (#11). Expect schema bump → `OUTPOST3` or TLV/JSON-in-sign. Lock (a)–(e) in concept FIRST, then finalise this spec. | (post-lock) GS publishes the AI-required fields; QMTR parses a view matching GS state. |
| **3.2** | 2.6 | Battle-strategy skeleton | New `BattleStrategy` class. No-op `Tick`, logging-only `BattleScan`. Wire into AAAHogEx `main.nut` top loop, monthly maintenance, save/load. No behaviour change. | Integration passes baseline soak unchanged; `BattleScan` log surfaces parsed Outpost view monthly. |
| **3.3** | 2.7a | AI decision primitives | §6 #1/#6/#12. `UtilityScore` = **projected own tile count** (pure territory-maximise, NOT composite); `PrioritiseTarget`; `ShouldGateVehicle` = **hybrid pause-then-sell** (`grace_pause_months`=3); reactivation = any priority bump. `battle_paused` AIGroup + `paused_since_month`. Unit tests. | Pure-territory score; pause-then-sell + reactivation verified. |
| **3.4** | 2.7b | Outpost siting + truck-mode apply | §6 #2/#3. `PickNextOutpostTile` = frontier-greedy `score=new_claim−overlap·α−logistics·β` + **hard contiguity gate** + NewGRF 10-Manhattan spacing floor. Hook into truck-mode build + vehicle loops. Soak vs vanilla (truck-only). | Siting picks contiguous well-spaced high-score tiles; A/B non-regression. |
| **3.5** | 2.7c | Propagation rail / ship / air | Same hook pattern across `railbuilder.nut`, `water.nut`, `air.nut`. Per-mode soak baseline. | All four modes use BattleStrategy; baseline for 3.6. |
| **3.6** | 2.7d | AAAHogEx neuter + cash-gated cargo focus | §6 #5/#7/#8. Gate profit decisions behind `battle_active`. **Cash-gated hybrid cargo** (MATE-first whitelist while cash > `cash_floor` £200k, hysteresis £220k; native loop below floor). Vehicle-sell suppression. Construction-site no-policy confirm. **NO event layer (#8 deletes it).** A/B soak. | Profit-fights-territory gone; cash-gated MATE focus measurable. |
| **3.7** | 2.7e | Frontier-first allocator + surrender + tile-share halt | §6 #4/#9/#10/#13. **Frontier-first MATE allocator** (frontier→interior, pulse tile-conversion gate). Surrender (cash floor + zero owned, reads 2.3d `logical_owner`). Tile-share halt at 75%. **NO endgame phases (#9); NO loan-override (moot).** Full-stack A/B vs vanilla. | Full QMTR stack wins ≥ 60% vs vanilla; static profile, no phases. |
| **3.8** | 2.8 | Soak coverage + Stage 3 exit | Soak matrix over `pulse_constant_k`, `pulse_auto_range`, `victory_tile_ratio`, grace, AI knobs (`α`, `β`, `cash_floor`, `grace_pause_months`, `surrender_cash_floor`). Filter desync / AI deadlock / runaway. Exit check: AI completes matches at expected rate; player beats AI on defaults; no recurring anomaly. | Stage 3 done gate signed off; Stage 4 (polish) unblocked. |

## Critical-path dependencies

- **Entry:** Stage 2 human-test exit + Quartermaster rename + 2.3d done.
- 3.0 first (independent; renames + seam map + baseline).
- **3.1 BLOCKED** on §14 (a)–(e) concept session. After lock: needs
  3.0 (AI in tree) + Stage-2 ownership matrix + 2.3d `logical_owner`.
- 3.2 needs 3.0 + 3.1.
- 3.3 needs 3.2.
- 3.4 needs 3.3.
- 3.5 needs 3.4.
- 3.6 needs 3.5.
- 3.7 needs 3.6 (+ 2.3d for surrender).
- 3.8 last.

**Total Stage 3 sub-stage count: 9** (3.0, 3.1 ⚠️blocked, 3.2,
3.3, 3.4, 3.5, 3.6, 3.7, 3.8).

## Open questions

- **AI design re-lock before 3.6/3.7 — REQUIRED.** The §6 locks
  (2026-06-18) were written single-cargo + Medium-only. Two
  mechanics now invalidate parts of them and must be folded into
  ONE re-lock pass before the allocator/siting sub-stages:
  - **Dual cargo (concept §D-6):** #4 allocator + #5 cargo
    whitelist assume MATE-first; now Troops + Materiel both route.
  - **Outpost size tiers (Stage 2.6, moved 2026-06-24):** #2
    siting score hard-codes radius-20 ring + 10-Manhattan spacing
    + single cap; three sizes break all three.
  Re-lock once, against the human-tested Stage 2 mechanics.
- **§14 GS-data exposure (a)–(e) — OPEN, blocks 3.1.** Concept
  session required (frontier_flag / new_claim projection /
  own-vs-enemy / tile-share / schema versioning). Opener in §14.
- **decay-mode AI tuning (S2-0 Q3c) — DEFERRED, backlog #147.**
  Ship persist-tuned QMTR; tune siting+allocator under `decay`
  after first decay soak. Q3a (per-mode allocator) vs Q3b (accept
  degraded) decided on soak evidence.
- **AAAHogEx won't found Outposts unaided** (not profitable) — no
  cheap "dumb AI for soak" exists, so the AI moves as one block;
  this is why Stage 3 is a single heavy stage, not drip-fed.

## File locations

- Task docs: `design/stage3.0_tasks.md` … `stage3.8_tasks.md`.
- Concept locks: `design/concept.md` §6 (14 AI locks), §14.
- AI working copy: `ai/quartermaster-ai/`. Upstream ref:
  `~/openttd-battle/.refs/AAAHogEx/` (read-only).
- Seam map (to write at 3.0): `design/stage3.0_notes.md`.
- Older AI notes (stale): `design/stage2_ai.md`.
