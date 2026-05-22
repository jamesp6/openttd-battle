# Scripted tests — architecture & handoff

Status: **working prototype, Mac-only, pure-logic + self-constructed-state
tests proven.** Integration tests that need a funded Outpost are not yet
runnable (see §6). VM/CI host not yet wired (see §8 — this is the part
the next session is picking up).

This is the deterministic, assertion-based counterpart to the soak rig
(`testing/soak-rig.md`). Soak *hunts anomalies* in stochastic AI-vs-AI
matches and LLM-judges them. Scripted tests *assert* a specific rule and
return a hard PASS / FAIL / ERROR.

---

## 1. Locked decisions

| # | Decision | Rationale |
|---|----------|-----------|
| Test kind | **GS-driven Squirrel scenarios** | Mod behaviour is GS-visible; omniscient reads. |
| Process model | **Process-per-test** — one fresh `openttd` per scenario | OpenTTD has heavy global state (map, companies, RNG, command queue, GS instance) and **no clean mid-session world reset**. Isolation per test is mandatory for integration tests; only pure-logic tests may safely batch in one session. |
| Signalling | **Sentinel log lines** scraped from openttd stderr (`-d script=4`) | Zero patch cost; reuses soak's stderr capture. |
| Location | **In-repo**: `testing/scenarios/*.nut` + `scripts/ottd-test` | Feature + test in one commit; VM auto-syncs the repo. |
| Host (v1) | **Mac-only runner**, host-agnostic by construction | Simplest. VM is a later additive step (§8). |
| Mod access | **Scenario GS is the only GS in its game; it `require()`s the staged mod sources and calls mod functions directly** | Resolves the one-GS-per-game collision (§4). |

Not in `design/concept.md` on purpose — that file is the gameplay-concept
session stream (`CLAUDE.md §14`). Test infra is operational, like the
soak rig has its own doc.

---

## 2. The core constraint that shaped everything

OpenTTD runs **exactly one Game Script per game**. The mod's entire
gameplay (territory, Outposts, demolition, victory) is implemented as a
single 1797-line `GSController` subclass, `MainGS`, in
`mod/gs/main.nut` (+ `mod/gs/config.nut`).

Therefore a test cannot be "a second GS running alongside the mod GS" —
there is no second GS slot. The resolution adopted (§4) is: **the
scenario's GS replaces the mod GS for that test, but pulls the mod's
code in via `require()` and calls it directly.** The mod is the library
under test, not a co-running process.

`MainGS` has **no constructor side effects** — all initialisation and
all live-world interaction is inside `MainGS::Start()` and the methods
it calls. So a scenario can `MainGS()` cheaply and invoke individual
methods without running the real GS loop. This is what makes the
require-and-call pattern safe.

---

## 3. Output grammar

One record per line, emitted via `GSLog.Info`, captured from openttd
stderr under `-d script=4` (level 2 suppresses info logs — using 2
would misclassify every run as ERROR):

```
[TEST] CASE <name>
[TEST] PASS <name>
[TEST] FAIL <name> tick=<n> reason=<one-line>
[TEST] DONE <total> <passed> <failed>
```

Classification by `scripts/ottd-test`:

| Condition | Result |
|---|---|
| `DONE` seen, `failed == 0`, `total > 0` | **PASS** |
| `DONE` seen, `failed > 0` (or `total == 0`) | **FAIL** |
| No `DONE` line (crash / hang / wall timeout) | **ERROR** (distinct from FAIL: openttd never finished the scenario) |

The benign log line `dbg: [script:0] The script died unexpectedly.` is
expected — a GS with no main loop "dies" once `Start()` returns; `DONE`
is already emitted by then, so classification is unaffected.

---

## 4. The require-and-call pattern (how a scenario uses mod code)

Per test, `scripts/ottd-test` builds a throwaway GS dir:

```
<rundir>/game/scripted-test/
  info.nut      generic GSInfo (static; from testing/scenarios/_runner/)
  main.nut      generic entry: require harness + scenario, run, Finish()
  harness.nut   Harness class: Case / AssertTrue / AssertEq / AssertNeq / Finish
  scenario.nut  the chosen testing/scenarios/<name>.nut
  modgs.nut     copy of mod/gs/main.nut   (renamed to avoid clashing with main.nut)
  config.nut    copy of mod/gs/config.nut (kept by name: modgs.nut does require("config.nut"))
```

A scenario that needs mod logic does:

