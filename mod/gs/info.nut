/*
 * info.nut — Game Script descriptor for the Battle mod companion GS.
 *
 * Stage 1: minimal skeleton that, on game start, scans for Outpost
 * industries created by warworks.grf and draws a 41x41 sign perimeter
 * around each one as a placeholder territory visualisation.
 */

class OutpostGS extends GSInfo {
    function GetAuthor()      { return "openttd-battle"; }
    function GetName()        { return "Warworks (V2.2B)"; }
    function GetShortName()   { return "OPGS"; }
    function GetDescription() { return "Warworks (V2.2B) — Stage 2.2 multi-company territory + 2.2B polish bundle: V1.12 UX/UI port (SCC-coloured Goals, day-1 territory %, grace-period refresh, monthly HQ reminder, currency-aware welcome briefing, HQ reward 600k), news + visualisation extensions, save-schema bumped to v12 (territory_goal_seeded persisted). Map drying deferred."; }
    function GetVersion()     { return 14; }
    function GetAPIVersion()  { return "1.11"; }
    function GetDate()        { return "2026-06-18"; }
    function CreateInstance() { return "MainGS"; }
}

RegisterGS(OutpostGS());
