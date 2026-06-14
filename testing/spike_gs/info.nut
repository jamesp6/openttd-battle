/*
 * info.nut — Game Script descriptor for the Stage 2.1 throwaway spike.
 *
 * NOT loaded automatically. Sync packages this dir as
 * warworks_spike_gs.tar and drops it in ~/Documents/OpenTTD/game/.
 * Operator picks "Warworks Spike (2.1)" in the GS selection dialog
 * before starting a new game (paired with IdleTestAI in the AI dialog).
 *
 * Standalone mode is the seed-iteration UI: load this GS + one
 * idle-AI on a 64x64 map at @seed:N until the canonical fixture
 * (HQ + supplier + Outpost + rail + station + train, all within
 * Chebyshev 10 of the Outpost at (32,34)) materialises cleanly.
 *
 * Scripted-test mode does NOT use this file — scripts/ottd-test
 * stages the runner's own info.nut and includes builder.nut next
 * to scenario.nut via @requires-spike-builder.
 */

class SpikeGS extends GSInfo {
	function GetAuthor()      { return "openttd-battle"; }
	function GetName()        { return "Warworks Spike (2.1)"; }
	function GetShortName()   { return "SPKE"; }
	function GetDescription() {
		return "Throwaway 2-company fixture for the Stage 2.1 cross-co " +
		       "demolition spike. Builds a canonical HQ + supplier + " +
		       "Outpost + rail + station + train layout on the first " +
		       "company found, then idles forever.";
	}
	function GetVersion()     { return 1; }
	function GetAPIVersion()  { return "1.11"; }
	function GetDate()        { return "2026-06-14"; }
	function CreateInstance() { return "SpikeMain"; }
}

RegisterGS(SpikeGS());
