# Stage 2.3d — implementation notes

Overrun-Outpost capture (logical-ownership transfer). Implements
concept §6 lock #11 "Overrun-Outpost fate" (2026-06-18) and resolves
the §14 "Overrun Outpost fate" knot.

Session: implementation, 2026-06-22. GS Squirrel only — **no engine
fork, no NewGRF change** (confirmed: only `mod/gs/*.nut` touched).

---

## What landed

- **`logical_owner` shadow field** on the per-Outpost `outpost_audit`
  row (alongside `founder`, `last_capture_tick`, `capture_count`).
  Set to the founder on fresh fund (`EnsureAudit`), re-pointed by
  `RecordCapture` on every transfer. Persisted in `Save`/`Load`.
- **`LogicalOwner(iid)` accessor** — the single source of truth the
  battle layer consults. Returns the cached `logical_owner` when an
  audit row exists, else falls back to the live territory derivation
  `OutpostOwner()`.
- **Capture detection** (`DetectAndRecordCaptures`, rewritten) — for
  each Outpost reads the post-M2 owner of its centre (tower) tile via
  `OutpostOwner` (whose primary resolution is `ownership_matrix[centre]`);
  if non-neutral and ≠ current `logical_owner`, transfers ownership,
  bumps `capture_count`, stamps `last_capture_tick`, and rewrites the
  label in the same tick.
- **Delivery credit filter** — `PollOutpostMateDeliveries` now reads
  the MATE delivery monitor for the **logical owner only** (was:
  `OutpostOwner`). For a captured Outpost the supply credit follows the
  captor.
- **Pulses from logical owner** — `FindNearestEligibleEnemy` resolves
  attacker + target ownership through `LogicalOwner`, so a captured
  Outpost fires on behalf of its captor and reclassifies friend/foe
  from the captor's perspective.
- **Sign / label CAP rewrite** — on capture the label becomes
  `<CaptorColour>-CAP-<FounderColour>-<N>` (e.g. `Blue-CAP-Red-3`).
  Centralised in `ComputeOutpostLabel`, used by both the capture path
  (`ApplyCaptureLabel`, immediate) and the monthly `SyncLabels`
  (idempotent). The global label counter `N` is **not** advanced on
  capture — captures inherit the founder's number; the CAP prefix is
  always built from the original founder base, so a third-party
  re-capture gives `Green-CAP-Red-3`, never a nested string.

---

## Phase 0 — sequence position (decision)

Capture detection runs in `ProcessMonthEnd` at the existing
`DetectAndRecordCaptures` call site: **after** `ApplyM2Transitions`
(§S2-4 step 6) and **before** `ProcessForeignInfraSweep` (step 7). The
sweep therefore sees the post-capture logical owner. This matched the
slot the Stage 2.2 audit pass already used, so no re-ordering was
needed — `DetectAndRecordCaptures` was rewritten in place and the
mirror in `testing/scenarios/_runner/helpers/cycle.nut::RunMonthCycle`
stays valid (it already calls the same function in the same position).

`pre_tx_owner` (the pre-M2 snapshot) is now vestigial — the
logical-owner comparison subsumes the month-over-month diff and is
robust to no-op cycles — but the parameter is retained for call-site
compatibility.

---

## The `SetStockpiledCargo` blocker + the foreign-drop design call

The locked Phase 3 spec said foreign companies' MATE deliveries to a
captured Outpost are "dropped on arrival — no stockpile refill", and a
stale comment in `combat.nut` claimed a `GSIndustry.SetStockpiledCargo`
engine API existed for it.

**It does not exist** — verified in both the Mac engine-fork source and
the VM source (`script_industry.{hpp,cpp}` define only
`GetStockpiledCargo`). Production combat never writes the stockpile
directly; it drains via `SetProductionLevel` NewGRF signalling
(quantised, requires a sleep). The defence stockpile the radius reads
is the NewGRF's engine-filled `incoming_cargo_waiting(MATE)` buffer,
which accumulates **any** company's delivery. And `outpost_mate_in`
(the per-owner credit tally) turns out to be vestigial — nothing reads
it for live gameplay (pulse fuel switched to TRPS). So the only real
gameplay effect of foreign MATE is raising the captured Outpost's
defence radius, and removing it would need either the non-existent
engine API or a second monthly signal-drain pass.

