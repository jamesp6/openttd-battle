# Stage 3.2 — Battle-strategy layer skeleton in QMTR

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Drop a `BattleStrategy` class into QMTR with no-op `Tick` and
> logging-only `BattleScan`. Wire it into AAAHogEx's main loop,
> monthly maintenance, event dispatch, and save/load. NO behaviour
> change vs vanilla AAAHogEx yet — that's 3.3. This stage proves
> the skeleton survives soak.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §6 (Stage 3 AI subsections), AI implementation block
> - `design/stage2_ai.md` — older AI design notes, §3-7 still
>   useful as strategy-layer interface sketch (file names changed
>   from AdmiralAI to AAAHogEx)
> - `design/stage3.0_notes.md` — seam map against AAAHogEx
> - `design/stage3.1_tasks.md` — sign reader (provides
>   `_outpost_view` consumed here)
>
> **Stage 3.2 scope:**
> 1. New `BattleStrategy` class in QMTR.
> 2. Wire into `main.nut`: Init, top loop, monthly maintenance,
>    event dispatch, Save/Load.
> 3. `BattleScan` logs the current parsed Outpost view + a threat
>    summary (own vs enemy Outpost counts, stockpile totals,
>    cluster centroids).
> 4. No behaviour change — `Tick` is no-op; mode managers
>    unchanged.

---

## Locked decisions (carried from concept §6)

- `BattleStrategy` is a single class; no per-mode-manager
  proliferation in v1.
- Drives mode managers by setting goals, not by replacing their
  loops.
- Saves under main AAAHogEx save data via a single keyed entry.

---

## Phase 0 — Prerequisites

- 3.0 rename + soak baseline green.
- 3.1 sign reader populating `_outpost_view`.

---

## Phase 1 — Skeleton class

- New file `ai/quartermaster-ai/battle.nut`.
- Class `BattleStrategy`:
  - Constructor takes the QMTR instance reference.
  - `Tick()` — no-op.
  - `BattleScan()` — read `_outpost_view`; log summary every
    monthly tick.
  - `Save()` — return `{}`.
  - `Load(data)` — no-op.

**Tests:**
- Manual: log lines show `[BS] scan: own=N enemy=M ...` once a
  month.

**Exit:** class instantiable.

---

## Phase 2 — Wire into `main.nut`

- `Init()`: `this._battle = BattleStrategy(this);`
- `Start()` while-loop top: `this._battle.Tick();` before the
  cash-tiered build block.
- `DoMaintenance()`: add monthly timer calling
  `this._battle.BattleScan()`.
- `HandleEvents()`: after the existing switch, call
  `this._battle.HandleBattleEvent(...)` for unrecognized event
  kinds. (No event kinds in v1 — just stub.)
- `Save()` / `CallLoad()`: add/restore `"battle"` key.

**Tests:**
- Vanilla-soak baseline (5 matches, 18 months) — assert no
  regression vs 3.0 baseline.

**Exit:** integration passes baseline soak; `BattleScan` log
fires monthly.

---

## Phase 3 — Threat summary in BattleScan

- Compute and log:
  - `own_outposts: N`, `enemy_outposts: M`.
  - `own_stockpile_total`, `enemy_stockpile_total`.
  - `own_centroid`, `enemy_centroid` (mean Outpost tile).
  - `contested_tiles_estimate` (Outpost pairs within range 40 +
    eligible).
- No decisions; pure observability.

**Tests:**
- Manual: log lines parse + summarise correctly.

**Exit:** threat summary visible.

---

## Phase 4 — Save/Load round-trip

- Battle state stored under one key.
- Per concept §S2 D-rule: on load, rebuild internal Outpost view
  from signs on first scan; no persistence of the parsed view
  needed.
- Persistence in 3.2 is minimal: just the existence of the
  `"battle"` key under main save.

**Tests:**
- `s3.2_save_load.nut` (or equivalent AI-test scenario) — save
  mid-match, reload, assert AI continues without error.

**Exit:** save/load survives.

---

## Phase 5 — Soak baseline

- Submit 5-match soak with QMTR including battle skeleton.
- Compare to 3.0 baseline: should be identical in behaviour,
  similar runtime.
- Investigate any regression.

**Exit:** soak baseline holds.

---

## Phase 6 — Concept doc updates + handoff

- Update `design/stage2_ai.md` §3 strategy-layer sketch — file
  names corrected for AAAHogEx; mention `_outpost_view` source.
- Write `design/stage3.2_notes.md`.
- Hand off to 3.3 (AI utility function).

---

## Reference index

- `ai/quartermaster-ai/main.nut` — `Init`, `Start`, `DoMaintenance`,
  `HandleEvents`, `Save`, `CallLoad`.
- `ai/quartermaster-ai/battle.nut` — new file.
- `design/stage3.0_notes.md` — seam map.
- Concept §6.

---

## Out of scope for 3.2

- Any actual battle decision logic — 3.3.
- Per-mode manager modifications — 3.3.
- AI write-back signs — Stage 3.
