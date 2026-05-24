/*
 * Idle test AI — exists only so a GS scripted test can puppet a company
 * (rail/stations/vehicles are company-owned; a deity GS cannot build them).
 * The runner starts this for scenarios marked `@requires-company` via a
 * staged scripts/game_start.scr that runs `start_ai`. The AI itself does
 * nothing but take a max loan so the puppeting GS has cash to build with.
 */
class IdleTestAI extends AIInfo {
	function GetAuthor()      { return "openttd-battle"; }
	function GetName()        { return "IdleTestAI"; }
	function GetShortName()   { return "IDLE"; }
	function GetDescription() { return "Idle company holder for GS scripted tests."; }
	function GetVersion()     { return 1; }
	function GetDate()        { return "2026-05-23"; }
	function CreateInstance() { return "IdleTestAI"; }
	function GetAPIVersion()  { return "1.11"; }
}

RegisterAI(IdleTestAI());
