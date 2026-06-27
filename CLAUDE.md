# CLAUDE.md — openttd-battle

> **🚫 DO NOT BUILD OPENTTD LOCALLY ON THE MAC. 🚫**
>
> Local builds of this fork (`cmake --build`, `make`, IDE build buttons,
> `./scripts/ottd-test` with `OTTD_BIN` pointing at a local binary) have
> taken the Mac down twice (2026-05-19, 2026-05-20). The OpenTTD compile
> is 4-core-bound for ~10 min and saturates RAM + thermals.
>
> **The remote build pipeline is live and the canonical path.** All
> compilation happens on the openttd-test VM (pve3, 192.168.178.22), kicked
> off by the Windmill nightly schedule or by manual invocation of the same
> orchestrator. The Mac is for editing source, reading docs, and running
> the `./scripts/backlog` CLI — nothing else.
>
> ## How to build / test against fresh code, without crashing your Mac
>
> Source flows: Mac edits → Mac→Unraid launchd rsync (every 5 min) →
> Windmill orchestrator pulls Unraid → VM. So just **save your files**
> and the next nightly (or a manual fire) picks them up.
>
> **Manual rebuild + smoke** (everything runs remote):
>
> ```bash
> TOKEN=$(cat ~/.claude/credentials/windmill_admin_token)
> # Optional: stage a short-budget override so this completes in ~2 min
> # instead of 9 h (skip if you want a full nightly):
> ssh james@192.168.178.22 'sudo tee /etc/systemd/system/ottd-soak.service.d/prove.conf <<EOF
> [Service]
> Environment=SOAK_RUNTIME=300
> Environment=SOAK_MAX_MATCHES=1
> Environment=SOAK_MONTHS_PER_MATCH=12
> EOF
> sudo systemctl daemon-reload'
> # Fire Windmill — same flow the nightly uses
> curl -sk -X POST "https://windmill.camjam.org/api/w/homelab/jobs/run/p/f/homelab_ops/ottd_soak_nightly" \
>   -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{}'
> # Afterwards, remove the override if you staged one:
> ssh james@192.168.178.22 'sudo rm -f /etc/systemd/system/ottd-soak.service.d/prove.conf && sudo systemctl daemon-reload'
> ```
>
> **If you only need a binary built, no soak:** just `ssh james@192.168.178.22`
> and `cmake --build /opt/openttd/src/build -j4` on the VM. Do NOT run
> cmake on the Mac.
>
> **For ad-hoc batches / replay tests:** use `ottd-soak-batch submit ...`
> on the VM. See `testing/soak-rig.md` §3-4.
>
> **Allowed on the Mac:** editing source, `git`, `./scripts/backlog`,
> reading docs, running the (tiny, fast) NML compile if you ever want to
> sanity-check a `.nml` change without a full build — `nmlc mod/newgrf/warworks.nml`
> from `/opt/openttd/src/mod/newgrf` on the VM is still the canonical path.
>
> **Forbidden on the Mac:** `cmake`, `make`, `ninja`, openttd's own build
> button in any IDE, `./scripts/ottd-test` with `OTTD_BIN=build/openttd`
> (because that builds locally). Run scripted tests via the VM path
> instead.
>
> Full architecture + fault history: `testing/soak-rig.md` §2 and
> `~/.claude/projects/-Users-james/memory/reference_openttd_test_vm.md`.

---

A fork of OpenTTD on the `battle` branch, intended as the base for a "battle"
gameplay mod (combat / conflict between companies). At time of writing the
branch has **no divergence** from `upstream/master` — this is a fresh
starting point.

This document is a high-level map of the codebase aimed at planning mods,
not at code review. Boilerplate (build files, 3rdparty bundles, language
files, video/sound/blitter drivers) is summarised but not described in
detail — assume it does what it sounds like.

---

## 1. What is OpenTTD, structurally?

OpenTTD is a large, single-binary C++ transport-tycoon simulation. The whole
game lives under `src/`. There is **no plugin runtime in the C++ sense** —
all gameplay code is compiled into the executable. User-extensibility comes
from three external systems:

- **NewGRF** — binary "graphics + behaviour" packs that override sprites,
  vehicles, industries, towns, stations etc. Driven by a small
  domain-specific bytecode.
- **AI scripts** — Squirrel (`.nut`) scripts that play as a company.
- **Game Scripts (GS)** — Squirrel scripts that act as a "dungeon master"
  on top of a running game (set goals, place subsidies, show news, etc.).

Most "mod"-style ideas can be implemented via NewGRF or GS *without
recompiling the game*. A combat/battle mod will almost certainly need
**core C++ changes** because it introduces new commands, new vehicle
interactions, and likely new map state. The Squirrel scripts (AI/GS) can
then be extended to expose the new capabilities.

---

## 2. Top-level layout

