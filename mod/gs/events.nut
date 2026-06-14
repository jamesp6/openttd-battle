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
        if (et != GSEvent.ET_COMPANY_NEW) continue;

        local ce  = GSEventCompanyNew.Convert(e);
        this.RegisterCompany(ce.GetCompanyID(), "event");
    }
}
