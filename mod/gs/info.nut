/*
 * info.nut — Game Script descriptor for the Battle mod companion GS.
 *
 * Stage 1: minimal skeleton that, on game start, scans for Outpost
 * industries created by warworks.grf and draws a 41x41 sign perimeter
 * around each one as a placeholder territory visualisation.
 */

class OutpostGS extends GSInfo {
    function GetAuthor()      { return "openttd-battle"; }
    function GetName()        { return "Warworks (V1.10)"; }
    function GetShortName()   { return "OPGS"; }
    function GetDescription() { return "Warworks (V1.10) — single-player opening: mandatory HQ placement, HQ-sustained first Outpost (within 10 tiles), first-time briefing on HQ build, raw producers removed from the fund dialog, starting balance £1M cash with loans disabled."; }
    function GetVersion()     { return 10; }
    function GetAPIVersion()  { return "1.11"; }
    function GetDate()        { return "2026-06-01"; }
    function CreateInstance() { return "MainGS"; }
}

RegisterGS(OutpostGS());