```
src/                  All game source (C++)
  3rdparty/           Vendored libs (fmt, nlohmann json, squirrel, icu, …) — ignore
  ai/                 AI script host (manages player AIs)
  game/               Game Script host (the "dungeon master" scripts)
  script/             Shared Squirrel runtime + the script API surface
  network/            Multiplayer networking
  saveload/           Save game serialisation
  pathfinder/         Vehicle pathfinding (mostly YAPF)
  newgrf/             NewGRF support code (parsing, callbacks, sprites)
  blitter/            Pixel pushers (8/32/40 bpp variants) — ignore
  video/ sound/ music/  Backend drivers per-OS — ignore
  spriteloader/       Loads sprites from GRF/PNG — ignore
  fontcache/          Font/text rendering — ignore
  os/                 OS-specific glue — ignore
  table/              Static lookup tables (vehicle stats, etc.)
  lang/               Translation .txt files; english.txt is the source-of-truth
  widgets/            Per-window widget ID enums (UI layout glue)
  strgen/             Tool that compiles lang/*.txt into binary string blobs
  settingsgen/        Tool that generates settings tables
  tests/              Catch2 unit tests (sparse)

build/                CMake out-of-source build dir
bin/                  Runtime data (baseset, ai, game, scripts, lang)
docs/                 Architecture docs (MUST READ: directory_structure.md,
                      savegame_format.md, multiplayer.md, desync.md)
media/                Icons & launcher images
regression/           Regression test scripts (AI/GS test scenarios)
os/                   Per-OS packaging metadata
```

`src/` is otherwise a flat sea of `*.cpp` / `*.h` files. The naming
convention is the key to navigation — see §4.

---

## 3. The mental model: "everything is a Command"

OpenTTD enforces *strict determinism* (multiplayer is lockstep, savegames
must replay identically). This shapes everything. The single most
important rule:

> Any change to the simulation state must go through the **Command** system.

A Command is a typed RPC: client builds args → server validates & executes
on every peer at the same tick → state changes identically everywhere. If
you write code that mutates the world outside a command, you will
introduce **desyncs** (see `docs/desync.md`).

Key files:
- `command_type.h` — `CommandCost`, command flags, return-value plumbing.
- `command.cpp` / `command_func.h` — dispatch table and execution path.
- `*_cmd.cpp` / `*_cmd.h` — one pair per gameplay area
  (e.g. `train_cmd.cpp`, `rail_cmd.cpp`, `terraform_cmd.cpp`,
  `company_cmd.cpp`, `tunnelbridge_cmd.cpp`).

**For a battle mod this is the single most important pattern to internalise.**
Adding "attack vehicle X" or "place mine at tile Y" means defining a new
command with proper validation, cost, and replay-safety.

---

## 4. Naming conventions in `src/`

Once you see the pattern, the flat directory becomes navigable:

| Suffix              | What it is                                              |
| ------------------- | ------------------------------------------------------- |
| `foo_type.h`        | Plain-old-data types, enums, IDs (no logic)             |
| `foo_base.h`        | Class definitions for the live runtime objects          |
| `foo.h` / `foo.cpp` | General API + simulation logic for `foo`                |
| `foo_cmd.h/.cpp`    | The Commands that mutate `foo`'s state                  |
| `foo_func.h`        | Free helper functions related to `foo`                  |
| `foo_gui.h/.cpp`    | UI window(s) for `foo`                                  |
| `foo_map.h`         | Tile-bit layout: how `foo` is encoded on the map array  |
| `foo_sl.cpp`        | Savegame serialisation (lives in `saveload/`)           |
| `newgrf_foo.*`      | NewGRF integration hooks for `foo`                      |
| `foo_widget.h`      | Widget ID enum for the GUI window (in `widgets/`)       |

Example: trains span `train.h`, `train_cmd.cpp/.h`, `train_gui.cpp`,
`vehicle_base.h` (shared base), `saveload/vehicle_sl.cpp`, and
`widgets/vehicle_widget.h`.

---

## 5. Core simulation building blocks

### 5.1 The Map (`map.cpp`, `tile_*`, `*_map.h`)
The world is a 2D grid of "tiles". Each tile is a small struct in a flat
array. The *type* of a tile (rail, road, water, town, industry, station,
object, void, clear, tree, tunnel/bridge head) determines how the bits in
that struct are interpreted — that's what the various `*_map.h` headers
document. **A battle mod that adds map features (bunkers, mines,
craters, walls) likely needs either a new tile type or a re-use of
`object_map.h` / new "object" definitions.** The latter is much cheaper
and is the path GRFs already use.

### 5.2 Vehicles (`vehicle*.cpp`, `train*`, `roadveh*`, `aircraft*`, `ship*`)
- `vehicle_base.h` defines the polymorphic `Vehicle` hierarchy.
- Each subtype has its own `_cmd.cpp` (build/sell/move) and `_gui.cpp`.
- `ground_vehicle.hpp` is shared between trains and road vehicles.
- `disaster_vehicle.cpp` is the closest existing precedent for "a vehicle
  that exists, moves, and interacts destructively with the world" —
  **read this first when designing combat units**.
- `effectvehicle.cpp` handles purely visual entities (smoke, sparks,
  explosions). Useful for projectile/explosion VFX.

### 5.3 Companies & Economy (`company_*`, `economy*`, `cargopacket*`,
`subsidy*`, `goal*`, `league*`)
Companies own everything. Money flows through `economy.cpp`.
`CommandCost` carries an `ExpensesType` so attacks could naturally bill
to a "Military" expense category.

### 5.4 Stations & Infrastructure (`station*`, `rail*`, `road*`, `water*`,
`tunnelbridge*`, `airport*`, `dock*`, `waypoint*`, `depot*`, `signal*`,
`elrail*`, `tree*`, `industry*`, `town*`)
Each is its own subsystem with the conventional file split (§4).

### 5.5 Pathfinding (`pathfinder/`)
YAPF — A*-style pathfinder used by trains, road vehicles, ships. Well
isolated; you usually don't need to touch it unless you change movement
rules.

