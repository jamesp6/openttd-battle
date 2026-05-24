# Reference mods, graphics, and AIs

Curated list of existing OpenTTD content that's worth studying when
building this mod. Grouped by what they're useful for. URLs verified
2026-05.

## Most directly relevant: territory-control GS precedents

**CityDomination** — the closest existing precedent to what we're
building. A Game Script that assigns "ownership" of a town to whichever
company has the best station ratings serving it. Companies compete to
dominate as many towns as possible. Not the same mechanic as our radius
model, but solves the same fundamental problem: a GS overlaying a
competitive territory layer on top of vanilla OpenTTD.
<https://bananas.openttd.org/package/game-script/53504345>

**City Controller** — town-claim variant, simpler than CityDomination.
Worth a skim for how ownership transitions are signalled to the player.
<https://bananas.openttd.org/package/game-script/43544354>

**Simple City Builder (simplecb)** — source on GitHub. Worth reading
for clean modern GS structure even though the gameplay is unrelated.
<https://github.com/TheDude-gh/simplecb>

## Game Script libraries (drop-in utility code)

**SuperLib for NoGo** — port of the AI-side SuperLib to the GS API.
Tile helpers, sign helpers, town helpers, pathfinder helpers. Useful
as a foundation rather than a reference. Project docs at the TT-Forums
link from the BaNaNaS page.
<https://bananas.openttd.org/package/game-script-library/5350524c>

**MinchinWeb's MetaLibrary (GS)** — broader utility belt. Pathfinder,
list helpers, line-of-sight, etc.
<https://bananas.openttd.org/package/game-script-library/4c4d6d57>

**Script Communication for GS** — protocol for AI ↔ GS message passing.
Relevant later if we want our practice-mode AI to coordinate with the
GS (e.g. respond to territory events). Not Stage 1 work.
<https://bananas.openttd.org/package/game-script-library/5343504c>

**IndustryStabilizeLib** — keeps industries alive (prevents random
closure). Probably relevant since our Outposts and starter factories
must not vanish for engine reasons.
<https://bananas.openttd.org/package/game-script-library/494e534c>

## Game Script learning material

**Beginner Tutorial — Game Script** — official BaNaNaS package walking
through GS basics. Start here for any new contributor.
<https://bananas.openttd.org/package/game-script/5455545f>

**OpenTTD wiki — Game Script manual + Development → Script section.**
Living docs.
<https://wiki.openttd.org/en/Manual/Game%20script>
<https://wiki.openttd.org/en/Development/Script/>

## Industry NewGRF references

**NML compiler** (OpenTTD/nml on GitHub). What we'll use to build the
Outpost NewGRF. Repo has `examples/industry/example_industry.nml`
which is a clean template for a custom industry.
<https://github.com/OpenTTD/nml>
<https://github.com/OpenTTD/nml/blob/master/examples/industry/example_industry.nml>

**FIRS (Industry Replacement Set)** — the gold standard for industry
modding. Multi-cargo chains, callback-driven production, fully NML.
Read its source for industry-spec patterns. Modern source is hosted
by OpenTTD-coop; the funkyL/FIRS-0.7.5 GitHub fork is one accessible
mirror.
<https://bundles.openttdcoop.org/firs/releases/LATEST/docs/html/code_reference.html>
<https://github.com/funkyL/FIRS-0.7.5>

**Wannaroo Basic Industries** — smaller, more modern, easier to
digest than FIRS. Demonstrates clean cargo chain modelling.
<https://github.com/jrook1445/wannaroo-basic-industries>

**Wasteland** — post-apocalyptic NewGRF set. Useful aesthetic
reference for a "war-ravaged map" feel if we go that direction.
<https://bananas.openttd.org/package/newgrf/415a2077>

## Military-themed graphics

**Military Items** (adpro) — military aircraft + 2CC liveries.
Vehicles only, not industries. Aesthetic match. Voxel models in
MagicaVoxel; GPLv2.
<https://bananas.openttd.org/package/newgrf/41440101>
<https://github.com/adpro/openttd-military-grf>

