/*
 * Idle test AI implementation. Takes the maximum loan (so a puppeting GS
 * has cash for rail + a train), then sleeps forever. Never builds anything
 * itself, so it cannot interfere with the GS-driven test rig.
 */
class IdleTestAI extends AIController {
	constructor() {}

	function Start() {
		AICompany.SetLoanAmount(AICompany.GetMaxLoanAmount());
		AICompany.SetName("Puppet");
		while (true) this.Sleep(10000);
	}

	function Save() { return {}; }
	function Load(version, data) {}
}