### 5.6 Time (`timer/`)
Three clocks: **calendar** (in-game date), **economy** (payments tied to
date but adjustable), **tick** (74ms simulation step), plus realtime &
window timers. Anything that ticks every game tick (e.g. cooldowns,
projectile movement) wires into `timer_game_tick.h`.

### 5.7 Persistence (`saveload/`)
Every new field on a persisted struct needs an entry in the matching
`*_sl.cpp`, with a **savegame version bump** in `saveload.h`. The format
is documented in `docs/savegame_format.md`. Skipping this step → corrupted
saves on load.

### 5.8 Networking (`network/`)
Lockstep model. All commands are broadcast and executed on every client
on the same tick. `network_command.cpp` is the relevant glue. New
commands are automatically networked as long as they go through the
command framework — *but* any RNG you call must use OpenTTD's seeded
`Random()` in `core/random_func.hpp`, never `rand()`.

### 5.9 NewGRF (`newgrf*`, `newgrf/`)
A whole DSL/runtime for binary mod packs. Vehicles, stations,
industries, towns etc. all have a `newgrf_<thing>.cpp` that exposes
gameplay state to GRFs and accepts overrides. Probably **out of scope
for the first iteration of a battle mod**; revisit if you want
combat-themed graphics packs.

---

## 6. The scripting layer (`script/`, `ai/`, `game/`)

- `src/script/squirrel*.{hpp,cpp}` — embedded Squirrel VM + helpers.
- `src/script/api/` — the wrapped C++ API exposed to scripts. **This is
  where you add new bindings** (e.g. `ScriptCompany.DeclareWar(other)`).
  Each binding is a small C++ class that calls into the underlying
  Command.
- `src/ai/` — host that runs *AI* scripts (one per company slot).
- `src/game/` — host that runs *the* Game Script (one per game).
- The scripts themselves live outside the source tree, in
  `bin/ai/` and `bin/game/`, plus user content under
  `~/Documents/OpenTTD/{ai,game}/`.

Both AI and GS share the same engine and most of the API; GS gets extra
"omniscient" calls (place subsidy, show news, set goal, push story page).

For a battle mod, the layered approach is:
1. Add the Command + simulation rules in C++.
2. Expose it through `script/api/` as both an AI and (if applicable) GS
   call.
3. Optionally ship a sample Game Script in `bin/game/` that orchestrates
   campaigns / declarations of war / victory conditions.

---

## 7. UI (`*_gui.cpp`, `widgets/`, `window.cpp`, `widget.cpp`)

- `window.cpp` — base window class & event loop.
- `widget.cpp` + `widget_type.h` — widget tree & layout primitives.
- `widgets/*_widget.h` — per-window enums giving names to widget IDs.
- `*_gui.cpp` — concrete windows (one per major feature).
- `viewport*.cpp` — the main scrolling map view; tile selection,
  cursor highlighting, sprite sorting.
- `gfx*.cpp`, `palette*.cpp` — drawing primitives.
- Strings come from `lang/english.txt` (compiled by `strgen/`) and are
  referenced as `STR_*` enums in C++. **Add new user-facing text by
  appending to `lang/english.txt`** and rebuilding.

A battle mod will likely want a new window (e.g. a "Military" panel).
Pattern: copy the smallest existing GUI (say `cheat_gui.cpp` +
`widgets/cheat_widget.h`) as a template.

---

## 8. Boilerplate / "assume it works" zones

Don't dive into these unless something specifically goes wrong:
`3rdparty/`, `blitter/`, `video/`, `sound/`, `music/`, `fontcache/`,
`spriteloader/`, `os/`, `strgen/`, `settingsgen/`, `lang/` (other than
appending strings to `english.txt`), `media/`.

---

## 9. Build & run

```bash
# Configure once
cmake -S . -B build
# Iterate
cmake --build build -j
./build/openttd
```

`vcpkg.json` declares dependencies; CMake will fetch via vcpkg if
configured. The build is heavy — first compile is several minutes.

---

## 10. Suggested entry points for a "battle" mod

In rough dependency order:

1. **`disaster_vehicle.cpp`** — closest precedent for damaging the
   world from a moving vehicle. Read end-to-end before designing units.
2. **`command_type.h` + an existing `*_cmd.cpp`** (e.g.
   `terraform_cmd.cpp`) — to learn the Command pattern by example.
3. **`vehicle_base.h` + `train_cmd.cpp`** — to understand how a unit is
   created, ticked, and destroyed.
4. **`object_cmd.cpp` + `object_map.h`** — cheapest path to "place a
   thing on a tile" (turrets, walls, mines).
5. **`saveload/vehicle_sl.cpp`** — template for persisting any new
   fields you add.
6. **`script/api/script_company.hpp`** — template for exposing new
   verbs to AI/GS scripts.
7. **`docs/desync.md`** — read before you write anything that touches
   RNG or per-client state.

Remember: deterministic simulation first, network second, UI third,
graphics last.

---

## 11. Offload to local models (do this BEFORE reading large files)

This homelab has a Postgres-backed **inference-router** at
`http://192.168.178.71:4007` that fronts ~9 local LLM backends across five
tiers. It is free, fast, and your jobs at P0 priority jump in front of
all background work (sentiment pipeline etc).

**Rule of thumb:** for any read-only analysis — summarising files, finding
patterns, explaining unfamiliar code, classification, regex extraction,
cluster-and-summarise of grep results — route through the router first.
Only spend Anthropic context on tasks that genuinely need frontier
reasoning (architecture decisions, hard refactors, subtle debugging,
multi-file diff synthesis).

