/*
 * info.nut — Game Script descriptor for the Battle mod companion GS.
 *
 * Stage 1: minimal skeleton that, on game start, scans for Outpost
 * industries created by warworks.grf and draws a 41x41 sign perimeter
 * around each one as a placeholder territory visualisation.
 */

class OutpostGS extends GSInfo {
    function GetAuthor()      { return "openttd-battle"; }
    function GetName()        { return "Outpost Battle Stage 1"; }
    function GetShortName()   { return "OPGS"; }
    function GetDescription() { return "Companion Game Script for the Battle mod. Stage 1.4: Materiel (Defense) + Troops (Offense) cargoes; offensive radius from monthly Troops (sqrt curve, one-month delay); dormant altitude multipliers."; }
    function GetVersion()     { return 6; }
    function GetAPIVersion()  { return "1.11"; }
    function GetDate()        { return "2026-05-21"; }
    function CreateInstance() { return "MainGS"; }
}

RegisterGS(OutpostGS());