```squirrel
require("modgs.nut");          // defines class MainGS (+ requires config.nut)

function RunTests(t) {
    local gs = MainGS();        // safe: no constructor side effects
    local boundary = gs.ComputeBoundaryTiles(claim);
    t.Case("...");
    t.AssertEq(...);
}
```

The working directory is an OpenTTD search path, so the generated GS is
discovered there — the same trick `cmake/scripts/Regression.cmake` uses
with `./ai/`. The mod sources are staged unconditionally; scenarios that
don't need them (e.g. `smoke`, `hello_world`) simply don't `require`
them.

A scenario file defines exactly one function: `RunTests(t)`. `t` is a
`Harness`: `t.Case(name)`, `t.AssertTrue(cond, reason)`,
`t.AssertEq(got, want, reason)`, `t.AssertNeq(got, bad, reason)`.
`Finish()` is called for you. An uncaught exception becomes a failed
`scenario-exception` case, not a silent ERROR.

---

## 5. What works today

Proven, green:

| Scenario | What it proves |
|---|---|
| `hello_world.nut` | Pipeline alive: GS loads, log captured, PASS/DONE scraped. |
| `smoke.nut` | Harness assertions + GS API reachable. |
| `s1.0_territory_geometry.nut` | **Real mod code** (`MainGS::ComputeBoundaryTiles`) tested with a synthetic claim — no companies/Outposts needed. |

Runnable test classes **now**:

- **Pure logic** — geometry, radius formula, economy math, label
  formatting. Call the mod method with synthetic inputs.
- **Self-constructed state** — anything a scenario can build in a fresh
  empty world using GS API, then assert.

---

## 6. What does NOT work yet (and why)

**Integration tests needing a funded Outpost owned by a real company.**
Many invariants (territory ownership, cascade demolition, demolition
refund, victory) need: a company exists + an Outpost industry exists +
the monthly loop has run. A fresh empty world has none of these, and
`MainGS::Start()`'s loop is not driven (we call methods, not `Start`).

Two unresolved options for this class — **decision still open**:

| Option | Mechanism | Trade-off |
|---|---|---|
| **Fixture savegame** | Hand-build a mid-game `.sav` (company + Outpost + state), runner loads it with `-g <save>`, scenario `require`s mod code and asserts against the loaded world | Reproducible; mirrors soak's `save-put`. Needs a save-store + `-g <save>` runner flag (not yet built). Save must match the fork commit. |
| **Scenario builds state via real `Start()` + driven ticks** | Let the scenario run the genuine `MainGS::Start()` then advance ticks and assert | Closest to reality, but `Start()` assumes a human company / funded industries; hard to bootstrap headless without a save anyway. |

Earlier-discussed alternatives **considered and parked**:

- **Test-AI driver** (AI in a company slot, mod GS runs unmodified): no
  GS collision, but AI is sandboxed to its own company — weaker
  observability. Viable fallback if the require-pattern can't reach a
  given invariant.
- **Instrument the mod GS** (test hook behind a flag inside `MainGS`):
  full omniscient access, but mixes test+prod code. Rejected for now in
  favour of require-and-call, which keeps `mod/gs/` clean.

---

## 7. Runner reference (`scripts/ottd-test`)

```bash
scripts/ottd-test                 # every testing/scenarios/*.nut
scripts/ottd-test smoke           # one by name
scripts/ottd-test a b c           # several
```

Exit code 0 iff every selected scenario PASSed; 1 on any FAIL/ERROR
(drops straight into CI / a git hook).

| Env var | Default | Meaning |
|---|---|---|
| `OTTD_BIN` | `build/openttd` | fork binary under test |
| `OTTD_TICKS` | 20000 | per-match tick budget (`-vnull:ticks=`) |
| `OTTD_TIMEOUT` | 120 | per-match wall seconds before kill→ERROR |
| `OTTD_KEEP` | 0 | `1` keeps rundirs even on PASS (failures/ERRORs always kept) |

Engine invocation (mirrors the upstream regression harness):

```
openttd -x -c openttd.cfg -g -snull -mnull -vnull:ticks=N -d script=4 -Q
```

`-g` starts a fresh game immediately; the `[game_scripts]
ScriptedTestRunner =` cfg entry auto-starts the generated GS. Map forced
small (`map_x=8 map_y=8`), AIs disabled, for speed/determinism. The
runner kills openttd the instant it sees `[TEST] DONE`, so a fast
scenario finishes in a few seconds despite the large tick budget.