OpenTTD's source is ~1800 files / ~500k LOC. Pulling them into your
context window for trivial tasks burns tokens for no gain when a local
Phi-4-mini can answer in 2 seconds for free.

### Endpoint

- URL: `http://192.168.178.71:4007` (LAN only, docker-vm)
- API: OpenAI-compatible. **Use the async `POST /jobs` + poll `GET /jobs/{id}` pattern.**
  The sync `/v1/chat/completions` endpoint times out under queue depth.
- Auth header: `Authorization: Bearer sk-aUvaprdviXFPekVms94fuQ` (P0 key)
- Source header: `X-Source: claude-code-openttd-battle` (so jobs are traceable)

### Tiers — pick the smallest one that does the job

| `model:` field   | Backend                              | Ctx (per slot) | Use for |
|------------------|--------------------------------------|----------------|---------|
| `general-mini`   | Phi-4-mini 3.8B (Jetson / LXC / laptop) | 8 KiB       | Single-file summary, "what does this fn do", classification, regex extraction, simple boilerplate — anything <2k tokens |
| `general-mid`    | Qwen3-30B-A3B (LXC workers)          | 8 KiB         | Multi-file reasoning, moderate refactor sketches, "cluster these grep matches by purpose" |
| `general`        | Qwen3-80B-A3B Q4_K_M (Mac Studio)    | 8 KiB         | Hard reasoning where you've already chunked input small |
| `general-coder`  | **Qwen3-Coder-30B-A3B Q8 (EVO-X2 :11500)** | **64 KiB**  | **CODE tasks: read whole files, code review, refactor sketches, parse-and-explain, function-level edits. Default for any "look at this code" job.** Up to 4 concurrent. |
| `general-large`  | **Qwen3-Next-80B-A3B Q8 (EVO-X2 :11501)** | **32 KiB**  | **Hard reasoning + bigger context. Multi-file synthesis, ~89% Claude agreement on benchmark. Use when the small tiers can't fit the input or aren't smart enough.** Up to 2 concurrent. |

**Spillover is automatic.** If a tier is busy, the router upgrades to a
larger one. Pick the floor; don't manage it.

**Heuristic for THIS project (OpenTTD C++):**
- Reading any `.cpp` / `.h` / `.nut` file → `general-coder` (Q8, 64 KiB ctx, fits most files whole).
- Summarising > 1 file or synthesising a design seam map → `general-large`.
- Boolean / classification / regex per match → `general-mini` (still cheapest by far for fan-out).
- Don't reach for `general` (Mac Studio) for code — it has the same 8 KiB ceiling as the smaller tiers and is slower than `general-coder`.

### Canonical Python helper (drop into a script)

```python
import httpx, time

ROUTER  = "http://192.168.178.71:4007"
KEY     = "sk-aUvaprdviXFPekVms94fuQ"
HEADERS = {
    "Authorization": f"Bearer {KEY}",
    "X-Source": "claude-code-openttd-battle",
}

def ask(prompt: str, *, tier: str = "general-mini",
        system: str | None = None, max_tokens: int = 600) -> str:
    msgs = []
    if system: msgs.append({"role": "system", "content": system})
    msgs.append({"role": "user", "content": prompt})
    payload = {"model": tier, "messages": msgs, "max_tokens": max_tokens}

    job_id = httpx.post(f"{ROUTER}/jobs", json=payload, headers=HEADERS,
                        timeout=10).json()["job_id"]
    while True:
        j = httpx.get(f"{ROUTER}/jobs/{job_id}", timeout=10).json()
        if j["status"] == "done":
            return j["result"]["choices"][0]["message"]["content"]
        if j["status"] == "failed":
            raise RuntimeError(j["error"])
        time.sleep(2)
```

A ready-to-use version of this lives at `scripts/llm.py` (see below);
pipe files into it: `cat src/road_cmd.cpp | python3 scripts/llm.py`.

### Worked examples — when to offload

| Task | Approach |
|------|----------|
| "What does `src/road_cmd.cpp` do?" | `ask(open(path).read(), tier="general-coder", system="Summarise in 5 bullets, focus on Commands defined and what state they mutate.")` — fits the whole file, doesn't need chunking. |
| "Read 6 `script_*.hpp` files and tell me which expose vehicle mutators" | Fan out one call per file at `general-coder`; collect Yes/No+reason; final synthesis at `general-large`. |
| "Find every callsite of `RoadType` and group by purpose" | `grep -rn 'RoadType' src/` first → feed the matches to `general-large` to cluster (needs the bigger ctx for 100s of hits). |
| "Which `*_cmd.cpp` files mutate `Vehicle` state?" | grep first, then `general-mini` per file with a yes/no prompt — boolean tasks don't need the coder model. |
| "Diff QuartermasterAI's `main.nut` against upstream AAAHogEx and describe what's intentional vs. drift" | `general-coder` — needs to read both files + reason about renames, 64 KiB ctx fits. |
| "Sketch a unit-system architecture compatible with vehicle classes" | `general-large` first draft; only escalate to Anthropic ctx if the answer is shallow. |
| "Add a getter to this 30-line class" | Just do it — offloading has fixed overhead, not worth it for trivial edits |

### Anti-patterns

- ❌ Sync `/v1/chat/completions` — times out at the per-tier server-side
  deadline (60s mini, 240s mid, 300s general/coder, 600s large). Use `/jobs`.
