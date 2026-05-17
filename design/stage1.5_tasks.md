# Stage 1.5 — Real industry chain + single-player feature audit

> Replace placeholder Defense/Offense sources with the locked
> two-level chain: four raw resources → four Level 1 processors →
> Defense Factory and Offense Factory. NewGRF asset pass plus GS
> post-gen placement to guarantee each company has reachable
> resources. The Phase 8 hand-off becomes the explicit gate that
> the prototype is single-player feature-complete against §11 of
> the concept doc — including the audit that the £100k vanilla
> Fund-new-industry cash flow (Stage 1.3) is correctly wired in
> production mode and only flipped to £0 for feature testing.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §7 (industry chain spec), §11 (raw
>   resource guarantee, factory placement rules, build cost
>   modes)
> - `design/concept.compressed.md` — `stage3.level1`,
>   `stage3.level2a_defense_factory`,
>   `stage3.level2b_offense_factory`,
>   `starting.factory_placement_hybrid`,
>   `starting.level1_processors_hybrid`,
>   `starting.raw_resources`, `outpost_build_cost`
> - `design/stage1.4_notes.md`
> - `design/references.md` — FIRS and Wannaroo for industry-spec
>   patterns; NML industry example
>
> **Stage 1.5 scope:**
> - Define four Level 1 cargoes (Food, Petrol, Weps, Ammo)
> - Define four raw resource producers (corn farm, oil well, copper
>   mine, coal mine)
> - Define four Level 1 processors
> - Define Defense Factory (Level 2a)
> - Define Offense Factory (Level 2b, takes Defense + Passengers)
> - GS post-gen pass: guarantee resource access + pre-place starter
>   factories near HQ
> - Tune so the player can bootstrap the full chain before the
>   starter Outpost's stockpile drops far enough that its radius
>   starts shrinking under the continuous Defense decay
> - Phase 8 audit: confirm single-player feature-complete against
>   §11, including the £100k production / £0 testing build-cost
>   toggle from Stage 1.3
>
> Single company. NewGRF-heavy stage.

---

## Phase 0 — Prerequisites

- [ ] Stage 1.4 complete and tagged.
- [ ] FIRS source bookmarked for reference patterns. The Wannaroo
      Basic Industries repo is a more digestible secondary
      reference.

## Phase 1 — Level 1 cargo definitions

- [ ] In `outpost.nml` (or a new file `industries.nml` if the spec
      grows past one file), define four new cargoes:
      Food, Petrol, Weps, Ammo.
- [ ] Each cargo gets a distinct colour and label. Worth doing
      art-light here — these cargoes need to be visually
      distinguishable on station cargo bars.

## Phase 2 — Raw resource producers

Four primary industries that produce Level 1 inputs from nothing.

- [ ] **Corn Farm** — produces corn (a raw cargo; can reuse
      vanilla cargo class or define a new one).
- [ ] **Oil Well** — produces oil.
- [ ] **Copper Mine** — produces copper ore.
- [ ] **Coal Mine** — produces coal.
- [ ] All four use placeholder or recolour sprites from existing
      industries. Real art is Stage 5 polish.
- [ ] Standard vanilla production rates. Tune later.
- [ ] Mark all four as randomly placeable by world gen.

## Phase 3 — Level 1 processors

Four industries, each taking one raw and producing one Level 1
cargo.

- [ ] **Food Processor:** corn → Food.
- [ ] **Refinery:** oil → Petrol.
- [ ] **Factory:** copper → Weps. (Yes, this conflicts with the
      vanilla "Factory" industry name — rename to "Weapons Plant"
      to avoid collision in the industry pickup menu.)
- [ ] **Munitions:** coal → Ammo.
- [ ] Each is player-fundable via vanilla fund flow.

## Phase 4 — Defense Factory

- [ ] Inputs: Food + Petrol + Weps + Ammo (all four).
- [ ] Output: Defense (the cargo introduced in Stage 1.2).
- [ ] Production gate: all four input stockpiles must be > 0 for
      the production callback to emit Defense. Standard NML
      pattern; see FIRS multi-input examples.
- [ ] Set output rate to a starting value (knob in NewGRF
      properties). Target: with steady supply of all four inputs,
      one Defense Factory produces enough Defense to keep a
      single Outpost's stockpile climbing (faster than the
      placeholder S1 consumption rate drains it). Pressure-driven
      drain (where Outposts need to refill against real enemy
      pressure) lands in Stage 2.x; for 1.5 the tuning target is
      simply "chain output > placeholder consumption."
- [ ] Player-fundable for additional factories beyond the starter.

## Phase 5 — Offense Factory

- [ ] Inputs: Defense (cargo) + Passengers.
- [ ] Output: Offense.
- [ ] Production gate: both inputs must be > 0.
- [ ] Set output rate as another knob. Should produce less Offense
      per unit of input than Defense Factory produces Defense
      (Offense is rarer and more strategically valuable; thematic
      and balance reason).

## Phase 6 — GS post-gen pass

Run once after world generation; ensures every company has all
four raw resources within reach, and pre-places starter factories
+ processors near each HQ per the hybrid placement rule.

