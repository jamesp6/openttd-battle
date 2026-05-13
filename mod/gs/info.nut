/*
 * info.nut — Game Script descriptor for the Battle mod companion GS.
 *
 * Stage 1: minimal skeleton that, on game start, scans for Outpost
 * industries created by outpost.grf and draws a 41x41 sign perimeter
 * around each one as a placeholder territory visualisation.
 */

class OutpostGS extends GSInfo {
    function GetAuthor()      { return "openttd-battle"; }
    function GetName()        { return "Outpost Battle Stage 1"; }
    function GetShortName()   { return "OPGS"; }
    function GetDescription() { return "Companion Game Script for the Battle mod. Stage 1 prototype: scans for Outpost industries and draws their 41x41 territory perimeters with signs."; }
    function GetVersion()     { return 1; }
    function GetAPIVersion()  { return "1.11"; }
    function GetDate()        { return "2026-05-13"; }
    function CreateInstance() { return "MainGS"; }
}

RegisterGS(OutpostGS());
