# Stage 3.1 — GS→AI sign channel (read-only)

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> ⚠️ **BLOCKED ON CONCEPT SESSION (raised 2026-06-19).** The 14 §6
> AI locks (2026-06-18) imply the AI needs MORE than this doc's
> `OUTPOST2|id|owner|mode` carries: per-Outpost `frontier_flag` +
> `new_claim_tiles` projection (#2 siting, #4 allocator), some
> own-vs-enemy tile view (#13 tile-share / #1 utility), and
> `logical_owner` (#11, from 2.3d). §14 "GS-data exposure for
> QuartermasterAI" sub-questions (a)–(e) MUST be locked in a concept
> session BEFORE this task spec is finalised. Expect a schema bump
> `OUTPOST2` → `OUTPOST3` (or flexible TLV/JSON-in-sign per (e)).
> Opener prompt in §14. Do NOT start 3.1 implementation until (a)–(e)
> are locked. Phases below are the PRE-lock skeleton and will be
> rewritten against the concept outcome.

> GS emits structured `OUTPOST2|...` signs each monthly tick over
> every Outpost. QMTR reads via `AISignList` / `AISign.GetName` and
> populates an internal Outpost view. One-way GS→AI in v1; no AI
> write-back.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §6 GS↔AI communication channel LOCKED
> - `design/concept.md` §S2-1 (audit row) + §11 sign schema lock
>   (2026-06-04 trim)
> - `mod/gs/territory.nut` — existing sign management for Outpost
>   labels (`<Colour>-<N>` per concept §11:701-707): `SyncLabels`,
>   `SyncSigns`, `BuildLabelText`. (Module layout in
>   `design/stage2.0b_notes.md`.)
> - `ai/quartermaster-ai/main.nut` — AAAHogEx's `DoStep` case 3
>   (place scan) — extension point for sign read
>
> **Stage 3.1 scope:**
> 1. GS emits `OUTPOST2|<industry_id>|<owner>|<mode>` signs per
>    Outpost.
> 2. Refresh cadence: monthly tick + on Outpost state-change
>    events.
> 3. Collision-resistant prefix; AI ignores malformed entries.
> 4. QMTR reads signs in `DoStep` case 3 and populates internal
>    Outpost view.
> 5. Sign content does NOT include stockpile / radius (trimmed
>    per 2026-06-04 lock); AI reads stockpile directly via
>    `AIIndustry.GetStockpiledCargo`.

---

## Locked decisions (carried from concept §6 + §11 trim)

- Schema: `OUTPOST2|industry_id|owner|mode`. No stock, no radius.
- Direction: GS → AI only in v1. AI write-back deferred to Stage 3.
- Refresh: monthly tick + state-change events.
- Sign placement: NW corner tile of Outpost's 3×3 footprint per
  Stage 1.1 lock.
- Sign owner: company-owned by founder so its text colour follows
  livery automatically.
- Mode value: literal string `"nearest"` in v1 (single mode); enum
  reserved for Stage 3 expansion.

---

## Phase 0 — Prerequisites

- 2.2 multi-co ownership matrix in place — GS knows current owner
  of each Outpost.
- 3.0 QMTR clone runs vanilla soak clean — base AI ready for
  extension.

---

## Phase 1 — GS sign writer

- New `WriteOutpostSigns()` helper in `MainGS`:
  - For each Outpost: build text
    `"OUTPOST2|<iid>|<owner>|<mode> <Colour>-<N>"` where the
    second word onwards is the human label.
  - Place via `GSSign.BuildSign(nw_tile, text)` under
    `GSCompanyMode(founder)` — sign colour follows founder livery.
  - Delete stale signs from previous month before placing new ones
    (per existing Stage 1 sign-management pattern).
- Call at end of monthly tick after M2 transitions resolve
  (ownership now stable).
- Also call on `ScriptEventIndustryOpen` for a new Outpost.

**Tests:**
- `s3.1_sign_written.nut` — found Outpost, advance month, assert
  sign at NW tile parses as `OUTPOST2|...`.

**Exit:** signs written + refreshed correctly.

---

## Phase 2 — Schema version safety

- AI parser checks prefix `OUTPOST2|` exactly; ignores
  `OUTPOST|...`, `AI_INTENT|...`, or any malformed string.
- Document version-bump pattern in `design/stage3.1_notes.md`.

**Exit:** parser robust against trash.

---

## Phase 3 — QMTR sign reader

- In `QuartermasterAI::DoStep()` case 3 (place scan): iterate
  `AISignList`; for each `AISign.GetName(sid)` starting with
  `OUTPOST2|`:
  - Parse fields.
  - Lookup industry by id; if invalid, skip.
  - Add/update entry in `this._outpost_view[iid] =
    { owner, mode, location, stockpile }`.
  - `stockpile` read via `AIIndustry.GetStockpiledCargo(iid, MATE_cargo)`.
- Log on first scan + on any owner change for an observed Outpost.

**Tests:**
- Manual: with GS active, log lines show parsed Outpost view per
  scan tick.

**Exit:** QMTR's internal view matches GS state after each scan.

---

## Phase 4 — State-change refresh

- On these GS events, immediately rewrite the affected Outpost's
  sign (don't wait for next month):
  - Outpost founded.
  - Ownership flip (M2 transition handler picks this up).
  - (Future) mode change. (No-op in v1 since all Outposts always
    `nearest`.)
- This means QMTR's view can stale by at most one monthly tick.

**Tests:**
- `s3.1_state_change.nut` — flip an Outpost via M2; assert sign
  text updates before next monthly tick.

**Exit:** state changes propagate immediately.

---

## Phase 5 — Concept doc updates + handoff

- Update concept §6 sign-channel lock (already trimmed in 2026-06-04
  edit) — confirm format matches implementation.
- Write `design/stage3.1_notes.md`.
- Hand off to 3.2 (battle layer skeleton).

---

## Reference index

- `mod/gs/territory.nut` — existing sign management (`SyncLabels`,
  `SyncSigns`, `BuildLabelText`).
- `ai/quartermaster-ai/main.nut` — `DoStep` case structure.
- Concept §6 (sign channel), §S2-1 (audit row).

---

## Out of scope for 3.1

- AI write-back (`AI_INTENT|...`) — Stage 4 polish.
- Extending sign content with audit row (founder_count etc.) —
  trimmed at 2026-06-04 lock.
- AI decisions based on parsed view — 3.2 / 3.3.
