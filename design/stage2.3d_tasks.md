# Stage 2.3d — Overrun-Outpost capture (logical-ownership transfer)

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> GS-side capture mechanic. Outposts are engine-indestructible, but
> logical ownership transfers when an enemy's M2 territory overruns
> an Outpost's centre tile. Implements §6 lock #11
> "Overrun-Outpost fate" (2026-06-18). Resolves the §14 "Overrun
> Outpost fate" knot.
>
> **Slots AFTER 2.3c** (territory/GS thread). Captured-Outpost
> ownership is read by the AI surrender condition (3.7 #10) and by
> the AI gating/reactivation (3.3 #6/#12), so it must land before
> the Stage 3 AI thread relies on it. All work is GS Squirrel + one
> sign-format change — no engine fork, no NewGRF change.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §6 lock #11 "Overrun-Outpost fate" —
>   **immutable spec, implement verbatim**
> - `design/concept.md` §S2-1 (ownership derived), §S2-3 (pulse),
>   §S2-4 (monthly sequence)
> - `design/stage2.2_tasks.md` + notes — M2 transitions, claim matrix
> - `design/stage3.1_tasks.md` — OUTPOST2 sign channel (publishes
>   the captured owner)
> - `mod/gs/territory.nut`, `mod/gs/lifecycle.nut` — monthly sequence
>
> **Stage 2.3d scope:**
> 1. `logical_owner` per-Outpost shadow field + save schema.
> 2. Capture detection on centre-tile M2 ownership (end-of-month).
> 3. Delivery credited to logical_owner only; others dropped.
> 4. Pulses fire from logical_owner.
> 5. Captured-stockpile inheritance.
> 6. `<NewOwner>-CAP-<original_label>` sign/label rewrite.
> 7. Re-capture symmetry.

---

## Locked decisions (from §6 #11 2026-06-18 — immutable)

- **Trigger.** Outpost overrun + ownership transfers at end-of-month
  tick when its **centre (tower) tile** — offset (1,1) of the 3×3
  footprint — is inside another company's M2 territory. New
  logical owner = owner of that tile. Single-tile check.
- **Shadow ownership.** GS per-Outpost `logical_owner` in save state.
  Engine industry-owner field ignored by battle layer. OUTPOST2
  sign publishes `logical_owner`.
- **Cargo acceptance stays ON; deliveries credited to logical_owner
  only.** Engine acceptance never flipped. Monthly GS reads
  `GSCargoMonitor.GetIndustryDeliveryAmount(company, industry_id,
  MATE)` for logical owner ONLY; all other companies' deliveries
  dropped on arrival (no stockpile refill, no pulse feed, no
  gameplay effect). Engine still collects cargo payment at unload
  (vanilla) — only gameplay effect dropped. Revenue zero-out is
  optional polish, out of scope.
- **Pulses fire from logical owner.** Pulse mechanic (§S2-3)
  operates on captured Outpost as any of new owner's. Targeting
  recomputes "nearest enemy" from conqueror's perspective.
- **Stockpile inherited at capture.** Whatever MATE was in it
  becomes conqueror's reserve.
- **Footprint still blocks placement.** `industry_distance >= 10`
  is owner-agnostic; captured Outpost blocks both companies. No
  special case.
- **Re-capture symmetric.** Centre flips to third party / back to
  original → transfers again next end-of-month. Stockpile inherits
  each time.
- **Sign/label.** On capture rewrite to
  `<NewOwnerColor>-CAP-<original_label>` (e.g. `Blue-CAP-Red-3`).
  New owner's per-company label counter does NOT increment for
  captures (only fresh funds do).
- **`owned_outpost_count` reads logical_owner** — makes #10
  surrender reachable.
- **Save schema.** `logical_owner` per Outpost (CompanyID, default
  founder on first load). Pre-#11 saves default
  `logical_owner = engine_owner` (no-op migration).
- **§S2-1 interaction.** §S2-1 "ownership derived from territory"
  still holds — `logical_owner` is the GS caching that derivation
  (computed each month from centre-tile owner) in save state + on
  the sign channel.

---

## Phase 0 — Prerequisites

- 2.2 M2 transitions + claim/ownership matrix live.
- 2.3a–c sweep live (capture runs in same monthly sequence; sweep
  acts on engine-owned infra, capture on logical ownership — they
  don't collide but both read the post-M2 ownership matrix).
- Decide sequence position: capture detection runs in §S2-4 monthly
  sequence AFTER M2 transitions (step 6) and BEFORE the foreign
  sweep (step 7), so the sweep sees the post-capture logical owner.
  Confirm + document in notes.

**Exit:** insertion point fixed in the monthly sequence.

---

## Phase 1 — `logical_owner` field + save schema

- Add per-Outpost `logical_owner` (CompanyID) to GS state.
- Save/load entry; migration default `logical_owner = engine_owner`
  for pre-existing saves.
- On fresh fund: `logical_owner = founder`.

**Tests:**
- `s2.3d_logical_owner_save_load.nut` — set, save, reload, assert
  intact.
- `s2.3d_migration_default.nut` — load a pre-field save; assert
  `logical_owner == engine_owner`.

**Exit:** field persists + migrates.

---

## Phase 2 — Capture detection

- End-of-month, after M2 transitions: for each Outpost read centre
  tile (footprint offset (1,1)) owner from the ownership matrix.
  If `!= logical_owner` and `!= neutral` → transfer.
- On transfer: set `logical_owner`, inherit stockpile (no-op — it
  stays in place), increment `capture_count` audit (§S2-1 row),
  set `last_capture_tick`.

**Tests:**
- `s2.3d_capture_on_centre_flip.nut` — push enemy territory over
  centre tile; assert `logical_owner` flips.
- `s2.3d_no_capture_edge_only.nut` — enemy covers a footprint edge
  but NOT centre; assert no transfer.
- `s2.3d_recapture.nut` — flip to third party then back; assert two
  transfers, stockpile inherited each time.

**Exit:** detection matches centre-tile rule.

---

## Phase 3 — Delivery credit filter

- Monthly MATE tally (§S2-4 step) reads
  `GetIndustryDeliveryAmount` for `logical_owner` only.
- Other companies' deliveries dropped: no stockpile refill, no
  pulse feed. (Engine payment untouched.)

**Tests:**
- `s2.3d_delivery_logical_only.nut` — captured Outpost; original
  owner delivers MATE; assert stockpile does NOT rise.
- `s2.3d_delivery_new_owner.nut` — new logical owner delivers;
  assert stockpile rises.

**Exit:** only logical-owner deliveries count.

---

## Phase 4 — Pulses from logical owner

- Pulse pipeline (§S2-3) uses `logical_owner` as the firing company.
- Targeting recomputes "nearest enemy" from new owner's perspective.

**Tests:**
- `s2.3d_pulse_from_captor.nut` — captured stocked Outpost; assert
  pulse fires at the captor's nearest enemy, not the founder's.

**Exit:** pulse origin = logical owner.

---

## Phase 5 — Sign / label rewrite

- On capture: sign → `<NewOwnerColor>-CAP-<original_label>`.
- New owner label counter does NOT increment.
- OUTPOST2 sign owner field = `logical_owner`.

**Tests:**
- `s2.3d_cap_label.nut` — capture Red-3 by Blue; assert sign reads
  `Blue-CAP-Red-3`; assert Blue's counter unchanged.

**Exit:** label provenance correct.

---

## Phase 6 — Soak + handoff

- Soak: 2-company match where one overruns the other; assert
  captures fire, no desync, ownership coherent across save/load
  mid-capture.
- Write `design/stage2.3d_notes.md` — sequence-position decision,
  edge cases.
- Hand off: unblocks 3.7 #10 surrender (zero-owned now reachable)
  and 3.3 #6/#12 gating-on-capture.

**Exit:** soak clean; AI thread can rely on logical_owner.

---

## Reference index

- `mod/gs/territory.nut`, `mod/gs/lifecycle.nut`, `mod/gs/victory.nut`.
- OUTPOST2 sign channel (Stage 3.1).
- Concept §6 #11; §S2-1, §S2-3, §S2-4.

---

## Out of scope for 2.3d

- Revenue zero-out for dropped deliveries — optional polish.
- AI reaction to capture (gating/surrender) — 3.3/3.7.
- Sign-schema expansion for AI data exposure (§14 a-e) — blocked on
  concept session; tracked at Stage 3.1 (sign channel).
- Engine industry-owner manipulation — impossible (engine-blocked).
