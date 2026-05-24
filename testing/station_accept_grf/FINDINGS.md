# Station-tile cargo acceptance — feasibility finding

## Question

For the artillery train Firing Position (see
`design/concept.artillerytrain.md`), can a single NewGRF station tile
advertise its own cargo acceptance such that delivered cargo is
consumed without a separate industry or town in the catchment?

## Answer

**No.** A NewGRF station tile cannot advertise cargo acceptance at
all. The feature is not exposed by the NewGRF station spec, and
therefore not by NML.

## Proof

Read directly from the installed NML source
(`~/.local/pipx/venvs/nml/lib/python3.14/site-packages/nml/`):

### 1. No cargo-acceptance callback for stations

`actions/action3_callbacks.py`, station block at line 141 (feature
0x04), lists every callback NML exposes for stations:

```
availability, select_sprite_layout, purchase_select_sprite_layout,
select_tile_type, anim_control, anim_next_frame, anim_speed,
tile_check, sprite_layouts, prepare_layout, foundations,
custom_spritesets
```

No `cargo_acceptance`, no `cargo_amount_accept`, no
`cargo_type_accept`. Compare:

- **Houses** (0x07, line 168): expose `cargo_amount_accept` (CB 0x1F)
  and `cargo_type_accept` (CB 0x2A). Houses *can* be cargo sinks via
  callback.
- **Industry tiles** (0x09, line 195): expose `cargo_amount_accept`
  (CB 0x2B) and `cargo_type_accept` (CB 0x2C). Industry tiles *can*
  be cargo sinks via callback.
- **Stations** (0x04, line 141): expose none of the above.

### 2. No cargo-acceptance Action 0 property for stations

`actions/action0properties.py`, station block at line 892
(properties[0x04]), lists every settable station property:

```
class, disabled_platforms, disabled_length, station_layouts,
cargo_threshold, draw_pylon_tiles, cargo_random_triggers,
general_flags, hide_wire_tiles, non_traversable_tiles,
animation_info, animation_speed, animation_triggers, name,
classname, tile_flags, badges, heights, blocked_pillars
```

`cargo_threshold` looks tempting but is **not** a sink — it is the
waiting-cargo amount at which the station's sprite swaps between
"empty" and "loaded" visuals. `cargo_random_triggers` is a bitmask
of cargo types that trigger random re-evaluation of sprites. Neither
makes the station tile a cargo consumer.

## Consequence for the artillery train design

The Firing Position must be paired with an accepting industry
(working name: **Forward Bunker**) for shells to be consumed at the
firing site. The NewGRF station provides:

- the tile the artillery train physically parks on
- the sprite work and animation hooks for the gun emplacement
- (via `cargo_random_triggers` + sprite layouts) visual feedback for
  shell stockpile level if desired

The bundled Forward Bunker industry, placed in the station's
catchment, provides the cargo sink that converts unloaded shells
into "consumed." This is exactly how Outpost works today (see
`mod/newgrf/outpost.nml`) — an industry with `accepted_cargos`
draining at production-tick rate.

This finding is reflected in `design/concept.artillerytrain.md` §4
(Ammo & reload model) and §10 (Open questions, item removed).

## Test NewGRF — not built

Attempted to write a standalone `station_accept_test.nml` that
declared a station with a `cargo_acceptance` callback returning 8/8
for GOOD. The compiler (`nmlc`) rejected the cargo-type variable
identifier, which led to inspecting the NML source above and finding
that the callback hook does not exist. Source-level proof obviated
the runtime test, so the NML file was removed.
