/*
 * info.nut — Game Script descriptor for the Battle mod companion GS.
 *
 * Stage 1: minimal skeleton that, on game start, scans for Outpost
 * industries created by warworks.grf and draws a 41x41 sign perimeter
 * around each one as a placeholder territory visualisation.
 */

class OutpostGS extends GSInfo {
    function GetAuthor()      { return "openttd-battle"; }
    function GetName()        { return "Warworks Battle GS (Stage 1.6)"; }
    function GetShortName()   { return "OPGS"; }
    function GetDescription() { return "Companion Game Script for the Battle mod. Stage 1.6: Materiel/Troops production chain, Outpost territory, raw-coverage corner setup, and HQ relocation (native-button trigger, snap-back, 18-month construction window)."; }
    function GetVersion()     { return 7; }
    function GetAPIVersion()  { return "1.11"; }
    function GetDate()        { return "2026-05-24"; }
    function CreateInstance() { return "MainGS"; }
}

RegisterGS(OutpostGS());
