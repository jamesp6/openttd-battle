# Soak rig — how to run tests against openttd-battle

This doc is the operator's guide to the headless test environment we use
to drive openttd-battle through batteries of AI-vs-AI matches without
sitting in front of it. Everything lives on a single VM (`openttd-test`,
pve3, 192.168.178.22). Three things run there:

- **Nightly soak** — fires at 22:00 CEST automatically, 9h budget,
  reports anomalies to the project backlog.
- **Ad-hoc batches** — you submit N runs with an objective; system runs
  them, files bugs for what it finds.
- **Savegame replay** — you play a state to mid-game, hand the .sav to
  the rig, then ask for N replays from there.

The infra is sandboxed: a dedicated `ottdsoak` Unix user with no shell
login, egress firewalled to just the inference-router + backlog + Loki,
and a per-night cap of 20 backlog inserts. The LLM-side judgement runs
against the local `general-coder` (qwen3-coder on evo-x2:11500); strictly
local, no Anthropic in this loop.

This doc explains the operator surface. For internals (sandbox details,
gotchas, file layout) see `~/.claude/projects/-Users-james/memory/reference_openttd_test_vm.md`
in the homelab memory tree.

---

## 1. When to reach for which mode

| Situation | Mode | Why |
|---|---|---|
| "Did anything regress?" — passive overnight check | Nightly | Auto-fires at 22:00 CEST. No action needed. Wake up to a backlog with bugs (or no new bugs). |
| "I just committed changes to the GS or NewGRF and want to soak them" | Ad-hoc batch | Direct, named, with an objective |
| "I want to know what happens after this specific mid-game state" | Savegame replay batch | Reproducible starting point |
| "Compare N rule variants from same starting conditions" | Config matrix batch (§6) | Per-match Config overlay; results land in `soak_balance` for SQL |
| "Manually drive one game to investigate" | `ottd-run` on the VM | Interactive, not part of the soak |

---

## 2. Nightly soak (Windmill-driven from 2026-05-20)

Scheduler lives in Windmill (docker-host:8400), not on the VM. Fires
22:00 Europe/Berlin daily via `f/homelab_ops/ottd_soak_nightly`. The
Windmill script SSH-backs to docker-host (slug `ottd-soak-nightly`)
which runs `~james/scripts/ottd-soak-orchestrate.sh`. Orchestrator:

1. Checks VM reachable (escalates Loki if not)
2. Refuses if another soak/batch is running
3. Stages Unraid `/mnt/user/documents/code/openttd-battle/` (Mac→Unraid
   syncs every 5 min) to docker-host, then rsyncs to VM
4. Rebuilds binary + recompiles `outpost.nml` + redeploys GS to ottdsoak
5. Triggers `ottd-soak.service` on VM
6. Polls until done (9.5h ceiling)
7. Tallies + emits Loki escalate on infra failure

Up to 60 matches at 18 game-months each, fast-forward on, AAAHogEx
loaded. Findings land in the backlog as `bug` items with
`source = ottd-soak/<run-ts>`.

To check what it did last night:

```bash
# Windmill run history (full step log, exit status, tally)
TOKEN=$(cat ~/.claude/credentials/windmill_admin_token)
curl -sk -H "Authorization: Bearer $TOKEN" \
  "https://windmill.camjam.org/api/w/homelab/jobs/list?script_path_exact=f/homelab_ops/ottd_soak_nightly&per_page=5" \
  | python3 -c "import sys,json; [print(j['id'],j.get('started_at'),'success=',j.get('success')) for j in json.loads(sys.stdin.read(), strict=False)]"

# Or on VM, post-run journal
ssh james@192.168.178.22 'sudo journalctl -u ottd-soak.service --since yesterday --no-pager | tail -40'
```

To browse for new bugs (from the Mac):

```bash
cd ~/openttd-battle
./scripts/backlog list --category bug --status proposed
```

To disable the nightly:

```bash
TOKEN=$(cat ~/.claude/credentials/windmill_admin_token)
curl -sk -X POST "https://windmill.camjam.org/api/w/homelab/schedules/setenabled/f/homelab_ops/ottd_soak_nightly" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"enabled":false}'
```

(Same endpoint, `enabled:true`, to re-enable.)

Manual fire (Windmill enqueues a job, runs immediately):

```bash
curl -sk -X POST "https://windmill.camjam.org/api/w/homelab/jobs/run/p/f/homelab_ops/ottd_soak_nightly" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{}'
```