This tripped the session rule "if a mechanic appears to require engine
work, STOP and surface". **Design call 2026-06-22 (user):** *ignore the
foreign-stockpile drop entirely — a rare, self-inflicted situation for
the losing player (an enemy who keeps railing MATE into an Outpost they
have already lost is feeding the captor at their own expense).* It is
**not** worth a monthly drain pass.

Phase 3 therefore reduces to the credit filter (read the logical
owner's monitor only), which is the spec's literal mechanism
("`GetIndustryDeliveryAmount` for logical owner ONLY") and lands
cleanly GS-side. No drain, no engine work.

If the foreign-drop is ever wanted: the implementable path is reusing
the `SetProductionLevel` signal-drain (quantised to `drain_quantum_mate`
steps) in `PollOutpostMateDeliveries` — GS-side, no engine fork —
adding one drain-sleep per month. Logged here so a future session
doesn't re-discover the dead `SetStockpiledCargo` lead.

---

## Test seams added

Scripted GS tests cannot run real cargo flow, and the engine has no
script-side stockpile writer, so two overridable read seams were added
to `combat.nut` (mirroring the existing `_PushDamageText` pattern):

- **`_MateDeliveredBy(company, iid)`** — wraps
  `GSCargoMonitor.GetIndustryDeliveryAmount`. Lets delivery tests inject
  synthetic per-company MATE.
- **`_OutpostStock(iid)`** — wraps `GetStockpiledCargo`. Lets targeting
  tests mark a candidate eligible (stock > 0) without a cargo rig.

Production behaviour is unchanged (both seams call the real engine API).

---

## Tests (all green on the openttd-test VM)

New (`testing/scenarios/`):

- `s2.3d_logical_owner_save_load` — captured + un-captured audit rows
  survive a Save→fresh-Load round-trip; `LogicalOwner()` reads the
  cached field.
- `s2.3d_migration_default` — pre-#11 saves (no `logical_owner` key)
  default it to `founder`; no-op migration, other fields preserved.
- `s2.3d_capture_on_centre_flip` — centre overrun flips `logical_owner`,
  bumps `capture_count`, founder immutable.
- `s2.3d_no_capture_edge_only` — enemy on a footprint **edge** does NOT
  transfer; positive control puts the enemy on the **centre** and DOES.
  (Driven against a hand-built `ownership_matrix` since the whole-Outpost
  override can't express per-tile coverage.)
- `s2.3d_recapture` — A→B→A, two transfers, `capture_count` monotonic,
  stockpile inherited (capture never mutates the engine buffer).
- `s2.3d_delivery_logical_only` — captor B is the logical owner; the
  original owner A's MATE is never credited (only B's window is polled).
- `s2.3d_delivery_new_owner` — captor B's delivery IS credited.
- `s2.3d_pulse_from_captor` — captured Outpost targets the captor's
  enemy, skipping a captor-friendly Outpost even when it is nearer.
- `s2.3d_cap_label` — `Blue-CAP-Red-3` form; counter unchanged; live
  sign text matches; monthly `SyncLabels` reproduces it (idempotent).

Updated:

- `s2.2_label_persist` — the old Option-A "label never changes on
  capture" assertion is **superseded** by #11; the test now drives
  `DetectAndRecordCaptures` and asserts the CAP rewrite while keeping
  the founder-immutability + N-never-re-mints guarantees.

Regression: `s2.2_audit`, `s2.0_*` territory/label suites stay green.

---

## Edge cases / notes for downstream

- **`owned_outpost_count` (3.3e #10 surrender, 3.3a #6/#12 gating):**
  not yet implemented (Stage 3). When it lands it MUST count Outposts
  by `LogicalOwner(iid)`, not engine owner or `OutpostOwner` — that's
  what makes "zero owned ⇒ surrender" reachable after a capture. The
  accessor is in place for it.
- **OUTPOST2 sign channel** (Phase 5 mentions "OUTPOST2 sign owner field
  = logical_owner") is a **Stage 3.1** artefact and does not exist yet;
  out of scope here. The visible label sign already publishes the
  captor via the CAP form. When the OUTPOST2 channel is built it should
  read `LogicalOwner`.
- **First-sight / pre-audit Outposts:** `LogicalOwner` falls back to
  `OutpostOwner`, so capture detection never spuriously fires on an
  Outpost the GS has not yet minted an audit row for.
- **Label colour scope:** `ApplyCaptureLabel` re-stamps the live sign
  under the captor's `GSCompanyMode` so the text renders in the captor's
  livery.
