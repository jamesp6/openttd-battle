/*
 * s2.2b_hq_reminder_qid_uint16.nut
 *
 * Backlog #117 — V1.12 port (sibling test to s2.2b_hq_reminder_modal).
 * The Question modal QID must fit in uint16 across all reachable
 * (cid, in-game date) combinations — script_goal.cpp:140
 * EnforcePrecondition(uniqueid <= UINT16_MAX) fails the modal
 * silently if it overflows, dropping the player back to the news
 * fallback unintentionally.
 *
 * Replicates the formula from RemindHQPlacementMonthly:
 *   month_idx = year * 12 + month
 *   QID = 4000 + cid + month_idx
 *   if QID > 65535: QID = 4000 + cid + (month_idx % 16384)
 *
 * Exhaustively sweep year 1900..7000, month 1..12, cid 0..14
 * (engine max). Assert 0 <= QID <= 65535 for every combination.
 */
require("modgs.nut");

function _compute_qid(cid, year, month) {
    local month_idx = year * 12 + month;
    local QID = 4000 + cid + month_idx;
    if (QID > 65535 || QID < 0) {
        QID = 4000 + cid + (month_idx % 16384);
    }
    return QID;
}

function RunTests(t) {
    local fail_examples = [];
    local total = 0;
    local in_range = 0;

    for (local year = 1900; year <= 7000; year += 7) {  // step keeps it fast
        for (local month = 1; month <= 12; month++) {
            for (local cid = 0; cid < 15; cid++) {
                local QID = _compute_qid(cid, year, month);
                total++;
                if (QID >= 0 && QID <= 65535) {
                    in_range++;
                } else if (fail_examples.len() < 5) {
                    fail_examples.append("year=" + year +
                                          " month=" + month +
                                          " cid=" + cid +
                                          " QID=" + QID);
                }
            }
        }
    }

    t.Case("qid_in_uint16_for_all_sampled_inputs");
    t.AssertEq(in_range, total,
               "every QID must be in [0, 65535]. " +
               (fail_examples.len() > 0
                   ? "Failures (first 5): " + _Join(fail_examples, "; ")
                   : "n=" + total));

    // Corner cases the sweep skipped because of the year step.
    foreach (corner in [
        [1900, 1, 0], [1900, 1, 14],
        [2026, 6, 0], [2050, 12, 14],
        [5460, 1, 14], [7000, 12, 14],
    ]) {
        local QID = _compute_qid(corner[2], corner[0], corner[1]);
        t.Case("qid_corner_y" + corner[0] + "_m" + corner[1] +
               "_c" + corner[2]);
        t.AssertTrue(QID >= 0 && QID <= 65535,
                     "corner (year=" + corner[0] +
                     ", month=" + corner[1] +
                     ", cid=" + corner[2] + ") QID=" + QID +
                     " must be in [0, 65535]");
    }

    // Successive months on the same cid must produce DIFFERENT QIDs
    // (engine dedupes "same question, same id" so the modal would
    // only fire once otherwise). Pre-overflow window only — once
    // month_idx exceeds 16384 the mod-collapse can recur.
    t.Case("qid_distinct_month_to_month");
    local qid_a = _compute_qid(0, 2026, 6);
    local qid_b = _compute_qid(0, 2026, 7);
    local qid_c = _compute_qid(0, 2026, 8);
    t.AssertTrue(qid_a != qid_b && qid_b != qid_c && qid_a != qid_c,
                 "consecutive months must produce distinct QIDs " +
                 "(a=" + qid_a + " b=" + qid_b + " c=" + qid_c + ")");
}
