/*
 * s2.2b_outpost_refund_reconcile.nut
 *
 * V1.13 §4 — ReconcileOutpostRefunds is the authoritative free-quota
 * refund pass. Idempotent, converges from any starting state to
 *   outpost_refunded[c] = min(outpost_count_hwm[c], free_quota)
 * regardless of burst events / dropped ET_INDUSTRY_OPEN.
 *
 * Test strategy: subclass MainGS, override the live-Outpost scan
 * (via a custom Reconcile shim that takes a synthetic alive_per_owner
 * map). Also override ChangeBankBalance via the captured Outpost-news
 * hook pattern. Drive a variety of pre-states (clean, partial-paid,
 * over-paid, post-demolition high-watermark) and assert convergence.
 */
require("modgs.nut");

class TestGS extends MainGS {
    credits = null;
    constructor() { this.credits = []; }
    // Replicate the reconciler logic but take the alive_per_owner
    // tally as input so we don't need real industries. Captures
    // credits into a list instead of touching GSCompany.
    function ReconcileFrom(alive_per_owner, engine_cost) {
        if (this.outpost_count    == null) this.outpost_count    = {};
        if (this.outpost_refunded == null) this.outpost_refunded = {};
        local free_quota = Config.outpost_free_count;
        foreach (owner, alive in alive_per_owner) {
            local prior = (owner in this.outpost_count) ? this.outpost_count[owner] : 0;
            local hwm   = (alive > prior) ? alive : prior;
            if (hwm != prior) this.outpost_count[owner] <- hwm;
            local owed = (hwm < free_quota) ? hwm : free_quota;
            local paid = (owner in this.outpost_refunded) ? this.outpost_refunded[owner] : 0;
            local short = owed - paid;
            if (short > 0) {
                this.credits.append({ owner = owner, amount = short * engine_cost });
                this.outpost_refunded[owner] <- paid + short;
            }
        }
    }
}

function _tally(pairs) {
    // pairs = array of [cid, alive] → table {cid: alive}.
    local out = {};
    foreach (p in pairs) out[p[0]] <- p[1];
    return out;
}

function RunTests(t) {
    local gs = TestGS();
    gs.outpost_count    = {};
    gs.outpost_refunded = {};
    local fq = Config.outpost_free_count;
    local ec = 500000;   // engine_cost stand-in (base units)

    // --- Sub-test 1: clean state, alive = 3 (≤ free_quota) -----------
    gs.ReconcileFrom(_tally([[0, 3]]), ec);
    t.Case("clean_alive_3_credits_3xec");
    t.AssertEq(gs.credits.len(), 1, "one credit row emitted");
    t.AssertEq(gs.credits[0].amount, 3 * ec,
               "credit = 3 × engine_cost (got " + gs.credits[0].amount + ")");
    t.AssertEq(gs.outpost_refunded[0], 3,
               "outpost_refunded[0] = 3 after first credit");
    t.AssertEq(gs.outpost_count[0], 3,
               "outpost_count[0] = 3 (high-watermark)");

    // --- Sub-test 2: re-run with same input → idempotent (no credit) -
    local before_credits = gs.credits.len();
    gs.ReconcileFrom(_tally([[0, 3]]), ec);
    t.Case("idempotent_no_double_pay");
    t.AssertEq(gs.credits.len(), before_credits,
               "second reconcile with same alive must not credit again");
    t.AssertEq(gs.outpost_refunded[0], 3,
               "outpost_refunded UNCHANGED at 3");

    // --- Sub-test 3: alive grows to free_quota + 2 → cap at free_quota
    gs.ReconcileFrom(_tally([[0, fq + 2]]), ec);
    t.Case("over_quota_credits_capped");
    t.AssertEq(gs.outpost_refunded[0], fq,
               "outpost_refunded capped at free_quota (" + fq + ")");
    t.AssertEq(gs.outpost_count[0], fq + 2,
               "outpost_count high-watermark advances to alive");

    // --- Sub-test 4: demolition → alive drops, count stays high ------
    gs.ReconcileFrom(_tally([[0, 1]]), ec);
    t.Case("demolition_high_watermark_holds");
    t.AssertEq(gs.outpost_count[0], fq + 2,
               "outpost_count MUST NOT decrease on demolish (high-watermark)");
    t.AssertEq(gs.outpost_refunded[0], fq,
               "outpost_refunded MUST stay at free_quota after demolish");

    // --- Sub-test 5: burst of N >> free_quota in one pass ------------
    local gs2 = TestGS();
    gs2.outpost_count    = {};
    gs2.outpost_refunded = {};
    gs2.ReconcileFrom(_tally([[0, fq + 100]]), ec);
    t.Case("burst_single_pass_converges");
    t.AssertEq(gs2.credits.len(), 1,
               "single reconcile call credits the entire owed amount");
    t.AssertEq(gs2.outpost_refunded[0], fq,
               "outpost_refunded = free_quota after burst");

    // --- Sub-test 6: multi-company independent tallies ---------------
    local gs3 = TestGS();
    gs3.outpost_count    = {};
    gs3.outpost_refunded = {};
    gs3.ReconcileFrom(_tally([[0, 2], [1, fq], [2, 100]]), ec);
    t.Case("multi_company_independent");
    t.AssertEq(gs3.outpost_refunded[0], 2,    "co0 refunded 2");
    t.AssertEq(gs3.outpost_refunded[1], fq,   "co1 refunded full quota");
    t.AssertEq(gs3.outpost_refunded[2], fq,   "co2 capped at free_quota");

    // --- Sub-test 7: pre-v14 back-fill semantics ---------------------
    // Simulate Load back-fill: outpost_refunded[c] = min(outpost_count[c], fq).
    local gs4 = TestGS();
    gs4.outpost_count    = _tally([[0, fq + 50]]);
    gs4.outpost_refunded = {};
    // Apply the back-fill that lifecycle.nut Load does:
    foreach (cid, n in gs4.outpost_count) {
        local capped = (n < fq) ? n : fq;
        gs4.outpost_refunded[cid] <- capped;
    }
    gs4.ReconcileFrom(_tally([[0, fq + 50]]), ec);
    t.Case("backfill_prevents_double_pay");
    t.AssertEq(gs4.credits.len(), 0,
               "back-filled save → reconciler must NOT re-credit");
    t.AssertEq(gs4.outpost_refunded[0], fq,
               "outpost_refunded stays at fq after back-fill + reconcile");
}