Artefacts: `testing/.runs/<utc-ts>/<scenario>/openttd.log` (gitignored).
Passes are pruned unless `OTTD_KEEP=1`; failures/ERRORs kept.

Layout:

```
testing/scenarios/
  _runner/{info,main,harness}.nut   generic generated-GS parts
  smoke.nut  hello_world.nut        infra self-tests
  s1.0_*.nut s1.1_*.nut ...         stage-tagged invariant tests
scripts/ottd-test                   the runner
testing/.runs/                      per-run artefacts (gitignored)
```

Naming convention (locked): `s<major>.<minor>_<snake_description>.nut`,
stage tag = the design doc it derives from (`s1.0_` ← `stage1_tasks.md`,
`s1.2_` ← `stage1.2_tasks.md`, …); description = the invariant.

---

## 8. VM integration — handoff notes for the next session

**Goal of that session:** make the soak VM (`192.168.178.22`, pve3,
VMID 111) able to run `scripts/ottd-test` unattended, as a sibling to
the soak rig — *without changing the runner or any scenario*. The runner
is host-agnostic by construction; everything below is additive.

What the VM side must provide / do:

1. **A built fork binary**, same commit as the scenarios being run.
   Point the runner at it via `OTTD_BIN=/opt/openttd/src/build/openttd`
   (the soak rig already rebuilds this; reuse it). Fork-commit mismatch
   is the #1 failure mode — see soak-rig.md §8.
2. **The repo synced** (already happens every 5 min). Scenarios +
   runner arrive for free.
3. **A sandbox user** analogous to `ottdsoak` — suggest `ottdtest`,
   no shell, own `~/.openttd`, **own lockfile** (the soak lock is
   `/tmp/ottd-soak.lock`; use a distinct one so a test run and a soak
   batch don't clobber each other — they share the binary build but
   must not share a running openttd).
4. **Own artefact tree** — keep `testing/.runs/` per-user or redirect
   to `/opt/ottd-test/runs/` so it doesn't collide with
   `/opt/ottd-soak/runs/`.
5. **A systemd unit** (and optionally a timer) modelled on
   `ottd-soak-batch@.service`, calling `scripts/ottd-test` with the
   right `OTTD_BIN`/`OTTD_TIMEOUT`. Declare `Conflicts=` against the
   soak units so test and soak never run an openttd at the same time.
6. **No backlog auto-filing.** Scripted-test failures are
   developer-facing and immediate (exit code + log), unlike soak
   anomalies. Do **not** wire the backlog inserter. Revisit only if a
   nightly scripted-test job is later wanted.
7. **No LLM judge, no egress changes.** Scripted tests are pure
   pass/fail; they don't call the inference router. The soak egress
   allowlist is load-bearing — don't touch it for this.

Things the next session will also need to decide/build (carry these
forward, they are **not** yet resolved):

- **Fixture-savegame capability** (§6): a `save-put`-style store under
  the test user + a `-g <save>` flag added to `scripts/ottd-test`.
  This is the blocker for integration tests; it is the highest-value
  next piece. Model it on soak's `ottd-soak-batch save-put` /
  `--savegame`.
- **Integration-test driver decision** (§6 table): require-and-call
  vs. fixture-save vs. test-AI. Recommend: fixture-save + require-and-
  call first; test-AI only as a fallback for invariants neither can
  reach.
- **Parallelism** — process-per-test is parallel-safe in principle;
  v1 runs serially. The VM could run N in parallel with per-run
  rundirs + per-run lockfiles. Not required for correctness.

Things the next session must **not** change without surfacing back:

- The `[TEST]` log grammar (§3) — both the harness and the runner
  parser depend on it verbatim.
- `-d script=4` — lower levels drop the records.
- The locked decisions in §1.

---

## 9. Open items (single source of truth)

- [ ] Fixture-savegame support (`-g <save>` flag + save store). **Blocks
      all integration tests.**
- [ ] Integration-driver decision (require-and-call / fixture-save /
      test-AI).
- [ ] VM `ottdtest` sandbox user + systemd unit + own lockfile.
- [ ] Backlog `testing` items + `--source` provenance for the stage-1
      invariant list extracted from `stage1*_tasks.md` (list exists,
      not yet scaffolded).
- [ ] Scaffold remaining pure-logic stage-1 scenarios (radius formula,
      defense cap, …).
- [ ] `scripts/llm.py` is stale (no `general-coder`/`general-large`
      tiers) — unrelated to tests but tripped us up during invariant
      extraction; worth fixing separately.
