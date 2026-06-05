/*
 * info.nut — Warworks Dummy Opponent AI metadata.
 *
 * Companion AI to the Warworks (openttd-battle) Game Script. Exists
 * only to hold a company slot the GS can puppet under
 * GSCompanyMode(...) to build a real rail rig (depot + 2 stations +
 * train) that supplies a "training dummy" Outpost. The AI itself
 * never builds anything — all building is GS-side under deity scope
 * + GSCompanyMode for company-owned assets.
 *
 * To use: add this AI from Advanced Settings -> AI/Game Scripts ->
 * AI before starting a new game. The Warworks GS detects this AI
 * by its company name set in main.nut and treats its Outposts as
 * enemy targets for manual combat playtests.
 *
 * Set Config.training_dummy_enabled = true in mod/gs/config.nut to
 * activate the GS-side rig builder.
 */
class WarworksDummyAI extends AIInfo {
	function GetAuthor()      { return "openttd-battle"; }
	function GetName()        { return "Warworks Dummy"; }
	function GetShortName()   { return "WDMY"; }
	function GetDescription() { return "Holder company for Warworks GS-driven training-dummy Outpost. The Game Script does all building under this company's scope."; }
	function GetVersion()     { return 1; }
	function GetDate()        { return "2026-06-05"; }
	function CreateInstance() { return "WarworksDummyAI"; }
	function GetAPIVersion()  { return "1.11"; }
	function GetURL()         { return ""; }
}

RegisterAI(WarworksDummyAI());
