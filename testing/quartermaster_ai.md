# QuartermasterAI — manual test checklist

Manual smoke + verification tests for the freshly forked QuartermasterAI,
to be run by a human in the OpenTTD UI. The goal is to confirm the
rename from AAAHogEx → QuartermasterAI did not break anything and that
the AI behaves identically to upstream until the battle-strategy layer
is added.

Each test below has: **Setup**, **Action**, **Expected**, and a
checkbox. Tick the checkbox when the test passes. If it fails, capture
the failure mode in the "Notes" line below the test.

---

## 0. Prerequisites

Before any of the below:

1. **Build the engine fork.**
   ```bash
   cd ~/openttd-battle
   cmake -S . -B build
   cmake --build build -j
   ```
   First build is slow (several minutes). Confirm `./build/openttd`
   exists and runs (`./build/openttd --help` shows usage).

2. **Install QuartermasterAI where OpenTTD will find it.** Easiest:
   symlink so edits to the source are picked up immediately.
   ```bash
   mkdir -p ~/Documents/OpenTTD/ai
   ln -sfn ~/openttd-battle/ai/quartermaster-ai \
           ~/Documents/OpenTTD/ai/quartermaster-ai
   ```
   Verify: `ls -l ~/Documents/OpenTTD/ai/quartermaster-ai/info.nut`
   resolves through the symlink.

3. **(Optional, for the comparison test.)** Also install upstream
   AAAHogEx side-by-side:
   ```bash
   ln -sfn ~/openttd-battle/.refs/AAAHogEx \
           ~/Documents/OpenTTD/ai/aaa-hog-ex
   ```

4. **Launch the engine fork**, *not* a system-installed OpenTTD:
   ```bash
   ~/openttd-battle/build/openttd
   ```
   On the title screen, check the version string in the bottom corner
   matches what `git describe` reports inside `~/openttd-battle`.

5. **Open the AI debug log window** before any test:
   - In-game console: press `~` (backtick) to open.
   - Type: `debug_level script=4` and press Enter. This raises AI log
     verbosity so we can see what QuartermasterAI is doing.
   - Open the AI Debug window: **Menu → AI / Game Script → AI Debug**
     (or `Ctrl+Alt+D`). Select **QuartermasterAI** from the dropdown
     once a game is loaded.

---

## Test 1 — AI is selectable in the UI

**Setup:** OpenTTD running, on the title screen.

**Action:**

1. **Menu → AI / Game Script → AI Settings**.
2. In the company-slot list, click an empty slot and pick from the
   AI dropdown.

**Expected:**

- ☐ "QuartermasterAI" appears in the dropdown by name (not "AAAHogEx",
  not "HogeAI", not "QMTR").
- ☐ Selecting it shows the description string from `info.nut`:
  starts with "Practice-mode AI for the openttd-battle mod."
- ☐ The author line shows "Rei Ishibashi (upstream), openttd-battle
  project (fork)".
- ☐ The version reads `1` (not `115`).
- ☐ "Configure AI" opens a settings window with the AAAHogEx
  settings list (usable_cargos, disable_veh_train, …).

Notes:

---

## Test 2 — Smoke load (does it start without exploding)

**Setup:** Single-player. Map size 256×256. One human company, one
QuartermasterAI company. Start year 1950, default settings, no NewGRFs.

**Action:**

1. **New Game** with the settings above.
2. Add QuartermasterAI to one company slot (Test 1 covers how).
3. Start the game, immediately pause (`Pause` button or spacebar).
4. Open the AI Debug window and select QuartermasterAI.
5. Unpause for 30 seconds of real time, then pause again.

**Expected:**

- ☐ Game starts without a Squirrel error popup.
- ☐ AI Debug window shows log lines from QuartermasterAI — at minimum
  a startup line containing `"QuartermasterAI Started! version:1
  name:..."`.
- ☐ No red error lines in the AI Debug window.
- ☐ AI is not "Dead" in the company list — has a positive bank
  balance, has taken a loan, has at least one unit purchased *or*
  is visibly in the middle of building infrastructure.
- ☐ Company name on the toolbar reads "QuartermasterAI" (or
  "QuartermasterAI #2" etc. if name collision).
- ☐ President name shows as "Q. Master" in the **Company → Manager**
  window.

Notes:

---

## Test 3 — Rename completeness (no stale upstream strings visible)

**Setup:** Continue from Test 2's running game.

**Action:**

1. Open the AI Debug window and scroll back through the entire log
   so far.
2. Open the company info window for the QuartermasterAI company.
3. Open the player list (right-click the map, "Players list" or
   similar) and verify all visible names.

**Expected:**

- ☐ No log line contains the literal string "HogeAI", "AAAHogEx",
  "HOGE", "hogeAI", "hogeNum", "hogeIndex", "R. Ishibashi",
  "ExistsOtherHoge", or "Hogex".