A running nightly conflicts with ad-hoc batches (Windmill SSH-back +
on-VM systemd `Conflicts=`). Two soak/batch units never run at once.

**Note:** the on-VM `ottd-soak.timer` is **disabled** as of 2026-05-20.
Don't re-enable it — Windmill is now the single scheduler. If you
`systemctl start ottd-soak.service` directly, it'll run but skip the
precondition chain (no rebuild, no Loki escalate).

---

## 3. Ad-hoc batches

Use this when you want a focused soak with an explicit objective. Example:

```bash
ssh james@192.168.178.22

sudo ottd-soak-batch submit \
    --runs 30 \
    --months 30 \
    --name stage2-flip \
    --ai AAAHogEx \
    --objective "look for territory flips that don't demolish the loser's rail, or GS-side bookkeeping mismatches after a flip"
```

The submit prints the batch id, the spec path, and the systemd unit to
follow.

### Monitoring

```bash
sudo ottd-soak-batch list                # all known batches + state
sudo ottd-soak-batch show <id>           # spec + matches recorded so far
sudo journalctl -u ottd-soak-batch@<id>.service -f
```

Loki query to watch events in Grafana while a batch runs:

```
{service="ottd-soak"} |= "batch=<id>"
```

### Cancelling

```bash
sudo ottd-soak-batch cancel <id>
```

That stops the systemd unit cleanly. Any matches already filed stay in
the backlog.

### Submit options

