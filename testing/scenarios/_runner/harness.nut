/*
 * Scripted-test harness library.
 *
 * Shipped into the generated Game Script alongside a scenario. A scenario
 * file defines `function RunTests(t)`; `t` is an instance of Harness.
 *
 * Output grammar (one line each, emitted via GSLog.Info, captured from
 * openttd stderr under `-d script=2` by scripts/ottd-test):
 *
 *   [TEST] CASE <name>
 *   [TEST] PASS <name>
 *   [TEST] FAIL <name> tick=<n> reason=<one-line>
 *   [TEST] DONE <total> <passed> <failed>
 *
 * No DONE line  => harness treats the run as ERROR (openttd crashed or
 * hung before the scenario finished) — distinct from FAIL.
 *
 * Keep reasons single-line: newlines are stripped to spaces so the
 * grammar stays one-record-per-line.
 */

class Harness {
	_total   = 0;
	_passed  = 0;
	_failed  = 0;
	_current = null;

	constructor() {
		this._total   = 0;
		this._passed  = 0;
		this._failed  = 0;
		this._current = null;
	}

	function _tick() {
		// Economy tick is the deterministic clock most assertions care
		// about; cheap and replay-stable.
		return GSDate.GetCurrentDate();
	}

	function _line(s) {
		// Collapse newlines so one record stays one line.
		local out = "";
		foreach (ch in s) out += (ch == '\n' || ch == '\r') ? ' ' : ch.tochar();
		GSLog.Info("[TEST] " + out);
	}

	// Open a case. Every assertion until the next Case() is attributed
	// here. Case() does NOT bump _total — each assertion does, so the
	// DONE line's total reflects the number of checks actually run
	// (not the number of Case labels opened). A Case with N asserts
	// counts as N tests; a Case with no asserts counts as 0.
	function Case(name) {
		this._current = name;
		this._line("CASE " + name);
		return this;
	}

	function _fail(reason) {
		this._total++;
		this._failed++;
		this._line("FAIL " + this._current + " tick=" + this._tick() +
		           " reason=" + reason);
	}

	function _pass() {
		this._total++;
		this._passed++;
		this._line("PASS " + this._current);
	}

	// --- assertions -------------------------------------------------
	// Each assertion is terminal for its case: first failure marks the
	// case failed; a case with no failed assertion passes when the next
	// Case() or Finish() is reached. To keep parsing trivial we emit
	// PASS/FAIL immediately and treat one assertion == one case. Author
	// one logical check per Case().

	function AssertTrue(cond, reason) {
		if (cond) { this._pass(); }
		else      { this._fail(reason == null ? "expected true" : reason); }
	}

	function AssertEq(got, want, reason) {
		if (got == want) { this._pass(); }
		else {
			local r = (reason == null ? "" : reason + " ");
			this._fail(r + "got=" + got + " want=" + want);
		}
	}

	function AssertNeq(got, bad, reason) {
		if (got != bad) { this._pass(); }
		else {
			local r = (reason == null ? "" : reason + " ");
			this._fail(r + "got=" + got + " (must differ)");
		}
	}

	// Call once, after all cases. Emits the terminal DONE record.
	function Finish() {
		this._line("DONE " + this._total + " " + this._passed + " " +
		           this._failed);
	}
}
