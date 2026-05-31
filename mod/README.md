# mod/ — companion NewGRF + Game Script

Stage 1 modding artifacts live here. The C++ patch fork is the OpenTTD
source tree itself (`src/` at repo root); this directory holds the two
Squirrel/NML companion pieces.

## Layout

```
mod/
├── newgrf/   NML source for the Warworks NewGRF (warworks.nml + sprites).
│             Compiled with `nmlc` into build/warworks.grf.
├── gs/       Squirrel source for the Game Script (info.nut, main.nut, …).
│             Tarred into build/warworks_gs.tar.
└── build/    Generated artifacts (.grf, .tar). Gitignored.
```

## Toolchain

- **nmlc** — NewGRF Meta Language compiler. Installed via
  `pipx install nml`. Verify with `nmlc --version`.
- **tar** — system tar is fine for packaging the GS.

## Build (manual, until a Makefile lands)

```bash
# NewGRF
cd mod/newgrf && nmlc -o ../build/warworks.grf warworks.nml

# Game Script
cd mod/gs && tar -cf ../build/warworks_gs.tar .
```

## Install (local OpenTTD content dirs)

```bash
cp mod/build/warworks.grf       ~/Documents/OpenTTD/newgrf/
cp mod/build/warworks_gs.tar    ~/Documents/OpenTTD/game/
```

Then enable the NewGRF and select the Game Script in OpenTTD's settings
when starting a new game.

### Soft runtime dependencies (Stage 1.8+)

From Stage 1.8 onwards, `warworks.grf` references sprites from
external NewGRF packs. Install them via OpenTTD's in-game Content
Downloader before starting a battle game:

| Pack name (BaNaNaS search) | Used for |
|---|---|
| **AuzObjects Military** (by GarryG) | Outpost tower, hut, Barracks composition (Stage 1.8+) |
| **AuzObjects Fences** (by GarryG) | Perimeter border marker fence (Stage 1.8+) |
| **Iron Horse** (by andythenorth) | Pre-1950 flatbeds / hoppers that refit Materiel and show the load on the wagon (Stage 1.9 Phase 4) |
| **Road Hog** (by andythenorth) | Pre-1950 flatbed trucks that refit Materiel with on-vehicle cargo visual (Stage 1.9 Phase 4) |

All four packs are GPLv2 and credited in [`newgrf/LICENSES.md`](newgrf/LICENSES.md).
The Outpost will still build without the Auz packs — sprites fall back
to the Stage 1.7 procedural placeholders, just with a coarser look.
Materiel transport without Iron Horse / Road Hog falls back to the
vanilla Steel Wagon (per-engine refit override in `warworks.nml`),
which carries MATE but does not visualise its fill level.

## Scope

Stage 1 only. See `design/stage1_tasks.md` for the worklist and
`design/concept.md` for the full design.