| Flag | Default | Meaning |
|---|---|---|
| `--runs N` | required | match count (PER-cell when `--config-matrix` is set; total otherwise) |
| `--months M` | 18 | game-months per match (target; openttd may overshoot slightly because we round up to whole years) |
| `--ai NAME` | `AAAHogEx` | AI to spawn at game start |
| `--objective "..."` | "" | free-text; injected into the judge prompt so it biases toward your concern |
| `--name SLUG` | "" | human-friendly suffix on the batch id |
| `--seed N` (repeatable) | auto | explicit seeds; otherwise deterministic per-date |
| `--no-fast-forward` | off | turn off `fast_forward 1` (slower, more representative timing) |
| `--savegame NAME` | — | replay from this installed save; see §4 |
| `--start-ai-on-load` | off | when replaying a save, *also* spawn `--ai` (default: don't) |
| `--config '{...}'` | — | inline JSON Config overlay (see §6) |
| `--config-file FILE` | — | path to a JSON file with same shape as `--config` |
| `--config-matrix FILE` | — | path to JSON list of cells; round-robin across matches (see §6) |

---

## 4. Savegame replay

The "human gets game to state ready to test" path. Play on your Mac,
hand the .sav to the rig, ask for N replays from there.

### Step 1 — prepare the state

Use any OpenTTD installation you like. Real common choice: the
fork-built binary itself, run on the Mac or via the VM's noVNC GUI at
`https://ottd.camjam.org/`. Save normally; the file lands in the local
OpenTTD save dir.

> Make sure the saving binary is the **same fork commit** as the binary
> on the VM. Cross-fork load mismatches show up as silent failure or
> partial-state weirdness. Re-sync `/opt/openttd/src` and rebuild on the
> VM before relying on a new save shape.

### Step 2 — upload

From the Mac:

```bash
scp ~/Documents/OpenTTD/save/stage2-midbattle.sav james@192.168.178.22:/tmp/
```

On the VM:

```bash
sudo ottd-soak-batch save-put /tmp/stage2-midbattle.sav --name stage2-midbattle
```

`save-put` writes to `/opt/ottd-soak/saves/<name>.sav`, owned by the
soak user, mode 0640. You can store many saves; they don't expire.

### Step 3 — replay

```bash
sudo ottd-soak-batch submit \
    --runs 20 \
    --months 18 \
    --name stage2-flip-replay \
    --savegame stage2-midbattle \
    --objective "from this mid-game state, look for desync after the next territory flip, or GS losing track of who owns Blue-3"
```

Every match loads the same save, then diverges per its own seed of
state. AI is not respawned by default — the save already declares who
is playing. Override with `--start-ai-on-load` if you want a fresh
AAAHogEx grafted onto the existing companies (rare; usually wrong).

### Inspecting + managing saves

```bash
sudo ottd-soak-batch save-list           # name, bytes, mtime
sudo ottd-soak-batch save-rm <name>      # remove
```

### Common pitfalls

- **Loaded save but no companies?** The save was made in spectator
  mode, or all companies bankrupted before save. Replays will report
  `company_count=0` and triage will classify as CLEAN. Resave with at
  least one company alive.
- **"Failed to load save"** in `openttd.log` — usually the fork commit
  on the VM differs from the one that saved. Re-sync + rebuild the VM.
- **Same save behaves wildly different each replay** — that's expected.
  Identical state + different RNG continuation = different stories. If
  you want bit-for-bit determinism, use `--seed N --runs 1` and don't
  set a savegame.

---

## 5. What gets filed as a bug, and what doesn't

Two filters between a run and the backlog.

### Filter 1 — deterministic regex (no LLM)

These always file a bug. No judgement.

| Pattern | Severity |
|---|---|
| `Segmentation fault` / `Segfault` | critical |
| `^assert failed:` / `ASSERT FAILED` | high |
| `FATAL ERROR` | critical |
| `Desync … detected` | high |
| `Traceback (most recent call last)` | high |
| `Unhandled exception` | high |
| `abort()` | critical |
| openttd never bound the admin port | high |
| exit code ≠ 0 | high |

### Filter 2 — local LLM judge (only for ambiguous matches)

If filter 1 stays silent but soft signals exist (`ERROR`/`WARN`/`Failed to
load`/`[script]…Error`/`NewGRF.*error`/`could not`, or run was cut
short), the judge gets called with a focused payload (suspect log
lines + log tail + per-year company stats + your batch objective).

The judge defaults conservative — it files a bug only when it has a
concrete reason. False positives are worse than false negatives here
because humans only look at flagged stuff.

If you find the judge being too conservative for a known category of
issue, **give it a stronger objective**:

> Bad: "look for bugs"
> Good: "look for cases where Company N's revenue drops to zero within
> one month then recovers exactly — that's a known economy-rollback
> symptom"

The objective is appended to the system prompt verbatim.

### Filter 3 — operator review

The agent never updates, completes, or rejects backlog items. It only
inserts. You triage in `cam-backlog.camjam.org` (or via `./scripts/backlog`).

Items filed by the rig carry `source = ottd-soak/<run-ts>`, so:

```bash
./scripts/backlog list --category bug | grep ottd-soak
```

Reject false positives with `./scripts/backlog reject <id> --notes "..."`.

---

## 6. Tuning seam — per-match Config overlay (2026-05-22)

The GS exposes 17 numeric/string/list tunables in `mod/gs/config.nut`
(starter cash, radii, k/coef formulas, victory ratio, defense cap,
grace, mode flags, …). The soak rig can override any subset on a
per-match basis without rebuilding the engine or the NewGRF.

### Mechanism

1. `ottd-soak-batch submit ... --config '{"radius_offense_k":0.2}'`
   writes an inline JSON overlay into the batch spec.
2. Just before each match, soak.py serialises the overlay map to
   Squirrel literal form and writes
   `~ottdsoak/.openttd/game/warworks/overlay.nut`, e.g.

   ```squirrel
   // Auto-generated per-match overlay. Do not edit by hand.
   Config.radius_offense_k <- 0.2;
   Config.defense_cap_units <- 500;
   ```

3. `mod/gs/main.nut` does `try { require("overlay.nut"); } catch (e) {}`
   right after `require("config.nut")`. Overlay assignments mutate
   `Config` in place.
4. `MainGS::Start()` emits a single line scraped by the rig:

   ```
   [script:4] [overlay-effective] loaded=true grace_months=6 radius_offense_k=0.2 ...
   ```

5. soak.py reads that back into `match-summary.json` under
   `effective_config`, and inserts a row into the `soak_balance` Postgres
   table (one row per match — all configs + outcomes for later analysis).

The `loaded=true|false` field tells you whether the overlay actually
applied (false = `require("overlay.nut")` threw — but the rig always
stages at least a no-op file, so false in practice = bug in the rig).

### Inline single-config override

Useful when you want every match in a batch to run with the same
non-default Config:

```bash
sudo ottd-soak-batch submit \
    --runs 5 --months 18 --name hot-economy \
    --config '{"starter_cash_bonus": 50000000, "radius_offense_k": 0.15}' \
    --objective "is starter cash + offense-k change still playable at 18mo?"
```

### Config matrix (A/B/C/...)

Submit one batch that exercises N different overlays on the same
starting conditions. With `--config-matrix`, `--runs` becomes
**per-cell**; total matches = `runs * len(matrix)`. Cells cycle
round-robin so they interleave (not "all 5 baseline first then all 5
aggressive") — that means a partial-completion still has each cell
represented.

```bash
cat > /tmp/balance.json <<'JSON'
[
  {"name": "baseline",      "radius_offense_k": 0.10, "defense_cap_units": 1000},
  {"name": "aggressive-2x", "radius_offense_k": 0.20, "defense_cap_units":  500},
  {"name": "defender-tight","radius_offense_k": 0.05, "defense_cap_units": 2000}
]
JSON
sudo ottd-soak-batch submit \
    --runs 5 --months 30 --name stage2-balance \
    --config-matrix /tmp/balance.json \
    --savegame stage2-cliff \
    --objective "find which cell keeps matches between 18 and 28 months without snowball"
```

Total = 15 matches. Cells cycle: baseline → aggressive → defender →
baseline → ... so a partial run still has each cell evenly represented.

### Combine with savegame replay

`--savegame` and `--config-matrix` compose: same starting state,
different mechanics per cell. **Caveat**: the savegame's *baked-in* GS
takes precedence — if the .sav was made when no GS was running, the
matrix cell GS won't activate. Save FROM the rig (each match writes
`/opt/ottd-soak/.openttd/save/soak-<seed>.sav` automatically) or via
the GUI mode with the warworks GS already running, then `save-put`
that fresh save.

### Analysis (the `soak_balance` table)

```sql
-- per-cell tier breakdown for a batch
SELECT cell_name, triage_tier, count(*)
FROM soak_balance
WHERE batch_id = '20260522T134250Z-stage2-balance'
GROUP BY cell_name, triage_tier
ORDER BY cell_name, triage_tier;

-- mean match length per cell
SELECT cell_name,
       avg(months_completed) AS mean_months,
       avg(duration_s)       AS mean_wall_s,
       count(*)              AS n
FROM soak_balance
WHERE batch_id = '20260522T134250Z-stage2-balance'
GROUP BY cell_name;

-- which configs produced the most stable runs (no hard fails)?
SELECT config_hash, overlay, count(*) AS n, sum(case when triage_tier='HARD_FAIL' then 1 else 0 end) AS hard
FROM soak_balance
WHERE inserted_at > now() - interval '7 days'
GROUP BY config_hash, overlay
ORDER BY hard ASC, n DESC;
```

`config_hash` is a 16-char SHA-1 prefix of the canonicalised overlay
JSON, so identical overlays across batches share a hash and can be
aggregated.

Connection from any homelab host:

```bash
PGPASSWORD=$(cat ~/.openttd_battle_db_password) \
    psql -h 192.168.178.101 -U openttd_battle_user -d openttd_battle
```

(On docker-host the file lives at `~james/.openttd_battle_db_password`.)

### What can NOT be overlayed

Stuff in `mod/newgrf/warworks.nml` is compile-time and the overlay
cannot reach it:
- `produce_256_ticks` (cargo consumption rate)
- `prob_in_game`, `prob_map_gen`
- `life_type`
- `fund_cost_multiplier`
- cargo accept slot widths

Combat-balance constants like drain rates and pressure projection
multipliers belong in `mod/gs/config.nut` precisely so the overlay can
hit them. If a tuning experiment needs to vary a NewGRF property, move
the math into the GS first (see `mod/gs/main.nut` — the GS already
handles cargo math via cargo waiting reads).

### Auto-tuner (stage 2, not built yet)

The `soak_balance` table is the data substrate for a future Bayesian
optimiser. Sketch: Windmill script reads recent batch outcomes, scores
each `config_hash` against an objective function (e.g. "match length
between 25 and 35 months, neither side wins >60%"), proposes a new
matrix, submits the batch, repeats. Out of scope for v1; the schema is
in place so it's a clean add later.

---

## 7. Reading match artefacts

Every match writes a self-contained dir under
`/opt/ottd-soak/runs/<utc-ts>/`. The two files there are:

- **`openttd.log`** — the engine's debug output
- **`match-summary.json`** — what triage decided, plus run metadata
  (seed, batch_id, savegame, exit code, duration, company count,
  observed months)

To list recent matches:

```bash
sudo ls /opt/ottd-soak/runs/
```

To dump a summary:

```bash
sudo cat /opt/ottd-soak/runs/<ts>/match-summary.json | jq
```

To pull a savegame from a finished match (so you can replay it):

```bash
scp james@192.168.178.22:/opt/ottd-soak/.openttd/save/soak-<seed>.sav .
```

(The .sav lives in the soak user's openttd dir; `sudo` may be needed.)

---

## 8. Tuning knobs

These are environment overrides. Set in
`/etc/systemd/system/ottd-soak.service.d/*.conf` (nightly) or pass via
the batch spec.

| Var | Default | When to change |
|---|---|---|
| `SOAK_RUNTIME` | 32400 (9h) | longer / shorter wall budget |
| `SOAK_MAX_MATCHES` | 60 | hard cap per session |
| `SOAK_MONTHS_PER_MATCH` | 18 | how deep each match goes |
| `SOAK_FAST_FORWARD` | 1 | set 0 to run real-time speed |
| `SOAK_BACKLOG_CAP` | 20 | per-session bug filing cap |
| `SOAK_AI` | `AAAHogEx` | which AI to spawn |
| `SOAK_PER_MATCH_CAP` | 1200s | per-match wall cap before bail |
| `SOAK_PER_YEAR_CAP` | 60s | per-year polling budget |

For one-off overrides, the cleanest path is a drop-in:

```bash
sudo tee /etc/systemd/system/ottd-soak.service.d/once.conf > /dev/null <<EOF
[Service]
Environment=SOAK_MAX_MATCHES=200
Environment=SOAK_MONTHS_PER_MATCH=30
EOF
sudo systemctl daemon-reload
sudo systemctl start ottd-soak.service
# remember to remove the drop-in after if it shouldn't stick
```

---

## 9. When something is wrong

| Symptom | Where to look |
|---|---|
| Nightly didn't fire | `systemctl status ottd-soak.timer`; check VM time zone (must be Europe/Berlin) |
| Service active but no progress | `journalctl -u ottd-soak.service -f`; `ps -fu ottdsoak` |
| Lots of false-positive bugs filed | Reject them; check the objective wording; widen the harness's deterministic patterns rather than relying on the judge if it's a category we always want flagged |
| openttd dies on a known-good save | Almost always: fork-commit mismatch. Rebuild the VM binary off the latest source. |
| Backlog inserts failing | `/etc/ottd-soak/secrets.env`'s `BACKLOG_TOKEN` is empty or wrong; or token expired |
| Loki events missing | Backlog might still be filing — check `~/openttd-battle/scripts/backlog list` first |

---

## 10. What the rig does NOT do

So you don't waste effort asking it to:

- It will not **fix** anything it finds — it only observes and files.
- It will not **edit the source** — `/opt/openttd/src` is read-only to
  the soak user.
- It will not **build** anything. Rebuild on the VM yourself when the
  fork commit advances:
  ```bash
  ssh james@192.168.178.22 'cd /opt/openttd/src && cmake --build build -j4'
  ```
- It will not **download AIs / mods**. Pre-stage them in
  `/opt/ottd-soak/.openttd/ai/`. Re-deploy `mod/newgrf/outpost.grf` via
  `nmlc` when the NML source changes.
- It will not **reach Anthropic** — strictly local. If you want a
  frontier judge over a specific match, copy the run dir to the Mac and
  ask Claude directly.

---

## 11. Cookbook — three concrete starts

### A. "Did anything regress since my last commit?"

Wait for tonight's nightly, then:

```bash
cd ~/openttd-battle
./scripts/backlog list --category bug --status proposed | head
```

If empty: probably nothing regressed at the engine level. (The rig
doesn't catch logic-level regressions in your battle code unless they
cause crashes, asserts, or obvious anomalies.)

### B. "Find pathfinder problems in my changes"

```bash
ssh james@192.168.178.22
sudo ottd-soak-batch submit \
    --runs 40 --months 30 --name pathfinder-hunt \
    --objective "look for stuck trains, pathfinder giving up, AI rebuilding the same junction repeatedly, or trains routing to the wrong end of a station"
sudo ottd-soak-batch show <id>            # later
```

### C. "Stress-test stage 2 starting from my hand-built setup"

```bash
# Mac
scp my-stage2-setup.sav james@192.168.178.22:/tmp/

# VM
ssh james@192.168.178.22
sudo ottd-soak-batch save-put /tmp/my-stage2-setup.sav --name stage2-setup
sudo ottd-soak-batch submit \
    --runs 30 --months 24 --name stage2-stress \
    --savegame stage2-setup \
    --objective "look for territory flip failing to demolish loser's rail, GS bookkeeping mismatch after flip, or pressure projection diverging from expected"
```
