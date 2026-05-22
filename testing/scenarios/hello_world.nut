/*
 * hello_world.nut — minimal infrastructure check.
 *
 * Prints "Hello World" to the log and asserts one trivial truth so the
 * runner sees a clean PASS/DONE. No mod behaviour is exercised.
 */
function RunTests(t) {
	GSLog.Info("Hello World");

	t.Case("hello-world-prints");
	t.AssertTrue(true, "infrastructure alive");
}
