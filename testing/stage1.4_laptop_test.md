# Stage 1.4 — laptop playtest

Mod-only stage. Needs **vanilla OpenTTD** (same version family as the
fork's base) + the two files in `mod/build/`. No fork build required.

## Install

OpenTTD user dir:
- macOS: `~/Documents/OpenTTD/`
- Windows: `Documents\OpenTTD\`
- Linux: `~/.local/share/openttd/` (or `~/.openttd/`)

1. Copy `mod/build/outpost.grf` → `<userdir>/newgrf/`.
2. Copy the **GS as a loose folder** (most reliable): copy the whole
   `mod/gs/` folder → `<userdir>/game/outpost_gs/` (must contain
   `info.nut`, `main.nut`, `config.nut`). Alternatively drop
   `mod/build/outpost_gs.tar` in `<userdir>/game/`.
3. Launch OpenTTD. New Game → enable NewGRF "Battle mod — Outpost
   (Stage 1.4)". In game-script settings select "Outpost Battle
   Stage 1" v6.
4. Start a new game (changes only apply to new games).

## Pre-flight

- [ ] NewGRF loads without error; GS shows v6 in the GS list.
- [ ] GS log (console: `set developer 1`, or the AI/GS debug window)
      prints: Outpost type resolved, "Defense cargo … (label MATE)",
      "Offense cargo … (label TRPS — Troops)".

## Phase 1 — cargoes exist

- [ ] Cargo list / payment-rates window shows **Materiel** (olive) and
      **Troops** (orange) as distinct cargoes.
- [ ] Fund an Outpost on a flat 3×3 pad. Its industry window lists
      acceptance of **both** Materiel and Troops.

## Phase 2 — Troops not stockpiled

- [ ] Fund a `[TEST] Troops Cheat Plant`. Rail+station it to the
      Outpost, refit a steel wagon to Troops, deliver.
- [ ] Open the Outpost window: it shows **no Troops stockpile** (buffer
      drained to 0). Materiel still stockpiles normally.

## Phase 3 — offensive radius (sqrt curve, one-month delay)

- [ ] Keep the Outpost fully stocked on Materiel (test Materiel plant).
- [ ] Deliver a known Troops quantity in one month. The radius does
      **NOT** change that month.
- [ ] At the FOLLOWING month-end, radius grows by the offense
      component. Check the GS log line `off_component=… troops_this_month=…`.
- [ ] Curve check (k=1.0): ~100 troops/month → +10 tiles, ~400 → +20,
      ~900 → +30. Roughly floor(sqrt(troops)).
- [ ] Stop delivering Troops → next month the offense component drops
      back toward 0 (territory retreats).

## Phase 4 — altitude multipliers (dormant)

- [ ] On a hilltop Outpost (terraform up a few levels) the industry
      window shows non-1 multiplier lines:
      `Materiel absorption ×: ×1 + 0.05·N (dormant)` and
      `Troops pulse ×: ×1 + 0.10·N (dormant)`, N = altitude level.
- [ ] Drain Materiel to 0 → both multiplier lines should reflect the
      starved gate (GS log `def_mult=1 off_mult=1` when stockpile 0).

## Phase 5 — display split

- [ ] Outpost industry window (NewGRF "more text") shows: Materiel %,
      defensive radius, altitude bonus, total (def+alt), both dormant
      multipliers, and the "Troops/offense shown on label sign" note.
- [ ] Outpost **label sign** reads e.g. `Red-3  T:120 ->+11t` and
      refreshes each month with the new Troops total.

## Phase 6 — feel / UX

- [ ] One-month delay is understandable, not confusing.
- [ ] Does k=1.0 reward investment proportionally? Note any retune.

## File a bug for any failed step

`./scripts/backlog bug-new --title "..." --step-id ... --run-id ...`
or just describe it back in the session.