- [ ] In `mod/gs/main.nut`, add an `EnsureResourceCoverage(company)`
      method called once at match start.
- [ ] For each company's HQ tile, scan within `resource_radius`
      (knob, default 60 tiles) for each of the four raw
      industries. If any is missing, fund one at the nearest
      legal tile via `GSIndustry.BuildIndustry`.
- [ ] Pre-place starter industries per concept doc §11 (hybrid
      placement rule):
      - One Defense Factory near HQ
      - One Offense Factory near HQ
      - One of each of the four Level 1 processors near HQ
- [ ] All starter placements use the GS impersonation path so
      they belong to no specific company (industries are
      world-objects; this is fine).

## Phase 7 — Playtest the chain

- [ ] Generate a 256×256 no-water map. Play one full sandbox
      session from match start.
- [ ] Specifically test:
  - The starter Outpost begins at full Defense cap (1000) and
    therefore at full defensive-component plateau (radius 20,
    plus any altitude term). The continuous Defense drain (from
    placeholder S1 consumption — real pressure-driven drain
    arrives in S2) gradually reduces the stockpile. Can the
    player lay rail, fund and connect Level 1 processors, fund
    and connect the Defense Factory, and start feeding the
    starter Outpost before its stockpile drops below
    `P × cap = 250` (where the defensive component starts
    shrinking and the slope begins to bite)?
  - Does the four-input requirement on the Defense Factory
    create satisfying bottlenecks? When one input runs dry, the
    whole front-line system stops producing Defense — is that
    readable to the player?
  - Does the Offense Factory's Passenger dependency feel right?
    Are towns close enough to make this practical?
  - Tune production rates and the 60-tile resource radius until
    the early game has texture without being unfair.
  - Note the "reserve window" is now framed continuously, not
    against a fixed-tier consumption cliff. The window's length
    is a function of the placeholder S1 consumption rate and the
    P knob; the question is whether the chain can be online
    before the slope steepens, not whether the chain can
    "outrun" a discrete depletion event.
- [ ] Write findings to `design/stage1.5_notes.md`.

## Phase 8 — Hand-off prep + single-player feature-complete audit

This is the gate for moving to Stage 2. The single-player
experience should already feel like a game. Audit explicitly
against §11; flag any missing piece.

- [ ] Tag the build (`stage-1.5-prototype`).
- [ ] Confirm the prototype is now at "single-player feature
      complete." Audit each entry of concept §11 that does not
      require a second company. Specifically verify:
      - **Outpost build-cost toggle (Stage 1.3 audit):** the
        production-mode cost is £100,000 and the testing-mode
        cost is £0; the toggle works; the testing-mode flag is
        currently **off** at hand-off time (no competitive match
        should land while testing mode is on).
      - Continuous-radius behaviour from Stage 1.2 (no cliff
        depletion).
      - Altitude radius bonus from Stage 1.2; altitude
        multipliers from Stage 1.4 (dormant but coded).
      - Flat-3×3 slope check from Stage 1.3.
      - Terraform burst/regen (12 / ~12 per game month) from
        Stage 1.3.
      - Voluntary Outpost demolition from Stage 1.3
        (backlog #57): 50% refund, stockpile forfeit, Story Page
        flow.
      - Defense cap of 1000 for v1 Medium 3×3.
      - Industry chain (this stage): four raw, four processors,
        Defense Factory, Offense Factory, GS post-gen pass,
        starter pre-placements.
      - Industry-window display covers all components (Defense
        stockpile, defensive component, offensive component,
        altitude term, predicted next-month total, multiplier
        values).
- [ ] Flag any §11 item that is locked but not yet implemented in
      1.x — these are candidates for either retroactive 1.x work
      or explicit 2.x carry-forward. Examples likely to land in
      this bucket:
      - Stranded-vehicle order-clearing on territory loss
        (no enemy in 1.x → no stranded vehicles).
      - Time-limit win tiebreaker (lowest company ID on exact
        tile-count tie).
      - GS↔AI sign channel format
        (`OUTPOST|<industry_id>|<owner>|<radius>|<stock>|<mode>`).
      - HQ-engulfment loss trigger wiring (stubbed in 1.6).
- [ ] This is the gate for moving to Stage 2. Before proceeding,
      the single-player experience should already feel like a
      game.

---

## Reference index

| Doc / file | Why |
|---|---|
| `design/concept.md` §7, §11 | Industry chain spec, hybrid placement, resource guarantee knob, build-cost modes |
| `design/concept.compressed.md` | Quick-skim keys for the same |
| `design/references.md` | FIRS, Wannaroo, NML industry example |
| `https://github.com/OpenTTD/nml/blob/master/examples/industry/example_industry.nml` | Canonical NML industry template |
| `src/script/api/script_industry.hpp` | `BuildIndustry` |
| `design/stage1.3_tasks.md` | Build-cost toggle to audit in Phase 8 |

## Out of scope for Stage 1.5

- Anything multiplayer (Stage 2.x)
- AI (Stage 2.5)
- Pressure projection (Stage 2.x)
- Real industry art / polish (deferred until the chain mechanics
  are proven)
- Wiring of dormant altitude multipliers (Stage 2.x — once
  pressure and enemy pulses exist as inputs)
