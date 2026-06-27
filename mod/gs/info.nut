/*
 * info.nut — Game Script descriptor for the Battle mod companion GS.
 *
 * Stage 1: minimal skeleton that, on game start, scans for Outpost
 * industries created by warworks.grf and draws a 41x41 sign perimeter
 * around each one as a placeholder territory visualisation.
 */

class OutpostGS extends GSInfo {
    function GetAuthor()      { return "openttd-battle"; }
    function GetName()        { return "Warworks — Stage 2.4 (WIP)"; }
    function GetShortName()   { return "OPGS"; }
    function GetDescription() { return "A territory-conquest 'battle' mod for OpenTTD.\n\nHow it plays: each company founds an Outpost HQ and supplies it by rail / road / ship with two cargoes. MATERIEL (from the Munitions Works) defends your ground and is drained when an enemy hits you. TROOPS (from the Barracks, which needs Materiel + Civilians) fuel monthly attacks on the nearest enemy Outpost. Your territory radius grows with what you stockpile and deliver; whoever holds the most ground wins. Borders are drawn as company-coloured flags — you can build straight through your OWN flags (not an opponent's), and water frontiers get sparse corner flags so ship lanes stay open.\n\nStage 2.4 (WIP) — this build: dual-cargo supply restored (Troops + Materiel + Barracks chain), boats carry both cargoes, and the border-marker rework (build-through land flags + on-water corner flags). Includes all Stage 2.3 work (foreign-infrastructure sweep, Outpost overrun-capture).\n\nThe Version and Date shown above are an auto-stamped build number (GS and GRF always share it). If they look older than your latest deploy, OpenTTD is running a stale cached Game Script — redeploy and start a NEW game."; }
    function GetVersion()     { return 33; }
    function GetAPIVersion()  { return "1.11"; }
    function GetDate()        { return "2026-06-27"; }
    function CreateInstance() { return "MainGS"; }
}

RegisterGS(OutpostGS());
