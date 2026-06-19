/*
 * events.nut — Stage 2.0B per-domain module.
 *
 * Game-script event drain.
 *
 * Pure refactor: every method below was lifted verbatim from
 * mod/gs/main.nut. See design/stage2.0b_tasks.md.
 */


function MainGS::DrainEvents() {
    while (GSEventController.IsEventWaiting()) {
        local e  = GSEventController.GetNextEvent();
        local et = e.GetEventType();

        if (et == GSEvent.ET_INDUSTRY_OPEN) {
            local ie = GSEventIndustryOpen.Convert(e);
            this.HandleIndustryOpen(ie.GetIndustryID());
            continue;
        }
        // Stage 2.2B (backlog #82) — company elimination news.
        // Engine fires ET_COMPANY_BANKRUPT when a company's net
        // worth crosses the bankruptcy threshold and the engine
        // removes it. Surface this to every live company as a news
        // entry so the match context is shared (concept §S2-7).
        if (et == GSEvent.ET_COMPANY_BANKRUPT) {
            local be = GSEventCompanyBankrupt.Convert(e);
            this.AnnounceCompanyElimination(be.GetCompanyID(), "bankruptcy");
            continue;
        }
        if (et != GSEvent.ET_COMPANY_NEW) continue;

        local ce  = GSEventCompanyNew.Convert(e);
        this.RegisterCompany(ce.GetCompanyID(), "event");
    }
}