- ❌ Wall-clock client deadlines on the poll — queue depth varies, trust it.
- ❌ Batching multiple files into one `general-mini` / `general-mid` /
  `general` prompt — those tiers are 8 KiB ctx. Use `general-coder`
  (64 KiB) if you need a whole file, or chunk.
- ❌ Sending without a P0 key — your job sinks to P3 and queues behind
  background agents.
- ❌ Asking `general-mini` to reason across the whole codebase — it can't.
  That's what `general-large` is for.
- ❌ Pointing `general-coder` at architecture-level synthesis. It's tuned
  for code patterns; use `general-large` (Qwen3-Next-80B) for "design a
  thing across multiple files".

### Health check

```bash
curl -s http://192.168.178.71:4007/health | jq
curl -s http://192.168.178.71:4007/admin/backends | jq '.[] | {name,tier,current_state}'
```

### Reference docs (on this Mac)

- Router design + cutover state: `~/.claude/projects/-Users-james/memory/project_inference_router_migration_2026.md`
- Why async-only: `~/.claude/projects/-Users-james/memory/feedback_inference_queue_usage.md`

### Verified gotchas

- **Context windows are NOT uniform across tiers (2026-05-14):**
  - `general-mini`, `general-mid`, `general` → 8 KiB (the original 2026-05-03
    finding). One 1000-line C++ file ≈ 10k tokens, doesn't fit.
  - `general-coder` → **64 KiB per slot** (native 256 KiB, capped). Designed
    for "read the whole file in one go" tasks.
  - `general-large` → **32 KiB per slot** (Qwen3-Next-80B Q8).
  - When a request gets `exceed_context_size_error` with `n_ctx: 8192`, the
    fix is to specify `model="general-coder"` or `model="general-large"`,
    not to chunk.
- **Spillover direction:** the router will *upgrade* small→large when busy,
  but `general-coder` and `general-large` are siblings — workers from one
  may pull from the other's queue ("less-capable upgrade for free"). For
  deterministic targeting (e.g. benchmarking), POST directly to
  `http://192.168.178.70:11500` (coder) or `:11501` (large), bypassing the
  router.
- **Quality vs Anthropic (choral-tier2 replay, 2026-05-13):** `general-large`
  (Qwen3-Next-80B Q8) reached ~89% field match with Claude haiku-4-5;
  `general-coder` reached ~57%. Treat large as "good enough for a first
  draft of most things"; treat coder as "good enough for parse / summarise
  / yes-no on code".
- **Latency:** `general-coder` p50 ~4s + 56 tok/s; `general-large` p50 ~7s +
  40 tok/s. Fan-out is cheap on coder (max_concurrent=4); large is
  max_concurrent=2.
- For OpenTTD-scale work, the router is best for **fan-out across many
  small files** AND now for **deep single-file reads** (via `general-coder`).

---

## 11a. Soak rig — automated testing on the openttd-test VM

A headless test environment at `192.168.178.22` (pve3 / VMID 111) runs
this fork through batteries of AI-vs-AI matches and files anomalies as
`bug` items in the project backlog. Four modes:

- **Nightly soak** — Windmill `f/homelab_ops/ottd_soak_nightly`, fires
  22:00 Europe/Berlin daily. Rebuilds binary, recompiles NewGRF,
  redeploys GS, runs up to 60 matches, escalates on failure.
- **Ad-hoc batches** — `ottd-soak-batch submit --runs N --objective "..."`.
- **Savegame replay** — `save-put` a `.sav`, then `submit --savegame NAME`.
- **Config overlay / matrix** — `--config '{...}'` or `--config-matrix
  file.json` to override any of the ~17 `mod/gs/config.nut` tunables
  on a per-match basis. Per-match `match-summary.json` records the
  effective config; results land in `soak_balance` Postgres for
  SQL-driven A/B analysis. **This is the seam for combat-mechanic
  tuning.** See `testing/soak-rig.md` §6.

Skill: `.claude/skills/soak-rig/SKILL.md` (auto-loaded when relevant).
Operator guide: `testing/soak-rig.md`.

Rules of thumb:

- Always pass an `--objective` to ad-hoc batches. Vague objectives waste
  the LLM judge.
- For replay batches, the objective should reference the specific state
  in the save (e.g. "from this mid-stage-2 layout, look for X").
- For matrix batches, give cells descriptive `name` fields — they're
  the SQL `GROUP BY` key in `soak_balance`.
- Items filed by the rig carry `source = ottd-soak/<run-ts>`. Triage
  with the normal `./scripts/backlog` workflow; reject false positives
  rather than leaving them in `proposed`.
- Combat-balance constants belong in `mod/gs/config.nut`, not in
  `mod/newgrf/warworks.nml`. The overlay cannot reach NewGRF
  compile-time properties.

---

## 11b. Backlog / test-checklist service

This project has a dedicated backlog + test-checklist system. Use it
instead of scattering TODOs across markdown files, and instead of asking
the user "what's left to do?".

- **Web UI:** <https://cam-backlog.camjam.org> (LAN-only, behind
  Authentik SSO).
- **JSON API:** `https://cam-backlog.camjam.org/api/` (bypasses SSO so
  scripts work).
- **CLI:** `./scripts/backlog` from the repo root. Full subcommand
  reference + categories/priorities/statuses in
  `.claude/skills/backlog/SKILL.md`.
- **DB:** Postgres `openttd_battle` on 192.168.178.101, role
  `openttd_battle_user`. Service code + systemd unit on docker-vm at
  `~/openttd-battle-backlog/` (port 8782).

### When to reach for it

