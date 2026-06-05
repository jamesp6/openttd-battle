/*
 * Warworks Dummy Opponent — AI runtime.
 *
 * Holds a company slot at max loan for the Game Script to puppet via
 * GSCompanyMode(this_company). Sets a distinctive primary livery
 * (orange) so its trains and rail tiles stand out on the map.
 *
 * Once Start() has set the name + colour + loan, the AI sleeps
 * forever. Every building action (Outpost, [TEST] All Supplies,
 * depot, stations, rail, train) is performed by the Warworks GS
 * under GSCompanyMode(this_company), not by this AI.
 *
 * IMPORTANT: must be named exactly "Warworks Dummy" via
 * AICompany.SetName — the GS detects this AI by that name string.
 */
class WarworksDummyAI extends AIController {
	constructor() {}

	function Start() {
		AICompany.SetName("Warworks Dummy");
		AICompany.SetPresidentName("WD Opponent");
		// Take maximum loan so the GS has the cash to build rail + a
		// train under this company's scope.
		AICompany.SetLoanAmount(AICompany.GetMaxLoanAmount());
		// Orange primary livery (COLOUR_ORANGE = 12). The GS-built
		// trains + stations + rail show up in orange so the user can
		// distinguish the dummy's infrastructure from their own.
		AICompany.SetPrimaryLiveryColour(AICompany.LS_DEFAULT, 12);
		// Sleep forever. The GS does all the building.
		while (true) this.Sleep(10000);
	}

	function Save() { return {}; }
	function Load(version, data) {}
}
