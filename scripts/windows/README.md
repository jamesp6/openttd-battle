# Windows test-deploy scripts

Three profiles, three launchers. Each one wipes the Warworks-adjacent
files under `%USERPROFILE%\Documents\OpenTTD\` (newgrf, game, ai) and
then drops in only what its profile needs — so you never accidentally
test Stage-2 dev code with a stale Stage-1 tar still loaded, or vice
versa.

| Script (double-click)        | Underlying PowerShell | Source | Use when |
|---|---|---|---|
| `Deploy latest Stage 1.bat` / `2` / `3` | `deploy-latest.ps1 -Stage N` | highest `\\…\openttd-battle-releases\stage-N.*\` | **Grab-and-test the latest build of a major stage.** Auto-finds the highest sub-stage folder (e.g. `stage-2.3c`) and deploys its `.grf` + `_gs.tar` (+ `_ai.tar` if present). For the in-progress major stage this is the current build (refreshed every ~5 min by the Mac sync). |
| `Deploy Stage 1 release.bat` | `deploy-stage1.ps1` | `\\192.168.178.101\documents\code\openttd-battle-releases\stage-1.13\` | Smoke-testing a SPECIFIC pinned BaNaNaS release. Pulls the released `.tar` + `.grf`. Stage-2 combat code is excluded. |
| `Deploy Stage 2 dev.bat`     | `deploy-stage2.ps1` | `\\192.168.178.101\documents\code\openttd-battle\mod\` | Iterating on Stage-2.x combat work on the active dev branch. Mirrors loose `.nut` so Mac edits propagate via the launchd sync. |
| `Deploy Spike.bat`           | `deploy-spike.ps1`  | `\\192.168.178.101\documents\code\openttd-battle\testing\spike_gs\` + `testing\scenarios\_runner\idle-ai\` | Running the Stage-2.1 demolition-probe spike. Does **not** auto-load — pick "Warworks Spike (2.1)" from the in-game GS dialog. |
| `Deploy Artillery.bat`       | `deploy-artillery.ps1` | `\\192.168.178.101\documents\code\openttd-battle\mod\newgrf\artillery_train\artillery_train.grf` | Iterating on the rail-mounted artillery (Gustav) dev GRF. **Independent of Stage 1/2** — does not touch `warworks.grf` / GS / AI. Can run alongside any of the three Warworks profiles. Pick "Warworks Artillery Train (dev)" in the NewGRF list. |

**Why .bat wrappers?** Windows double-click on a `.ps1` opens it in
Notepad (security default). The `.bat` files call PowerShell with
`-ExecutionPolicy Bypass` and `pushd "%~dp0"` so they work even when
run directly from the UNC share path. They also keep the console
window open with a final `pause` so deploy errors stay readable.

Shared cleanup + launch live in `_warworks-common.ps1` — dot-sourced
by each launcher. Adding a new artefact = one edit to the common
file, all three launchers pick it up.

## Common flags

All three accept the same launch flags. From a PowerShell prompt:

```powershell
.\deploy-stageN.ps1                 # mirror + launch
.\deploy-stageN.ps1 -NoLaunch       # mirror only (sanity check)
.\deploy-stageN.ps1 -Capture        # launch with -d script=4,
                                    # logs written to the Unraid share
                                    # under openttd-battle\debug-logs\
```

Or via the `.bat` wrappers from cmd / Explorer:

```bat
"Deploy Stage 2 dev.bat" -NoLaunch
"Deploy Stage 2 dev.bat" -Capture
```

`deploy-stage1.ps1` additionally accepts `-Release <name>` to switch
between historical release dirs:

```powershell
.\deploy-stage1.ps1 -Release stage-1.13   # default
.\deploy-stage1.ps1 -Release stage-1.13   # whenever the next ships
```

And `-Tar` to drop the release tarball into `game\` as-is instead
of extracting it. Use this to smoke-test the Bananas upload package
itself (the actual .tar players will download), **not** just the
code inside:

```powershell
.\deploy-stage1.ps1 -Tar                  # drop game\warworks_gs.tar
.\deploy-stage1.ps1                       # extract into game\warworks-gs\ (default)
```

Or from cmd:

```bat
"Deploy Stage 1 release.bat" -Release stage-1.13
"Deploy Stage 1 release.bat" -Tar
```

The default (loose-extract) sidesteps a Windows-side OpenTTD
tar-scanner quirk that ignores `./info.nut`-rooted GS tars dropped
directly into `game\`. Bananas-installed tars take a different code
path through the Content Downloader, so the upload still works as
hosted — but you can't reproduce that path purely with a `.tar` in
`game\`.

## Latest-stage auto-pick (`deploy-latest.ps1`)

`deploy-latest.ps1 -Stage <N>` browses the release area, parses every
`stage-N.<minor>[<letter>]` folder name, version-sorts (numeric minor,
then letter: `2.3b` < `2.3c`, `1.2` < `1.10`), and deploys the highest.
Trailing words like `stage-1.10-finished` are tolerated. If no
`stage-N.*` folder exists (e.g. Stage 3 before it ships) it errors
clearly. Accepts the same `-Tar` / `-NoLaunch` / `-Capture` flags.

```bat
"Deploy latest Stage 2.bat"            REM newest stage-2.* (current build)
"Deploy latest Stage 1.bat" -Tar       REM newest stage-1.*, BaNaNaS-shape tar
"Deploy latest Stage 2.bat" -NoLaunch  REM deploy only
```

Use this for everyday "test the current stage" — it tracks the
in-progress sub-stage automatically. Use `Deploy Stage 1 release.bat
-Release <name>` only when you need a SPECIFIC pinned version.

## Stage-1 release directory layout

Each `openttd-battle-releases\stage-1.X\` dir is expected to contain:

```
warworks.grf
warworks_gs.tar
SHA256SUMS         (optional — verified post-copy if present)
RELEASE-NOTES.md   (informational)
git-ref.txt        (informational)
```

If `SHA256SUMS` exists, `deploy-stage1.ps1` verifies both artefacts
on the Windows side post-copy and aborts on mismatch — catches partial
network copies before you waste time wondering why the GS misbehaves.

## Legacy

`deploy-and-launch.ps1` is the old single-profile script. Equivalent
to `deploy-stage2.ps1` minus the explicit cleanup pass; kept around so
muscle memory from older docs still works. Prefer the new launchers
for new testing.

## Mac side

The launchd sync (`~/scripts/sync-openttd-battle`, every 5 min) keeps
the share's `mod\newgrf\warworks.grf` + `mod\gs\*.nut` and
`testing\spike_gs\*.nut` current from the active worktree on the Mac.
Stage-1 release dirs are produced manually (the `1.11` one was
populated from a `release-1.11` worktree at commit `1ea3e66bdc`).