| Situation | Action |
|---|---|
| User asks "what's open?" / "what's the status?" | `./scripts/backlog list` (or **Kanban** tab in the UI) |
| User describes a new enhancement / idea / bug | `./scripts/backlog add ...` and print the new id |
| Finished a piece of work | `./scripts/backlog complete N --notes "..."` |
| Defining a new manual test | `add --category testing`, then `checklist-add`, then `step-add` |
| Running a manual test | `run-start CL_ID`, then `step-update RUN STEP --status ...`, then `run-complete` |
| Test step failed → file a bug | `./scripts/backlog bug-new --title ... --step-id ... --run-id ...` (first encounter link auto-created) |
| Same bug seen again on a step | `./scripts/backlog bug-recur --bug-id N --step-id ... --run-id ...` |
| Audit where a bug appeared | `./scripts/backlog bug-encounters N` |

Categories: `enhancement | idea | bug | testing`. Use `testing` only
for things that have (or will have) a checklist attached.

### Provenance

Always pass `--source path/to/doc.md` when an item is derived from a
design or testing doc — the existing rows ingested from
`design/stage1_tasks.md`, `design/stage1_phase1_test.md`,
`design/stage2_ai.md`, and `testing/quartermaster_ai.md` all carry
their source, so you can cross-reference later.

### What NOT to do

- Don't write raw SQL against the DB. Use the CLI / API.
- Don't store project TODOs in markdown next to the code anymore —
  put them in the backlog so they show up in the web UI and survive
  beyond the next compaction.
- Don't invent backlog IDs; always confirm by `list` or `show` first.

---

## 12. Sync to Unraid documents share

This repo syncs one-way to `/mnt/user/documents/code/openttd-battle` on
Unraid (192.168.178.101) every 5 minutes via launchd. The `build/`
directory is excluded.

- Sync script: `~/scripts/sync-openttd-battle`
- launchd plist: `~/Library/LaunchAgents/com.james.openttd-battle-sync.plist`
- Manual run:   `~/scripts/sync-openttd-battle`
- Logs:         `~/.claude/logs/openttd-battle-sync.log`

To browse from another machine, mount the Unraid `documents` SMB share
and look in `code/openttd-battle/`. Edits there will **not** propagate
back — make changes on this Mac. (If you want bidirectional sync,
ask — `unison` or `mutagen` would be the right tools.)

### Per-stage release area

The full-source mirror above feeds the Windmill build pipeline, so it
must stay complete. SEPARATELY, the release area holds **clean,
mod-files-only builds per sub-stage** that testers / distribution pull
without wading through the source tree:

```
/mnt/user/documents/code/openttd-battle-releases/
  stage-1.10-finished/  stage-1.11/  stage-1.12/  stage-1.13/   ← blessed
  stage-2.3b/  stage-2.3c/                                      ← cuts
```

**Folder naming is `stage-<label>` (hyphen).** Established convention;
all consumers rely on it. Two publishers write here:

1. **Blessed-release publisher** — `~/scripts/sync-openttd-battle-stage1.13`
   (and similar). Run from a release worktree; writes the artifacts PLUS
   provenance (`SHA256SUMS`, `RELEASE-NOTES.md`, `git-ref.txt`) for a
   deliberate, finished version. This is the BaNaNaS-shape cut.

2. **Live auto-publish (added 2026-06-22)** — the main
   `~/scripts/sync-openttd-battle` ("Per-stage release area" block).
   Every sync refreshes the CURRENT in-progress sub-stage's folder so a
   testable build is always one grab away:
   - **Current sub-stage = the repo-root `STAGE` file** (e.g. `2.3c`).
     Sync publishes player-facing artifacts (`*.grf`, `*_gs.tar`,
     `*_ai.tar`; spike GS + dev fixtures excluded) to
     `releases/stage-<STAGE>/` + a `README.txt`.
   - **NO `--delete`** — coexists with any blessed provenance files in
     the same folder without wiping them.
   - **Freeze a finished sub-stage = bump the `STAGE` file** (`2.3c` →
     `2.4`). The old folder is no longer touched by the live publisher;
     a blessed cut can then enrich it.
   - **Going-forward only** — sub-stages finished before 2026-06-22 are
     not backfilled (future job from git tags `stage-1.x-prototype` /
     `v1.12` / `v1.13`).
   - **Rename-proof** — artifact glob keys on suffix, so the Stage 2→3
     Warworks→Quartermaster rename needs no edit here.
   - Disable per-run with `RELEASE_SKIP=1`; override base with
     `RELEASE_BASE=...`.

