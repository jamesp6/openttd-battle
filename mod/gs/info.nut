/*
 * info.nut — Game Script descriptor for the Battle mod companion GS.
 *
 * Stage 1: minimal skeleton that, on game start, scans for Outpost
 * industries created by warworks.grf and draws a 41x41 sign perimeter
 * around each one as a placeholder territory visualisation.
 */

class OutpostGS extends GSInfo {
    function GetAuthor()      { return "YK7942"; }
    function GetName()        { return "Warworks (V1.12)"; }
    function GetShortName()   { return "YK74"; }
    function GetDescription() { return "Warworks (V1.12) — Stage-1 finished + polish on top of V1.10. Lang/english.txt now ships, defensive try/catch around the welcome modal and the main Tick loop. Outpost fund dialog shows the real cost (~500K in your currency); the first 5 Outposts per company are refunded by the GS, the 6th onward pays the engine charge. HQ placement reward 600K with monthly reminder modal until placed correctly. Goals window shows territory % from day 1 in your company colour; refreshes each month including during the founding grace. AI competitors are no longer exempt from the post-grace neutral-territory cleanup. Border markers resolve as company-coloured flag objects (works around the engine's byteswap bug in ResolveNewGRFID). GS terraforms the four corner zones to land at game start so raw industries have somewhere to spawn. Industries scatter randomly inside the corner radius instead of clustering at the anchor."; }
    function GetVersion()     { return 112; }
    function GetAPIVersion()  { return "1.11"; }
    function GetDate()        { return "2026-06-14"; }
    function CreateInstance() { return "MainGS"; }
}

RegisterGS(OutpostGS());
