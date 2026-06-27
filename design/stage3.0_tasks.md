# Stage 3.0 — QuartermasterAI fork prep

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
  - **"Fork prep" in this stage's title refers to forking the AAAHogEx AI SCRIPT (a Squirrel-file clone + rename under `ai/quartermaster-ai/`) — NOT forking the OpenTTD binary.**
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Stand QMTR up as a working vanilla AI before adding any battle
> logic. Rename completion, API version bump (if needed), seam
> map against AAAHogEx flat layout. Replaces stale
> `design/stage2_ai.md §2`.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §6 (Stage 3 AI subsections), AI implementation
>   approach LOCKED block
> - `design/stage2_ai.md` — older AI design notes; banner notes
>   §§2-7 stale
> - `ai/quartermaster-ai/` — partial-rename working copy
> - `~/openttd-battle/.refs/AAAHogEx/` — upstream reference
>   (read-only)
>
> **Stage 3.0 scope:**
> 1. Finish rename of AAAHogEx → QuartermasterAI (HogeAI → QMTR
>    every body file).
> 2. Verify API version (`14` per `info.nut:22` — likely no
>    bump needed; confirm).
> 3. Vanilla-soak baseline — QMTR plays a complete 18-month
>    match without errors.
> 4. New seam map document against AAAHogEx's flat-16-file
>    layout, replacing stale §2 of `design/stage2_ai.md`.

---

## Locked decisions (carried from concept §6)

- Base AI: AAAHogEx (v115, 2026-03-18 fork point).
- Fork name: QuartermasterAI; short `QMTR`.
- Two-layer architecture: economy layer (inherited unchanged)
  + battle layer (new, lands in 3.2+).
- Sign channel one-way GS→AI in v1 (no AI write-back).
- Targeting: all AI Outposts permanent `nearest` in v1.

---

## Phase 0 — Prerequisites

- `ai/quartermaster-ai/` clone exists with partial rename
  (info.nut + display strings done).
- AAAHogEx upstream reference at `.refs/AAAHogEx/`.

---

## Phase 1 — Complete rename

- Grep `ai/quartermaster-ai/` for `HogeAI`, `AAAHogEx`, `HOGE`
  → rename to `QuartermasterAI`, `QMTR`.
- Per-file: class names, save keys, log prefixes, comments.
- Carefully preserve any field names that might be save-format
  load keys (would break loading existing AI saves; unlikely
  but verify).

**Tests:**
- Manual grep: zero remaining `HogeAI`, `AAAHogEx`, `HOGE`
  references in `ai/quartermaster-ai/`.

**Exit:** clean rename.

---

## Phase 2 — API version verification

- `info.nut` reports `GetAPIVersion() = "14"`. Check whether
  any internal call uses an API that was removed in 14.
- If 14 works, no bump. If not, bump to whatever the fork
  binary's max supported version is and chase the
  `bin/ai/compat_*.nut` shims.

**Exit:** AI loads + runs under fork's current API version.

---

## Phase 3 — Vanilla-soak baseline

- Submit ad-hoc batch:
  - `--ai QuartermasterAI`
  - `--runs 5`
  - `--months 18`
  - `--objective "QMTR plays a vanilla 18-month match without errors; baseline before battle-layer work."`
- Inspect logs for AI exceptions, infinite Sleep loops, build
  failures.

**Exit:** 5/5 matches complete without anomalies.

---

## Phase 4 — Seam map against AAAHogEx layout

- Walk the flat 16-file AAAHogEx layout: `main.nut`, `air.nut`,
  `road.nut`, `railbuilder.nut`, `trainroute.nut`, `water.nut`,
  `route.nut`, `station.nut`, `place.nut`, `tile.nut`,
  `pathfinder.nut`, `roadpathfinder.nut`, `aystar.nut`,
  `estimator.nut`, `utils.nut`, `info.nut`.
- For each seam from `design/stage2_ai.md §2` (top loop, periodic
  upkeep, event dispatch, cargo prioritisation, per-mode build,
  vehicle disable, per-station tracking, per-town bookkeeping,
  save state):
  - Identify which AAAHogEx file + function + line range
    implements it now.
  - Note any structural differences from AdmiralAI (which the
    stale §2 was written against).

**Deliverable:** `design/stage3.0_notes.md` with updated seam
table. Replaces `stage2_ai.md §2`. Old §2 marked SUPERSEDED in
place.

**Exit:** seam map complete; every battle-layer-hook point in
the AAAHogEx codebase has a file:line reference.

---

## Phase 5 — Concept doc updates + handoff

- Update `design/stage2_ai.md` §2 banner to point to
  `design/stage3.0_notes.md` for the live seam map.
- Update concept §6 AI implementation block if any locked
  decision turns out to be wrong against AAAHogEx (unlikely;
  the lock was specifically calibrated to AAAHogEx).
- Hand off to 3.1 (sign channel) — independent; can run in
  parallel after 2.2.

---

## Reference index

- `ai/quartermaster-ai/` — working copy.
- `.refs/AAAHogEx/` — upstream read-only.
- `design/stage2_ai.md` — older AI design notes.
- Concept §6 — locked AI architecture.

---

## Out of scope for 3.0

- Any battle-layer code — 3.2.
- Sign channel reading — 3.1.
- AI behaviour change vs vanilla AAAHogEx — 3.2.
- Targeting mode write-back — Stage 4 polish.
