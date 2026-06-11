# Stage 2.7c — Propagation to rail / ship / air + final A/B soak

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Repeat the 2.7b truck-mode hook pattern across the other
> three mode managers. Final A/B soak across all four modes.
> Last AI sub-stage before exit prep (2.8).
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/stage2.7a_tasks.md` — primitives.
> - `design/stage2.7b_tasks.md` — truck-mode hook pattern.
> - `design/stage2.4_notes.md` — seam map (per-mode build +
>   vehicle loops).
> - `ai/quartermaster-ai/railbuilder.nut`, `water.nut`, `air.nut`.
>
> **Stage 2.7c scope:**
> 1. Rail-mode `PrioritiseTarget` + `ShouldGateVehicle` hooks.
> 2. Ship-mode hooks.
> 3. Air-mode hooks.
> 4. Full four-mode A/B soak vs vanilla AAAHogEx.
> 5. Iterate utility weights if results suboptimal.

---

## Locked decisions (carried)

- Same hook pattern across all four modes per 2.7b precedent.
- Targeting stays `nearest`.
- Iterate weights between modes if A/B shows regression.

---

## Phase 0 — Prerequisites

- 2.7b green + soak baseline established for truck-only.

---

## Phase 1 — Rail-mode hooks

- Per 2.4 seam map: locate rail-mode `BuildNewLine()` /
  `BuildNewRoute()` and vehicle-check loop in
  `railbuilder.nut` + `trainroute.nut`.
- Hook `PrioritiseTarget` before profit logic.
- Hook `ShouldGateVehicle` before profit-driven disposal.

**Tests:**
- Soak: rail+truck modes enabled; assert no regression vs 2.7b
  baseline.

**Exit:** rail-mode hooks operational.

---

## Phase 2 — Ship-mode hooks

- Per 2.4 seam map: locate ship-mode build + vehicle loops in
  `water.nut`.
- Same hook pattern.

**Tests:**
- Soak: rail+truck+ship enabled; assert no regression.

**Exit:** ship-mode hooks operational.

---

## Phase 3 — Air-mode hooks

- Per 2.4 seam map: locate air-mode build + vehicle loops in
  `air.nut`.
- Same hook pattern.

**Tests:**
- Soak: all four modes enabled; assert no regression.

**Exit:** air-mode hooks operational.

---

## Phase 4 — Full A/B soak

- Ad-hoc batch:
  - Cell A: vanilla AAAHogEx, all four modes.
  - Cell B: QMTR + battle layer, all four modes.
  - Same map, same seed, 10 runs each, 30 months.
- Metrics:
  - Win rate per cell.
  - Territory share at match end.
  - MATE throughput per match.
  - Pause-cycle counts (does QMTR pause excessively?).
  - Crash counts (does sweep crash QMTR's trains?).

**Exit:** QMTR not worse than vanilla; ideally better in win rate
or territory share.

---

## Phase 5 — Weight iteration

- If QMTR loses: iterate `qmtr.w_*` knobs.
- Re-run reduced-cell A/B.
- Document chosen weights in `design/stage2.7c_notes.md`.

**Exit:** stable weight set.

---

## Phase 6 — Concept doc updates + handoff

- Update concept §6 if any locked-AI assumption proves wrong.
- Update `design/stage2_ai.md` §3 — interface now matches
  implementation across all four modes.
- Write `design/stage2.7c_notes.md`.
- Hand off to 2.8 (soak coverage + exit).

---

## Reference index

- `ai/quartermaster-ai/battle.nut`.
- `ai/quartermaster-ai/railbuilder.nut`, `trainroute.nut`,
  `water.nut`, `air.nut`, `road.nut`.
- `design/stage2.4_notes.md` — seam map.
- Concept §6.

---

## Out of scope for 2.7c

- Stage 2 exit verification — 2.8.
- Multi-mode targeting per Outpost — Stage 3 polish.
- AI sign write-back — Stage 3 polish.
- Outpost size tier siting — Stage 3.