**Windows consumers** (`scripts/windows/`): `deploy-latest.ps1 -Stage N`
auto-finds + deploys the highest `stage-N.*` release (everyday "test the
current stage"; `.bat` wrappers "Deploy latest Stage 1/2/3");
`deploy-stage1.ps1 -Release stage-1.13` pulls a SPECIFIC pinned release;
`deploy-stage2.ps1` pulls loose from the dev mirror. The shared module
`_warworks-common.ps1` exposes `$WarworksShareReleases` for the release
area.

---

## 13. Modding frameworks: power tiers and the add-on / fork verdict

OpenTTD has four official extensibility surfaces, each strictly more
powerful and strictly more invasive than the previous. The decision
"add-on or fork?" is really "which of these tiers can carry the idea?"

### Tier A — NewGRF (binary content packs)
- **Format:** `.grf` files. Hand-written in NFO (don't), or compiled
  from **NML** (NewGRF Meta Language — a Python-ish DSL,
  compiler at <https://github.com/OpenTTD/nml>).
- **Distribution:** content service ("BaNaNaS"); end users run vanilla
  OpenTTD and just enable the GRF.
- **Can:** replace/add vehicles, stations, industries, houses, towns,
  airports, bridges, signals, rail/road types, cargos, objects, badges.
  Per-entity callbacks for animation, custom properties, conditional
  sprites, simple state transitions, randomisation.
- **Cannot:** add new game commands, add new top-level entity
  categories (no "unit", "weapon", "shield"), mutate other companies,
  damage things outside the existing demolish path, change pathfinding,
  override core economy rules.
- **Reference:** specs at <https://newgrf-specs.tt-wiki.net/> (note:
  the URL pattern keeps changing — search "NewGRF specs" if it 404s).
  Local `src/newgrf*.cpp` is the engine side. Existing GRFs you can
  read: NewGRF set sources are mostly on GitHub under `OpenTTD/`.
- **Power envelope for a battle mod:** can supply combat-themed
  sprites and stat overlays. Cannot be the whole mod.

### Tier B — AI scripts (Squirrel)
- **Format:** `.tar` of `.nut` files; `info.nut` declares metadata.
- **Distribution:** BaNaNaS or local `~/Documents/OpenTTD/ai/`.
- **Runtime:** one AI per company slot, sandboxed Squirrel VM in
  `src/script/squirrel*.cpp`.
- **API surface:** ~70 `Script*` classes in `src/script/api/`. Strictly
  "things a human player could do": build infra, buy/sell/route
  vehicles, manage groups, read maps, query the world.
- **Cannot:** see or mutate another company's private state, add new
  verbs, run code outside the script's own company context.
- **Reference:** `src/script/api/ai_changelog.hpp` (local — API
  evolution log), `bin/ai/compat_*.nut` (compat shims = great
  documentation of what existed when), Doxygen output from
  `src/script/api/Doxyfile_AI.in` (`doxygen` on this).
- **Power envelope for a battle mod:** could *use* combat verbs once
  exposed (i.e. a "war AI" would be an AI script). Cannot *add* combat
  verbs.

### Tier C — Game Scripts (Squirrel, privileged)
- **Format:** same as AI but installed under `bin/game/` /
  `~/Documents/OpenTTD/game/`. Exactly **one** GS runs per game.
- **API surface:** AI's verbs plus the "story author" verbs:
  `ScriptGoal`, `ScriptNews`, `ScriptStoryPage*`, `ScriptLeague`,
  `ScriptSubsidy`, `ScriptClient*`, `ScriptAdmin`, plus omniscient
  reads across all companies.
- **Cannot:** still cannot mutate another company's assets, still
  cannot add new commands, still cannot directly damage or destroy
  player property. Can suggest, narrate, score, reward.
- **Reference:** `src/script/api/game_changelog.hpp`, `bin/game/compat_*.nut`,
  `Doxyfile_GS.in`. Online docs: <https://docs.openttd.org/gs-api/>
  (sparse landing page, but the changelog tells the real story).
- **Power envelope for a battle mod:** ideal layer for orchestration —
  declarations of war, victory conditions, scoring, news flashes,
  campaign goals. Pairs naturally with C++ Commands added in Tier D.

### Tier D — Source patches (C++ fork)
- **Format:** patches against the OpenTTD C++ tree, distributed as a
  custom binary. Examples: cargodist (now upstream), JGR's Patch Pack
  (JGRPP), various signal patches.
- **Distribution:** users must download the modified executable.
  **Multiplayer requires every client to run the exact same fork** —
  vanilla and modded clients cannot coexist on a server.
- **Can:** anything. New commands, new vehicle subclasses, new tile
  types, new persistent state, new pathfinding, new AI/GS verbs (by
  also extending `src/script/api/`), new NewGRF callbacks.
- **Cost:** ongoing rebase work to track upstream, savegames not
  backwards-compatible with vanilla, players can't get it through
  Steam, must distribute binaries per platform, social cost (your
  fork lives outside the official content service).
- **Reference:** JGRPP <https://github.com/JGRennison/OpenTTD-patches>
  is the gold standard for "large feature fork that stays mergeable
  with upstream" — read its commit history for technique.

### Verdict for a battle mod

**Cannot be done as Tier A/B/C alone.** Reasons in order of severity:

1. The script API has no verb that mutates another company's vehicles
   or buildings. There is no `ScriptCompany.Attack(other)` and there
   cannot be one without C++ changes — the underlying Commands also
   don't exist.
2. NewGRF callbacks fire on entities the active company already owns;
   there is no callback for "another vehicle has hit me" because no
   such event is in the simulation.
3. Vehicles have no `health`, `armour`, `weapons`, or `team` concept.
   Adding them requires per-vehicle state, which requires save/load
   version bumps, which is C++.

**Must be done as Tier D**, but it does **not** have to be a rewrite.
The OpenTTD architecture is friendly to additive C++ mods because
its conventions (§3, §4) carve out clean extension points:

- New gameplay verbs → new `*_cmd.cpp` files, registered in the
  command dispatch table.
- New per-vehicle state → new fields on `Vehicle` subclasses + entries
  in `saveload/vehicle_sl.cpp` + savegame version bump.
- New on-map combat objects (turrets, mines, wreckage) → almost
  certainly belong as new `ObjectType`s rather than a new tile type,
  reusing `object_cmd.cpp` and `object_map.h`.
- Combat AI / orchestration → extend `ScriptCompany` and add a new
  `ScriptCombat` (or similar) class under `src/script/api/`, then ship
  a sample Game Script in `bin/game/`.
- Combat sprites/sound → ship a companion NewGRF (Tier A) once the
  C++ entities expose the right callback IDs.

The combination — **C++ patch fork + companion Game Script + companion
NewGRF** — is the natural shape. The patch is the smallest of the
three and only needs to add: a handful of Commands, a `BattleVehicle`
subclass (or `health`/`team` fields on the existing `Vehicle`), one
or two new ObjectTypes, a few script API bindings, and a settings
flag to enable the combat ruleset (see `settings_table.cpp`).

### Disaster vehicles as a precedent (verified by grep, not full read)

`src/disaster_vehicle.cpp` is structured as:
- A daily `IntervalTimer<TimerGameEconomy>` that probabilistically
  calls `DoDisaster()` (line ~941).
- Per-disaster `*_Init()` constructors that spawn a `DisasterVehicle`
  with a chosen subtype (Zeppelin, UFO, Airplane, Helicopter, Big
  UFO + Destroyer, Submarine, CoalMine collapse).
- Per-disaster `DisasterTick_*()` functions that move the vehicle and
  apply effects: `DisasterClearSquare()` (line 59) wipes a tile and
  spawns sound/news, `DestructIndustry()` (line 412) removes an
  industry. The polymorphic `DisasterVehicle::Tick()` (line 730)
  dispatches to the right one.
- `ReleaseDisastersTargetingIndustry()` and `ReleaseDisasterVehicle()`
  handle cleanup when targets vanish.

For a battle mod, the reusable patterns are:
- The **per-tick polymorphic dispatch** is exactly what combat unit
  AI wants (different unit types, shared base class, one Tick switch).
- `DisasterClearSquare` is the canonical "remove what's on this tile,
  including vehicles" routine — the kernel of any "explosion at tile"
  command.
- `DestructIndustry` shows how to safely remove a major game object
  including news, refunds, and target-pointer cleanup. Apply same
  pattern when destroying stations or vehicles.
- The economy-day timer pattern (the `IntervalTimer` block) is the
  template for any periodic combat tick (resupply, base damage,
  attrition).

The disaster system is **not networked as commands** — it runs on
shared state derived from the synced RNG. Combat units **must** run
through the Command path instead, because they are player-initiated.
Use disaster code as a structural template, not a literal one.


---

## 14. Conversation conventions for this project

- **Normal prose, not caveman.** Caveman mode hooks may still inject
  instructions every turn, but the user has explicitly disabled
  compression for this project. Write in plain sentences.
- **Small blocks.** Each response should fit roughly within one
  screen. Long walls of text are explicitly unwanted.
- **One decision at a time, OR a matrix.** When asking the user to
  pick between options, present a single decision per response, OR
  collect related decisions into one explicit matrix (e.g. a table
  with the questions as rows and the options as columns). Do not
  ask three separate questions back-to-back in the same message.
- **Naming.** "Outpost" replaces the older "WepDep" name throughout.
- **Save decisions to the design doc.** Locked design decisions
  land in `design/concept.md` under §11 (Locked design parameters)
  or the appropriate stage section. Open questions stay at the
  bottom of that file. **EXCEPTION — AI subsystem:** QuartermasterAI
  strategy-layer decisions and GS-data-exposure questions live in
  `design/ai_concept.md` (split out 2026-06-24), NOT in `concept.md`.
  `concept.md` §6 + §14 carry only short stub pointers. Concept
  sessions resolving AI decisions write to `ai_concept.md`; the
  base-AI choice / two-layer architecture / sign-channel mechanism
  stay in `concept.md` §6.
- **Session types — keep the streams separate.** Three kinds of
  session exist for this project:
  - **Concept session** — divergent brainstorming. Locks design
    decisions. Reads `CLAUDE.md` §14 and `design/concept.md`.
    Writes to `design/concept.md`. Never writes task files.
  - **Planning session** — convergent task-file authoring. Reads
    `CLAUDE.md`, `design/concept.md`, `design/references.md`,
    and existing task files. Writes new `design/stageX.Y_tasks.md`
    files. Treats locked concept decisions as immutable. If a
    design ambiguity surfaces, STOP, append the question to the
    Open Questions section of `design/concept.md`, and surface it
    to the user for a future concept session. Do NOT resolve
    design questions in a planning session.
  - **Implementation session** — code-writing. Reads `CLAUDE.md`
    and the specific `design/stageX.Y_tasks.md` file being
    executed. Executes the phases. Writes NewGRF + Squirrel
    code and commits. Records playtest findings in
    `design/stageX.Y_notes.md`. If the implementation contradicts
    a locked decision, stop and surface it.
  - **Boundary rule:** concept sessions don't write task files;
    planning sessions don't resolve design questions;
    implementation sessions don't redesign or replan. Each kind
    surfaces work that belongs in another kind back to the user.
  - **Starting prompts** that signal the kind to the assistant:
    - "Concept session. Read CLAUDE.md §14 and design/concept.md.
      We're brainstorming. No task files."
    - "Planning session. Read CLAUDE.md, design/concept.md,
      design/references.md. We're writing task files only.
      Concept is locked — flag ambiguity by writing to Open
      Questions, don't resolve it."
    - "Implementation session. Read CLAUDE.md, design/stageX.Y_tasks.md.
      Execute the phases. Stop and flag if anything contradicts
      the locked concept."
