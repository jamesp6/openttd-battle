/*
 * Generic GS metadata for the scripted-test runner. Static: the active
 * scenario is selected by scripts/ottd-test, which copies the chosen
 * scenario in as scenario.nut. Do not edit per-scenario.
 */
class ScriptedTestRunner extends GSInfo {
	function GetAuthor()      { return "openttd-battle"; }
	function GetName()        { return "ScriptedTestRunner"; }
	function GetShortName()   { return "BTST"; }
	function GetDescription() { return "openttd-battle scripted-test runner"; }
	function GetVersion()     { return 1; }
	function GetDate()        { return "2026-05-19"; }
	function GetAPIVersion()  { return "15"; }
	function CreateInstance() { return "TestRunner"; }
}

RegisterGS(ScriptedTestRunner());
