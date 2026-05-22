/*
 * smoke.nut — proves the scripted-test pipeline end to end.
 *
 * Asserts nothing about the battle mod; only that: a GS loads, the
 * harness runs, GS API is reachable, and PASS/FAIL/DONE records reach
 * the runner. If this scenario fails or ERRORs, the infrastructure is
 * broken — not the mod.
 *
 * A scenario file defines exactly one function: RunTests(t).
 */
function RunTests(t) {
	t.Case("harness-runs");
	t.AssertTrue(true, "harness executes");

	t.Case("gs-api-reachable");
	// GSController.GetVersion() is always available in a live GS VM.
	t.AssertTrue(GSController.GetVersion() > 0, "GS API callable");

	t.Case("arithmetic-sanity");
	t.AssertEq(2 + 2, 4, "squirrel math");

	t.Case("date-advances-or-valid");
	// Game just started; date must be a sane positive value.
	t.AssertTrue(GSDate.GetCurrentDate() > 0, "date valid");
}