- ☐ All company / president / station names visible reference
  "QuartermasterAI" or "Q. Master" only.

Notes:

---

## Test 4 — Behaviour: builds road infrastructure

**Setup:** Continue from Test 2; unpause.

**Action:** Let the game run at default speed for 5 minutes real time.

**Expected:**

- ☐ At least one bus or truck station has been built by the AI.
- ☐ At least one road vehicle (bus or truck) is moving between
  stations.
- ☐ The AI is generating cargo income (Company → Finances shows
  positive cargo revenue).

Notes:

---

## Test 5 — Behaviour: builds rail infrastructure including double track

**Setup:** Continue running, or restart with map size 512×512 and a
fresh QuartermasterAI for better chances of triggering a rail route.

**Action:** Let the game run 10–15 minutes real time. Pan around the
map looking for AI-built rail lines.

**Expected:**

- ☐ At least one train depot, train station, and rail line built by
  the AI.
- ☐ **Double-tracked mainline observed.** Find an AI-built rail
  line between two stations. The mainline between the stations
  should be two parallel rails with one-way signals — *not* a single
  bidirectional track with passing loops. (The double-track build is
  AAAHogEx's `buildedPath1`/`buildedPath2` algorithm; this confirms
  that algorithm still fires after the rename.)
- ☐ Trains run on the double track in opposite directions on
  separate rails.

Notes:

---

## Test 6 — Save / load round-trip

**Setup:** Continue from a running test with QuartermasterAI active
for at least 5 minutes.

**Action:**

1. Note the AI's current cash and number of vehicles (Company
   → Finances and Company → Vehicle List).
2. **Save** the game (`Ctrl+S`).
3. **Quit to title** (Menu → Abandon Game).
4. **Load** the saved game.
5. Unpause for 60 seconds.

**Expected:**

- ☐ Save completes without error.
- ☐ Load completes without a Squirrel error popup or "Failed to load
  AI" message.
- ☐ AI Debug window after load shows QuartermasterAI still running.
- ☐ AI cash and vehicle count after the 60-second unpause are within
  a reasonable delta of the pre-save values (the AI continues from
  where it was; no reset to zero).

Notes:

---

## Test 7 — Multi-instance coordination

QuartermasterAI inherits AAAHogEx's multi-instance coordination logic
(the `quartermasterNum` / `quartermasterIndex` segmenting we renamed
from `hogeNum`/`hogeIndex`). Confirm two instances on one map don't
collide.

**Setup:** New game, map 512×512. Add **two** QuartermasterAI
companies (plus your human company if you like).

**Action:** Run for 10 minutes real time. Open the AI Debug window
and switch between the two AI instances using the dropdown.

**Expected:**

- ☐ Both instances reach positive cargo income.
- ☐ Their log lines look distinct — different industries served,
  different station names. They are not building duplicate routes
  on the same source industries.
- ☐ Neither instance is "Dead".
- ☐ No error log lines on either instance.

Notes:

---

## Test 8 — Comparison against upstream (optional but recommended)

If upstream AAAHogEx was installed in step 0.3, run side-by-side to
confirm behavioural parity.

**Setup:** New game, map 512×512. Add **one** QuartermasterAI
company and **one** AAAHogEx company.

**Action:** Run for 15 minutes real time, identical conditions for
both (same map, same start date, same NewGRFs = none).

**Expected:**

- ☐ Both AIs build infrastructure of roughly the same scale by
  the 15-minute mark (within a factor of ~2 on cash and vehicle
  count — AI randomness means they won't be identical).
- ☐ Both build at least one rail line with double track.
- ☐ Neither is dramatically more profitable than the other. A large
  gap would suggest the rename touched something behavioural.

Notes:

---

## If a test fails

1. **Copy the AI Debug log** verbatim (right-click in the log window
   → Copy, or screenshot).
2. **Note which test number** and which checkbox failed.
3. **Try the same scenario with upstream AAAHogEx** (Test 8 setup)
   — if upstream fails the same way, it's not our fork's fault.
4. **Diff the affected file** against
   `~/openttd-battle/.refs/AAAHogEx/<file>` to spot rename damage:
   ```bash
   diff ~/openttd-battle/.refs/AAAHogEx/main.nut \
        ~/openttd-battle/ai/quartermaster-ai/main.nut
   ```
   Filter out the expected `HogeAI → QuartermasterAI`, `AAAHogEx →
   QuartermasterAI`, `HOGE → QMTR`, `R. Ishibashi → Q. Master`, and
   `version = 115 → version = 1` lines. Anything else is suspect.

## Test summary

When all of 1–7 pass (and 8 if run), the rename is verified clean and
the fork is ready for the next work pass (seam map re-read against
AAAHogEx, then strategy-layer code).

- Date tested: __________
- Tester: __________
- All required tests (1–7) pass: ☐
- Optional test 8 passes: ☐
- Notes / follow-ups: __________
