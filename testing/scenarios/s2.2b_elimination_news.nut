/*
 * s2.2b_elimination_news.nut
 * @requires-company:3
 *
 * Backlog #82 — When a company is eliminated, every OTHER live
 * company must receive exactly one news entry.
 *
 * Strategy: subclass MainGS as TestGS, override the _SendElimNews
 * hook to capture every (target, body) pair into a list instead of
 * touching the real engine queue. Drive AnnounceCompanyElimination
 * and assert the captured set matches _LiveOpponents.
 */
require("modgs.nut");

class TestGS extends MainGS {
    captured = null;
    constructor() { this.captured = []; }
    function _SendElimNews(target, body) {
        this.captured.append({ target = target, body = body });
        return true;
    }
}

function _wait_company_count(n, max_polls) {
    for (local i = 0; i < max_polls; i++) {
        local found = [];
        for (local c = 0; c < 15; c++) {
            if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) {
                found.append(c);
            }
        }
        if (found.len() >= n) return found;
        GSController.Sleep(10);
    }
    return [];
}

function RunTests(t) {
    local gs = TestGS();
    local companies = _wait_company_count(3, 200);
    t.Case("three_companies_present");
    t.AssertTrue(companies.len() >= 3,
                 "three puppet companies exist (got " + companies.len() + ")");
    if (companies.len() < 3) return;

    gs.company_founding = {};
    foreach (c in companies) {
        gs.company_founding[c] <- GSDate.GetCurrentDate();
    }

    // --- Sub-test 1: news fires to every survivor, once each ----------
    gs.captured = [];
    gs.AnnounceCompanyElimination(companies[0], "bankruptcy");

    local survivors = gs._LiveOpponents(companies[0]);
    t.Case("survivor_count_matches_news_count");
    t.AssertEq(gs.captured.len(), survivors.len(),
               "captured news count must equal survivor count " +
               "(survivors=" + survivors.len() +
               ", captured=" + gs.captured.len() + ")");

    // Every survivor must appear exactly once in captured.
    local survivor_set = {};
    foreach (s in survivors) survivor_set[s] <- 0;
    foreach (entry in gs.captured) {
        if (entry.target in survivor_set) {
            survivor_set[entry.target] += 1;
        }
    }
    foreach (s in survivors) {
        t.Case("survivor_" + s + "_got_exactly_one_news");
        t.AssertEq(survivor_set[s], 1,
                   "company " + s + " must receive exactly one " +
                   "elimination news (got " + survivor_set[s] + ")");
    }

    // Loser must NOT appear in captured (they get the popup, not the news).
    t.Case("loser_excluded_from_news");
    foreach (entry in gs.captured) {
        t.AssertTrue(entry.target != companies[0],
                     "the loser must not receive their own elimination " +
                     "news (would duplicate the loss popup)");
    }

    // --- Sub-test 2: invalid cid → no news ---------------------------
    gs.captured = [];
    gs.AnnounceCompanyElimination(GSCompany.COMPANY_INVALID, "bankruptcy");
    t.Case("invalid_loser_emits_no_news");
    t.AssertEq(gs.captured.len(), 0,
               "INVALID cid must short-circuit before any news fires");

    // --- Sub-test 3: null company_founding → no news -----------------
    local gs2 = TestGS();
    gs2.company_founding = null;
    gs2.AnnounceCompanyElimination(0, "bankruptcy");
    t.Case("null_founding_emits_no_news");
    t.AssertEq(gs2.captured.len(), 0,
               "null company_founding must short-circuit before any news");
}
