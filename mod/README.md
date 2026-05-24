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

## Scope

Stage 1 only. See `design/stage1_tasks.md` for the worklist and
`design/concept.md` for the full design.
