/*
 * Generic GS entry point for the scripted-test runner. scripts/ottd-test
 * copies harness.nut, this file, and the selected scenario (as
 * scenario.nut) into one generated GS dir, then launches a headless
 * openttd. The scenario defines `function RunTests(t)`.
 */
require("harness.nut");
require("scenario.nut");

class TestRunner extends GSController {
	constructor() {}

	function Start() {
		local t = Harness();
		try {
			RunTests(t);
		} catch (e) {
			// Surface a scenario-level exception as a failed synthetic
			// case rather than a silent missing-DONE ERROR.
			t.Case("scenario-exception");
			t.AssertTrue(false, "uncaught: " + e);
		}
		t.Finish();
		// Scenario is done. Nothing else to do; openttd is bounded by
		// the runner's -vnull:ticks budget and gets killed once the
		// harness sees [TEST] DONE.
	}
}
