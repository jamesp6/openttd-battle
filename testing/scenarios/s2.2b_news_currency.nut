/*
 * s2.2b_news_currency.nut
 * @requires-company:2
 *
 * Backlog #119 — Player-visible GSNews.Create bodies must not embed
 * the hardcoded £ symbol (UTF-8 "\xC2\xA3"). Amounts surface via
 * the engine bank-balance UI which renders the player's chosen
 * currency.
 *
 * Strategy: subclass MainGS to capture every news body emitted by
 * the V1.12-port news call sites via the test hooks
 * (_SendOutpostNews, _SendElimNews). Assert no captured body
 * contains the U+00A3 byte sequence.
 *
 * Sites tested by direct invocation:
 *   - AnnounceDepletion + AnnounceDemolition  (outpost news)
 *   - AnnounceCompanyElimination              (elim news)
 * Sites NOT covered (require real engine context):
 *   - PayHQPlacementReward news
 *   - HQ-corner-warning news
 *   - Welcome-nudge news
 *   - Foreign-Outpost fine news
 * Those four were grep-verified at commit time:
 *   grep -B1 -A3 'GSNews.Create' mod/gs/ | grep 'xC2.xA3' → empty.
 */
require("modgs.nut");

class TestGS extends MainGS {
    outpost_news = null;
    elim_news    = null;
    constructor() {
        this.outpost_news = [];
        this.elim_news    = [];
    }
    function _SendOutpostNews(news_type, body, target, ref_type, ref_id) {
        this.outpost_news.append({ body = body, target = target });
        return true;
    }
    function _SendElimNews(target, body) {
        this.elim_news.append({ body = body, target = target });
        return true;
    }
}

// U+00A3 in UTF-8 = 0xC2 0xA3. Scan a string for that sequence.
function _contains_pound(s) {
    if (s == null) return false;
    local n = s.len();
    for (local i = 0; i < n - 1; i++) {
        local b0 = s[i];
        local b1 = s[i + 1];
        if (b0 == 0xC2 && b1 == 0xA3) return true;
    }
    return false;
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
    // --- Pound-detector sanity --------------------------------------
    t.Case("pound_detector_positive");
    t.AssertTrue(_contains_pound("cost \xC2\xA3 500"),
                 "detector must find the £ byte sequence when present");
    t.Case("pound_detector_negative");
    t.AssertTrue(!_contains_pound("cost 500 see your bank balance"),
                 "detector must reject strings without £");

    local gs = TestGS();
    local companies = _wait_company_count(2, 200);
    t.Case("two_companies_present");
    t.AssertTrue(companies.len() >= 2,
                 "two puppet companies (got " + companies.len() + ")");
    if (companies.len() < 2) return;

    gs.human_company = companies[0];
    gs.outpost_audit = {};
    gs.outpost_owner = {};
    gs.outpost_audit[100] <- {
        founder = companies[0], last_capture_tick = -1, capture_count = 0,
    };
    gs.company_founding = {};
    foreach (c in companies) {
        gs.company_founding[c] <- GSDate.GetCurrentDate();
    }

    // --- Drive every captured news path -----------------------------
    try { gs.AnnounceDepletion(100); } catch (e) {}
    try { gs.AnnounceDemolition(100); } catch (e) {}
    gs.AnnounceCompanyElimination(companies[0], "bankruptcy");

    t.Case("captured_news_present");
    t.AssertTrue(gs.outpost_news.len() >= 2,
                 "expected 2 outpost news (depletion + demolition) " +
                 "(got " + gs.outpost_news.len() + ")");
    t.AssertTrue(gs.elim_news.len() >= 1,
                 "expected at least 1 elim news " +
                 "(got " + gs.elim_news.len() + ")");

    // --- Assert no captured body carries the £ byte sequence --------
    local total = 0;
    local offenders = [];
    foreach (entry in gs.outpost_news) {
        total++;
        if (_contains_pound(entry.body)) {
            offenders.append("outpost-news: " + entry.body);
        }
    }
    foreach (entry in gs.elim_news) {
        total++;
        if (_contains_pound(entry.body)) {
            offenders.append("elim-news: " + entry.body);
        }
    }
    t.Case("no_pound_in_any_captured_body");
    t.AssertEq(offenders.len(), 0,
               "captured news bodies must contain zero £ bytes " +
               "(scanned " + total + " bodies). Offenders: " +
               _Join(offenders, " | "));
}