## AI reference implementations

Worth studying when designing the practice-mode AI for Stage 2.

**Comparison of AIs (wiki)** — overview of all major AIs in the
ecosystem with strengths / weaknesses. Start here.
<https://wiki.openttd.org/en/Community/AI/Comparison%20of%20AIs>

**Notable competitive AIs:**
- **AdmiralAI** — long-running general-purpose AI, well-rounded.
- **trAIns** — rail-focused, sophisticated routing.
- **NoNoCab** (fork of NoCab) — multi-modal, competitive.
- **PathZilla** — pathfinder-heavy.

All available via BaNaNaS' AI section. For our purposes we don't need
a full general AI — we need a battle-aware AI that understands
Outposts, two-cargo flows, and pressure. We can fork the simplest
useful one and extend.

## Pulled threads worth knowing

- **No "PVP mode" exists in vanilla OpenTTD or in any community
  release we found.** That's the green-field opportunity for this
  project.
- **No existing combat / war-themed GS** appears on BaNaNaS as of
  May 2026. There are military-flavoured vehicle GRFs but no
  gameplay layer.
- **The closest gameplay analogues to what we're building are not
  in OpenTTD at all** — they're in HoI4 (Equipment / Manpower
  cargoes), Foxhole (logistics-driven territory), and Creeper World 3
  (resource-as-pressure). The mod design has been borrowing from
  these references throughout (see concept.md notes on each).

## Pure documentation references (use during build)

- **NewGRF specs wiki** — primary NML reference.
  <https://newgrf-specs.tt-wiki.net/>
- **Industry NML example.** Already linked above; bookmark it.
- **OpenTTD source `src/script/api/`** — 158 files; this IS the GS
  API surface. Doxygen-friendly. Browse via the AI/GS changelog
  headers (`ai_changelog.hpp`, `game_changelog.hpp`) for fastest
  orientation.

## Sources

- [CityDomination — BaNaNaS](https://bananas.openttd.org/package/game-script/53504345)
- [SuperLib for NoGo — BaNaNaS](https://bananas.openttd.org/package/game-script-library/5350524c)
- [MinchinWeb's MetaLibrary GS — BaNaNaS](https://bananas.openttd.org/package/game-script-library/4c4d6d57)
- [Script Communication for GS — BaNaNaS](https://bananas.openttd.org/package/game-script-library/5343504c)
- [IndustryStabilizeLib — BaNaNaS](https://bananas.openttd.org/package/game-script-library/494e534c)
- [Beginner Tutorial Game Script — BaNaNaS](https://bananas.openttd.org/package/game-script/5455545f)
- [City Controller — BaNaNaS](https://bananas.openttd.org/package/game-script/43544354)
- [Simple City Builder — GitHub](https://github.com/TheDude-gh/simplecb)
- [OpenTTD NML — GitHub](https://github.com/OpenTTD/nml)
- [NML industry example](https://github.com/OpenTTD/nml/blob/master/examples/industry/example_industry.nml)
- [FIRS docs](https://bundles.openttdcoop.org/firs/releases/LATEST/docs/html/code_reference.html)
- [FIRS-0.7.5 mirror — GitHub](https://github.com/funkyL/FIRS-0.7.5)
- [Wannaroo Basic Industries — GitHub](https://github.com/jrook1445/wannaroo-basic-industries)
- [Wasteland — BaNaNaS](https://bananas.openttd.org/package/newgrf/415a2077)
- [Military Items — BaNaNaS](https://bananas.openttd.org/package/newgrf/41440101)
- [Military GRF — GitHub](https://github.com/adpro/openttd-military-grf)
- [Comparison of AIs — wiki](https://wiki.openttd.org/en/Community/AI/Comparison%20of%20AIs)
- [Game Script manual — wiki](https://wiki.openttd.org/en/Manual/Game%20script)
- [Script development — wiki](https://wiki.openttd.org/en/Development/Script/)
- [NewGRF specs wiki](https://newgrf-specs.tt-wiki.net/)
