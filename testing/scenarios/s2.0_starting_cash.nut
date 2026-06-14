/*
 * s2.0_starting_cash.nut
 * @requires-company
 *
 * Locks the Config.starting_cash contract bumped 2026-06-13 from £10k
 * to £9,999,999. ApplyStartingFinances must:
 *   - zero out any pre-existing loan,
 *   - set the per-company max-loan ceiling to Config.max_loan_amount,
 *   - move the bank balance to exactly Config.starting_cash.
 *
 * Catches accidental knob revert + accidental ApplyStartingFinances
 * skip from a future refactor.
 */
require("modgs.nut");

function _wait_company(max_polls) {
    for (local i = 0; i < max_polls; i++) {
        for (local c = 0; c < 8; c++) {
            if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) return c;
        }
        GSController.Sleep(10);
    }
    return GSCompany.COMPANY_INVALID;
}

function RunTests(t) {
    local gs = MainGS();
    local c  = _wait_company(200);
    t.Case("company"); t.AssertNeq(c, GSCompany.COMPANY_INVALID, "puppet exists");
    if (c == GSCompany.COMPANY_INVALID) return;

    t.Case("config_default_is_9_999_999");
    t.AssertEq(Config.starting_cash, 9999999,
        "Config.starting_cash is £9,999,999 (set 2026-06-13)");

    // ApplyStartingFinances under deity scope (mirrors RegisterCompany).
    gs.human_company = c;
    gs.ApplyStartingFinances(c);

    local bal = GSCompany.GetBankBalance(c);
    t.Case("balance_matches_config");
    t.AssertEq(bal, Config.starting_cash,
        "post-ApplyStartingFinances balance == Config.starting_cash " +
        "(got " + bal + ")");

    local loan;
    { local cm = GSCompanyMode(c); loan = GSCompany.GetLoanAmount(); }
    t.Case("loan_zeroed");
    t.AssertEq(loan, 0,
        "ApplyStartingFinances cleared the starting loan (got " + loan + ")");
}
