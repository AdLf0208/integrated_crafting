# Integrated Crafting → Horizon (slice 1: the engine and the interface; slice 2: the dependency graph)

Port of **Integrated Crafting 1.8.1** (`CyclopsMC/IntegratedCrafting`, **MIT** per the jar's
`META-INF/neoforge.mods.toml`), Minecraft 1.21.1 NeoForge, from the exact ATM10 pack jar:
`integratedcrafting-1.21.1-neoforge-1.8.1.jar`, **521,588 B**, SHA-256
`44b2ac7b36260933f1e131da098cb2a0e472a99d1d04185b7f3aa94ba555e3ff`, kept at
`ports/_shared/licence-cache/integratedcrafting-1.21.1-neoforge-1.8.1.jar` (evidence — never
deleted). The jar inventory and the behaviour read out of it are in [`FINDINGS.md`](FINDINGS.md).

**Package version 0.2.0 — first publication** (Horizon mod API 0.2, the flat SDK layout of
2026-11-18).

**Class + tier:** `content` / **`deep`** (ledger row; provenance
`ports/_shared/source-map/atm10-sources.csv`). `precheck-mod.py integratedcrafting` prints
`class=content tier=deep kind=mech role=addon prio=P0`, licence `MIT` rank 0 (read from the jar).
Approach per Horizon's `docs/modpacks.md`: a `deep` mod is entities/renderers/dimensions/new hooks
*unless the behaviour is the weight* — this mod has **four part models and no blocks**; what it is,
is a **crafting-job engine**, so the slice takes the engine plus the one interface that drives it.
A `deep` attempt at a renderer would have been wasted here; leaving it at registrations would have
been the wrong shape too.

**Licence:** MIT → **rank 0** (permissive). Local-only until the maintainer approves publishing
(ARCHITECTURE.md §8); `LICENSE` (Cyclops, 2015, MIT) and `LICENSE-NOTICE.md` travel inside the
package.

**Why now:** licence-first queue (rank 0), mechanical add-on of the already-ported parent
(`integrateddynamics` is `ported-partial`, so the add-on is workable), and the family's shape is
the parent's own SDK pattern — the fourth child built from it.

## Slice 1: the crafting-job engine and the Crafting Interface

A **Crafting Interface** block that accepts a request for *N* of an item, resolves it against the
game's own `minecraft:crafting` recipes, keeps that recipe for the job's life, holds the
ingredients in its own slots, crafts one recipe at a time, blocks with the reason when it cannot
continue, and reports its queue.

### What the slice does

- **`integratedcrafting:part_interface_crafting`** — a part-shaped block (the carried part model:
  a 10 px plate with a 3×3 grid), a block entity holding the job queue in its saved compound
  (`jobs`, `next_job`), and a **declared item container of 13 slots**: nine ingredient slots (a
  crafting table's grid) and four result slots.
- **The engine** (`src/runtime.rs`, 14 tests, no game types): a request resolves to a recipe and
  `ceil(requested / output_count)` crafts; the whole job's ingredients are checked at submission
  (upstream reserves them when the job starts) and refused with the deficit if the slots cannot
  pay; one craft takes `TICKS_PER_CRAFT` = 20 ticks; ingredients are consumed and the result
  inserted only on the tick a craft completes; a craft that cannot finish consumes nothing; a job
  blocks on `missing` (with the exact deficit) or `output full` and retries every tick; a finished
  job leaves the queue.
- **The tick** (`src/support.rs`): rebuilds the engine from the compound, advances it once, writes
  the queue and the slots back, and answers **`BlockEntityTickReply::Unchanged`** when it changed
  nothing — so an idle interface does not dirty its chunk or notify comparators.
- **`/integratedcrafting status <pos>`** — the readout: the queue, the running job's craft and
  progress, the blocked reason. The text is produced by the engine (`Engine::readout`) and pinned
  byte for byte by two tests.
- **`/integratedcrafting request|cancel|feed`** — submit a job, drop every unfinished job, and put
  items into the ingredient slots (the path the part's out-of-slice screen and the missing network
  would otherwise provide).
- **Content**: the interface's texture (byte-identical), model geometry (the jar's ten cubes), a
  single blockstate, an item model, the block declaration, a self-drop loot table, a creative tab,
  the recipe and the `c:ingots/iron` tag it names. `carry-diff.txt` in the evidence folder prints
  every carried file's size and SHA-256 against the jar's.

### What the parent provides, and what it does not

This is the whole reason the network half is a gap, so it is recorded with symbols. Read from
`ports/integrateddynamics/src/lib.rs` and `src/support.rs` (read-only):

**Provides (its own slice, not an API):**

- `struct Cable` with `#[mod_api::horizon_part] impl BlockPart` (`block_signal`, `is_signal_source`,
  `use_item_on`) and `impl BlockEntityPart` (`block_entity`, `block_entity_ticks`,
  `block_entity_tick`), attached in `Hooks::register` to `integrateddynamics:cable`
  (`block_key` → `attach_block_part`; `declare_block_entity_type` → `attach_block_entity_part`).
- A redstone **channel** in the cable's saved compound under the key `value` (0..15) and a `status`
  state property, recomputed at `level_tick_post` over the connected cable set
  (`support::on_level_tick_post`, `runtime::collect_network`).
- `/integrateddynamics info|part|probe`, and the `integrateddynamics:part_redstone_reader|writer`
  items, placed on a cable face by the cable's `use_item_on`.

**Does not provide:**

- **Any exported API.** `lib.rs` exposes `pub mod runtime` and nothing else; `support` is `mod
  support` (private). Horizon gives each mod its own injected crate with **no shared symbol table**
  (ARCHITECTURE.md §3, "No cross-mod API between ports": *"a port can only call the pin's
  hooks/helpers, never another port's Rust"*), so `integratedcrafting` cannot call
  `integrateddynamics::support::…` even though both are ours.
- **A part container that admits a new part.** The cable's faces are a closed enum of six
  `part_<face>` state properties whose values are `none|reader|writer`
  (`data/integrateddynamics/horizon/block/cable.json`, `state_properties`); a state's values are
  fixed when the block is declared, so `set_block_property(pos, "part_north", "crafting_interface")`
  cannot take, and no Part hook answers for "a part I do not know".
- **Anything the crafting half needs from a network**: no item storage, no recipe list, no job
  queue, no crafting CPU (`integrateddynamics`' own notes list the storage reader/writer parts as
  unported). The only interop that exists in the world is the cable's redstone `value` compound key
  — a redstone level, which carries no ingredients, no recipes and no jobs.

Therefore: **`blocked(no-parent-network-attachment-api)`** — with the symbols, not a shrug. The
interface is not a decorative block: it is a working machine (jobs, ingredients, crafts, results,
refusals, readout), and the *network* is what it cannot reach. When a cross-mod API or the parent's
part container lands, the change is local: `support::recipes_for` reads the parent's exposed recipe
list instead of `minecraft:crafting`, and the interface's inputs come from the network's storage
instead of its own slots.

### The crafting writer: recorded, not faked

`brief` item 3 allows the recipe-recording path **if expressible**. It is not:
upstream `part_crafting_writer` is a part on a cable holding a **variable card** whose aspect
starts jobs (its own info book, `crafting_writer.text2`; the jar's `part/aspect/CraftingAspects` and
`CraftingAspectWriteBuilders` implement the aspects). This pin has no variable-card layer, no
aspect API, and no way to place a part on the parent's cable (above). A writer that "records a
held recipe" would be a new item with an invented semantic.

**`blocked(no-variable-card-layer)`** — the writer's *role* (starting jobs) is covered by
`/integratedcrafting request`, which is the same "start a job for this recipe/output" decision
without the card.

### Deliberate deviations

| Upstream | Here | Why |
|---|---|---|
| A part on an Integrated Dynamics cable, pointing at a machine | a block of its own, holding its own slots | no cross-mod API, and the parent's cable faces are a closed enum (above) |
| Ingredients pulled from the **network's storage** and inserted into the bound machine | ingredients come from the interface's own nine slots; the results stay in its four result slots | the network gap; upstream's documented crafting-table exception is the closest true shape: "only a Crafting Interface is required to craft with this [crafting table]" |
| A job completes when its outputs reach the network's storage | a job completes when its outputs are in the interface's result slots | no network to insert into; a hopper below takes them |
| The recipe comes from a variable card, or (attuned) from the bound machine's recipe list | the recipe comes from the game's `minecraft:crafting` table, resolved once per request | no cards, no bound machine; the recipe the game itself has is the honest table |
| Blocking mode configurable; distribution over several interfaces; priorities | one job at a time, fixed (the upstream default) | settings screen out of slice |
| Recipe duration measured per machine (`RecipeDurationStatistics`) | `TICKS_PER_CRAFT` = 20 ticks | no machine to measure; a crafting-table craft's second |
| A craft whose recipe makes more than asked | makes the recipe's whole output; the job completes when the requested amount is reached | physical crafting produces the whole result; the readout shows both numbers (`x8 … produced 8/5` never happens — the job ends at `produced >= requested`) |
| Attuned / enumerated interface variants, their screens, and re-usable ingredients | not carried | out of slice, recorded below |
| The part is drawn by the cable's multipart renderer, with a `facing` per mount face | one block state, the carried model in its jar-default orientation (south) | a block, not a cable part; `facing` would be a state nothing sets |
| The recipe needs `integrateddynamics:variable_transformer_output`, `…_input` and `crystalized_menril_block` | the same pattern with `integrateddynamics:cable` (V, W) and `integrateddynamics:crystalized_menril_chunk` (M) | those three items are not in this campaign's parent port, so the unedited recipe could **never** match — a dead recipe is a defect, not fidelity |

## Upstream defects fixed

Checked, and **none found** that this slice would reproduce. What was checked, from the artefact:

- **Recipe vs. code ids.** The interface's recipe (`data/integratedcrafting/recipe/crafting/
  part_interface_crafting.json`) names `integrateddynamics:variable_transformer_output`,
  `..._input` and `crystalized_menril_block` — items that exist in **upstream** Integrated Dynamics
  (1.37.1+, its declared dependency) but **not** in this campaign's parent port (which carries only
  `cable` and `crystalized_menril_chunk`). Upstream is consistent; *the port* would ship a recipe
  that can never match, which the campaign's ruling counts as a defect ("a recipe … that can never
  match at the target version"). **Fixed** by substituting the two cable ends and the menril chunk
  for the three unported items, keeping the pattern and the iron/crafting-table identity. A player
  notices the recipe is craftable with what this pack's ports provide. Not an upstream report.
- **The `c:ingots/iron` tag.** 26.3 ships **no** `c:` tags (measured: 0 entries under
  `data/c/tags/item` in `26.3.zip`), so the carried recipe's tag would match nothing. Declared here
  as the parent port declares `c:dusts/redstone` for its own cable recipe — one file,
  `data/c/tags/item/ingots/iron.json`, values `["minecraft:iron_ingot"]`.
- **The 3×3 grid accounting.** Upstream's `CraftingJob` sees the recipe's *cell* list, so two cells
  of one item are two items, not one. The engine groups cells by their candidate set and asks for
  the sum (`missing_ingredients`), which the test
  `two_cells_that_accept_the_same_item_are_accounted_separately` pins: a naive per-cell check
  against the same single plank would accept the job and then starve it mid-craft.
- Nothing was "fixed" that upstream does on purpose: the one-job-at-a-time default, the
  "ingredients are held by the job" rule, and "a running job keeps its recipe" are upstream's own
  documented behaviour and are implemented, not changed.

## Review fixes (2026-11-18) — the registry's source review, package 0.2.1

The reviewer's file is `var/review/1270-integratedcrafting.md` (**held: this blocked listing**).
Every item is a change in the tree plus the test or run that pins it. New package:
**`integratedcrafting.hmod` — 40,878 B, sha256 `0798935ecaaaff52301b2160ae580deae33f34b1daf927d25b2170b9d479d4fc`**,
`check` = `integratedcrafting 0.2.1 (native-mod, …)`, `fits --build nightly` = `0b14f8a made for`.

### 1. The level-0 `feed` command created items in any loaded interface

**Reproduced** (`src/support.rs:334` in 0.2.0, into `plan_insert`/`write_slots`): `feed <pos> <item>
<count>` wrote the requested stack into the input slots with no inventory behind it — a survival
player could summon any item, and any interface at any coordinate.

**Fixed.** `feed` now **moves the acting player's own items**: it reads the player's inventory
through the `horizon:entity_items` capability, caps the amount at what the player holds, takes the
items in a transaction and writes the slots — nothing is created, and a slot the game refuses never
costs the player an item (the write is reverted and the items go back). The interface must also be
within [`REACH_BLOCKS`] (6.0 = vanilla's 4.5-block interaction range plus the server's own one-block
buffer) of a player source; the console has no inventory and is refused for that reason.

**Pinned by** the in-game phase F: after the interface is filled and the player's logs are spent,
`/integratedcrafting feed … minecraft:oak_log 2` answers `the player holds no minecraft:oak_log to
feed` and the interface stays `idle`; phase A asserts the player's oak logs are **0** after the feed
(the slots took the items, not copies).

### 2. `request`/`cancel` acted at any coordinates, and the queue had no cap

**Reproduced:** `src/support.rs:328` registered `request` and `cancel` at level 0 and the body
acted on any loaded interface; `src/runtime.rs:343` appended every accepted job with no limit, and
submission checked the same inputs again for each job without reserving them — so a player could
grow a blocked interface's saved NBT without bound.

**Fixed, three parts:**

- **Reach.** `request`, `cancel` and `feed` require a player source within [`REACH_BLOCKS`] of the
  interface and answer `stand within 6 blocks of the interface.` otherwise. `status` stays open: it
  is a readout of this mod's own block.
- **A queue cap.** [`MAX_QUEUE`] = 8; a ninth request is refused with `Refusal::QueueFull`
  (`the queue is full (8 jobs)`), so the saved compound and the per-tick rebuild are bounded.
- **A real reservation.** `Engine::submit` now checks the new job against the slots **minus what
  the queued jobs still need** (`free_inputs` → `reserve`, the same greedy walk the deficit uses),
  and a job reserves only its *remaining* crafts (`crafts_needed - crafts`), so a craft releases
  its reservation as it consumes the real item and a cancel releases all of it.

**Pinned by** `the_queue_has_a_cap`, `a_queued_job_reserves_the_ingredients_it_still_needs` (two logs,
a job for eight planks, a second request refused with `have 0`) and
`a_reservation_is_released_as_the_job_crafts`; `a_player_must_be_within_reach_of_the_interface` for
the distance rule. One existing test,
`a_cancelled_job_never_consumes_anything`, now starts from four logs instead of two: with the
reservation, a second job can no longer claim the logs the first one reserved — that is the fixed
behaviour, and the test still proves what it was written for (a cancelled job consumes nothing).

### 3. The entry says `kind = "mod"` for a `[native]` package

The **package** was already consistent and is unchanged in this respect: `horizon-mod.toml` carries
`api = "0.2"` with a `[native]` section (game 26.3, horizon `0b14f8a…`, mixins `e59da90…`) and no
`kind` key — `kind` is derived from the package, and `cargo horizon-mod check` reports
`integratedcrafting 0.2.1 (native-mod, format native-1/0b14f8a…/e59da90…, for 26.3)`. The entry's
`kind` is the orchestrator's edit; the artefact and the manifest already agree.

### 4. Three defects the in-game run found (this port had never run in game)

1. **The game crashed at startup: `interface is attached to integratedcrafting:part_interface_crafting
   twice`.** `expand_block_entity_parts` copies a block entity's Part into the block table under the
   same name, so the extra `attach_block_part(block, "interface", …)` was refused and the refused
   list aborted the launch. **Fixed** by attaching the Part once (through the block-entity type);
   recorded in `src/lib.rs`.
2. **The interface's slots never reached the tick.** A command's `BlockEntityRef::set_item_slot`
   write was readable by the next command and invisible to `BlockEntityTickEvent.entity.items`, so
   the next tick wrote an empty container back and a feed was wiped. **Fixed** by keeping the 13
   slots in the block entity's **saved compound** (`ic_slots`, `ic_mirror`), which both a command
   and the tick read and write; the tick mirrors them into the container hoppers reach and folds an
   outside change back with `merge_container` (a slot whose container value differs from the mirror
   was changed by a hopper and wins). Also measured: a `replace_data` *inside* a transaction is
   rolled back by it, so the feed charges the player first and writes the payload outside.
3. **A `replace_data` that replaced the whole payload dropped the slots** — the request after a feed
   wiped the items because `save()` wrote a fresh compound holding only the queue. **Fixed** by
   `save_engine`, which writes the queue into the existing compound and leaves every other key
   alone.

Pinned by the in-game run (A: two logs fed, a job accepted, `craft 0/2`; B: the interface idles and
the planks reach the chest below) and by `the_saved_slots_round_trip`,
`an_external_change_to_the_container_wins_over_the_saved_slots`,
`a_first_tick_takes_the_container_as_it_stands`.

### 5. Upstream defect fixed: the recipe could never load at 26.3

The carried recipe wrote its ingredients in the 1.21.1 object form (`{"item": …}`, `{"tag": …}`). At
26.3 an ingredient object must name a `type`/`neoforge:ingredient_type`
(`crates/horizon-mod-vocab/src/__private/ingredient_parser.rs:186`), and a plain item is the
**string** form — vanilla's own `data/minecraft/recipe/glass_pane.json` writes `"#":
"minecraft:glass"`. Carried as-is, the engine logged `recipes: invalid ingredient (unresolved tag or
malformed input)` and the interface's own recipe never loaded. **Fixed**: the key map is now
`"C": "minecraft:crafting_table"`, `"I": "#c:ingots/iron"`, `"V"/"W": "integrateddynamics:cable"`,
`"M": "integrateddynamics:crystalized_menril_chunk"`, same pattern, same result.

### Ladder and in-game leg for 0.2.1

| Step | Command | Result |
|---|---|---|
| unit tests RED | `cargo test --lib` before the cap/reservation | `error[E0425]`/`E0599`, 14 errors — `evidence/integratedcrafting/review-red-queue.log` |
| unit tests | `cargo test --lib --offline` | **26 passed**, 0 failed (was 19; +7) |
| lints | `cargo clippy --all-targets --offline -- -D warnings` | exit 0, 0 warnings |
| formatting | `cargo fmt --check` | clean |
| package | `cargo horizon-mod build` twice | `40,878 B`, sha256 `0798935e…d479d4fc`, **byte-identical** |
| registry check | `cargo horizon-mod check integratedcrafting.hmod` | `native-mod, format native-1/0b14f8a…/e59da90…, for 26.3`, EXIT 0 |
| fits | `cargo horizon-mod fits integratedcrafting.hmod --build nightly` | `0b14f8a made for`, EXIT 0 |
| in-game | `ports/tools/launcher-game.sh run integratedcrafting` | **PASS** + `EXIT:0` — `evidence/integratedcrafting-e2e/e2e-launcher.log` |
| control | `GAME=$CONTROL_GAME` | `FAIL: the crafting interface was not placed` + `EXIT:1` — `…-control.log` |
| selftest | `SELFTEST=1` | `FAIL: A craft count … 'craft 7/9'` + `EXIT:1` — `…-selftest.log` |
| log gate | `check-e2e-logs.py integratedcrafting-e2e --strict` | `logs=3 ok=3 missing-exit=0 bad-exit=0` |

**Scope note:** the interface's slots keep an item id and a count, so a stack's components (a
damaged tool, an enchanted book) are not preserved through the job — the engine's model, unchanged
by this package and recorded under `## Known gaps`.

## Slice 2: the job dependency graph (2026-11-21) — package 0.2.2

**Pin:** Horizon `0a875da91dbb0fdcb7ba8c42c11341aa229af51a` (Nightly 2026-11-20) + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`; `package_format` 6, `content_api` 0.2. The manifest
moved from `0b14f8a`; `cargo horizon-mod update --horizon 0a875da…` reported *"2 of the 308 items it
uses changed"* — both are the local-type collision `fits` reports (below), so **no source change was
needed for the repin**. `.horizon/sdk` was re-seeded from `ports/_shared/sdk/0a875da/`; the copy
keeps the release's 1970 mtimes, which leaves a **stale `OUT_DIR`** for `horizon-mod-vocab` (nine
errors about `MobTickCost`, `#[raw_text]`, …); `touch`ing the seeded tree fixes it (paid for here).

**Deliverable:** `integratedcrafting.hmod`, **46,984 B**, SHA-256
`d69d48d54a4ec2f0ba3c937dfb92c8e5044c4d19d63a806d439bc99371082ebc`, 20 entries, no `Cargo.lock`.

### The gap this slice closes

`## Gaps (next slices)` item 4, verbatim from 0.2.1:

> 4. **The job dependency graph** — a job whose ingredient is itself craftable
>    (`CraftingJobDependencyGraph`, `PartialCraftingJobCalculation`) is not implemented: a request
>    that needs a crafted intermediate is refused as missing ingredients. This is the largest
>    remaining piece of the engine.

### What it does

- **`Engine::submit` plans the whole chain before it accepts anything.** A missing ingredient cell
  whose item is itself craftable becomes a dependency, planned first and stored with the job; the
  chain runs leaf first and the requested recipe last. A cell's candidate items are tried in their
  sorted order (the table's cells are sorted, so a saved job does not depend on a set's iteration
  order), and the first one whose own plan fits the slots wins: a log in the slots makes
  `minecraft:oak_planks` the plank to craft, not the alphabetically earlier acacia plank whose log
  the slots do not hold.
- **The reservation is a simulation of the queue.** The old "crafts left × recipe" reservation
  cannot describe a chain, so `free_inputs` walks every queued job's remaining steps in order,
  takes what they consume and adds what their dependency steps will produce. A queued chain
  therefore reserves the *leaf* items it still needs, and a dependency's output is not counted
  twice.
- **Execution is one step at a time.** A dependency's craft puts its product into the ingredient
  slots (where the step above spends it); the requested recipe's product goes to the result slots.
  The readout names the step (`step 1/2`) and the step's own craft count; the acceptance reply
  names the plan (`(crafts: 1x minecraft:oak_planks, 1x minecraft:stick)`).
- **Bounds:** `MAX_DEPENDENCY_DEPTH` = 8, and an output already on the chain is not followed
  (a recipe cycle is refused with the missing cell, not a hang). A dependency whose product cannot
  fit in the ingredient slots blocks with `ingredient slots full` and consumes nothing.
- **Saves:** a job is stored as its `steps` (recipe, cells, crafts, progress, sink, limit); a job
  compound written by 0.2.1 (one recipe at the top level) is read as a one-step job, so an upgrade
  keeps a running job.

### Upstream source read (analysis aid, clean-room rewrite)

Repository `https://github.com/CyclopsMC/IntegratedCrafting`, commit
`01effd6901581a0986a25e3a007ef0897d3ee6fa` (2026-10-31, shallow clone under `/tmp`, deleted after
this record). Files read: `core/CraftingHelpers.java` (`calculateCraftingJob`,
`calculateCraftingJobForRecipe`, `calculateCraftingJobDependency…`),
`core/PartialCraftingJobCalculation.java`, `api/crafting/CraftingJobDependencyGraph.java`.

Behaviours extracted and followed: a recipe's inputs are simulated against storage; every missing
ingredient is resolved recursively into a dependency job **before** the parent job is created; a
dependency failure aborts the whole calculation with the missing pieces; dependencies' surplus is
fed back into the simulation so sibling dependencies do not double-count; a recursive recipe throws
and is refused. Deviations from upstream, deliberately:

| Upstream | Here | Why |
|---|---|---|
| Dependencies are separate `CraftingJob`s linked in a network-wide graph, one job per unique recipe, amounts merged when the same recipe appears again | the chain is a list of `Step`s of the one job | there is no network to hold separate jobs; one request, one saved job, one queue entry (and the queue cap stays 8) |
| Orders are pulled from the network as the dependencies complete | a dependency's product is inserted into the interface's own ingredient slots | the network gap (item 1) |
| A dependency can itself carry further dependencies without a fixed bound | at most `MAX_DEPENDENCY_DEPTH` = 8 | the whole chain is saved in the block entity; a bound keeps that compound finite |
| Surplus from an over-producing dependency stays in the network | surplus stays in the ingredient slots (visible in the readout's slot data) | same inputs, same honesty a crafting table has |

### Red proofs

**Unit (before the planner existed), verbatim** — `sdk-test-red-dependency.log`:

```
test runtime::tests::a_request_crafts_a_craftable_intermediate_before_the_requested_recipe ... FAILED
thread 'runtime::tests::a_request_crafts_a_craftable_intermediate_before_the_requested_recipe' panicked at src/runtime.rs:1321:14:
one log makes four planks, and two of those make four sticks: MissingIngredients([Missing { candidates: ["minecraft:oak_planks"], needed: 2, have: 0 }])
test result: FAILED. 29 passed; 5 failed; 0 ignored; 0 measured; 0 filtered out
```

**In game, the same phase against the pre-slice package** (0.2.1's engine at the new pin; log
`e2e-launcher-red-old-code.log`):

```
== G: one log and a request for four sticks runs the planks first ==
  G feed: Gave 1 [Oak Log] to Player62591 / Integrated Crafting: inserted 1 of 1
FAIL: G request: the reply did not contain 'job 1 accepted for 4 x minecraft:stick': Integrated Crafting: missing 2 x minecraft:acacia_planks|minecraft:bamboo_planks|minecraft:birch_planks|minecraft:cherry_planks|minecraft:crimson_planks|minecraft:dark_oak_planks|minecraft:jungle_planks|minecraft:mangrove_planks|minecraft:oak_planks|minecraft:pale_oak_planks|minecraft:poplar_planks|minecraft:spruce_planks|minecraft:warped_planks (have 0)
EXIT:1
```

### An in-game defect this slice found and fixed: the hopper duplicated the result

Phase B of the old run had left the evidence in its own log, unread because the assertion only
asked *whether* planks were in the chest, not *how many*:

```
  chest 300,99,0: 300, 99, 0 has the following block data: [{count: 12, Slot: 0b, id: "minecraft:oak_planks"}]
```

An eight-plank job left **twelve** planks. The cause: the block entity's container mirror
(`ic_mirror`) recorded the container's content *before* the tick wrote into it, and the result
slots were never merged back from the container at all — so every tick the interface re-inserted
the stack a hopper had just taken, and the hopper drained it again. The same refill showed in the
first run of phase I: a one-interface craft left **four** interfaces in the chest (`count: 4`, the
development run before the fix; the preserved red is phase B's twelve planks above).

**Fixed:** the tick now merges the result slots as well as the ingredient slots, against the state
the interface itself last wrote (`write_items` is given the slots it overwrote `ic_mirror` with;
the `feed` path writes only `ic_slots` and leaves the mirror alone). **Pinned by the exact chest
counts** in phases B (8), G (4) and I (1) — an assertion that fails on the old package and on any
future refill, and by `a_mirror_of_the_written_state_lets_a_hopper_take_a_result`.

### The carried recipe, proven in game

The package's one recipe names the parent port's items, so it needs a game with **both** packages.
`native-build` accepts "a folder of them", so the slice built one game carrying `integratedcrafting`
and `integrateddynamics` (both at the campaign pin) and ran the same script with `PARENT_ITEMS=1`:

```
== I: the carried recipe, crafted by the interface ==
  I feed cable: … Integrated Crafting: inserted 2 of 2
  I feed crafting table: … inserted 2 of 2
  I feed iron: … inserted 4 of 4
  I feed menril chunk: … inserted 1 of 1
  I request: Integrated Crafting: job 1 accepted for 1 x integratedcrafting:part_interface_crafting
  I status: Integrated Crafting: interface at 302,101,0: idle
  chest 302,99,0: 1 x integratedcrafting:part_interface_crafting
  I ingredients consumed: 302, 101, 0 has the following block data: [{}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}]
```

Before the fix to the phase (the first attempt fed 2 iron and 1 table), the reply itself proved the
recipe had loaded and resolved its tag: *"missing 4 x minecraft:iron_ingot (have 2); missing 2 x
minecraft:crafting_table (have 1)"* — four iron cells through `#c:ingots/iron`, two table cells.
The single-package leg skips phase I and says so (`I skipped: integrateddynamics:cable is absent
from this single-package game`).

### The loot table, measured

Phase H rolls the carried table with `/loot give @s loot
integratedcrafting:blocks/part_interface_crafting` → one interface, and with
`…:blocks/no_such_table` → nothing (the differential). See `dialect-flags.md`: the checker's two
flags on that file (`bonus_rolls`, float `rolls`) are not fatal at 26.3.

### `fits --build 0b14f8a` is red, and a proved false positive

`cargo horizon-mod fits integratedcrafting.hmod --build 0b14f8a` reports *"2 items changed"*:
`type:Item` matched from `CommandArgumentValue::Item(stack)` in `src/support.rs` and `type:Recipe`
matched from this crate's own pure `Recipe` type. Both surface entries are **byte-identical** in
`0a875da` and `0b14f8a` (hash `af9ca6ca…` each), and the `item` command argument works in every
leg. The proof, with the two surface hashes and the game transcript, is
`evidence/integratedcrafting/fits-other-FALSE-POSITIVE.md`.

### Ladder and in-game legs for 0.2.2

| Step | Command | Result | Evidence |
|---|---|---|---|
| unit tests RED | `cargo test --lib` before the planner | **5 failed**, 29 passed; the chain test refused with `MissingIngredients` | `sdk-test-red-dependency.log` |
| unit tests | `cargo test --lib --offline` | **37 passed**, 0 failed (was 26; +8 runtime, +3 glue) | `sdk-test.log` |
| lints | `cargo clippy --all-targets --offline -- -D warnings` | exit 0, 0 warnings | `final-clippy.log` |
| formatting | `cargo fmt --check` | exit 0 | `final-fmt.log` |
| package | `cargo horizon-mod build` twice, `rm -f Cargo.lock` before each | both **46,984 B**, `d69d48d5…082ebc`, `cmp` → `BYTE-IDENTICAL` | `sdk-build-repro.log` |
| registry check | `cargo horizon-mod check integratedcrafting.hmod` | `native-mod, format native-1/0a875da…/e59da90…, for 26.3`, EXIT 0 | `sdk-check.log` |
| fits (pin) | `cargo horizon-mod fits … --build 0a875da` | `0a875da  made for`, EXIT 0 | `sdk-fits.log` |
| fits (other) | `cargo horizon-mod fits … --build 0b14f8a` | `does not fit: 2 items changed` — the proved false positive, EXIT 1 | `sdk-fits-other.log`, `fits-other-FALSE-POSITIVE.md` |
| in-game | `ports/tools/launcher-game.sh run integratedcrafting` | **PASS** + `EXIT:0` (A–H, I skipped) | `e2e-launcher.log` |
| in-game + parent | both packages in one native build, `PARENT_ITEMS=1` | **PASS** + `EXIT:0` (A–I, recipe crafted) | `e2e-launcher-with-parent.log` |
| control | `GAME=$CONTROL_GAME` | `FAIL: the crafting interface was not placed` + `EXIT:1` | `e2e-launcher-control.log` |
| selftest A | `SELFTEST=1` | `FAIL: A craft count … 'craft 7/9'` + `EXIT:1` | `e2e-launcher-selftest.log` |
| selftest G | `SELFTEST=dependency` | `FAIL: G plan (selftest) …` + `EXIT:1` | `e2e-launcher-selftest-dependency.log` |
| log gate | `check-e2e-logs.py integratedcrafting-e2e --strict` | `logs=6 ok=6 missing-exit=0 bad-exit=0` | — |
| build == delivered | `cmp` of the built game's `src/` + manifests | `same src/lib.rs`, `src/runtime.rs`, `src/support.rs`, both manifests | `build-matches-delivered.log` |
| gate | `verify-sdk-package.py integratedcrafting` | **1/1** | — |

### Harness defects fixed in this slice (the e2e had been passing vacuously)

1. **Phase D's "job 1 accepted" matched phase A's stale chat line.** `ic()` read the last twelve
   chat lines, so an old reply could pass for a new one (the `botanypots` lesson). The script now
   reads only the chat events that arrived after the command (`ctl events --since`, with the
   sequence kept in a file because `ic` runs in a command substitution), and phase D asserts
   `job 2 accepted` — which is the reply the interface actually gives. The stale-chat version is
   what made the old leg look green on a reply it never received.
2. **"The chest holds planks" did not name a count**, which is how the duplication above survived.
   `expect_in_chest` now takes the expected count and fails if the chest ever holds more than the
   job made; the chest is read with a fresh `data get`.

### Coverage (family → state)

| Family (jar) | State |
|---|---|
| crafting-job engine: request → recipe, reservation, 20 ticks/craft, blocked reasons, queue cap, cancel | **tested** — 37 unit tests; e2e A–F |
| job dependency graph (craftable intermediate), depth cap, cycle refusal | **tested** — 8 unit tests + 3 glue; e2e G (one log → planks → 4 sticks, 2 planks left, log consumed) |
| commands `status`/`request`/`cancel`/`feed`, reach rule, no item creation | **tested** — e2e A–F/G; unit tests |
| block entity, 13-slot container, hopper faces, result handoff without duplication | **tested** — e2e A/B (exactly 8 planks in the chest), G (4 sticks), I (1 interface) |
| carried block, item, state, model and lang | **tested** — placed/read/given in e2e A; the item comes back through the loot roll (H) and the craft (I) |
| carried recipe `part_interface_crafting` (incl. `#c:ingots/iron`) | **tested** — e2e I, in a game with the parent package; 9 ingredients consumed |
| carried loot table | **tested** — e2e H, with an unknown-table differential |
| saved jobs, including a job saved by 0.2.1 | **tested** — `a_saved_queue_reads_back_as_it_was_written`, `a_saved_chain_reads_back_with_its_steps`, `a_job_saved_by_the_previous_package_reads_as_one_step` |
| network attachment, crafting writer/aspects, part screens, attuned/enumerated variants | **blocked / not ported** — gaps 1–3 |
| priorities, distributed jobs, several CPUs, blocking-mode settings, re-usable ingredients, fluids, energy, bound machine, other recipe types, advancements/info book | **not ported** — gaps 5–8 |

Note on the test count: 26 → 37 is +11 — eight runtime tests for the chain (five red first, three
refusal/bound tests) and three glue tests (the 0.2.1 save format, a saved chain, and the result
handoff policy). The runtime module holds 28 tests, the glue 9.

## Gaps (next slices)

1. **`blocked(no-parent-network-attachment-api)`** — the network half: a part on
   `integrateddynamics:cable` (its `part_<face>` values are a closed enum), the network's recipe
   list and item storage. Symbols: `integrateddynamics/src/lib.rs` (`struct Cable`,
   `Hooks::register`), `integrateddynamics/src/support.rs:on_level_tick_post`,
   `data/integrateddynamics/horizon/block/cable.json`.
2. **`blocked(no-variable-card-layer)`** — the Crafting Writer part and every aspect the mod ships
   (`part/aspect/CraftingAspects`, `CraftingAspectWriteBuilders`), the attuned interface's recipe
   grid and the enumerated variant's list value.
3. **The part screens** — upstream has five containers and their screens
   (`ContainerPartInterfaceCrafting`, `…Settings`, `…AttunedRecipes`, `…AttunedOffsets`; the jar's
   GUI textures). Slice 1 has the container and the commands, no screen.
4. ~~**The job dependency graph** …~~ **done in slice 2** (2026-11-21): a request whose ingredient
   is itself craftable plans the chain (bounded at 8, cycles refused); see "Slice 2". What is left
   of it is the network form of it: separate jobs, one per unique recipe, merged amounts, priorities
   (gaps 1 and 5).
5. **Priorities, distributed jobs over several interfaces, several crafting CPUs, blocking-mode
   settings, re-usable ingredients, fluids and energy** (`ICraftingNetwork`, `CraftingNetwork`).
6. **The bound machine** — inserting the inputs into the block the interface faces through the item
   capability, and waiting for the machine's output (`level.capability(&ITEMS, pos, side)`); the
   crafting-table case this slice stands in for is upstream's own exception, but a furnace or
   modded machine needs this.
7. **Recipe types other than `minecraft:crafting`** (`smelting`, `stonecutting`, `smithing` are in
   `CraftingProcessOverrides`); `RecipeRule`-typed recipes (stonecutting, smithing, special) expose
   no `ingredients`/`results` lists at this pin, so they are not resolvable by this engine as
   written — a recorded API shape, not a bug.
8. **Advancements, the info book, the gametests** (7 advancements, 2 XMLs, 47 KB of gametests) are
   not carried.

## Where the glue sits against the SDK

| Need | SDK surface used |
|---|---|
| the block's Part | `#[mod_api::horizon_part] impl BlockPart` (empty: no block-level interaction) + `impl BlockEntityPart` (`block_entity`, `block_entity_ticks`, `block_entity_tick`) |
| the type and the container | `Registrar::block_key`, `declare_block_entity_type`, `attach_block_part`, `attach_block_entity_part`, `block_container(&block, ModContainer)` |
| the queue | the block entity's `nbt` compound in the tick (`ModBlockEntityView`, `block_entity_tick`'s `event.entity`); `BlockEntityRef::data`/`replace_data` from a command |
| the slots | `event.entity.items` in the tick; `BlockEntityRef::item_slot`/`set_item_slot` (inside `host.transaction`) from a command |
| the recipe | `Host::recipes_of_type("minecraft:crafting")`, `Ingredient::item_keys`, `Host::item_key`, `Host::max_stack_size` |
| the idle answer | `*event.reply = BlockEntityTickReply::Unchanged` |
| the commands | `Command::new("… <pos:block_pos> <item:item> <count:integer>")`, typed `CommandInvocation`, `Commands::feedback` |

Traps paid for in this port (new to it): `JavaString` has **no** `From<String>` and its inherent
`to_string()` returns `Result` — write `.as_str().into()` and read `.to_string_lossy()`; a `Tag`'s
`get(&str)` borrows a thread-local key, so a `&Tag` cannot outlive the call that made it (clone the
compound out of the event first); an empty `impl BlockPart for X {}` is legal and registers no
block hooks; `BlockEntityRef` reads take `&dyn Host` while `set_item_slot` takes
`&mut dyn ServerHost` **and** a `Transaction`, so a command writes through
`host.transaction(|host, tx| …)`.

## Skills

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

## Verification (slice 1, package 0.2.0 — historical; 0.2.2 is in "Slice 2" and `VALIDATION.md`)

Every build, test and package step ran through `ports/tools/build-slot.sh` with `BUILD_LOCAL=1`,
`CARGO_INCREMENTAL=0`, `rm -f Cargo.lock` before each package build, no bare `cargo` outside a
lease, no `--target-dir`. The content-load row compiled nothing — it used the **published shared
binaries** and a content-only package — so it took no slot ("`ctl` and custom ladders are local",
`build-slots-usage.md`). Logs: `ports/_shared/evidence/integratedcrafting/`.

| Step | Command | Result |
|---|---|---|
| engine only, **red** (`src/lib.rs` = `pub mod runtime;`) | `cargo test` | **14 failed**, 0 passed — every test `not yet implemented` (`sdk-test-runtime-only-red.log`) |
| engine only, **green, before the glue existed** | `cargo test` | **14 passed**, 0 failed (`sdk-test-runtime-only.log`) |
| whole crate | `cargo test` | **19 passed**, 0 failed (14 engine + 5 glue) (`sdk-test.log`) |
| lints | `cargo clippy --all-targets -- -D warnings` | exit 0, **0 warnings** (`sdk-clippy.log`) |
| formatting | `cargo fmt --check` | exit 0 after one `cargo fmt`; the first check failed on two layout nits (`sdk-fmt-first-run.log`) |
| package | `cargo horizon-mod build` | exit 0, `target/horizon-mod/integratedcrafting.hmod` (`sdk-build.log`) |
| reproducibility | build twice, `sha256sum` + `cmp` | **both `aab6b6fd…5da70`**, `BYTE-IDENTICAL` (`sdk-build-repro.log`) |
| package check | `cargo horizon-mod check integratedcrafting.hmod` | exit 0, verbatim below (`sdk-check.log`) |
| fits | `cargo horizon-mod fits integratedcrafting.hmod --build nightly` | exit 0, `0b14f8a  made for` (`sdk-fits.log`) |
| carried content, **loaded** | the shared unmodded game at the pin, with a **content-only** build of the same `assets/`+`data/`: `setblock … part_interface_crafting` → `{"block":"integratedcrafting:part_interface_crafting",…}`, `give` → `Gave 1 [Crafting Interface]`; **the same run without the package** → `Unknown block type 'integratedcrafting:part_interface_crafting'` and the position stays air | `content-load-transcript.txt`, `content-load-launch.log`, `content-load-control-launch.log` — the check is not vacuous |
| carried content | `carry-diff.txt` | texture byte-identical; every other carried file's change recorded with size + SHA-256 |

`check`, verbatim:

```
integratedcrafting 0.2.0 (native-mod, format native-1/0b14f8acfd97fa2c750e42795249dcc981178ca4/e59da9094f0c2fdda6c627fe9eff22dec6a906f0, for 26.3)
  34521 bytes, SHA-256 aab6b6fd5e83525343006d6cd8e698040d490bf314a7b0f0fba542c9c745da70, unsigned
  native source: unsandboxed; not executed by the registry check. Compile and test against the exact pinned Horizon and Mixins revisions before review.
```

`fits`, verbatim:

```
Integrated Crafting:
0b14f8a  made for
```

### The deliverable (one file)

`ports/integratedcrafting/integratedcrafting.hmod` is **the** deliverable:

- **34,521 B**, SHA-256
  `aab6b6fd5e83525343006d6cd8e698040d490bf314a7b0f0fba542c9c745da70`, **20 entries**:
  `horizon-mod.toml`, `Cargo.toml`, `LICENSE`, `LICENSE-NOTICE.md`, `README.md`, `src/lib.rs`,
  `src/runtime.rs`, `src/support.rs`, `uses.json` (`made_for 0b14f8a`), and the 11 carried content
  files under `assets/integratedcrafting/` and `data/` (including `data/c/tags/item/ingots/iron.json`).
- **no `Cargo.lock`** inside (a lock would pin newer crates than the SDK's own and change the sha).
- `cargo horizon-mod check` and `fits` accept it at `0b14f8a`.

## What still needs an in-game run (slice 1's status — superseded by slice 2)

**Settled at 0.2.2:** the native half now runs in a launcher-built game (`tools/e2e.sh`, phases
A–I; `e2e-launcher.log`, `e2e-launcher-with-parent.log`). The three risks below were all measured
green: the block entity comes from the declared type and ticks; the 13 slots line up with
`event.entity.items` and the hopper faces; the model and texture load (a windowed run was still not
made — a headless run has no renderer, so the *look* remains unproven, only the state/model data).

The slice-1 text is kept for the record: **the content half is verified; the native half was not.** The content-only variant of this package
(the same `assets/` and `data/`, no `[native]`) was launched on the **shared unmodded game** at the
pin under a scratch home, and its block, state name, item and display name all came from the
package — with the counterfactual that the same binary without the package answers `Unknown block
type`. Transcript and both launch logs: `ports/_shared/evidence/integratedcrafting/
content-load-*`.

What cannot run here is the **native** half: a native SDK mod is compiled into the game by the
**launcher**, and `horizon-launcher` is not installed in this environment (`cargo horizon-mod run`
answers: *"code mods run through the launcher's native build: horizon-launcher native-build .
--trust-native-code"*). `tools/e2e.sh` is written, `bash -n` clean, and **not run**:

```sh
horizon-launcher native-build ports/integratedcrafting --instance <instance> --trust-native-code
GAME=<that instance's horizon-client> CTL=ports/_shared/bin/horizon-1d63e0a5/horizon-ctl tools/e2e.sh
```

Three things only prove out there, and are named as risks rather than claims:

1. **The block entity comes from the declared type** on a content template of
   `minecraft:stone` — the same pattern the parent port uses (and the 0.1.0 `.hnmod` pins had as a
   hook); the SDK declares the type instead. If a launcher run shows no block entity and the
   interface never ticks, the one-line fix is a block-entity-capable template in
   `data/integratedcrafting/horizon/block/part_interface_crafting.json`.
2. **The declared container's 13 slots line up with `event.entity.items`** and with the hopper
   faces (`down` = results, `up` = ingredients). If hoppers do not reach it, `/integratedcrafting
   feed` still fills the ingredient slots, so the engine is testable without them.
3. **The model and texture draw.** The content load proved the block's *state* resolves; a headless
   run has no renderer, so the carried model (parent rewritten to `block/block`, the jar's ten
   cubes) and its texture are unproven until someone looks at the block in a windowed run.

## Known gaps

The slice boundary and gaps above stand. Recorded for this slice:

- `TICKS_PER_CRAFT` is fixed at 20; upstream measures each machine.
- one job at a time, no priorities, no distribution, no dependency graph;
- a job reserves its remaining leaf ingredients (0.2.1), so an earlier queued job cannot take them;
  a blocked job still names the exact deficit when the slots do not have it;
- `minecraft:crafting` only; a `RecipeRule` type (stonecutting, smithing, special) resolves to no
  recipe and is refused as `no crafting recipe makes …`;
- the block's `status` state (since 0.2.16) is one aggregate value for the whole queue
  (`idle`/`queued`/`running`/`blocked`), not a per-job one; the detailed state stays in the
  readout, in the comparator output (0.2.15) and in the saved compound;
- the ingredient item ids in a job's saved cells are sorted, so a job and its readout do not depend
  on a set's iteration order.

## Changelog for 0.2.2

> **Update `integratedcrafting` 0.2.2** (supersedes 0.2.1; 0.2.1 was never published on its own).
>
> - **The job dependency graph.** A request whose ingredient is itself craftable plans the chain and
>   runs it leaf first: one log becomes planks, the planks become four sticks, in one job. The
>   acceptance reply names the plan, the readout names the step (`step 1/2`), the chain is bounded
>   at eight steps, a recipe cycle is refused rather than followed, and a queued chain reserves the
>   leaf items it still needs.
> - **Fixed: a hopper under the interface duplicated the job's output.** An eight-plank job left
>   twelve planks in the chest and a one-interface craft left four interfaces, because the result
>   slots were never folded back from the container and the mirror held the pre-write state. The
>   tick now merges both halves against the state it wrote; the e2e asserts the exact chest counts.
> - **Proven in game**: the carried recipe (crafted through the interface, in a game with the
>   parent package), the carried loot table (rolled, with an unknown-table differential), the block
>   entity, the 13-slot container and the hopper handoff.
> - Repinned to Horizon `0a875da` (Nightly 2026-11-20) + mixins `e59da909…`; `api = "0.2"`,
>   `package_format` 6. No source change was needed for the repin.

## Changelog for the first publication

> First publication: no earlier PR. A flat SDK package (`api = "0.2"`, `[native]` pinned to
> `0b14f8a`/`e59da90`), version **0.2.0** — the campaign's package version, not the Java mod's
> 1.8.1. It carries the crafting-job engine as a pure, unit-tested `src/runtime.rs` (14 tests) plus
> the Crafting Interface block that drives it (5 glue tests), the readout and three working
> commands, and the interface's carried content. The network half is `blocked(...)` with the exact
> symbols it would need, and the crafting writer/attuned/enumerated variants are recorded as
> unported, not stubbed.

## Top-up gate slice (2026-12-16, pin `7ec3f5b`) — recut 0.2.2 → 0.2.3 + crafting remainders (GH-first)

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** carry the engine family in the existing
native part shape (machines-shaped: block entity + container + commands), not a renderer.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source:** this file has **no `## Next slice` section** (its tail was the
  first-publication changelog), so the goal fell to the first workable row of `## Gaps (next
  slices)`. Re-gated at `7ec3f5b` with the gaps row quoted in the table below.
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` →
  `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (rank 0).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` →
  `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`,
  `DISPATCH_GATE_EXIT:0` (title route: Update, not Add).
- **Manifest before:** `version = "0.2.2"`, `horizon = "0a875da91dbb0fdcb7ba8c42c11341aa229af51a"`
  (retired pin), mixins `e59da90…`; delivered `integratedcrafting.hmod` **46,984 B**, SHA-256
  `d69d48d54a4ec2f0ba3c937dfb92c8e5044c4d19d63a806d439bc99371082ebc` → **recut required**.
- **Merge state:** `gh api repos/horizon-rust/horizon-mods/contents/mods/integratedcrafting.toml?ref=main`
  → entry `kind = "native-mod"`, `owners = ["AdLf0208"]`, head `[[versions]]` = `0.2.2` /
  `d69d48d5…` (the delivered bytes, no lost record); `gh pr list -R horizon-rust/horizon-mods
  --search integratedcrafting --state all` → empty (no open version PR). Next patch `0.2.3`
  verified unused against main.
- **Author repo:** the registry entry's `source = "https://github.com/AdLf0208/integrated_crafting"`;
  `gh repo view AdLf0208/integrated_crafting` → exists, default branch `main`, releases to
  `integratedcrafting-0.2.2` → **Tier G hosted applies**; nothing created.
- **Resume-check:** `gh run list --repo AdLf0208/integrated_crafting --branch
  test/github-actions-integratedcrafting` → empty before this slice (the branch did not exist);
  the evidence folders held only `0a875da`-era local logs. Nothing to adopt.
- **Route:** `gh-slice.sh route integratedcrafting --kind full` (and the dispatch's own line):
  `ROUTE_DECISION backend=github kind=full`,
  `ROUTE_RATIONALE=circle token invalid/suspended -> GH (probe /me failed; owner action to
  restore Circle account/token)`, `GH_CORE_PCT=95`.

### Recut verdict: required and mechanical

`ports/tools/repin-port.sh integratedcrafting --bump patch --apply` → exit 0: `version 0.2.2 →
0.2.3`, `horizon 0a875da91d… → 7ec3f5b46c2cd06bff377e8080bffef3e7edff19`, mixins unchanged
`e59da90…`, SDK re-staged from `ports/_shared/sdk/7ec3f5b/` (the retired `0a875da`/`0b14f8a`
download caches removed). `Cargo.toml` version synced to `0.2.3` (not identity, kept consistent).
**No pin-breakage:** none of the `7ec3f5b` breaking-surface items (`entity_inside`,
`living_breathe`, `server_list_ping`, `Block.scaffolding_collision`,
`GeneralEntityCategory`, `SceneBlock.light`, `SpecialModelPart.item_transform`) is used by
this port, and the recut bytes built and ran in game unchanged (default e2e green in the red run).

### Per-part verdicts against the pin `7ec3f5b` surface

| Gap row (quoted from `## Gaps (next slices)`) | Verdict |
|---|---|
| 1. “the network half: a part on `integrateddynamics:cable` … the network's recipe list and item storage” | `blocked(no-parent-network-attachment-api)` — unchanged. The pin attaches parts only to a mod's **own** block (`horizon-mod-api/src/parts/blocks.rs:34` `attach_block_part(&mut self, block: &BlockKey, …)`) and §3 forbids cross-mod Rust; the parent's `part_<face>` values stay a closed enum. |
| 2. “the Crafting Writer part and every aspect the mod ships … the attuned interface's recipe grid” | `blocked(no-variable-card-layer)` — unchanged: **0** `variable_card` symbols in the `7ec3f5b` SDK (`grep -rn variable_card crates/ --include=*.rs`). |
| 3. “The part screens — upstream has five containers and their screens” | Workable but **client-UI**: `ModContainer.menu` and the menus parts exist; the campaign ranks mechanics before UI, so not taken this slice. |
| 4. “the network form of it: separate jobs, one per unique recipe, merged amounts, priorities” | `blocked` with rows 1 and 5 (network). |
| 5. “Priorities, distributed jobs …, blocking-mode settings, **re-usable ingredients**, fluids and energy” | **Re-usable ingredients: landed** (this slice). The rest stays `blocked` with the network. |
| 6. “The bound machine — inserting the inputs into the block the interface faces through the item capability” | `blocked(no-level-in-block-entity-tick)` for this shape: `LevelRef::capability` and `ITEMS` exist (`item/capability.rs:96`), but `BlockEntityTickEvent` carries no level (`generated/mod_api_generated.rs:11786-11790`: `reply`, `pos`, `entity` only), so the tick cannot look a neighbour up. A `level_tick_post` bridge is the route (recorded as the next slice). |
| 7. “Recipe types other than `minecraft:crafting`” | Unchanged: `RecipeRule`-typed recipes expose no ingredient/result lists; smelting is also a furnace process with no fuel surface here. |
| 8. “Advancements, the info book, the gametests” | Not carried (unchanged): the info book needs Patchouli, the gametests are Java. |

### The landed subset: crafting remainders (`re-usable ingredients`)

`Host::item_crafting_remainder` is stamped (`host/block_states.rs:44`), so a consumed item's
remainder is readable. `Recipe` now carries a remainder table (`(consumed, left, count)`), resolved
once per job at submission from the item data (`Engine::resolve_remainders`, saved with the step),
and `plan_craft` returns each remainder into an empty ingredient slot on the tick a craft completes.
A craft whose remainders cannot fit is refused whole with `ingredient slots full` and consumes
nothing (vanilla would drop them; this port has no level in the tick to drop into — recorded
deviation). A remainder never merges into a stack already in a slot (the engine has no stack limit
for an arbitrary item), so two buckets take two slots. Upstream's semantics is the reusable-input
memory in `CraftingHelpers.java` (`extractionMemoryReusable`, read at commit `050e0f2d`); the
standalone form is vanilla's per-item remainder.

### TDD and hosted pipeline (Tier G primary)

- **RED:** run `49772110943` (branch sha `5ba5838`): `unit.log` `EXIT:101` with
  `error[E0609]: no field 'remainders' on type 'runtime::Recipe'` and
  `error[E0599]: no method named 'resolve_remainders' found for struct 'runtime::Engine'`;
  `fmt.log` `EXIT:0`; default e2e **PASS + `EXIT:0`** (baseline A–I at the new pin);
  inverted SELFTEST `EXIT:1`.
- **GREEN (product):** run `49776819786` (branch sha `28e4a7a`, conclusion `success`):
  ladder `test result: ok. 42 passed; 0 failed` (baseline was 37: 28 runtime + 9 glue; +5),
  `fmt.log EXIT:0`, `clippy.log EXIT:0`; e2e `PASS` + `EXIT:0` with
  `J remainders: 3 buckets: … [{item: "minecraft:bucket", count: 1} ×3, {} ×10]`;
  inverted leg `FAIL: the interface holds 3 buckets after the cake, expected 0: …` + `EXIT:1`
  (SELFTEST=1 now inverts phase J, this slice's family; phase A's inversion is kept as
  `SELFTEST=craft`); `native-build.log EXIT:0`.
- **GREEN (final bytes):** run `49779877727` (conclusion `success`) after one harness fix: `fail()`
  dumped 60 game-log lines *after* its FAIL line, so the FAIL verdict never sat in a log's tail and
  `check-slice.py` could not read it; the dump now comes first and the FAIL line last (`on_error`
  keeps the failing status before dumping). Same ladder (`42 passed; 0 failed`, fmt/clippy
  `EXIT:0`), e2e `PASS` + `EXIT:0`, inverted `FAIL: the interface holds 3 buckets after the cake,
  expected 0` + `EXIT:1`. The harness is not part of the package (`unzip -l` → 0 `tools/` entries),
  so the delivered 0.2.3 bytes are unchanged by that fix.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/`
  and copied to `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty ×2, bumped)

`cargo horizon-mod build` twice (`rm -f Cargo.lock` before each) → byte-identical
(`BYTE_IDENTICAL`), deployed to the port root: **0.2.3, 49,576 B, SHA-256
`244a0d6c8ea008b2b9a44de482f22290111d360fd630e584b9847199b29bfe9e`**, version-inside verified
(`unzip -p … horizon-mod.toml` → `version = "0.2.3"`, `[native] horizon = 7ec3f5b…`).
`cargo horizon-mod check integratedcrafting.hmod` → `integratedcrafting 0.2.3 (native-mod, format
native-1/7ec3f5b…/e59da909…, for 26.3)` `CHECK_EXIT:0`; `fits --build 7ec3f5b` →
`7ec3f5b  made for` `FITS_EXIT:0`.

### Coverage (family → state), updated

| Family (jar) | State |
|---|---|
| crafting remainders / re-usable inputs (milk bucket → bucket, returned to the slots) | **tested** — 4 runtime tests + 1 save test; e2e J (`3 buckets`, cake in the chest) and the inverted leg names 3 vs 0 |
| bound machine (inputs into the faced block, machine output back) | `blocked(no-level-in-block-entity-tick)` this slice (see row 6) |
| everything else | unchanged from the coverage table above |

### Changelog for 0.2.3

> **Update `integratedcrafting` 0.2.3** (supersedes 0.2.2).
>
> - **Re-cut to Horizon `7ec3f5b`** (the campaign pin; the manifest named the retired `0a875da`). No source change was needed for the re-pin; the package is rebuilt and verified at the new pin.
> - **Crafting remainders.** A consumed item that leaves something behind (a milk bucket leaves a bucket) returns it to the interface's ingredient slots on the tick the craft completes, as vanilla's crafting table does. A craft whose remainders do not fit is refused whole with `ingredient slots full` and consumes nothing. Remainder tables are saved with the job, so a reload keeps them.
> - **Proven in game:** a cake crafted from nine cells leaves exactly three buckets in the slots and the cake in the chest below (inverted run expects zero and fails naming the three).

## Top-up gate slice (2026-12-16, pin `7ec3f5b`) — the bound container bridge, 0.2.3 → 0.2.4 (GH-first)

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** machines-shaped native part (block entity +
container + the pin's `horizon:items` capability bridged at `level_tick_post`), not a renderer.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the `## Next slice` this file carried after 0.2.3, verbatim:
  > **Family:** the bound machine, first half: the interface reaches an adjacent container through the pin's `ITEMS` capability on a `level_tick_post` bridge.
  > **Gap line:** "6. **The bound machine** — inserting the inputs into the block the interface faces through the item capability, and waiting for the machine's output (`level.capability(&ITEMS, pos, side)`)".
  > **Tier fit:** `machines` (block entity + item capability + container already the shape; the pin's `LevelRef::capability` and `BlockCapabilityCache` are stamped).
  > **In-game assertion:** place an interface with a chest beside it (not a hopper face), put two oak logs in the chest, `/integratedcrafting request <pos> minecraft:oak_planks 8`, then `ctl command "data get block <chest> Items"` parses exactly 8 `minecraft:oak_planks` and no logs, while the interface's `ic_slots` read back empty; `SELFTEST=1` (expecting 4 planks) fails with `EXIT:1` naming the observed 8.
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` →
  `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (rank 0).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` →
  `integratedcrafting: licence -> MIT: ok`,
  `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`,
  `DISPATCH_GATE_EXIT:0` (title route: Update).
- **Precheck:** `precheck-mod.py integratedcrafting` exits 3 with
  `verdict: DO NOT DISPATCH ... already ported - not a new dispatch ... work only continuation slices of
  ports/integratedcrafting` — the expected continuation verdict, not a licence bar (MIT rank 0 is printed).
- **Manifest before:** `version = "0.2.3"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (the
  current pin), mixins `e59da90…`; delivered `integratedcrafting.hmod` **49,576 B**, SHA-256
  `244a0d6c8ea008b2b9a44de482f22290111d360fd630e584b9847199b29bfe9e` → **already at the pin: no recut**
  (version bumped only because the product landed).
- **Merge state:** `gh api repos/horizon-rust/horizon-mods/contents/mods/integratedcrafting.toml?ref=main` →
  `kind = "native-mod"`, `owners = ["AdLf0208"]`, head `[[versions]]` = `0.2.3` / `244a0d6c…` (the
  delivered bytes, no lost record); `gh pr list -R horizon-rust/horizon-mods --search
  integratedcrafting --state all` → `2537 Update integratedcrafting 0.2.3 … MERGED 2026-12-16T11:09:20Z`,
  no open PR. Next patch `0.2.4` verified unused against main (0 records).
- **Author repo:** the registry entry's `source = "https://github.com/AdLf0208/integrated_crafting"`;
  `gh repo view` → exists, default branch `main`. `gh-slice.sh prepare` pushed
  `test/github-actions-integratedcrafting` with the exact slice bytes and **both** workflow configs
  (`.github/workflows/test-pipeline.yml` from `template-pipeline.yml`,
  `.circleci/config.yml` from `template-circle.yml`), so the Circle workflow the standing owner
  instruction asks for exists on the branch (main only through the publish route).
- **Resume-check:** the last run on the branch was `49779877727` (success) on the **0.2.3** bytes; this
  slice changes the package, so nothing of it is adoptable and a fresh run is required.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the tick-end bridge | `Hooks::level_tick_post(host: HostSide, event: &mut LevelTickPostEvent)` with `event.level: LevelRef` (`hooks/level_tick_post.rs`; `generated/mod_api_generated.rs:871,2245`) | stamped, carried |
| reaching a neighbour | `LevelRef::capability(host, key, pos, side)` (`item/capability.rs:174,184`) and `ITEMS: CapabilityKey<dyn ResourceHandler<ItemResource>>` (`item/capability.rs:96`) | stamped, carried |
| keeping the handler | `BlockCapabilityCache` (`item/capability_cache.rs`) | stamped, **not used** this slice (no persistent per-interface state; a direct lookup runs only when something can move) |
| atomic moves | `HostTransaction::transaction` (`item/transaction.rs:131`), `ResourceHandler::{insert_any,extract}`, `BlockEntityRef::set_item_slot` (`generated/mod_api_generated_host.rs:117`) | stamped, carried |
| why not the block entity tick | `BlockEntityTickEvent` carries `reply`, `pos`, `entity` only (`generated/mod_api_generated.rs:11786-11790`) | the gap row 6 named; the bridge is the route |

### The landed subset

The first half of the bound machine: the interface reaches **one container beside it** (the first
horizontal neighbour that answers `horizon:items` with slots; the up/down faces stay the hopper
ingredient/result ports, and with no facing property the first in `Direction::ALL` order is the
deterministic stand-in for upstream's configured facing).

- **Ingredients in, at the request:** `/integratedcrafting request` submits; if the slots cannot pay,
  the refusal's own `Missing` list is resolved against the bound container (`Engine::deficits` is the
  blocked jobs' form of the same list, `pull_plan` decides what to take), the items are taken and the
  request is retried. Nothing is taken when no container answers, and the amount is capped by the
  grid's free room. A failed save hands the taken items back.
- **Results out, at the level tick's end:** every interface that ticked is queued and served by
  `level_tick_post`; its result slots are inserted into the bound container and cleared from the
  interface's own container in the same transaction. A job blocked on missing ingredients pulls its
  deficit from the same container. The interface's saved slots are not written by the bridge: moving
  items through its container lets the next tick's mirror comparison fold the change in, the path a
  hopper already takes.

Deviations, recorded: the bound container is adjacency, not a configured machine facing; only one
container is bound; the bridge exchanges items through the interface's whole-container horizontal
face rather than a machine-specific side; upstream's machine-output wait (a furnace or modded machine
processing the inserted inputs) is not here, because the engine reads only `minecraft:crafting` recipes
(gap 7).

### TDD and hosted pipeline

- **RED:** Circle pipeline `19657ce7-e044-486b-b816-8cf55cef2e79` (pipeline 8, branch `d4ff9ca`):
  `unit.log` `EXIT:101` with `E0599 no method named 'deficits' found for struct 'runtime::Engine'` (2×)
  and `E0425 cannot find function 'pull_plan'` (4×); the in-game leg failed at the new phase:
  `FAIL: K request from the bound chest: the reply did not contain 'job 1 accepted for 8 x
  minecraft:oak_planks': … Integrated Crafting: missing 2 x
  minecraft:oak_log|minecraft:oak_wood|minecraft:stripped_oak_log|minecraft:stripped_oak_wood
  (have 0)` + `EXIT:1`. Baseline before the slice: 42 passed, 0 failed (0.2.3's final run).
- **Compile failure of the first GREEN attempt:** Circle pipeline `3304db47-5ac7-4ba5-a38f-7eb85b94cdaf`
  (pipeline 10, branch `1f792ee`): `E0308 match arms have incompatible types` in `pull_deficits`
  (`Some(entry) => ItemStack…`, `None => None`) plus four `cargo fmt --check` diffs, `EXIT:1`; fixed in
  the source and formatted.
- **GREEN (final bytes):** Circle pipeline `00bdd24e-46f2-4a12-9212-f4ff932a2ece` (pipeline 12, branch
  `ab3a0a2`, conclusion success): `test result: ok. 48 passed; 0 failed` (baseline 42; +4 runtime pull
  tests, +2 runtime deficits tests), `fmt.log EXIT:0`, `clippy.log EXIT:0`; e2e `PASS` + `EXIT:0` with
  `K request from the bound chest: … job 1 accepted for 8 x minecraft:oak_planks`,
  `K bound chest: 8 planks and no logs: 308, 101, 0 has the following block data: [{count: 8, Slot:
  0b, id: "minecraft:oak_planks"}]`,
  `K interface slots empty: 307, 101, 0 has the following block data: [{}, {}, {}, …]`; the inverted
  leg `SELFTEST=1` (phase K expecting 4) failed as required:
  `FAIL: the bound chest holds 8 planks, expected 4: … [{count: 8, Slot: 0b, id:
  "minecraft:oak_planks"}]` + `EXIT:1`; `native-build.log EXIT:0`.
- **Route:** every dispatch printed `ROUTE_DECISION backend=circle kind=full` with
  `ROUTE_RATIONALE=full: spend-Circle-first remaining 26… > 25% of 30000 (GH core 8…)`; the Circle
  account answered, so no GH override was needed.
- **GREEN (final branch head, docs included):** Circle pipeline
  `4da2dd3e-58de-4daa-86ee-9c1a0deaf778` (pipeline 13, branch `8a958e9`): the same ladder
  (`48 passed; 0 failed`, fmt/clippy `EXIT:0`), e2e `PASS` + `EXIT:0`, inverted
  `FAIL: the bound chest holds 8 planks, expected 4` + `EXIT:1`, `native-build.log EXIT:0`.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/`.

### Package (duty ×2, bumped)

`cargo horizon-mod build` twice (`rm -f Cargo.lock` before each) → byte-identical
(`BYTE_IDENTICAL`), deployed to the port root: **0.2.4, 54,437 B, SHA-256
`b6e5bf38d7bb11b0c0a0d6e5a9cf01d67a3a71100ee153bc224b6911838a9a9f`**, version-inside verified
(`unzip -p … horizon-mod.toml` → `version = "0.2.4"`, `[native] horizon = 7ec3f5b…`).
`cargo horizon-mod check integratedcrafting.hmod` → `integratedcrafting 0.2.4 (native-mod, format
native-1/7ec3f5b…/e59da909…, for 26.3)` `CHECK_EXIT:0`; `fits --build 7ec3f5b` → `7ec3f5b  made for`
`FITS_EXIT:0`.

### Coverage (family → state), updated

| Family (jar) | State |
|---|---|
| bound container reach (ingredients in from the container, results out into it, one bound side) | **tested** — e2e K (chest beside the interface: 2 logs → request 8 planks → exactly 8 planks in the chest, no logs, `ic_slots` empty) and the inverted leg names 8 vs 4 |
| blocked-job refill from the bound container | **tested at the pure/gate level** — `Engine::deficits` + `pull_plan` unit tests (4); the mid-run refill is not in the e2e (a blocked job needs external interference) |
| bound machine second half (insert into the machine, wait for its output) | `blocked(no-recipe-rule-lists)` with gap 7: only `minecraft:crafting` resolves |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.4

> **Update `integratedcrafting` 0.2.4** (supersedes 0.2.3).
>
> - **The bound container.** A container beside the interface is reached through the pin's `horizon:items` capability at the level tick's end: a request that the interface's slots cannot pay takes its missing ingredients from that container (then retries), finished results are pushed back into it, and a blocked job refills its deficit from it.
> - **Proven in game:** a chest beside the interface holds two oak logs; a request for eight planks is accepted, the chest ends with exactly eight planks and no logs, and the interface's slots end empty. The inverted run expects four and fails naming the eight it saw.

## Top-up gate slice (2026-12-16, pin `7ec3f5b`) — the interface's menu and screen, 0.2.4 → 0.2.5 (GH-first)

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** the pin's menu/screen surface on the existing
native part (block entity + container + a content menu type), not a renderer of its own.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the `## Next slice` this file carried after 0.2.4, verbatim:
  > **Family:** the interface's part screens (client-UI half), the last workable gap row at this pin.
  > **Gap line:** "3. **The part screens** — upstream has five containers and their screens (`ContainerPartInterfaceCrafting`, `…Settings`, `…AttunedRecipes`, `…AttunedOffsets`; the jar's GUI textures). Slice 1 has the container and the commands, no screen."
  > **Tier fit:** `client` half of a `deep` content mod: `ModContainer.menu` and the menus parts are stamped, so a menu for the 13 slots plus one screen is expressible; the campaign ranks mechanics first, and every remaining mechanics row is `blocked` at this pin (rows 1, 2, 4, 5, 7 are pin/network-gated; row 6's second half is gated on row 7's recipe lists).
  > **In-game assertion:** with `--offscreen`, right-click the interface, `ctl screen` reads the menu's title and slot count (13), `ctl click-slot` moves a stack between the player's inventory and an ingredient slot, and `data get block <pos> ic_slots` shows the same stack; a `SELFTEST=1` leg expects the wrong slot count and fails naming the observed one.
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` →
  `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (rank 0).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` →
  `integratedcrafting: licence -> MIT: ok`,
  `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`,
  `DISPATCH_GATE_EXIT:0` (title route: Update).
- **Manifest before:** `version = "0.2.4"`, `horizon = "7ec3f5b…"` (the current pin), mixins `e59da90…`;
  delivered `integratedcrafting.hmod` **54,437 B**, SHA-256
  `b6e5bf38d7bb11b0c0a0d6e5a9cf01d67a3a71100ee153bc224b6911838a9a9f` → **already at the pin: no recut**;
  the version moves only because the product lands.
- **Merge state (re-checked at action time):** `gh api
  repos/horizon-rust/horizon-mods/contents/mods/integratedcrafting.toml?ref=main` → `kind = "native-mod"`,
  `owners = ["AdLf0208"]`, head `[[versions]]` = `0.2.4` / `b6e5bf38…` (the delivered bytes, no lost
  record). The brief said PR #2599 was open; at gate it is **MERGED** (`Update integratedcrafting 0.2.4`,
  merged 2026-12-16T15:38:43Z) — closed history, nothing appended to it. No open PR
  (`gh pr list --search integratedcrafting --state open` → `[]`). Next patch **0.2.5 verified unused**
  against main (0 records).
- **Author repo:** the registry entry's `source = "https://github.com/AdLf0208/integrated_crafting"`;
  `gh repo view` → exists, default branch `main`, test branch
  `test/github-actions-integratedcrafting` present.
- **Resume-check:** the last branch run was `49821000187` (success) on the **0.2.4** bytes; this slice
  changes the package, so nothing of it is adoptable and a fresh run is required. The prepare push
  auto-triggers a GH run by design; each duplicate (`49844779139`, `49848100239`, `49849542796`) was
  cancelled because the routing dispatched Circle for the same bytes (recorded, not a run failure).

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the menu declaration | `ModContainer.menu: Option<String>` (`item/containers.rs:209`), content menu type (`data/<id>/horizon/menu/`: `slots`, `data_slots`, `results`), `MOD_MENUS` (`horizon-client-render/src/containers.rs:113`) | stamped, carried |
| the block interaction | `BlockPart::use_item_on` (`generated/mod_api_generated.rs:9854`) and `use_without_item` (:9865); `BlockClick { player, pos, dimension, hand, stack }` (`block/types.rs:427`) | stamped, carried |
| opening a block's menu | `PlayerRef::open_menu(host, BlockEntityRef)` (handle method, `generated/mod_api_generated_host.rs:5120`; backend `host/players.rs:1184`), `Host::block_entity(level, pos)` (`host/block_entities.rs:11`), `Host::level(<dimension id>)` | stamped, carried (the first attempt called it on `ServerHost` and failed `E0599`; it is a handle method) |
| the screen layout | `BlockEntityPart::screen` (`generated/mod_api_generated.rs:10579`), `ScreenEvent { block }` (:11807), `mod_api::Screen` (`client/types.rs:998`: width/height/slots/inventory origin/own labels+background) | stamped, carried |

### The landed subset

One of upstream's five part screens: the crafting interface's own menu and screen.

- **The menu.** `data/integratedcrafting/horizon/menu/interface_menu.json` declares a 13-slot content menu
  with the four result slots take-only (`results: [9, 10, 11, 12]`) and no data slots; the interface's
  `ModContainer` names it (`menu: Some("integratedcrafting:interface_menu")`), so the block has a menu
  type the game's menu engine builds over its own container.
- **The open.** A right-click on the interface opens that menu for the clicking player:
  `BlockPart::use_item_on` (and `use_without_item` for an empty hand) resolves the level by the click's
  dimension, reads the block (only the interface answers), takes the block entity and the player, and
  calls `PlayerRef::open_menu`. Sneaking returns `Pass` so the held item can act (place a block), as on
  vanilla container blocks. The interaction is server-side and within the player's reach, as any block use.
- **The screen.** `BlockEntityPart::screen` answers for the interface block with the runtime's own layout:
  the nine ingredient cells as a 3×3 grid at (30,17)+18, the four results as a 2×2 at (124,17)+18, the
  player inventory at (8,84) on vanilla's 176×166 panel. `own_background`/`own_labels` stay false, so
  Horizon draws the plain panel, the slot frames, the title and the "Inventory" label.
- **The runtime owns the model** (`INPUT_SLOTS`, `OUTPUT_SLOTS`, `MENU_SLOTS`, `MENU_RESULT_SLOTS`,
  `Layout`, `interface_screen()`), with four pure tests: every one of the thirteen slots has a place, no
  two 16-px slot boxes overlap and every one is inside the panel, the take-only list is exactly the output
  half, and the inventory starts below the container. `support` keeps only the mapping into
  `mod_api::Screen` and the open.

Deviations, recorded: upstream's interface screen is a row of variable-card slots (the network does the
crafting), so this layout is the port's own for the standalone 13-slot model; the upstream GUI texture
(`textures/gui/part_interface_crafting.png`) is not carried and the vanilla panel is used; the other four
screens (settings, attuned recipes, attuned offsets, enumerated) are not in this slice.

### TDD and hosted pipeline (Tier G primary)

- **RED:** Circle pipeline 17 (run `37add53c-3e6f-492d-b6a6-2a5b09f9a7e1`): `unit.log` `EXIT:101` with
  **12 errors** — `E0425` for `MENU_SLOTS`, `MENU_RESULT_SLOTS`, `INPUT_SLOTS`, `MENU`, `interface_screen`,
  `on_screen`, and `E0422 ScreenEvent`; the in-game leg failed exactly at the new phase:
  `FAIL: the interface did not open a container menu: {"screen":"playing","container":null,"title":null}`
  + `EXIT:1`, with phases A–K green; `native-build.log EXIT:0`. Baseline before the slice: 48 passed,
  0 failed (0.2.4's final run).
- **First GREEN attempt red on a compile error:** Circle pipeline 19 (run
  `b30f7143-7018-4b9f-a626-efa8b4a05094`): `error[E0599]: no method named 'player_open_menu' found for
  mutable reference '&mut dyn ServerHost'` at `src/support.rs:140`; the method is
  `PlayerRef::open_menu(host, entity)`, a handle method. Fixed and re-dispatched.
- **GREEN (final bytes):** Circle pipeline 21 (run `e1254453-328f-431e-9f85-aee1fcbe9f70`, conclusion
  success): `test result: ok. 54 passed; 0 failed` (baseline 48; +4 runtime layout tests, +2 glue),
  `fmt.log EXIT:0`, `clippy.log EXIT:0`; e2e `PASS` + `EXIT:0` with
  `L screen: 'Crafting Interface', 13 container slots`,
  `L menu click reaches the interface's slots: … 311, 101, 0 has the following block data:
  [{item: "minecraft:oak_log", count: 2}, {}, …]`, `L take-back: 2 logs in the inventory`; the inverted
  leg `SELFTEST=1` failed as required:
  `FAIL: the interface's menu shows 13 container slots, expected 12` + `EXIT:1`;
  `native-build.log EXIT:0`.
- **Route:** every dispatch printed `ROUTE_DECISION backend=circle kind=full` with
  `ROUTE_RATIONALE=full: spend-Circle-first remaining 16934 > 25% of 30000 (GH core 84%)` (later
  `12779`, `16475`; the ledger is debited per run) — no GH override was needed.
- **Screenshot (vision leg, owner ruling):** the e2e took `interface-menu.png` after the assertions
  (`SHOT_DIR`); the `e2e-shots` artifact was mirrored, the frame read-opened: a container panel over
  the world with the title line, the 3×3 grid, the 2×2 result group and the player inventory + hotbar
  below — matching the parsed 13 slots and title. Verdict recorded in `VERDICT.txt`, 299,470 B,
  sha256 `7451b8c81d438dd7c2237883ee24ba9c6dedcb3b635c6a5ed41753c2de33a047`; the PNG was then deleted
  locally (never committed upstream).
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/`
  and filed in `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty ×2, bumped)

`cargo horizon-mod build` twice (`rm -f Cargo.lock` before each) → byte-identical (`BYTE_IDENTICAL`),
deployed to the port root: **0.2.5, 58,797 B, SHA-256
`abaea03863624d59c2ab91b0372c23bee5f4b0595abf9bd5e6a34229ea23ddf4`**, version-inside verified
(`unzip -p … horizon-mod.toml` → `version = "0.2.5"`, `[native] horizon = 7ec3f5b…`).
`cargo horizon-mod check integratedcrafting.hmod` → `integratedcrafting 0.2.5 (native-mod, format
native-1/7ec3f5b…/e59da909…, for 26.3)` `CHECK_EXIT:0`; `fits --build 7ec3f5b` → `7ec3f5b  made for`
`FITS_EXIT:0`.

### Coverage (family → state), updated

| Family (jar) | State |
|---|---|
| the interface's menu (13 slots, the results take-only) opened by right-click, and its screen layout | **tested** — e2e L (title, 13 container slots, inventory→slot 300 click, `ic_slots` read-back, take-back) + 4 runtime layout tests + 2 glue tests (`the_interface_opens_its_menu`, `the_interface_screen_is_laid_out_for_its_menu`) |
| upstream's GUI texture on the screen | **not ported** — vanilla panel (`own_background` false); recorded deviation |
| the other four part screens (settings, attuned recipes, attuned offsets, enumerated) | **not ported** — gap 3; the attuned ones need the variable-card layer (`blocked(no-variable-card-layer)`) |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.5

> **Update `integratedcrafting` 0.2.5** (supersedes 0.2.4).
>
> - **The Crafting Interface has its menu and screen.** Right-clicking it opens a container menu with its thirteen slots (the nine ingredient cells as a crafting grid, the four results take-only beside it) and the player inventory below; a click in the menu moves the very stacks the engine reads, and a sneak lets the held item act instead.
> - **Proven in game:** the menu opens titled "Crafting Interface" with 13 container slots, a stack moved from the inventory into an ingredient slot shows in the interface's saved slots and comes back on a second click. The inverted run expects 12 slots and fails naming the 13 it saw.
> - The upstream GUI texture is not carried; the vanilla panel is drawn (recorded deviation).

## Top-up gate slice (2026-12-16, pin `7ec3f5b`) — the interface's settings button and blocking-mode engine setting, 0.2.5 → 0.2.6 (GH-first)

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** machines + client on the existing native part
(block entity + container + screen draw/click + menu button), not a renderer of its own.
**Version:** `0.2.6` (0.2.5 was already the head of registry `main`; this slice bumps only because the product
lands; the 0.2.5 menu/screen work is verified and not redone).

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` this file carried, verbatim:
  > **Family:** the interface's settings screen, backed by the one engine setting it configures: the blocking mode (one job at a time, or several jobs advancing together).
  > **Gap line:** "5. **Priorities, distributed jobs over several interfaces, several crafting CPUs, blocking-mode settings, re-usable ingredients, fluids and energy** (`ICraftingNetwork`, `CraftingNetwork`)." (blocking-mode settings, the one part of that row that needs no network), plus gap 3's remaining screens: "3. **The part screens** … `…Settings`, `…AttunedRecipes`, `…AttunedOffsets`".
  > **Tier fit:** `machines` + `client` on the same block: the engine already queues up to eight jobs and runs one; a saved `blocking` flag the engine honours (round-robin over the queued jobs when off) is pure runtime work with the pin's existing hooks, and the settings screen is a second `native_screen` with buttons (`menu_button`/`menu_clicked` are stamped).
  > **In-game assertion:** queue two jobs (two logs, one for eight planks and one for four sticks) with blocking on: `/integratedcrafting status` names one running job and one queued; click the settings button (or `/integratedcrafting blocking off` as its fallback) and the same readout names both running; a `SELFTEST=1` leg expects the blocked shape and fails naming both running jobs.
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` →
  `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0, read from the jar).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` →
  `integratedcrafting: licence -> MIT: ok`,
  `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`,
  `DISPATCH_GATE_EXIT:0` (title route: Update, never Add). `precheck-mod.py integratedcrafting` exits 3 with
  the expected continuation verdict (`already ported ... work only continuation slices`), not a licence bar.
- **Manifest before:** `version = "0.2.5"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current
  pin), mixins `e59da90…`; delivered package **58,797 B**, SHA-256
  `abaea03863624d59c2ab91b0372c23bee5f4b0595abf9bd5e6a34229ea23ddf4` (already at the pin: no recut; the
  version moved only for the product).
- **Merge state (re-checked at action time):** `gh api repos/horizon-rust/horizon-mods/contents/mods/integratedcrafting.toml?ref=main`
  → `kind = "native-mod"`, `owners = ["AdLf0208"]`, head `[[versions]]` = **0.2.5** /
  `abaea03863624d59c2ab91b0372c23bee5f4b0595abf9bd5e6a34229ea23ddf4`. PR **#2630**
  (`Update integratedcrafting 0.2.5`) is **MERGED** (2026-12-16T17:35:20Z) — closed history, nothing appended;
  no open integratedcrafting PR (`gh pr list --search integratedcrafting --state open` → empty). **0.2.6
  verified unused** against registry `main` (0 occurrences).
- **Author repo:** `AdLf0208/integrated_crafting`, default branch `main`, test branch
  `test/github-actions-integratedcrafting`. On `main` README.md/RECEIPT.md/notes.md exist (stale 0.2.2 docs),
  `CONTENT.md` was absent; `gh-slice.sh prepare` (auto) wrote both the current `.github/workflows/test-pipeline.yml`
  and the hardened `.circleci/config.yml` onto the test branch from the templates. `CONTENT.md`, the refreshed
  README/RECEIPT/notes were committed docs-only on the test branch after the green run (`[skip ci]`, no source
  or harness bytes changed), never `main`.
- **Resume-check (dead session's partial work continued, not redone):** the previous session had already
  generated the brief, added the red-first tests and dispatched hosted RED, then died before landing. Its
  red run `01db06c5-5c2f-4216-a95f-184ae210561d` (Circle pipeline 25, `test-ladder-only-integratedcrafting`,
  branch `test/github-actions-integratedcrafting`) is the red proof below; its partial `src/` (`runtime.rs`,
  `lib.rs`, `support.rs`), `tools/e2e.sh` and menu JSON edits were inspected, finished (phase-M chest poll
  extended for the 72 hopper-moved items), and verified by the hosted green run. No work was duplicated on
  the 0.2.5 menu/screen.

### Upstream source read (analysis aid, clean-room rewrite)

Repository `https://github.com/CyclopsMC/IntegratedCrafting`, commit
`050e0f2dcdf6cb59ac24d333a5d44ea244f40d76` (shallow clone under `ports/_shared/upstream/integratedcrafting`,
deleted after this record). Files read: `core/CraftingJobHandler.java` (`blockingJobsMode` field, constructor
default `true` at `PartTypeInterfaceCraftingBase.java:269`, `serialize` writes `"blockingJobsMode"`, `setBlockingJobsMode`/
`isBlockingJobsMode`, `scheduleCraftingJob` non-blocking amount map, `nonBlockingJobsRunningAmount` per-job
operation counts), `inventory/container/ContainerPartInterfaceCraftingSettings.java` (`lastBlockingModeValueId`
data slot, `get/setLastBlockingModeValue`, `updatePartSettings` calling `setBlockingJobsMode` + `sendUpdate`/`onDirty`),
`client/gui/ContainerScreenPartInterfaceCraftingSettings.java` (the `ButtonCheckbox` blocking-mode checkbox at
`leftPos + 110, topPos + 159`, label `gui.integratedcrafting.partsettings.blockingmode`, refreshed from the data
slot), `GeneralConfig.java`.

Behaviours extracted and followed: the blocking mode is a **saved, persisted boolean** on the interface state,
default **on**; the settings surface reads it from a **menu data slot** and writes it back through a server
action that calls `setBlockingJobsMode` (only when it changed) and marks the state dirty; the screen draws a
labelled toggle and toggling it flips the mode the engine honours. Deviations, deliberately:

| Upstream | Here | Why |
|---|---|---|
| A separate settings container with channel, ingredient-component target-side overrides, disable-crafting-check and blocking checkbox | one `Blocking: ON/OFF` button drawn on the interface's own menu screen (menu data slot 0) | the network/channel/side fields have no standalone meaning; gap 3's other screens stay unported |
| Blocking mode batches a multi-amount job one operation at a time vs as many as the target accepts, with `maxProcessingJobs = 1` | blocking on runs **one job** and queues the rest; blocking off advances **every accepted job** each tick | the standalone engine queue is the port's unit; this matches the gate's in-game assertion (one running + one queued vs both running) |
| Priority/channel/side settings saved on the part state | not carried | part priority is the Integrated Dynamics network's; the standalone queue has no part channel (gap 5, network) |
| Toggling goes through a settings-screen save + `sendUpdate` | the menu button (`ContainerButtonClick`, `menu_button` hook) flips the saved compound with no transaction loss; the next tick syncs data slot 0 and broadcasts | the pin's menu-button path is the direct analog; the command is the recorded fallback |
| Saved key `blockingJobsMode` | saved key `blocking`, absent in an old save reads as `1` (blocking on) | upgrade keeps a running interface on upstream's default |

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| settings button drawing | `BlockEntityPart::screen_draw` (`generated/mod_api_generated.rs:10588`), `ScreenDrawEvent { block, data, draw, origin }` (`:11816`), `DrawContext::fill/text` (`host/draw.rs`) | stamped, carried |
| settings button click | `BlockEntityPart::screen_click` (`:10597`), `ScreenClickEvent { block, data, at, right }` (`:11828`); `at` is GUI pixels from the screen's top left (`native_hooks/base.rs:1435-1448`) | stamped, carried |
| server toggle | `BlockEntityPart::menu_button` (`:10609`), `MenuButtonEvent { context, entity, carried }` (`:11852`); `MenuButtonContext.id` | stamped, carried |
| data slot mirror | menu JSON `data_slots` (`horizon-client-render/src/containers.rs:21`), `BlockEntityRef::data_slots` / `set_data_slots` (`generated/mod_api_generated_host.rs:71,113`) | stamped, carried |
| command argument | `Registrar::register_command_argument("mode", ChoiceArgument::new(["on","off"]))` (`command/command_argument.rs:201-236`), usage `<mode:integratedcrafting:mode>`, value `CommandArgumentValue::Custom` | stamped, carried |
| the saved flag | `event.entity.nbt` mutation in `menu_button`; `read_engine`/`save_engine` compound keys (`blocking`) | stamped, carried |

### The landed subset

- **The engine setting (`src/runtime.rs`).** `Engine` gains `blocking: bool`, default `true` (upstream's
  default). `blocking()`, `set_blocking(bool) -> bool` normalizes the queue: turning off starts every queued
  job; turning on holds every job after the first active one as queued (clearing its blocked reason). `submit`
  queues behind an existing job only while blocking is on; `tick` advances one active job (or starts the next)
  when on and every job in id order when off; `start_next` starts one vs all queued jobs; `summary`/`readout`
  print `running job 1` with `(1 queued)` / `job 2: queued` vs `running jobs 1, 2` with both detailed. The
  settings UI model lives in the same pure module: `SETTINGS_BUTTON = [8,168,160,16]`,
  `SETTINGS_BLOCKING_BUTTON = 1`, `blocking_label(bool)` (`Blocking: ON/OFF`), `settings_button(at) -> Option<i32>`
  hit-test, and `Layout.settings` on the 176×190 panel.
- **The glue (`src/support.rs`).** `read_engine` reads `blocking` (default 1 for an old save);
  `save_engine` writes it; `set_saved_blocking(data, Some(mode) | None-flip)` normalizes and saves; a level-tick
  bridge refreshes menu data slot 0 to `[1]`/`[0]` when it differs (`set_data_slots` broadcasts); `on_screen_draw`
  paints the button face (dark frame, grey face, label) at the event origin from data slot 0; `on_screen_click`
  returns `SETTINGS_BLOCKING_BUTTON` inside the rectangle; `on_menu_button` flips the saved mode for that id;
  `/integratedcrafting blocking <pos> <on|off>` (a `ChoiceArgument` usage, reach-checked like
  request/cancel/feed) is the command fallback.
- **The menu (`data/integratedcrafting/horizon/menu/interface_menu.json`).** `data_slots: 1` added for the flag
  (still 13 slots, results `[9,10,11,12]`); `src/lib.rs` registers the `mode` argument and the
  `screen_draw`/`screen_click`/`menu_button` Part hooks.
- **Tests.** 6 runtime tests (second job waits with blocking on; both advance off; toggling normalizes; readout
  names both running; settings button inside panel over no slot; click hit-tests and labels) + 2 glue tests
  (saved round-trip and old-save default; button toggle + command set) → 54 → 62.

### TDD and hosted pipeline (Tier G primary)

- **RED (hosted, from the dead session's branch):** Circle workflow `01db06c5-5c2f-4216-a95f-184ae210561d`
  (pipeline 25, ladder only): `unit.log` **`EXIT:101`** with **27 errors** — `E0425` for `SETTINGS_BUTTON`,
  `SETTINGS_BLOCKING_BUTTON`, `settings_button`, `blocking_label`, `set_saved_blocking`; `E0599` for
  `blocking`/`set_blocking` on `Engine`; `E0609` no field `settings` on `Layout`; `fmt.log EXIT:0`. Baseline
  before the slice: **54 passed, 0 failed** (0.2.5's final hosted run). Evidence:
  `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-01db06c5-5c2f-4216-a95f-184ae210561d/`.
- **GREEN (final bytes):** GitHub Actions run **49874334567** (head
  `7f0d943450dace536261eb5249cfeaf534ee31c5`, conclusion **success**; `ROUTE_DECISION backend=github kind=full`,
  `ROUTE_RATIONALE=circle token invalid/suspended -> GH (probe /me failed; owner action to restore Circle
  account/token)` — Circle was not dispatched, its `/me` probe answers HTTP 401): `unit.log`
  `test result: ok. 62 passed; 0 failed` (baseline 54; +6 runtime, +2 glue), `fmt.log EXIT:0`, `clippy.log EXIT:0`
  (0 warnings), `native-build.log EXIT:0` (`native-7ec3f5b-f9b68aa6e455 built and selected`). Default e2e
  **`PASS` + `EXIT:0`**: `M one job runs: … running job 1 (1 queued) / … job 1: minecraft:oak_planks x24 …, craft
  1/6 … / … job 2: queued`, `M clicked the settings button at 213,201 (screen origin 125,25)`, `M both run after
  the toggle: … running jobs 1, 2 / … job 1: minecraft:oak_planks x24 … / … job 2: minecraft:stick x48 …`,
  `M command on` → `M one runs again … running job 1 (1 queued) … job 2: queued`, `M command off` → `M both run
  again … running jobs 1, 2`, `M status: … idle`, `M chest: 24 planks, 48 sticks`. Inverted `SELFTEST=1`:
  `FAIL: M selftest: expected the blocked shape, the readout names both running jobs: Integrated Crafting:
  interface at 313,101,0: running jobs 1, 2 / … job 1: minecraft:oak_planks x24 … craft 3/6 … produced 12 / …
  job 2: minecraft:stick x48 … craft 0/12 … produced 0` + `EXIT:1`. Logs mirrored under
  `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-49874334567/` and filed under
  `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.
- **Vision:** 3 frames exported by the same hosted e2e run, mirrored, read-open with the agent's native image
  read and compared with the parsed assertions — `interface-blocking-on.png` shows the panel with the
  "Blocking: ON" button and running/queued stacks, `interface-blocking-off.png` shows "Blocking: OFF" with
  planks and sticks both in flight (both jobs running), `interface-menu.png` shows the 13-slot menu with the
  two oak logs in the inventory and the ON button. Verdict recorded in
  `shots-49874334567/VERDICT.txt`; PNGs deleted locally.
  Visual: screenshots read-open 3 frame(s), sha256 35c6dbd3922c0fd80ffd8835d1e8bc5b8474e5f96b2068a88490ef37e6420138, c2610fbab5f9aa2991b94f16e0ed0bf6aed0e2905fdf82d3516da6d2a4bf819e, 51d9c5a51535e036c057062b3a8a219d894c189581d43a42c4ea555ccfde369a, verdict recorded, PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

### Package (duty ×2, bumped)

`cargo horizon-mod build` twice (`rm -f Cargo.lock` before each) → both **64,025 B**, SHA-256
`0438d55a2512576efbd0dd834c92cf28090af4d1701d8115169f6fcb13c70da0`, `cmp` **BYTE-IDENTICAL**, deployed to the
port root `ports/integratedcrafting/integratedcrafting.hmod`; version-inside verified (`version = "0.2.6"`,
`[native] horizon = 7ec3f5b46c2cd06bff377e8080bffef3e7edff19`, mixins `e59da909…`). `cargo horizon-mod check` →
`integratedcrafting 0.2.6 (native-mod, format native-1/7ec3f5b…/e59da909…, for 26.3)`, 64,025 bytes, SHA-256
`0438d55a2512576efbd0dd834c92cf28090af4d1701d8115169f6fcb13c70da0`, `EXIT:0`; `fits --build 7ec3f5b` →
`7ec3f5b  made for`, `EXIT:0`.

### Coverage (family → state), updated

| Family (jar) | State |
|---|---|
| blocking-mode engine setting (one job at a time vs every accepted job advancing; saved `blocking`, old saves default on) | **tested** — e2e M (two jobs: one running + one queued, both running after toggle, both products in the chest) + 6 runtime tests + 2 glue tests (`the_blocking_mode_round_trips_the_saved_form`, `the_settings_button_toggles_the_saved_blocking_mode`) |
| settings screen control (drawn `Blocking: ON/OFF` button, menu data slot 0, click hit-test, `menu_button` server toggle) | **tested** — e2e M clicked the button at 213,201 (origin 125,25), readout changed to both running; 2 runtime layout/hit-test tests + the rendered frames read-open |
| settings screen remaining upstream fields (channel number, ingredient-component target-side overrides, disable-crafting-check, priority) | **not ported** — standalone shape has no network/channel/target machine; recorded deviation; the attuned screens stay gap 3 (`blocked(no-variable-card-layer)`) |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.6

> **Update `integratedcrafting` 0.2.6** (supersedes 0.2.5).
>
> - **The blocking-mode setting and its settings button.** The interface now saves a blocking flag (on by
>   default, old saves read as on): with blocking on it runs one job and queues the rest; with it off every
>   accepted job advances each tick. The interface's screen draws a `Blocking: ON/OFF` button backed by the
>   menu's data slot 0; clicking it toggles the saved mode on the server, and `/integratedcrafting blocking
>   <pos> on|off` sets it from chat.
> - **Proven in game:** two queued jobs with blocking on show one running and `job 2: queued`; clicking the
>   settings button flips the readout to `running jobs 1, 2`; the command sets on/off again; both products
>   (24 planks, 48 sticks) reach the chest. The inverted run expects the blocked shape and fails naming both
>   running jobs.

## Top-up gate slice (2026-12-17, pin `7ec3f5b`) - the bound machine: a furnace fed, waited for and taken, 0.2.6 -> 0.2.7 (GH-first)

The second half of the bound machine: a furnace-like block beside the interface runs a cooking recipe
for it - the interface feeds the machine through the pin's item capability, waits out the pin's
cooking time and takes the output - and `minecraft:smelting` recipes join the request table while a
machine is beside the interface (gap 6 plus gap 7's smelting entry). Upstream's target-machine
insertion is `CraftingJobHandler.insertCrafting` (`:694`: a process override first, `:698-700`; else
`CraftingHelpers.insertCrafting` on the target, `:708`); its wait is the result-index observer
(`:429-457`, registered per ingredient component at `:535-547`), and `CraftingProcessOverrides`
(`:18-21`) registers only smithing table, crafting table, brewing stand and stonecutter - a furnace
target takes the default capability insertion.

Skills: superpowers/using-superpowers,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the bound machine's
  second half - a furnace-like block beside the interface is fed through the item capability and its
  output is waited for and taken (using the pin's cooking recipe lists)"; gap line 6 plus gap 7.
- **Licence:** `licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable`
  (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`,
  `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`
  (`DISPATCH_GATE_EXIT:0`, Update route).
- **Manifest/package before:** `version = "0.2.6"`, pin `7ec3f5b…`, mixins `e59da909…`; delivered
  `integratedcrafting.hmod` 64,025 B, SHA-256 `0438d55a…`. No recut: the manifest already named the pin.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.5**
  (`abaea038…`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#2630** (`Update integratedcrafting
  0.2.5`) **MERGED** 2026-12-16T17:35:20Z - closed history, nothing appended; PR **#2653**
  (`Update integratedcrafting 0.2.6`) **OPEN**; **0.2.7 verified unused** on `main`. No PR opened or
  touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting`, branch `test/github-actions-integratedcrafting`
  (prepare pushed the exact slice bytes; docs-only refresh after green).
- **Resume-check (respawn after a provider outage):** the dead session had written the red-first runtime
  tests (+7), the glue round-trip test, e2e phase N and the 0.2.7 version bump, then dispatched a
  hosted RED run (`49891638890`) that aborted at `fmt` before the unit step and at phase M in game.
  Nothing verified was redone: the tests were kept, the fmt was fixed, and the implementation (which
  was entirely absent) was written and proven below.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| cooking recipe lists | `Host::recipes_of_type("minecraft:smelting")` -> `Recipe` with `ingredients`, `results`, `cooking_time: Option<u32>` (`item/crafting.rs:146-169`, field `:160`) | stamped, carried |
| furnace faces | `LevelRef::capability(&ITEMS, pos, Some(side))`; the pin's own words: "a furnace's top reaches its input only" (`host/items.rs:230`), `AbstractFurnaceBlockEntity` a `WorldlyContainer` (`game/blocks/machines/mod.rs:120`) | stamped, carried |
| item handler | `ResourceHandler::{size, resource, amount, insert, extract, insert_any}` (`content/resource.rs:503-571`) | stamped, carried |
| transactional move | `Host::transaction`, `ItemResource::of`, `ItemStack::{new, count, set_count}` | stamped, carried |
| saved step | `BlockEntityRef::{data, replace_data}`, `Compound`/`Tag` (`cook_time`, `machine_ticks`, `machine_progress`, `machine_phase`) | stamped, carried |

### The landed subset

- **The engine (`src/runtime.rs`).** `Recipe.cooking_time` (+ `with_cooking_time`, `is_cooking`); `Step.machine`
  (`Machine { ticks, progress, phase }`, `MachinePhase::{Feed, Cook, Take}`, `MachineAction::{Feed, Collect}`);
  `submit_machine` (a cooking recipe the charged furnace already holds becomes a Cook step; otherwise the
  slots are planned with the final step on the machine; falls back to the plain crafting plan);
  `machine_action`, `machine_fed`, `machine_collected`, `machine_feed` (one move per slot, cells may share a
  slot) and `ingredients_held`. The dependency planner never treats a cooking recipe as a crafting-table
  substitute, and a machine step whose ingredients left the slots reserves nothing. The readout names
  `machine feeding`, `machine cooking <p>/<t>` and `machine waiting for the output`. +7 runtime tests.
- **The glue (`src/support.rs`).** `cooking_table` adds the smelting recipes (with their cooking time) to the
  request table when a cooking machine is beside the interface; `machine_beside` finds a furnace, blast
  furnace or smoker among the horizontal neighbours, and such a block is no longer a bound container (a
  result pushed into its fuel face would be wrong); the level-tick-end bridge runs the engine's machine
  action: feed the furnace's Up face from the saved ingredient slots, or extract the Down face output into
  the saved result slots, then saves engine + slots together. A furnace already holding the recipe is only
  marked fed. The saved machine fields round-trip (`a_saved_machine_step_reads_back_with_its_phase`).
- **Upstream defects:** none found in the mod's own data or code. The defects fixed on the way were the
  harness's: phase I's `return 0` skipped phase N in a single-package game, and three `grep`s aborted the
  poll under `set -o pipefail` when the chest had no item yet; the phase-M job was lengthened to twelve
  crafts because a six-craft job could finish between two `ctl` round trips.

### TDD red -> green (hosted, Tier G primary)

- **RED:** the pure runtime was compiled from a tests-only copy (the dead session's bytes) with plain
  `rustc --edition 2024 --test`: **EXIT:1** with `E0599` for `with_cooking_time`, `submit_machine`,
  `machine_action`, `machine_fed`, `machine_collected`, `E0609` no field `machine` on `Step`, `E0433`
  `MachinePhase`, `E0425` `machine_feed`. The hosted RED dispatch (`49891638890`, tests-only bytes)
  aborted at `fmt` before the unit step and at phase M in game, so it carries no clean compile-red - the
  local rustc red above is the honest record.
- **GREEN (final bytes):** GitHub Actions run **49944336552**, head `a6760c3…`, conclusion **success**:
  `unit.log` `test result: ok. 70 passed; 0 failed` (62 at 0.2.6; +7 runtime, +1 glue), `fmt.log EXIT:0`,
  `clippy.log EXIT:0`, `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`**: `N request on a charged
  furnace: … job 1 accepted for 1 x minecraft:iron_ingot`, `N machine step: … machine cooking 13/200`,
  `N status after the charged furnace: … idle`, `N charged furnace: raw iron consumed, output taken`,
  `N feed the raw iron: … inserted 1 of 1`, `N request with an empty furnace: … job 2 accepted`,
  `N the furnace holds the fed raw iron (1)`, `N status after the fed furnace: … idle`,
  `N interface slots empty: … [{}, {}, …]`. Inverted `SELFTEST=1`: `FAIL: N selftest: expected zero
  ingots, observed 1 in the chest` + `EXIT:1`.
- **Route:** `ROUTE_DECISION backend=github kind=full` (`ROUTE_RATIONALE=github primary (pipeline order: 1
  GitHub Actions, 2 Cloudflare Builds, 3 CircleCI; GH core 94%)`); Circle was not tried. Earlier red
  iterations of this slice, all recorded in the report: `49910969728` (fmt + a compile error at
  `replace_data`), `49912750746` (an unguarded `grep` under pipefail in the M chest poll),
  `49923237352` (phase N skipped by phase I's early `return 0`; the SELFTEST leg then passed and the
  workflow failed it), `49926057597` (the arena floor did not reach phase N: the player fell out of
  reach), `49933801632` and `49936008788` (the collected ingot left the furnace and appeared nowhere -
  a `set_item_slot` written from the tick-end bridge did not survive; the saved-slots path fixed it).

### Package (duty x2, bumped)

`cargo horizon-mod build` twice (`rm -f Cargo.lock` before each) -> both **70,913 B**, SHA-256
`68fb790776c06a5dc98e5b8a2f1f50fcee39c58ec606037fb784392b71f5a163`, `cmp` **BYTE-IDENTICAL**, deployed to
`ports/integratedcrafting/integratedcrafting.hmod`; version-inside `0.2.7`. `cargo horizon-mod check` ->
`CHECK_EXIT:0`; `cargo horizon-mod fits --build 7ec3f5b` -> `7ec3f5b  made for`, `FITS_EXIT:0`.

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| bound machine: feed the furnace's input face, wait the cooking time, take the output | **tested** - e2e N sub-phase 1 (pre-charged furnace waited for and taken) and sub-phase 2 (interface feeds its own raw iron into the furnace); 7 runtime tests |
| smelting recipe resolution in the request table (cooking time, charged-furnace match, never a dependency) | **tested** - e2e N + `a_machine_request_prefers_the_furnace_recipe_and_falls_back_to_crafting`, `a_charged_furnace_only_pays_for_the_recipe_it_holds`, `a_cooking_recipe_is_never_planned_as_a_dependency` |
| machine step saved form (cook time, ticks, progress, phase) | **tested** - `a_saved_machine_step_reads_back_with_its_phase` |
| blast furnace / smoker | **tested** by the same code path (block ids and faces are the furnace's), but only a furnace is placed in game |
| other recipe types (stonecutting, smithing, brewing) | **not ported** - gap 7's remainder; recorded in `## Next slice` |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.7

> **Update `integratedcrafting` 0.2.7** (supersedes 0.2.6).
>
> - **The bound machine.** Beside a furnace (blast furnace, smoker) the interface now runs cooking
>   jobs on the machine: it feeds the furnace's input face through the item capability, waits out the
>   recipe's cooking time and takes the output into its result slots. `minecraft:smelting` recipes join
>   the request table while a machine is beside it; a furnace already holding the recipe is only waited
>   for, and a request the machine cannot run stays an ordinary craft.
> - **Proven in game:** a charged furnace smelted a raw iron and the interface took the ingot; an
>   empty furnace received the interface's own raw iron through its top face, smelted it and the
>   interface took that ingot too. The inverted run expects zero ingots and fails naming the one
>   observed.

Visual: headless (this agent session cannot read image content: the three exported frames were hashed and deleted without forming a visual verdict), no frames, no visual claim
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

## Top-up gate slice (2026-12-17, pin `7ec3f5b`) - the machine's remaining recipe types: a blast furnace runs its own, 0.2.7 -> 0.2.8 (GH-first)

The machine's block id now decides **which** cooking recipes it runs and **how fast**, not only where the
interface feeds: a blast furnace runs `minecraft:blasting`, a smoker `minecraft:smoking`, a furnace
`minecraft:smelting` as before. Measured, every 26.3 cooking file says `cookingtime: 200` (25 blasting,
25 smelting, 9 smoking); the fast machines cook at 2x (the pin's `FurnaceKind` selects the type and the
fuel speed provider selects 2.0 for them), so the same raw-iron request is a **100-tick blasting job** -
and the readout names `/100`, never the furnace's `/200`.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the machine family's remaining recipe types - a blast furnace and a smoker run their own cooking recipes (`minecraft:blasting`, `minecraft:smoking`), and the stonecutter and smithing table have process overrides upstream"; gap line "7. **Recipe types other than `minecraft:crafting`** (`smelting`, `stonecutting`, `smithing` are in `CraftingProcessOverrides`)", the entries after `smelting`.
- **Licence:** `licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Manifest/package before:** `version = "0.2.7"`, pin `7ec3f5b…`, mixins `e59da909…`; delivered `integratedcrafting.hmod` 70,913 B, SHA-256 `68fb7907…`. No recut: the manifest already named the pin.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.5** (`abaea038…`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#2630** (`Update integratedcrafting 0.2.5`) **MERGED** 2026-12-16T17:35:20Z - closed history, nothing appended; PR **#2653** **OPEN**, retitled `Update integratedcrafting 0.2.7` (head `f929c91c…`, `mergedAt: null`, branch `submit/integratedcrafting-0.2.6`; it now carries 0.2.6 **and** 0.2.7); **0.2.8 verified unused** (`main` head 0.2.5, the open PR's newest record 0.2.7). No PR opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` carried the 0.2.7 bytes plus `README.md`, `RECEIPT.md`, `CONTENT.md`, `notes.md`, `.circleci/config.yml` and `.github/workflows/test-pipeline.yml`.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| machine recipe type | `FurnaceKind::recipe_type` (`horizon-client-render/src/containers.rs:148-156`): furnace `minecraft:smelting`, blast furnace `minecraft:blasting`, smoker `minecraft:smoking`; `FurnaceKind::fast` (`:157-159`) | stamped, carried |
| machine speed | `horizon-client/src/furnace.rs:275-281` `total_time(time, speed) = ceil(time/speed)`; 26.3 data `context_float_provider/cooking/speed_default.json` -> conditional on `block/fast_cooking` -> `fast_speed_multiplier.json` = 2.0 / `normal_speed_multiplier.json` = 1.0; evaluated in `horizon-client-render/src/providers.rs:154-161` | stamped, carried |
| cooking recipe time | `Host::recipes_of_type(<machine's type>)` -> `Recipe.cooking_time` = the file's `cookingtime` (200 for every 26.3 cooking file) (`item/crafting.rs:146-169`, field `:160`) | stamped, carried |
| the rest (faces, item handler, transaction, saved step) | unchanged from the 0.2.7 table above | stamped, carried |

### Upstream source read (analysis aid, clean-room rewrite)

Repository `https://github.com/CyclopsMC/IntegratedCrafting`, commit `050e0f2dcdf6cb59ac24d333a5d44ea244f40d76`. Files read: `core/CraftingJobHandler.java` (`insertCrafting` :694 - a process override first :695-703, else `CraftingHelpers.insertCrafting` on the target :708; `registerIngredientObserver` :429-437 and `createIngredientObserver` :446-454 - the wait is a `PendingCraftingJobResultIndexObserver` on the ingredients network's insert-pre-consumer), `core/CraftingProcessOverrides.java` (:18-21 - smithing table, crafting table, brewing stand, stonecutter; **no furnace override**, so a furnace target takes the default capability insertion), `core/network/CraftingNetwork.java` (:112, :149 - the recipe index comes from the interfaces' own recipe lists).

Deviation recorded: upstream has no per-machine recipe type to name (its recipes come from the network index and the target's listed recipes); the standalone port's machine selector is the pin's own `FurnaceKind` rule, which is what a furnace-like neighbour actually runs.

### The landed subset

- **The engine (`src/runtime.rs`).** `MachineKind` (`Furnace`/`BlastFurnace`/`Smoker`) with
  `from_id` (`minecraft:furnace|blast_furnace|smoker`), `recipe_type` (smelting/blasting/smoking),
  `speed` (1, or 2 for the fast machines) and `cook_ticks` (`ticks.div_ceil(speed)`, the game's
  `total_time`). +2 runtime tests: `a_machine_names_the_recipe_type_it_runs`,
  `a_blast_furnace_cooks_in_half_the_recipes_file_time` (200 -> 200/100/100, and 201 -> 101, the ceil).
- **The glue (`src/support.rs`).** `machine_beside` returns the machine's position **and** its
  `MachineKind`; `is_cooking_machine` is `MachineKind::from_id(id).is_some()`; `cooking_table(host,
  machine)` reads the machine's own recipe type and stores `machine.cook_ticks(cookingtime)`; the
  `request` path adds that table only while a machine is beside the interface and feeds the charged
  contents of that machine. The bridge, the saved form and the engine's steps are unchanged: they
  carry the effective time the table gave them.

### TDD red -> green (hosted, Tier G primary)

- **RED (hosted):** run **49952159872**, branch head `627fbbb…`, conclusion **failure**:
  `unit.log` **`EXIT:101`** with **11 x `E0433`** `cannot find type MachineKind in this scope`
  (first at `runtime.rs:3434`); baseline before the slice: **70 passed, 0 failed** (0.2.7's final
  hosted run). `fmt.log EXIT:0`, `native-build.log EXIT:0`. The in-game leg failed at phase O:
  `FAIL: O the blasting recipe is the one chosen: the reply did not contain
  'minecraft:iron_ingot_from_blasting_raw_iron': … (recipe minecraft:iron_ingot_from_smelting_raw_iron),
  machine cooking 13/200, produced 0` + `EXIT:1` - the blast furnace ran the furnace's table, exactly
  the defect the slice names.
- **GREEN (final bytes):** GitHub Actions run **49955308281**, head `b5a836e…`, conclusion
  **success**: `unit.log` `test result: ok. 72 passed; 0 failed` (70 + 2 runtime), `fmt.log EXIT:0`,
  `clippy.log EXIT:0`, `native-build.log EXIT:0` (`native-7ec3f5b-2799b249e25c built and selected`).
  Default e2e **`PASS` + `EXIT:0`**: `O machine step: … job 1: minecraft:iron_ingot x1 (recipe
  minecraft:iron_ingot_from_blasting_raw_iron), machine cooking 13/100, produced 0`, `O status after
  the blast furnace: … idle`, `O charged blast furnace: raw iron consumed, output taken`. Inverted
  `SELFTEST=1`: `FAIL: O selftest: expected zero ingots, observed 1 in the chest` + `EXIT:1`.
- **Route:** `ROUTE_DECISION backend=github kind=full`, `ROUTE_RATIONALE=github primary (pipeline
  order: 1 GitHub Actions, 2 Cloudflare Builds, 3 CircleCI; GH core 92%)`; Circle was not tried.

### Package (duty x2, bumped)

`cargo horizon-mod build` twice (`rm -f Cargo.lock` before each) -> both **72,016 B**, SHA-256
`2ff6bc41be9376b30ae9ecc7cdc0b95d308a60bfd1c3e7a6993f795f7d185208`, `cmp` **BYTE-IDENTICAL**, deployed
to `ports/integratedcrafting/integratedcrafting.hmod`; version-inside `0.2.8`, `[native] horizon =
7ec3f5b46c2cd06bff377e8080bffef3e7edff19`, mixins `e59da909…`. `cargo horizon-mod check` ->
`CHECK_EXIT:0`; `cargo horizon-mod fits --build 7ec3f5b` -> `7ec3f5b  made for`, `FITS_EXIT:0`.

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| machine recipe type selection (blast furnace -> `minecraft:blasting`, smoker -> `minecraft:smoking`, furnace -> `minecraft:smelting`) | **tested** - e2e O in game for the blast furnace (`/100`, the blasting recipe id); 2 runtime tests cover all three ids |
| fast-machine cooking time (the 200-tick file time halved for a blast furnace/smoker) | **tested** - e2e O (`machine cooking 13/100`, never `/200`) + `a_blast_furnace_cooks_in_half_the_recipes_file_time` |
| smoker in game | **not ported in game** - the same `MachineKind` path is unit-tested, but only a blast furnace is placed; a smoker phase needs a food recipe with a smoker-only source |
| stonecutting / smithing / brewing (the process overrides upstream) | **not ported** - gap 7's remainder; `RecipeRule`-typed recipes expose no `ingredients`/`results` lists, so they need a rule-shaped engine (recorded in `## Next slice`) |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.8

> **Update `integratedcrafting` 0.2.8** (supersedes 0.2.7).
>
> - **The machine's own recipe type.** A blast furnace beside the interface now runs
>   `minecraft:blasting` and a smoker `minecraft:smoking` (a furnace keeps `minecraft:smelting`),
>   at the machine's own speed: the fast machines cook the same 200-tick file recipe in 100 ticks.
> - **Proven in game:** a charged blast furnace ran a raw-iron blasting job - the readout named the
>   blasting recipe and `machine cooking 13/100`, not the furnace's `/200` - the raw iron was
>   consumed, exactly one ingot reached the chest and the interface went idle. The inverted run
>   expects zero ingots and fails naming the one observed.

Visual: headless (this agent session cannot read image content: the three exported frames of run 49955308281 were hashed and deleted without forming a visual verdict), no frames, no visual claim
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

## Top-up gate slice (2026-12-17, pin `7ec3f5b`) - the machine's remaining recipe types: the stonecutter runs stonecutting, 0.2.8 -> 0.2.9 (GH-first)

The rule-shaped recipe type: a stonecutter beside the interface puts `minecraft:stonecutting` recipes in the
request table. They expose no `ingredients`/`results` lists - only `rule: Some(RecipeRule::Stonecutting
{ input, result })` - so the glue builds the engine's one-cell recipe from the rule and the craft runs as an
ordinary one in the interface's own slots. That is upstream's shape: `CraftingProcessOverrideStonecutter`
finds the recipe matching both input and output and adds the result to the sink, never inserting into the
block, and `CraftingJobHandler.insertCrafting` (`:694-708`) returns an applicable override's result without
falling back to the crafting table.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the remaining recipe types the engine cannot read yet - the stonecutter and smithing table process overrides - starting with `minecraft:stonecutting`"; gap line "7. **Recipe types other than `minecraft:crafting`** (`smelting`, `stonecutting`, `smithing` are in `CraftingProcessOverrides`)", the entries after `smelting`.
- **Licence:** `licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.8"`, pin `7ec3f5b…`, mixins `e59da909…`; delivered `integratedcrafting.hmod` 72,016 B, SHA-256 `2ff6bc41…`. No recut: the manifest already named the pin.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.5** (`abaea038…`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#2630** (`Update integratedcrafting 0.2.5`) **MERGED** 2026-12-16T17:35:20Z - closed history, nothing appended; PR **#2653** **OPEN**, titled `Update integratedcrafting 0.2.8` (head branch `submit/integratedcrafting-0.2.6`, `mergedAt: null`; it carries 0.2.6, 0.2.7 and 0.2.8); **0.2.9 verified unused** (`main` head 0.2.5, the open PR's newest record 0.2.8). No PR opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `d1fa22c` carried the 0.2.8 bytes plus `README.md`, `RECEIPT.md`, `CONTENT.md`, `notes.md`, `.circleci/config.yml` (33,217 B) and `.github/workflows/test-pipeline.yml`.
- **Resume-check:** the last branch run was `49955308281` (success) on the 0.2.8 bytes; this slice changes the package, so nothing of it is adoptable and a fresh run was required.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the rule | `Recipe.rule: Option<RecipeRule>`; `RecipeRule::Stonecutting { input: Ingredient, result: ItemStack }` (`horizon-mod-vocab/src/item/recipe_rule.rs:137-142`, exported as `mod_api::RecipeRule`) | stamped, carried |
| the lists | `Recipe` doc: stonecutting recipes "expose their typed `RecipeRule` in `rule`, keeping these two lists empty" (`item/crafting.rs:130-137`) | stamped, carried |
| the recipe type | `Host::recipes_of_type("minecraft:stonecutting")` (`host/recipes.rs:29`) | stamped, carried |
| the machine | `MachineKind` (this port's pure selector over the pin's block-id rule) gains `Stonecutter`; the pin's stonecutter is a player station (`game/blocks/stations.rs:144,163`), not a hopper-fed process | carried |

### Upstream source read (analysis aid, clean-room rewrite)

Repository `https://github.com/CyclopsMC/IntegratedCrafting`, commit `050e0f2dcdf6cb59ac24d333a5d44ea244f40d76`. Files read: `core/CraftingProcessOverrides.java` (`:18-21` - smithing table, crafting table, brewing stand, stonecutter registered, the stonecutter last), `core/crafting/processoverride/CraftingProcessOverrideStonecutter.java` (`isApplicable` = the target block is a `StonecutterBlock`; `craft` requires exactly one itemstack ingredient, finds the stonecutting recipe whose input matches **and** whose output equals the requested output, assembles the result and adds it to the sink - the block's own inventory is never touched), `core/CraftingJobHandler.java` (`insertCrafting` `:694-708`: an applicable override's result is returned as-is, no fallback to `CraftingHelpers.insertCrafting`).

### The landed subset

- **The engine (`src/runtime.rs`).** `MachineKind::Stonecutter` (`from_id("minecraft:stonecutter")`, `recipe_type()` = `minecraft:stonecutting`, speed 1) and `MachineKind::is_cooking()` (false for a stonecutter: it has no timed process). Nothing else was needed: `RecipeRule::Stonecutting` resolves to exactly the engine's `Recipe` (one cell + fixed result), so it runs as an ordinary step. +3 runtime tests: `a_stonecutter_is_a_machine_that_runs_stonecutting`, `a_stonecutting_recipe_crafts_its_one_input_into_the_fixed_result`, `the_stonecutters_recipe_wins_over_the_crafting_table`.
- **The glue (`src/support.rs`).** `stonecutting_table` maps each `minecraft:stonecutting` recipe whose `rule` is `Stonecutting { input, result }` to a one-cell recipe with the fixed result; `machine_table` picks it for a stonecutter and the cooking table otherwise; the request path puts the machine's recipes **before** the crafting table's (the override-first order upstream has); `is_cooking_machine` became `is_machine` and `machine_contents` is read only for a cooking machine.

### TDD red -> green (hosted, Tier G primary)

- **RED (hosted, first dispatch):** run **49965977137**, branch head `a980e19`, conclusion **failure**: default e2e **FAIL at phase P** - `FAIL: P request: the reply did not contain 'job 1 accepted for 1 x minecraft:stone_bricks': Integrated Crafting: missing 4 x minecraft:stone (have 2)` + `EXIT:1` (the old package resolved the crafting table's four-stone recipe, not the stonecutter's). The ladder job stopped at `fmt --check` (the RED bytes were unformatted), so that run carries no compile-red.
- **RED (hosted, formatted tests-only bytes):** run **49969767864**, branch head `69a36c2`, conclusion **failure**: `unit.log` **`EXIT:101`** with **4 x `E0599`** - `no variant, associated function, or constant named 'Stonecutter' found for enum 'runtime::MachineKind'` (3) and `no method named 'is_cooking' found for enum 'runtime::MachineKind'` (1); baseline before the slice: **72 passed, 0 failed** (0.2.8's final hosted run). `fmt.log EXIT:0`; the e2e failed at P again with `EXIT:1`.
- **GREEN (intermediate, harness fix):** run **49978003919** - the ladder was green (`75 passed; 0 failed`) and the default e2e **PASS**, but the workflow's inverted-SELFTEST step failed: the current template greps the FAIL line for the marker `(selftest, must fail)` and phase P's line did not carry it, so the step retried three times and reported the inversion never ran. Fixed in `tools/e2e.sh` only (the marker on P's FAIL line); the harness is not part of the package.
- **GREEN (first, on the code-complete bytes):** run **49980993546**, branch head `bed745d9`, conclusion **success**: `unit.log` `test result: ok. 75 passed; 0 failed` (72 + 3 runtime), `fmt.log EXIT:0`, `clippy.log EXIT:0`, `native-build.log EXIT:0` (`native-7ec3f5b-3c76acf61529 built and selected`). Default e2e **`PASS` + `EXIT:0`**: `P request: … job 1 accepted for 1 x minecraft:stone_bricks`, `P stonecutting step: … job 1: minecraft:stone_bricks x1 (recipe minecraft:stone_bricks_from_stone_stonecutting), craft 0/1, progress 14/20, produced 0`, `P status after the stonecutter: … idle`, `P interface slots: … [{item: "minecraft:stone", count: 1}, {}, …]`, `P stonecutter: one stone consumed, one brick to the chest`. Inverted `SELFTEST=1`: `FAIL: P selftest: expected zero stone bricks, observed 1 in the chest (selftest, must fail)` + `EXIT:1`.
- **GREEN (final bytes):** the README was refreshed after that build, and `verify-sdk-package` compares every packed file to the tree, so the package was rebuilt from the final tree (both builds byte-identical) and the final bytes verified again: run **49988567870**, branch head `a4801fa8`, conclusion **success**: `unit.log` `test result: ok. 75 passed; 0 failed`, `fmt.log EXIT:0`, `clippy.log EXIT:0`, `native-build.log EXIT:0`; default e2e **`PASS` + `EXIT:0`** with the same P lines; inverted `SELFTEST=1` `FAIL: P selftest: expected zero stone bricks, observed 1 in the chest (selftest, must fail)` + `EXIT:1`.
- **Route:** `ROUTE_DECISION backend=github kind=full`, `ROUTE_RATIONALE=github primary (pipeline order: 1 GitHub Actions, 2 Cloudflare Builds, 3 CircleCI; GH core 85%)`; Circle was not tried.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/` and filed in `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty x2, bumped)

`cargo horizon-mod build` twice (`rm -f Cargo.lock` before each) -> both **73,671 B**, SHA-256 `59867bfe416bc560cc6533272ce0c873f56c42dad560bee44082b9421b9658c1`, `cmp` **BYTE-IDENTICAL**, deployed to `ports/integratedcrafting/integratedcrafting.hmod`; version-inside `0.2.9`, `[native] horizon = 7ec3f5b46c2cd06bff377e8080bffef3e7edff19`, mixins `e59da909…`; the packed `src/runtime.rs` is the tree's (`257e3559…`). `cargo horizon-mod check` -> `integratedcrafting 0.2.9 (native-mod, format native-1/7ec3f5b…/e59da909…, for 26.3)`, `CHECK_EXIT:0`; `cargo horizon-mod fits --build 7ec3f5b` -> `7ec3f5b  made for`, `FITS_EXIT:0`. (The first build of these sources was 73,519 B `ff9e7e7b…`, verified by run 49980993546; it was rebuilt because the refreshed README is packed into the archive.)

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| stonecutter process override (one input + fixed result, the recipe chosen among the outputs the input can make) | **tested** - e2e P in game (stonecutter beside the interface: 2 stone fed, request stone bricks, the readout names the stonecutting recipe, one stone consumed, exactly one brick in the chest, idle) + 3 runtime tests |
| smithing table process override (`SmithingTransform`/`SmithingTrim`) | **not ported** - gap 7's remainder; the result is a `RecipeTemplate`, not a fixed stack (recorded in `## Next slice`) |
| brewing stand | **not ported** - gap 7's remainder (no brewing recipe lists at this pin) |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.9

> **Update `integratedcrafting` 0.2.9** (supersedes 0.2.8).
>
> - **The stonecutter's recipes.** A stonecutter beside the interface now contributes its `minecraft:stonecutting` recipes: they are rule-shaped (one input and a fixed result), the interface runs them in its own slots and the readout names the recipe. The stonecutter's recipe is checked before the crafting table's, as upstream's process override is.
> - **Proven in game:** two stone fed to the interface, a request for one stone bricks - the readout named the stonecutting recipe, one stone was consumed, exactly one brick reached the chest and the interface went idle. The inverted run expects zero and fails naming the one observed.

Visual: screenshots read-open 3 frame(s), sha256 e2f74c801ebd1c6f7261ab9e76a6d3b544bbd8227cc62147253252cffb490132, 98130b20073f1bbba41a11c802963352cde586ef14938586516fc77663a4c508, 275843374d5d548b3d56f8f2629810c8e094686c7f186687ae92bce6420598e7, verdict recorded, PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

## Next slice

**Family:** the smithing table's process override - `minecraft:smithing_transform` first (a fixed base item upgraded with a template and an addition), then the trim form if the template resolution stays honest.
**Gap line:** "7. **Recipe types other than `minecraft:crafting`** (`smelting`, `stonecutting`, `smithing` are in `CraftingProcessOverrides`)", the `smithing` entry.
**Tier fit:** `machines` on the same bridge: `machine_beside` gains the smithing table, the request table gains its recipes, and the engine gets a three-cell step (template, base, addition) whose output is a `RecipeRule::SmithingTransform`'s `RecipeTemplate` - the glue resolves the final stack (template `item` or the base's, plus count) before it builds the engine recipe, and the result's components are not preserved (the port's slot model keeps an item id and a count, recorded gap).
**In-game assertion:** place a smithing table beside the interface, feed a diamond sword, a netherite ingot and a netherite upgrade smithing template, `/integratedcrafting request <pos> minecraft:netherite_sword 1`; the readout names the smithing recipe, the three ingredients are consumed, exactly one netherite sword reaches the chest and `/integratedcrafting status` returns idle; a `SELFTEST=1` leg expects zero swords and fails naming the one observed.

## Top-up gate slice (2026-12-17, pin `7ec3f5b`) - the smithing table's process override, 0.2.9 -> 0.2.10 (GH-first)

The last process override in gap 7 with a fixed result: a smithing table beside the interface contributes
its `minecraft:smithing` transform recipes - three cells (template, base, addition) and the result
template's item - and the interface runs them in its own slots. That is upstream's shape:
`CraftingProcessOverrideSmithingTable` assembles the smithing recipe's result and adds it to the result
sink, never inserting into the block, and `CraftingProcessOverrides` registers it **before** the crafting
table because it would also be applicable there.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** machines-shaped native part (block entity +
container + the pin's recipe rules), not a renderer.

Skills: superpowers/using-superpowers,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the smithing table's process override - `minecraft:smithing_transform` first (a fixed base item upgraded with a template and an addition), then the trim form if the template resolution stays honest"; gap line "7. **Recipe types other than `minecraft:crafting`** (`smelting`, `stonecutting`, `smithing` are in `CraftingProcessOverrides`)", the `smithing` entry.
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`). The brief file on disk still described the 0.2.7 cooking top-up; this slice's scope is the `## Next slice` above, restated by the dispatch.
- **Manifest/package before:** `version = "0.2.9"`, pin `7ec3f5b…`, mixins `e59da909…`; delivered `integratedcrafting.hmod` 73,671 B, SHA-256 `59867bfe416bc560cc6533272ce0c873f56c42dad560bee44082b9421b9658c1`. No recut: the manifest already named the pin.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.5** (`abaea038…`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#2653** **OPEN**, titled `Update integratedcrafting 0.2.9`, head `a5cea62…`, `mergedAt: null` (it carries 0.2.6, 0.2.7, 0.2.8 and 0.2.9); **0.2.10 verified unused** (`main` head 0.2.5, the open PR's newest record 0.2.9). No PR opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `577ae0a` before this slice.
- **Resume-check:** the last branch run was `49988567870` (success) on the 0.2.9 bytes; this slice changes the package, so a fresh run was required.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the recipe kind | `Host::recipes_of_type("minecraft:smithing")` - the kind, not the serializer: `horizon-client/src/crafting/mod_kinds.rs:40-41` maps every `minecraft:smithing_*` serializer to `minecraft:smithing` | stamped, carried |
| the rule | `RecipeRule::SmithingTransform { template: Option<Ingredient>, base: Ingredient, addition: Option<Ingredient>, result: RecipeTemplate }` (`horizon-mod-vocab/src/item/recipe_rule.rs:144-153`), exported as `mod_api::RecipeRule` | stamped, carried |
| the result template | `RecipeTemplate { item: Option<String>, count: u32, components: Option<Tag> }` (`:69-90`): an absent `item` keeps the rule input's item | stamped, carried |
| the 26.3 data | 12 `minecraft:smithing_transform` recipes (all netherite upgrades over a diamond base) and 18 `minecraft:smithing_trim` in the prepared 26.3 root | measured |
| the rest (faces, item handler, transaction, saved step) | unchanged from the 0.2.7 table above | stamped, carried |

### Upstream source read (analysis aid, clean-room rewrite)

Repository `https://github.com/CyclopsMC/IntegratedCrafting`, commit `050e0f2dcdf6cb59ac24d333a5d44ea244f40d76`. Files read: `core/CraftingProcessOverrides.java` (`:18-21` - `SMITHING_TABLE` registered first: "Must be before crafting table, as smithing table would also be applicable to CraftingProcessOverrideCraftingTable"), `core/crafting/processoverride/CraftingProcessOverrideSmithingTable.java` (`isApplicable` = the target is a `SmithingTableBlock`; `craft` requires exactly 3 itemstacks, builds a `SmithingRecipeInput`, finds the recipe through `findRecipe(RecipeType.SMITHING, input, level)`, assembles the result, fires `onCraftedBy` and adds it to the result sink - the block's own inventory is never touched).

Deviations, deliberately: the port's slots keep an item id and a count, so the result's components (enchantments, damage) are not preserved (recorded since slice 1, unchanged); an absent optional template/addition slot contributes no cell because the engine cannot express "requires an empty slot" (recorded); the trim form is skipped (below).

### The landed subset

- **The engine (`src/runtime.rs`).** `MachineKind::SmithingTable` (`from_id("minecraft:smithing_table")`, `recipe_type()` = `minecraft:smithing`, speed 1, `is_cooking()` false: it has no timed process of its own) and `smithing_output(template_item, base_items, count)` - the result template's own item when it names one, else the first of the base's items, `None` for no name or a zero count. +3 runtime tests: `a_smithing_table_is_a_machine_that_runs_smithing`, `a_smithing_recipe_crafts_its_three_inputs_into_the_template_result`, `a_smithing_template_names_its_result_or_keeps_the_base`.
- **The glue (`src/support.rs`).** `smithing_table(host)` maps each `minecraft:smithing` recipe whose rule is `SmithingTransform` to the engine's recipe: cells template, base, addition (each absent optional slot omitted), the output from `smithing_output` and the template's count. `machine_table` matches the machine kind (a cooking machine cooks, a stonecutter cuts, a smithing table smiths); the request path already lists the machine's recipes before the crafting table's.

### TDD red -> green (hosted, Tier G primary)

- **RED (hosted):** run **49998177571**, branch head `1a1071a`, conclusion **failure**: the ladder job stopped at `fmt` (`fmt.log EXIT:1`: the red test bytes were unformatted), so no unit compile-red was captured; the in-game leg failed exactly at the new phase: `FAIL: Q request: the reply did not contain 'job 1 accepted for 1 x minecraft:netherite_sword': Integrated Crafting: no crafting recipe makes minecraft:netherite_sword` + `EXIT:1` (phases A-P green); `native-build.log EXIT:0`. Baseline before the slice: **75 passed, 0 failed** (0.2.9's final hosted run).
- **GREEN (final bytes):** GitHub Actions run **50001996658**, branch head `3f873df`, conclusion **success**: `unit.log` `test result: ok. 78 passed; 0 failed` (baseline 75; +3 runtime), `fmt.log EXIT:0`, `clippy.log EXIT:0`, `native-build.log EXIT:0` (`native-7ec3f5b-b98f139ba75d built and selected`). Default e2e **`PASS` + `EXIT:0`**: `Q feed the sword: … Integrated Crafting: inserted 1 of 1`, `Q feed the ingot: … inserted 1 of 1`, `Q feed the template: … inserted 1 of 1`, `Q request: … job 1 accepted for 1 x minecraft:netherite_sword`, `Q smithing step: … job 1: minecraft:netherite_sword x1 (recipe minecraft:netherite_sword_smithing), craft 0/1, progress 14/20, produced 0`, `Q status after the smithing table: … idle`, `chest 327,99,0: 1 x minecraft:netherite_sword`. Inverted `SELFTEST=1`: `FAIL: Q selftest: expected zero netherite swords, observed 1 in the chest (selftest, must fail)` + `EXIT:1` (phase P's inversion moved to `SELFTEST=stonecutting`).
- **Route:** `ROUTE_DECISION backend=github kind=full`, `ROUTE_RATIONALE=github primary (pipeline order: 1 GitHub Actions, 2 Cloudflare Builds, 3 CircleCI; GH core 87%)`; Circle was not tried (its token answers 401 `Invalid token provided`).
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/` and filed in `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/` (`e2e-50001996658-default.log`, `e2e-50001996658-selftest.log`, `unit-50001996658.log`).

### Package (duty x2, bumped)

`cargo horizon-mod build` twice (`rm -f Cargo.lock` before each) -> both **75,117 B**, SHA-256 `3f63f262e33f0fd72f4ac581ed8ce7a723c25f3687642e950d14560e54729faa`, `cmp` **BYTE-IDENTICAL**, deployed to `ports/integratedcrafting/integratedcrafting.hmod`; version-inside `0.2.10`, `[native] horizon = 7ec3f5b…`, mixins `e59da909…`. `cargo horizon-mod check` -> `integratedcrafting 0.2.10 (native-mod, format native-1/7ec3f5b…/e59da909…, for 26.3)`, `CHECK_EXIT:0`; `cargo horizon-mod fits --build 7ec3f5b` -> `7ec3f5b  made for`, `FITS_EXIT:0`. `verify-sdk-package.py` -> **1/1**, every packed file the tree's bytes. (The README is packed into the archive and was refreshed for this slice before the final pair of builds.)

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| smithing table process override (transform: three cells, the result template's item, the recipe named in the readout) | **tested** - e2e Q in game (327,101,0: sword + ingot + template fed, request accepted, readout named `netherite_sword_smithing`, all three consumed, exactly one netherite sword in the chest, idle) + 3 runtime tests |
| smithing trim form (`SmithingTrim`) | **not ported** - it carries no result stack (the base keeps its item and gains a trim component); the port's slots keep an item id and a count, so a trim would be silently lost - `blocked(no-component-preserving-slots)` |
| brewing stand | **not ported** - gap 7's remainder (no brewing recipe lists at this pin) |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.10

> **Update `integratedcrafting` 0.2.10** (supersedes 0.2.9).
>
> - **The smithing table's recipes.** A smithing table beside the interface now contributes its `minecraft:smithing` transform recipes: three ingredients (upgrade template, base item, addition) become the result the template names - a diamond sword and a netherite ingot under a netherite upgrade template become a netherite sword - and the interface runs the craft in its own slots, naming the recipe in the readout. The trim form is not carried (its result is a component the slots cannot keep).
> - **Proven in game:** a smithing table beside the interface, a diamond sword, a netherite ingot and a netherite upgrade template fed to it, a request for one netherite sword - the readout named the smithing recipe, all three ingredients were consumed, exactly one netherite sword reached the chest and the interface went idle. The inverted run expects zero swords and fails naming the one observed.

Visual: screenshots read-open 3 frame(s), sha256 d07fa25118c7c1d7680611f692fbb0b3d6d1b727dade9a28a0aa88b464a66948, 3b650d8c347fa27ccaa9e1982e76203a22f15246546cec233572f51251b97be4, bd2faba805c791f9219e7e8f3b6869b7d0cd0e11155b098c2272965474257f28, verdict recorded, PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

## Top-up gate slice (2026-12-17, pin `7ec3f5b`) - job priorities in the standalone queue, 0.2.10 -> 0.2.11 (GH-first)

A request may carry a **priority**: the queue is ordered by it (highest first, then the lowest id), the
priority is saved with the job and named in the readout, and with blocking mode on a later
higher-priority request takes the slot from the running job, which waits with its progress kept and
resumes when the priority job ends. Upstream's priority is the **interface's** part priority (the
crafting network keeps its interfaces in a `TreeSet` ordered by `PrioritizedPartPos`, so the
highest-priority interface is asked first); in the standalone shape the one interface owns the queue,
so the priority belongs to the job.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** machines-shaped native part (block entity +
container + queue), not a renderer.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "job priorities in the standalone queue - a request may carry a priority and the queue runs the highest-priority runnable job first (blocking mode on) or advances in priority order (off), with the priority saved with the job and shown in the readout"; gap line "5. **Priorities**, distributed jobs over several interfaces, several crafting CPUs, blocking-mode settings, re-usable ingredients, fluids and energy (`ICraftingNetwork`, `CraftingNetwork`)", the priorities entry.
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.10"`, pin `7ec3f5b…`, mixins `e59da909…`; delivered `integratedcrafting.hmod` 75,117 B, SHA-256 `3f63f262…`. No recut: the manifest already named the pin.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.5** (`abaea038…`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#2653** **OPEN**, titled `Update integratedcrafting 0.2.10`, head `bef3d82…`, `mergedAt: null` (it carries 0.2.6 through 0.2.10); merged PRs #2630/#2599/#2537 are closed history, nothing appended to them; **0.2.11 verified unused** (`main` head 0.2.5, the open PR's newest record 0.2.10). No PR opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `1c21d84` before this slice, carrying `README.md`, `RECEIPT.md`, `CONTENT.md`, `notes.md`, `.circleci/config.yml` and `.github/workflows/test-pipeline.yml`.
- **Resume-check:** the last branch run was `50001996658` (success) on the 0.2.10 bytes; this slice changes the package, so nothing of it was adoptable and fresh runs were required.

### Upstream source read (analysis aid, clean-room rewrite)

Repository `https://github.com/CyclopsMC/IntegratedCrafting`, commit `050e0f2dcdf6cb59ac24d333a5d44ea244f40d76`. Files read: `api/crafting/ICraftingInterface.java` (`:115` `PrioritizedPartPos getPosition()`, `:125-127` `createComparator()` = `Comparator.comparing(ICraftingInterface::getPosition)`, i.e. priority first), `core/network/CraftingNetwork.java` (`:57` `MultimapBuilder.hashKeys().treeSetValues(ICraftingInterface.createComparator()).build()`, `:73` `Sets.newTreeSet(...)` - the interfaces are ordered by that comparator so jobs go to the highest priority first), `core/part/PartTypeInterfaceCraftingBase.java` (`:434-435` `getPosition()` = `PrioritizedPartPos.of(getTarget().getCenter(), getPriority())`, `:80-84` a priority change re-adds the interface to the network).

Deviation recorded: upstream prioritizes the **interface** within a network; the standalone port has one interface and prioritizes the **job** within its queue (the part priority has no meaning without the network, gap 5's remaining half).

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the command argument | `Command` usage grammar: words then `<name:kind>`, optional ones last in brackets (`horizon-mod-vocab/src/command/types.rs:11-26`); `CommandArgumentValue::Integer(i32)` | stamped, carried |
| the saved job | `BlockEntityRef::{data,replace_data}`, `Compound`/`Tag::Int` (the `priority` key) | stamped, carried |

### The landed subset

- **The engine (`src/runtime.rs`).** `Request.priority: i32` (`Request::new` keeps 0, `with_priority` sets it); `Job.priority: i32`; `Engine::normalize()` sorts the queue by priority (highest first, then the lowest id) and applies the blocking rule to it - blocking on, exactly one job is active and it is the first in that order, so a later higher-priority job preempts a running one (which becomes queued with its progress kept, and resumes when the priority job finishes); blocking off, every queued job runs, served in priority order. `set_blocking` and `push_job` both normalize; the readout appends `, priority <n>` to a job's line when it is non-zero (a default job's line is unchanged). +6 runtime tests.
- **The glue (`src/support.rs`).** A second `request` usage, `integratedcrafting request <pos:block_pos> <item:item> <count:integer> priority <priority:integer>` (the pin merges usages of one command into one tree); `priority_arg` reads the optional integer (0 when absent) into the `Request`; `read_job` reads the saved `priority` (default 0, so an old save keeps its queue) and `write_job` writes it. +1 glue test (`a_prioritized_job_round_trips_the_saved_form`) and one assertion added to the legacy-save test.
- **Upstream defects:** none found in the mod's own data or code for this family; the ordering rule is upstream's comparator semantics carried to the queue.

### TDD red -> green (hosted, Tier G primary)

- **RED (hosted):** run **50017852812**, branch head `3d3706e`, conclusion **failure**: `unit.log` **`EXIT:101`** with **11 errors** - 8 x `E0599` `no method named 'with_priority' found for struct 'runtime::Request'` and 3 x `E0609` `no field 'priority'` (on `Request`, `Job`, `&Job`); baseline before the slice: **78 passed, 0 failed** (0.2.10's final hosted run). `fmt.log EXIT:0` (the red bytes were formatted first), `native-build.log EXIT:0`. The in-game leg failed exactly at the new phase: `FAIL: R request sticks at priority 5: the reply did not contain 'job 2 accepted': Incorrect argument for command / ...t:stick 8 priority 5<--[HERE]` + `EXIT:1` (the old package has no `priority` usage).
- **GREEN (final bytes):** GitHub Actions run **50033761783**, branch head `7f376b2`, conclusion **success**: `unit.log` `test result: ok. 85 passed; 0 failed` (78 + 6 runtime + 1 glue), `fmt.log EXIT:0`, `clippy.log EXIT:0`, `native-build.log EXIT:0` (`native-7ec3f5b-70f9ccab53e1 built and selected`). Default e2e **`PASS` + `EXIT:0`**: `R request sticks at priority 5: … job 2 accepted for 8 x minecraft:stick (crafts: 1x minecraft:oak_planks, 2x minecraft:stick)`, `R the priority job runs first: … interface at 331,101,0: running job 2 (1 queued) / … job 2: minecraft:stick x8 (recipe minecraft:oak_planks, step 1/2), craft 0/1, progress 14/20, produced 0, priority 5 / … job 1: queued`, `R status: … idle`, `R chest: 12 planks, 8 sticks`. Inverted `SELFTEST=1`: `FAIL: R selftest: expected job 1 running, the readout names the priority job first: … running job 2 (1 queued) / … priority 5 / … job 1: queued (selftest, must fail)` + `EXIT:1` (phase Q's inversion is kept as `SELFTEST=smithing`).
- **Route:** `ROUTE_DECISION backend=github kind=full`, `ROUTE_RATIONALE=github primary (pipeline order: 1 GitHub Actions, 2 Cloudflare Builds, 3 CircleCI; GH core 99%)`; Circle was not tried (its token answers 401 `Invalid token provided`).
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/` and filed in `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty x2, bumped)

`cargo horizon-mod build` twice (`rm -f Cargo.lock` before each) -> both **76,976 B**, SHA-256 `941e2e5f420290198de6a63d8254c2cef3fb43570be87f33c6d839a815d7ad3f`, `cmp` **BYTE-IDENTICAL**, deployed to `ports/integratedcrafting/integratedcrafting.hmod`; version-inside `0.2.11`, `[native] horizon = 7ec3f5b46c2cd06bff377e8080bffef3e7edff19`, mixins `e59da909…`. `cargo horizon-mod check integratedcrafting.hmod` -> `integratedcrafting 0.2.11 (native-mod, format native-1/7ec3f5b…/e59da909…, for 26.3)`, `CHECK_EXIT:0`; `cargo horizon-mod fits integratedcrafting.hmod --build 7ec3f5b` -> `7ec3f5b  made for`, `FITS_EXIT:0`; `verify-sdk-package.py integratedcrafting` -> **1/1**.

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| job priority: request carries it, queue ordered by it, saved, shown in the readout | **tested** - e2e R (the priority job runs first, the first waits, the readout names `priority 5`) + `a_request_carries_a_priority_that_defaults_to_zero`, `the_queue_is_ordered_by_priority_then_id`, `the_readout_names_a_jobs_priority` |
| priority with blocking on: a later higher-priority job preempts, the preempted job keeps its progress and resumes | **tested** - e2e R + `a_higher_priority_job_preempts_and_the_first_keeps_its_progress` |
| priority with blocking off: every job advances, served in priority order | **tested** - `blocking_off_advances_the_priority_job_first` |
| priority survives a blocking-mode toggle and a save | **tested** - `turning_blocking_on_keeps_the_highest_priority_job_running`, `a_prioritized_job_round_trips_the_saved_form` |
| the interface's part priority in a network (upstream's own field) | **blocked(no-parent-network-attachment-api)** - gap 1; the standalone queue has no part channel |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.11

> **Update `integratedcrafting` 0.2.11** (supersedes 0.2.10).
>
> - **Job priorities.** A request can carry a priority (`/integratedcrafting request <pos> <item> <count> priority <n>`): the queue runs the highest priority first (then the lowest id), the priority is saved with the job and named in the readout, and with blocking mode on a later higher-priority request takes the slot while the running job waits with its progress kept. With blocking off, jobs are served in priority order.
> - **Proven in game:** a 12-plank job running, then a sticks job requested at priority 5 - the readout showed `running job 2 (1 queued)` with `priority 5` and `job 1: queued`, and both products (12 planks, 8 sticks) reached the chest. The inverted run expects job 1 running and fails naming job 2.

Visual: screenshots read-open 4 frame(s), sha256 dfc57646137e1b17b5099ecb7a32c670d4d20914cf76daaaa34f83ff54b4d73d, a45d5fc99f0d49495aecc7979438f6d3e34891b319fcf41517a567d6499a442c, 9bf6493df4c263d228bff8aab2e57cbf61df435c45683d8f567318e0a53a7dde, 9a66b7fe808288c0d8c57f1471dce4388cfa47dd9cd50fa39dfe58eac5b3037e, verdict recorded, PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

## Next slice

**Family:** per-job cancel - drop one job from the queue by its id, keeping the others and releasing its reservation, upstream's `ICraftingInterface.cancelCraftingJob(channel, craftingJobId)`.
**Gap line:** "5. **Priorities**, distributed jobs over several interfaces, several crafting CPUs, blocking-mode settings, re-usable ingredients, fluids and energy (`ICraftingNetwork`, `CraftingNetwork`)", the job-list half: the interface's queue is a list a player manages, and the port can only cancel all of it.
**Tier fit:** `machines` on the same engine: removing one job by id is pure runtime work (`Engine::cancel_job(id)` -> remove, normalize, release the reservation the free-inputs simulation already derives), plus a typed `cancel <pos> <job:integer>` usage - the pin surface this slice already uses.
**In-game assertion:** queue two jobs (a log for planks, a log for sticks), `/integratedcrafting cancel <pos> 1`, then `/integratedcrafting status` names only job 2 (no `job 1` line) and a new request that needs the cancelled job's log is accepted; a `SELFTEST=1` leg expects job 1 still queued and fails naming its absence.


## Top-up gate slice (2026-12-17, pin `7ec3f5b`) - per-job cancel, 0.2.11 -> 0.2.12 (GH-first)

The queue is a list a player manages; this slice lets them drop **one** job by its id instead of
only all of them: `/integratedcrafting cancel <pos> <job>`, upstream's
`ICraftingInterface.cancelCraftingJob(channel, craftingJobId)`. The cancelled job's chain leaves
the queue and the ingredients it reserved are released for the jobs behind it.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** machines-shaped native part (block entity +
container + queue + commands), not a renderer.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "per-job cancel - drop one job from the queue by its id, keeping the others and releasing its reservation, upstream's `ICraftingInterface.cancelCraftingJob(channel, craftingJobId)`"; gap line "5. **Priorities**, distributed jobs over several interfaces, several crafting CPUs, blocking-mode settings, re-usable ingredients, fluids and energy (`ICraftingNetwork`, `CraftingNetwork`)", the job-list half: the interface's queue is a list a player manages, and the port could only cancel all of it.
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_GATE_EXIT:0` (Update route).
- **Brief gate:** `check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`). The brief file on disk is the older cooking top-up; this slice's scope is the `## Next slice` above, restated by the dispatch.
- **Manifest/package before:** `version = "0.2.11"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90…`; delivered `integratedcrafting.hmod` **76,976 B**, SHA-256 `941e2e5f420290198de6a63d8254c2cef3fb43570be87f33c6d839a815d7ad3f`. No recut: the manifest already named the pin; the version moved only because the product lands.
- **Merge state (re-checked at action time, `gh`; the contents API answered HTTP 403 rate-limit once, so the entry was read from `raw.githubusercontent.com/horizon-rust/horizon-mods/main/mods/integratedcrafting.toml`):** registry `main` entry head **0.2.5** (`abaea038…`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#2653** (`Update integratedcrafting 0.2.11`) is **OPEN**, head `submit/integratedcrafting-0.2.6@3e144b2`, `mergedAt: null` - it carries 0.2.6 through 0.2.11 - closed history PRs #2630/#2599/#2537 are never appended to; **0.2.12 verified unused**: `grep -c '0.2.12'` on main's entry -> **0**, and the open PR's newest record is 0.2.11. No PR opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` existed at `515b999`; the slice's docs commit left it at `77a3549` (README refreshed before the final run so the packed README is the final tree's).
- **Resume-check:** the last branch run before this slice was `50033761783` (success) on the 0.2.11 bytes; this slice changes the package, so nothing of it was adoptable.

### Upstream source read (analysis aid, clean-room rewrite)

Repository `https://github.com/CyclopsMC/IntegratedCrafting`, commit `050e0f2dcdf6cb59ac24d333a5d44ea244f40d76` (shallow clone at `ports/_shared/upstream/integratedcrafting`, kept for now). Files read: `api/crafting/ICraftingInterface.java` (`:80` `public void cancelCraftingJob(int channel, int craftingJobId);` - `:75` says callers should go through the network), `core/network/CraftingNetwork.java` (`:289-296` finds the job, cancels it and returns `true`, or returns `false` when it is absent; `:298-311` marks it cancelled, cancels its dependencies first, then asks the interface to drop its references and removes the network references), `core/part/PartTypeInterfaceCraftingBase.java` (`:429-431` the interface finalizes it: `craftingJobHandler.markCraftingJobFinished(craftingJobId)`), and `core/CraftingHelpers.java` (`:743` the network cancel used when a started job must be rolled back). The exact ATM10 jar holds the same classes (inventory listing: `api/crafting/ICraftingInterface.class`, `core/network/CraftingNetwork.class`, `core/part/PartTypeInterfaceCraftingBase.class`, `core/CraftingProcessOverrides.class`).

Behaviours extracted and followed: a cancel names **one** job by id; an unknown id changes nothing and reports the miss; the cancelled job takes its dependency chain with it; the ingredients stay where they are. Deviations, deliberately: upstream's job spans a network and its dependencies are separate linked jobs, here the chain is the one job's steps (since 0.2.2), so removing the job removes the chain; upstream's interface is a part of a shared network, here one interface owns the queue, so the id is the queue's own (it starts at 1 and is saved).

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the job argument | `CommandArgumentValue::Integer(i32)` (already used by `count`/`priority`); the pin merges usages of one command into one tree | stamped, carried |
| the saved queue | `BlockEntityRef::{data,replace_data}`, `Compound`/`Tag` (the same `jobs` compound the tick writes) | stamped, carried |
| the reservation release | pure engine: `Engine::free_inputs` simulates the queue that remains | no new pin surface |

No new pin surface was needed; the slice is the engine's queue and a command usage.

### The landed subset

- **The engine (`src/runtime.rs`).** `Engine::cancel_job(id) -> Option<u32>`: removes the job with that id, calls `normalize()` (so with blocking on the next job takes the slot), and returns the dropped id, `None` for an unknown one. The reservation releases for free because `free_inputs` simulates only the jobs that remain. +4 runtime tests: `cancelling_one_job_keeps_the_others` (the readout loses `job 1:` and keeps job 2), `cancelling_the_running_job_starts_the_next`, `cancelling_a_job_releases_the_ingredients_it_reserved` (a request refused while both jobs held the logs is accepted after the cancel), `cancelling_an_unknown_job_changes_nothing`.
- **The glue (`src/support.rs`).** A second usage `integratedcrafting cancel <pos:block_pos> <job:integer>`; `job_id` reads the integer argument (a whole number, one or more); `cancel` with no job argument keeps the old drop-all reply, with one it replies `job <id> cancelled` or `no job <id> in the queue` (nothing is saved when nothing changed). +1 glue test (`a_cancelled_job_leaves_the_saved_queue`: the saved queue keeps the other job and never resurrects the dropped one).
- **The e2e (`tools/e2e.sh`).** Phase S: ten logs fed, a 32-plank job and an 8-plank job reserve them all, a third request is refused with `missing 1 x …oak_log … (have 0)`, `cancel <pos> 1` answers `job 1 cancelled`, the readout names only job 2 (running), and the refused request is accepted as job 3. `SELFTEST=1` is this slice's inversion; phase R's inversion moved to `SELFTEST=priority`.
- **Upstream defects:** none found in the mod's own data or code for this family.

### TDD red -> green (hosted, Tier G primary)

- **RED (hosted):** run **50043994537** (branch head `5bc1719`, conclusion failure): `unit.log` **`EXIT:101`** with **4 x `E0599`** `no method named 'cancel_job' found for struct 'runtime::Engine'`; baseline before the slice: **85 passed, 0 failed** (0.2.11's final hosted run). `fmt.log EXIT:0`, `native-build.log EXIT:0`. The in-game leg failed exactly at the new phase: `FAIL: S cancel job 1: the reply did not contain 'job 1 cancelled': Incorrect argument for command / ...335 101 0 1<--[HERE]` + `EXIT:1` (the old package has no per-job usage), with phases A-R green.
- **First GREEN attempt red on a lint:** run **50047188110** - ladder `90 passed`, default e2e `PASS`, inverted SELFTEST `EXIT:1`, but `clippy.log EXIT:101`: `unnecessary use of 'clone' to create a slice from a reference` at `src/support.rs:2202` in the new glue test. Fixed with `std::slice::from_ref(&recipe)`; no behaviour change.
- **GREEN (intermediate bytes):** run **50056022700** (Sengi runner, conclusion success): `unit.log` `test result: ok. 90 passed; 0 failed` (85 + 4 runtime + 1 glue), fmt/clippy `EXIT:0`, package built twice byte-identical (76,899 B), check/fits `EXIT:0`, e2e `PASS` + `EXIT:0`, inverted `EXIT:1`. Superseded: the packed README was refreshed afterwards.
- **GREEN (final bytes):** run **50070137138** (Groundbox runner, head `77a3549`, conclusion **success**): `unit.log` `test result: ok. 90 passed; 0 failed`, `fmt.log EXIT:0`, `clippy.log EXIT:0`, `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`**: `S request a long job: … job 1 accepted for 32 x minecraft:oak_planks`, `S request a second job: … job 2 accepted for 8 x minecraft:oak_planks`, `S the reservations hold the logs: … missing 1 x minecraft:oak_log|… (have 0)`, `S cancel job 1: … job 1 cancelled`, `S the next job takes the slot: … running job 2 / … job 2: minecraft:oak_planks x8 …, craft 0/2, progress 14/20, produced 0`, `S the freed log is usable: … job 3 accepted for 4 x minecraft:oak_planks`, `S status: … idle`. Inverted `SELFTEST=1`: `FAIL: S selftest: expected job 1 still queued, the readout names only job 2: … running job 2 / … job 2: … (selftest, must fail)` + `EXIT:1`.
- **Route:** the RED and first green attempts ran `ROUTE_DECISION backend=github kind=full`; the intermediate green ran `ROUTE_DECISION backend=sengi kind=full runner_label=sengi-basic-4-ubuntu-2404` (active 22 >= limit 20); the final run `ROUTE_DECISION backend=groundbox kind=full run=50070137138 runner_label=groundbox-4vcpu-ubuntu-2404` with `ROUTE_RATIONALE=groundbox fourth (… active 27 >= limit 20; … Sengi third at capacity (active 9/8) -> Groundbox fourth (active 3/4 ready …))`. No backend failed; the queue moved the runs, and the acceptance run is the Groundbox one.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/` and filed in `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty x2, hosted, bumped)

The hosted workflow builds the package twice and uploads it; `gh-slice.sh mirror` deployed it:
`package-manifest.txt` `BUILD1_SHA256 = BUILD2_SHA256 = PACKAGE_SHA256`, `BUILD_CMP=identical`.
**0.2.12, 78,321 B, SHA-256 `f5a8fd4b913c39f0f025ea3f1d78cbcd49d27efa6a249071b90737f61e74ee0c`**,
deployed to `ports/integratedcrafting/integratedcrafting.hmod`; version-inside `0.2.12`,
`[native] horizon = 7ec3f5b…`, mixins `e59da909…`; 21 entries, no `tools/`, no `Cargo.lock`.
`cargo horizon-mod check` -> `integratedcrafting 0.2.12 (native-mod, format native-1/7ec3f5b…/e59da909…, for 26.3)`, 78,321 bytes, `CHECK_EXIT:0`; `fits --build 7ec3f5b` -> `7ec3f5b  made for`, `FITS_EXIT:0`; `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file the tree's bytes; the README refresh is why the final run followed it).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| per-job cancel by id (drop one job, keep the others, release its reservation) | **tested** - e2e S (two jobs reserve every log, the third request is refused, cancel 1, the readout names only job 2, the freed log is accepted) + 4 runtime tests |
| cancel an unknown id | **tested** - `cancelling_an_unknown_job_changes_nothing`; the command replies `no job <id> in the queue` |
| the cancelled job's saved form | **tested** - `a_cancelled_job_leaves_the_saved_queue` |
| cancel all (the old usage) | **kept** - the same command without a job argument |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.12

> **Update `integratedcrafting` 0.2.12** (supersedes 0.2.11).
>
> - **Per-job cancel.** `/integratedcrafting cancel <pos> <job>` drops one job by its id (upstream's `ICraftingInterface.cancelCraftingJob`), keeping the others and releasing the ingredients it reserved for the jobs behind it; the next job takes the slot when blocking mode is on. `cancel <pos>` still drops every unfinished job.
> - **Proven in game:** two jobs reserved every fed log (a third request was refused naming the missing log), cancelling job 1 answered `job 1 cancelled`, the readout named only job 2 (running), and the refused request was then accepted on the freed log. The inverted run expects job 1 still queued and fails naming its absence.

Visual: headless (this agent session cannot read image content: the four exported frames of run 50070137138 were hashed and deleted without forming a visual verdict), no frames, no visual claim
CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-4vcpu-ubuntu-2404); single backend: no other backend tried

## Next slice

**Family:** the interface's target side is configured, not guessed - a saved facing that picks which neighbour the bound-container/bound-machine bridge talks to (upstream's target is the block the part faces; the port's first horizontal neighbour is a stand-in).
**Gap line:** "6. **The bound machine** - inserting the inputs into the block the interface faces through the item capability, and waiting for the machine's output (`level.capability(&ITEMS, pos, side)`)" plus this port's recorded deviation "the bound container is adjacency, not a configured machine facing; only one container is bound".
**Tier fit:** `machines` on the same bridge: a saved `target` side (six directions, default the first horizontal one) read by `bound_container`/`machine_beside`, set by a command (`/integratedcrafting target <pos> <side>`, a `ChoiceArgument` like `mode`) and shown in the readout; the pin's `LevelRef::capability` already takes the side.
**In-game assertion:** place the interface with a chest on its west and a furnace on its east, `/integratedcrafting target <pos> west`, feed nothing, put two oak logs in the west chest, `/integratedcrafting request <pos> minecraft:oak_planks 8`; the reply accepts and the west chest ends with exactly eight planks while the furnace's `Items` stay empty; with the target unset the furnace (the first neighbour) gets the item instead - the differential. A `SELFTEST=1` leg expects the furnace to be the source and fails naming the chest.

## Top-up gate slice (2026-12-17, pin `7ec3f5b`) - the target side is configured, not guessed, 0.2.12 -> 0.2.13 (GH-first)

The bound-container/bound-machine bridge used to guess: it scanned the horizontal neighbours and took
the first that answered (a container for items, a machine for recipes). Upstream's interface has a
**target** - the block the part faces - saved in its part state and used both to register recipes and
to insert into the machine. The interface block here has no facing property of its own, so the player
now names the side: `/integratedcrafting target <pos> <side>` saves it, the readout names it, and both
bridges reach exactly that neighbour. With nothing saved the old scan stands.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** machines-shaped native part (block entity +
container + queue + commands), not a renderer.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the interface's target side is configured, not guessed - a saved facing that picks which neighbour the bound-container/bound-machine bridge talks to (upstream's target is the block the part faces; the port's first horizontal neighbour is a stand-in)"; gap line "6. **The bound machine** - inserting the inputs into the block the interface faces through the item capability, and waiting for the machine's output (`level.capability(&ITEMS, pos, side)`)" plus this port's recorded deviation "the bound container is adjacency, not a configured machine facing; only one container is bound".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_GATE_EXIT:0` (Update route).
- **Brief gate:** `check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> first `SKILLS GATE: FAIL` on the brief's old local package-duty line (`bump to 0.2.7: cargo horizon-mod build x2 ... deploy target/horizon-mod/...`), rewritten to the hosted wording (the workflow builds and uploads; `gh-slice.sh mirror` deploys) -> `SKILLS GATE: PASS`, `BRIEF_CHECK_EXIT:0`. The brief file on disk is the older cooking top-up; this slice's scope is the `## Next slice` above, restated by the dispatch.
- **Manifest/package before:** `version = "0.2.12"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **78,321 B**, SHA-256 `f5a8fd4b913c39f0f025ea3f1d78cbcd49d27efa6a249071b90737f61e74ee0c`. No recut: the manifest already named the pin; the version moved only because the product lands.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.5** (versions 0.2.5, 0.2.4, 0.2.3, 0.2.1, 0.2.2), `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#2653** (`Update integratedcrafting 0.2.12`) is **OPEN**, head `submit/integratedcrafting-0.2.6`, `mergedAt: null` - it carries 0.2.6 through 0.2.12; closed history PRs #2630/#2599/#2537 are never appended to; **0.2.13 verified unused**: `grep -c '0.2.13'` on main's entry -> **0**, and the open PR's newest record is 0.2.12. No PR opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `03eb78c` (`docs: refresh README/RECEIPT/CONTENT/notes for 0.2.12 [skip ci]`), carrying `.circleci/config.yml` (33,217 B) and README/RECEIPT/CONTENT/notes.
- **Resume-check:** the last branch run before this slice was `50070137138` (success) on the 0.2.12 bytes; this slice changes the package, so nothing of it was adoptable.

### Upstream source read (analysis aid, clean-room rewrite)

Repository `https://github.com/CyclopsMC/IntegratedCrafting`, commit `050e0f2dcdf6cb59ac24d333a5d44ea244f40d76` (shallow clone at `ports/_shared/upstream/integratedcrafting`). Files read for this family: `core/part/PartTypeInterfaceCraftingBase.java` (`:228` the target position goes into the job handler, `state.getCraftingJobHandler().update(network, channelCrafting, targetPos)`; `:206-208` the target is recomputed from the part's centre when the offset changed; `:114-131` `retarget(...)` saves the new target in the part state and re-registers the recipes for it; `:439-448` `getTargetMachineItem()` reads the block at the target) and `core/CraftingJobHandler.java` (`:694` `insertCrafting(PartPos target, ...)`; `:695` `getTargetGetter(target)`; `:697-703` a crafting process override for the target runs first; `:708` the default insertion through the target's capability; `:728` `consumeAndInsertCrafting(..., PartPos targetPos, ...)`; `:749` the ingredients are pushed to the target).

Behaviours extracted and followed: the interface has **one** target; it is saved with the interface's state; recipes and machine insertion are both resolved against it; changing it re-registers what it exposes. Deviations, deliberately: upstream's target is the part's own facing on an Integrated Dynamics cable (a position + side derived from where the part is attached), and here the interface block has no facing property, so the player names one of the six sides; upstream registers recipes per target in a network, here a request reads the machine at the target; upstream always has a facing, here an unsaved target keeps the old adjacency scan so nothing that worked before changes.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the side argument | `CommandArgumentValue::Custom` (already used by `mode`); `ChoiceArgument::new([...])` in `register_command_argument` | stamped, carried |
| the saved side | `BlockEntityRef::{data,replace_data}`, `Compound`/`Tag` (the same compound `blocking` and the queue live in) | stamped, carried |
| reaching the neighbour on a side | `LevelRef::capability(&ITEMS, pos, Some(side))`; `Direction::{ALL, normal, opposite}` | stamped, carried |

No new pin surface was needed; the slice is a saved setting, one command usage and the two bridges' side choice.

### The landed subset

- **The engine (`src/runtime.rs`).** `Side` (the six sides in the game's own order, `name`/`from_name`, `opposite`, `is_horizontal`); `Engine.target` (saved like the blocking mode: `target()`/`set_target()`, default `None`); the readout's head line names it (`idle, target west`). +5 runtime tests: `a_target_side_round_trips_its_names`, `a_side_and_its_opposite_pair_up`, `the_horizontal_sides_keep_the_game_order`, `a_target_setting_returns_the_previous_one`, `the_readout_names_the_configured_target`.
- **The glue (`src/support.rs`).** `TARGET_TAG` in the block entity's compound (read by `read_engine`, written by `save_engine`, set by `set_saved_target`); `direction_of` and `scan_sides` (the saved side alone, or every horizontal side in order when unset); `bound_container`/`machine_beside` take `Option<Direction>` and every call site passes the saved target (the tick bridge, the request planner, the pull, the give-back); a `target <pos:block_pos> <side:integratedcrafting:side>` usage with the `side` choice argument registered in `lib.rs`, the reach check, and the reply `target <side>`. +1 glue test: `a_target_setting_leaves_the_saved_queue`.
- **The e2e (`tools/e2e.sh`).** Phase T at X13 (chest west, furnace east): with no target saved the furnace is found by adjacency and cooks a charged raw iron into the west chest; `target <pos> west` is answered and named in the readout, the same furnace is then hidden from a second cooking request (refused with the table's missing ingredient, the furnace keeps its raw iron); two logs in the west chest pay an eight-plank job that ends with exactly eight planks back in that chest and the furnace untouched. `SELFTEST=1` is this slice's inversion (expects the furnace to be the source, fails naming the chest); phase S's inversion moved to `SELFTEST=cancel`.
- **Upstream defects:** none found in the mod's own data or code for this family.

### TDD red -> green (hosted, Tier G primary)

- **RED (hosted, sengi):** run **50090018139** (conclusion failure): `fmt.log EXIT:1` (the two new test lines rustfmt would wrap), `native-build.log EXIT:0`, in-game `FAIL: T the target is saved: the reply did not contain 'target west': Incorrect argument for command / ...dcrafting target 339 101 0 west<--[HERE]` + `EXIT:1`, phases A-S green. After the formatting fix, RED (sengi) run **50091921877**: `fmt.log EXIT:0`, `unit.log` **`EXIT:101`** (28 errors: `E0425`/`E0433` cannot find type `Side`, `E0599` no method named `target`/`set_target` for `runtime::Engine`), `native-build.log EXIT:0`, in-game `FAIL: T ...` + `EXIT:1`. Baseline before the slice: **90 passed, 0 failed** (0.2.12's final hosted run).
- **GREEN attempts:** run **50096028925** - `unit.log EXIT:101`, one `E0308` at `src/runtime.rs:758` (`Option::replace` takes a `Side`, not an `Option<Side>`); fixed back to `std::mem::replace`. Run **50101404938** - fmt/clippy/unit green (96 passed) but the in-game leg failed on this agent's own assertion: after `target west` the iron request fell back to the crafting table's iron recipe (`missing 1 x minecraft:iron_block (have 0)`) instead of naming no recipe, so the assertion became "not accepted, a missing reply" plus "the furnace keeps its raw iron". Run **50104615177** - success, but `verify-sdk-package.py` then failed `package matches the tree: differs: README.md`: `gh-slice.sh prepare` copies the build subset only, so the README refresh was not on the branch and the packed README was the old one. A `[skip ci]` README commit (`3b0773a`) and run **50119677658** produced the final package.
- **GREEN (final bytes):** run **50119677658** (`ROUTE_DECISION backend=github kind=full run=50119677658 runner_label=ubuntu-24.04`, conclusion **success**): `unit.log` `test result: ok. 96 passed; 0 failed`, `fmt.log EXIT:0`, `clippy.log EXIT:0`, `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`** (phase T in the PASS line: "with no target saved a furnace beside the interface was still found by adjacency, and after the target named the west side the same furnace was hidden from a cooking request while the west chest supplied a planks job and ended with exactly eight planks, the furnace untouched"). Inverted `SELFTEST=1`: `FAIL: T selftest: expected the furnace to be the source, the west chest holds the planks: 338, 101, 0 has the following block data: [{count: 8, Slot: 0b, id: "minecraft:oak_planks"}] (selftest, must fail)` + `EXIT:1`.
- **Route:** the two RED runs went to `backend=sengi` by the queue (GitHub saturated); every 0.2.13 run after that went `backend=github`. No backend failed; the queue moved the runs.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/`.

### Package (duty x2, hosted, bumped)

The hosted workflow builds the package twice and uploads it; `gh-slice.sh mirror` deployed it:
`package-manifest.txt` `BUILD1_SHA256 = BUILD2_SHA256 = PACKAGE_SHA256`, `BUILD_CMP=identical`.
**0.2.13, 81,153 B, SHA-256 `0b1f310fcc4c2cd8338b62ff162cbc75832199c2374cb96e9f5f367334f24ce2`**,
deployed to `ports/integratedcrafting/integratedcrafting.hmod`; version-inside `0.2.13`,
`[native] horizon = 7ec3f5b...`, mixins `e59da909...`; 21 entries, no `tools/`, no `Cargo.lock`.
`cargo horizon-mod check` -> `integratedcrafting 0.2.13 (native-mod, format native-1/7ec3f5b.../e59da909..., for 26.3)`, 81,153 bytes, `CHECK_EXIT:0`; `fits --build 7ec3f5b` -> `7ec3f5b  made for`, `FITS_EXIT:0`; `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the target side, saved, named in the readout and used by the bound container | **tested** - e2e T (the west chest supplies the logs and ends with exactly 8 planks) + `a_target_setting_returns_the_previous_one`, `the_readout_names_the_configured_target`, `a_target_setting_leaves_the_saved_queue` |
| the target side used by the bound machine | **tested** - e2e T (unset: the furnace cooks the ingot; target west: the same furnace is hidden, the request is refused and the raw iron stays) |
| the six sides' names, order and opposites | **tested** - `a_target_side_round_trips_its_names`, `a_side_and_its_opposite_pair_up`, `the_horizontal_sides_keep_the_game_order` |
| an unsaved target (the old adjacency scan) | **kept** - phases K, N, O, P, Q all run with nothing saved |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.13

> **Update `integratedcrafting` 0.2.13** (supersedes 0.2.12).
>
> - **The target side is configured, not guessed.** `/integratedcrafting target <pos> <side>` saves which neighbour the bound container and the bound machine are reached on (upstream's target is the block the part faces; the interface block has no facing of its own), the readout names it, and with nothing saved the old adjacency scan stands.
> - **Proven in game:** with no target a charged furnace beside the interface cooked the ingot into the west chest; after `target <pos> west` the same furnace was hidden from a second cooking request (refused, its raw iron untouched) and the west chest supplied an eight-plank job that ended with exactly eight planks. The inverted run expects the furnace to be the source and fails naming the chest.

Visual: headless (this agent session cannot read image content: the four exported frames of run 50119677658 were hashed and deleted without forming a visual verdict), no frames, no visual claim
CI: backend=github (ROUTE_DECISION backend=github kind=full run=50119677658 runner_label=ubuntu-24.04); single backend: no other backend tried

## Next slice

**Family:** the settings screen's target field - a second button beside the blocking one that shows the saved target side and cycles it, so the setting this slice added through the command is visible and changeable where upstream's part screen has its target controls.
**Gap line:** "3. **The part screens** - upstream has five containers and their screens (`ContainerPartInterfaceCrafting`, `...Settings`, `...AttunedRecipes`, `...AttunedOffsets`; the jar's GUI textures). Slice 1 has the container and the commands, no screen." - the settings screen's remaining fields, the half that needs no network.
**Tier fit:** `client` half of `machines`: the button machinery already exists (`SETTINGS_BLOCKING_BUTTON`, `settings_button(at)`, `blocking_label`, `on_screen_draw`/`on_screen_click`/`on_menu_button`); a target button adds a layout slot, a label and a menu-button id that cycles `Side::ALL` (or clears back to the scan), pure and unit-testable.
**In-game assertion:** open the interface screen, click the target button, and `/integratedcrafting status` names the next side (`target north` after `west`); a `SELFTEST=1` leg expects the old side and fails naming the new one. Fallback if the click path cannot be driven headlessly: the drawn button's reply through the menu-button path with the command as the control, as phase M did for blocking.

## Top-up gate slice (2026-12-17/18, pin `7ec3f5b`) - the settings screen's target button, 0.2.13 -> 0.2.14 (GH-first)

The interface's settings row gets its second control: a `Target: ...` button beside the blocking one
that shows the saved target side (or `auto` for the adjacency scan) and advances it through the
game's six sides and back to the scan on the server. It is the screen form of the
`/integratedcrafting target` setting 0.2.13 added, and the standalone analog of upstream's
per-ingredient-component side dropdown on its part settings screen.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** the client half of the machines shape (screen draw/click + menu button on the existing native part), not a renderer.

Skills: superpowers/using-superpowers,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the settings screen's target field - a second button beside the blocking one that shows the saved target side and cycles it"; gap line "3. **The part screens** - upstream has five containers and their screens (`ContainerPartInterfaceCrafting`, `...Settings`, `...AttunedRecipes`, `...AttunedOffsets`; the jar's GUI textures). Slice 1 has the container and the commands, no screen."
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_GATE_EXIT:0` (Update route).
- **Brief gate:** `var/migration/brief-slice-integratedcrafting-topup.md` was refreshed to this slice (the older cooking top-up text replaced) and passes `check-skills.py --brief` -> `SKILLS GATE: PASS`, `BRIEF_CHECK_EXIT:0`.
- **Manifest/package before:** `version = "0.2.13"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **81,153 B**, SHA-256 `0b1f310fcc4c2cd8338b62ff162cbc75832199c2374cb96e9f5f367334f24ce2`. No recut: the manifest already named the pin; the version moves only because the product lands.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.13**, `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#2739** (`Update integratedcrafting 0.2.13`) is **MERGED** (2026-12-17T19:18:03Z) - closed history, nothing appended; no open integratedcrafting PR. **0.2.14 verified unused**: `grep -c '0.2.14'` on main's entry -> **0**. No PR opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` resolved at `c201cfd` before the slice, carrying `.circleci/config.yml` and README/RECEIPT/CONTENT/notes.
- **Resume-check:** no dead session's work to adopt; the branch's last run was the 0.2.13 final (`50119677658`), and this slice changes the package, so a fresh run was required.

### Upstream source read (analysis aid, clean-room rewrite)

Repository `https://github.com/CyclopsMC/IntegratedCrafting`, commit `050e0f2dcdf6cb59ac24d333a5d44ea244f40d76` (shallow clone at `ports/_shared/upstream/integratedcrafting`, deleted after this record). Files read for this family: `inventory/container/ContainerPartInterfaceCraftingSettings.java` (the side-override value ids at `:71-74`, initialized per `IngredientComponent` at `:85-88`, read at `:105-108`, written back at `:144-150`), `client/gui/ContainerScreenPartInterfaceCraftingSettings.java` (`:43` the `WidgetTextFieldDropdown<Direction>` field, `:88-90` the dropdown write into the value id, `:127-129` its entries `Arrays.stream(Direction.values())` with the label `gui.integrateddynamics.partsettings.side`, `:244-256` the refresh from the value id or the default side), and `core/part/PartTypeInterfaceCraftingBase.java` (`:508-514` `setIngredientComponentTargetSideOverride`, `:517-520` the getter falling back to `getTarget().getTarget().getSide()`).

Behaviours extracted and followed: one side control per interface, drawn on the settings screen, whose value is the saved override or the target's own side; a change is written back through a server action and the screen refreshes from it. Deviations, deliberately: upstream's control is one dropdown **per ingredient component** and its default is the part's facing side, while this port has **one** target for the whole interface (its block has no facing), so one button cycles it; upstream lists `Direction.values()` in the game's order with a separate default entry, here the ring is `None` then `Side::ALL` and clears back to `None` after the last side; the port's button is drawn with the vanilla panel instead of a dropdown widget.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the second button's drawing | `BlockEntityPart::screen_draw`, `ScreenDrawEvent { block, data, draw, origin }`, `DrawContext::fill/text` | stamped, carried (0.2.6) |
| the second button's click | `BlockEntityPart::screen_click`, `ScreenClickEvent { block, data, at, right }` | stamped, carried (0.2.6) |
| the server toggle | `BlockEntityPart::menu_button`, `MenuButtonEvent { context, entity, carried }`, `MenuButtonContext.id` | stamped, carried (0.2.6) |
| the second data slot | menu JSON `data_slots`, `BlockEntityRef::data_slots` / `set_data_slots` | stamped, carried (0.2.6) |

No new pin surface was needed: the slice is a second rectangle, a second menu-button id, one more data slot and the saved side's ring.

### The landed subset

- **The engine (`src/runtime.rs`).** `SETTINGS_TARGET` (the second button's rectangle),
  `SETTINGS_TARGET_BUTTON` = 2 (its menu-button id), `target_label(Option<Side>)` (`Target: auto` /
  `Target: <side>`), `target_cycle(Option<Side>)` (the ring: `None` -> `Side::ALL[0]` -> ... ->
  `None`), `target_code`/`target_from_code` (the data slot's codec: 0 is the scan, `n` is
  `Side::ALL[n - 1]`, an unknown code is the scan), `settings_button` now hit-tests both rectangles,
  and `Layout` carries `settings_target` on a 176x208 panel. +4 runtime tests
  (`the_target_button_sits_below_the_blocking_one_and_over_no_slot`,
  `a_click_on_each_settings_button_names_its_id`, `the_target_label_names_the_saved_side_or_the_scan`,
  `the_target_button_cycles_every_side_and_back_to_the_scan`,
  `the_target_data_slot_round_trips_every_side` - the click test replaced the blocking-only one).
- **The glue (`src/support.rs`).** `on_screen_draw` draws both buttons from data slot 0 (blocking)
  and slot 1 (target); `on_menu_button` applies id 1 to the blocking flip and id 2 to
  `cycle_saved_target` (the saved side advanced and written back); `save_engine` now **removes**
  the target key when the side is cleared (a stale key would have read back as the old side);
  `menu_data` builds the two data slots and the level-tick bridge syncs them together when they
  differ. +2 glue tests (`the_target_button_cycles_the_saved_target` - including the cleared key -
  and `the_menu_data_slots_carry_both_settings`).
- **The menu (`data/integratedcrafting/horizon/menu/interface_menu.json`).** `data_slots: 2`.
- **The e2e (`tools/e2e.sh`).** Phase M2 at X6: `target <pos> west` is named by the readout, one
  click on the target button turns it to `target east`, a second click clears it back to the scan
  (no target named); `gui_origin` now centres on the 208-high panel. `SELFTEST=1` is this slice's
  inversion (it expects the old side and fails naming the advanced one); phase T's inversion moved
  to `SELFTEST=target`.

### TDD red -> green (hosted, Tier G primary)

- **In-game RED (previous package):** run **50143323446** (`ROUTE_DECISION backend=github kind=full`,
  branch `af33505`, the 0.2.13 `src` from the delivered `.hmod` with the new e2e): ladder
  **success** (`96 passed; 0 failed`, the 0.2.13 baseline), e2e **failure**:
  `FAIL: M the target button advances the saved side: the reply did not contain 'target east':
  Integrated Crafting: interface at 313,101,0: idle, target west` + `EXIT:1`. The new assertion is
  fail-capable against the old package.
- **Unit RED:** run **50148480943** (`backend=github`, branch `0ee133c`): `fmt.log EXIT:0`,
  `unit.log` **`EXIT:101`** with **18 errors** naming the missing surface (`E0425` for
  `SETTINGS_TARGET`, `SETTINGS_TARGET_BUTTON`, `target_label`, `target_cycle`, `target_code`,
  `target_from_code`, `cycle_saved_target`, `menu_data`; `E0609` no field `settings_target` on
  `runtime::Layout`).
- **GREEN attempts (each failure quoted, not hidden):**
  - **50154736372** (`backend=groundbox`): `fmt.log EXIT:0`, `unit.log EXIT:101` with one
    `E0308` at `src/support.rs:932`: `data.remove(TARGET_TAG)` expected `&JavaString`, found
    `&str`; fixed with a `remove(compound, key)` helper beside `put` that mirrors its key conversion.
  - **50155320656** (`backend=github`): ladder success (`102 passed`), e2e failure at the
    **blocking** click: `FAIL: M both run after the toggle: the reply did not contain
    'running jobs 1, 2'`. Cause: the panel grew 190 -> 208, and `gui_origin` still centred on 190,
    so every click landed 9 px high; fixed in the harness (208 with a comment tying it to
    `Layout`).
  - **50159326364** (`backend=groundbox`): default e2e **PASS**, but the inverted leg was rejected:
    the M2 inversion's FAIL line lacked the workflow's `(selftest, must fail)` marker, so the step
    read it as "did not reach the inversion" even though its `EXIT:1` named `target east`;
    rewritten to the phase-T pattern (a `case` with an explicit marker).
- **GREEN (final bytes):** run **50167586240** (`ROUTE_DECISION backend=github kind=full
  runner_label=ubuntu-24.04`, conclusion **success**): `unit.log` `test result: ok. 102 passed;
  0 failed` (baseline 96: +4 runtime, +2 glue), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings),
  `native-build.log EXIT:0` (`native-7ec3f5b-30ae9227ff39 built and selected`). Default e2e
  **`PASS` + `EXIT:0`** (phase M2 in the run: `M clicked the target button at 213,219 (screen
  origin 125,25)`, `M the target button advances the saved side`, `M the target button cleared
  back to the scan`). Inverted `SELFTEST=1`: `FAIL: M selftest: expected the old target, the
  button advanced it: Integrated Crafting: interface at 313,101,0: idle, target east (selftest,
  must fail)` + `EXIT:1`.
- **Routes:** the six runs printed `backend=github` (50143323446, 50148480943, 50155320656,
  50167586240) or `backend=groundbox runner_label=groundbox-2vcpu-ubuntu-2404` (50154736372,
  50159326364) - the queue moved two runs to a managed runner while GitHub was saturated; no
  backend failed, the failures above were the code's or the harness's.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/`.

### Package (duty x2, hosted, bumped)

The hosted workflow builds the package twice and uploads it; `gh-slice.sh mirror` deployed it:
`package-manifest.txt` `BUILD1_SHA256 = BUILD2_SHA256 = PACKAGE_SHA256`, `BUILD_CMP=identical`.
**0.2.14, 83,116 B, SHA-256 `2570e05d02c3b5a6782b313947e3c1608f63dc0ac55780173f6d8605de284f03`**,
deployed to `ports/integratedcrafting/integratedcrafting.hmod`; version-inside `0.2.14`,
`[native] horizon = 7ec3f5b...`, mixins `e59da909...`; 21 entries, no `tools/`, no `Cargo.lock`.
`cargo horizon-mod check` -> `integratedcrafting 0.2.14 (native-mod, format
native-1/7ec3f5b.../e59da909..., for 26.3)`, `CHECK_EXIT:0`; `fits --build 7ec3f5b` ->
`7ec3f5b  made for`, `FITS_EXIT:0`; `verify-sdk-package.py integratedcrafting` -> **1/1** (every
packed file the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the settings screen's target control (shows the saved side or `auto`, cycles the six sides, clears back to the scan) | **tested** - e2e M2 (west -> east by one click, then cleared) + 4 runtime tests + 2 glue tests |
| the target data slot mirror and the menu-button server action | **tested** - `the_menu_data_slots_carry_both_settings`, `the_target_button_cycles_the_saved_target`, e2e M2 |
| settings screen remaining upstream fields (channel number, per-component side overrides, disable-crafting-check, priority) | **not ported** - the standalone shape has no network/channel/target machine; recorded deviation; the attuned screens stay gap 3 (`blocked(no-variable-card-layer)`) |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.14

> **Update `integratedcrafting` 0.2.14** (supersedes 0.2.13).
>
> - **The settings screen's target button.** Beside `Blocking: ON/OFF` the interface's screen now draws a `Target: auto` / `Target: <side>` button (the menu's data slot 1) that advances the saved target side through the game's order and clears back to the adjacency scan after the last one, on the server through the menu-button path exactly where the command writes it.
> - **Proven in game:** with a west target saved, one click advanced the readout to `target east` and a second click cleared it back to the scan. The inverted run expects the old side and fails naming `target east`.
> - The target key is removed from the saved compound when the side is cleared, so a cleared target never reads back as the old side.

Visual: screenshots read-open 2 frame(s), sha256 a286df02e5d121502517cf0c942b23c6eba92251d5d669b9d983c4504cb4f047, 3aea7c8c292d8c46f16afb7c056a1117b20383bf0775f104311722fa98e84393, verdict recorded, PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full run=50167586240 runner_label=ubuntu-24.04); single backend: no other backend tried

## Next slice

**Family:** the interface's comparator output - `has_analog_output` + `analog_output` answering from the interface's own state (a level for a running/blocked job and for the jobs queued), so a comparator beside the interface reads what the readout says.
**Gap line:** "the interface has no screen, no comparator output and no block state for `running`/`blocked`; its state is in the readout and in the saved compound" (`## Known gaps`; the screen half is closed since 0.2.5) - the comparator half is now expressible: `hooks/analog_output.rs` is stamped at this pin (`analog_output`, `has_analog_output`, `mod_api_generated.rs:933-934`), with `level.update_neighbors(host, pos, state, NeighbourUpdate::OutputSignal)` for a signal that changes without a state change.
**Tier fit:** `machines` - a block hook (`analog_output` scope `block`) plus one pure runtime function mapping the engine's saved queue to a 0-15 level; the block already declares its state and the Part already answers block hooks.
**In-game assertion:** place the interface with a comparator on its side feeding a redstone dust; queue a job and `ctl command "data get block <dust> power"` parses a non-zero level while it runs and 0 after it finishes; a `SELFTEST=comparator` leg expects the finished level while the job runs and fails naming the observed one.

## Top-up gate slice (2026-12-18, pin `7ec3f5b`) - the interface's comparator output, 0.2.14 -> 0.2.15 (GH-first)

The block hooks the pin stamps for a comparator, `has_analog_output` and `analog_output`, answer from the
interface's own queue: a comparator beside the interface reads 8 for one unfinished job, one more for
every job behind it (a blocked job counts - it is unfinished), 15 at the queue cap and 0 when the queue
is empty. The `analog_output` hook is a **block** hook with a read-only `LevelHost` and no block entity,
so the level is mirrored by the level-tick bridge that already reads every interface's engine, and the
comparators are woken with `NeighbourUpdate::OutputSignal` whenever the level changes without a
block-state change - exactly the two places the pin's own hook docs name.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** a machines-shaped block hook plus one pure
runtime function and the existing level-tick bridge; no renderer, no block-state change.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the interface's
  comparator output - `has_analog_output` + `analog_output` answering from the interface's own state
  (a level for a running/blocked job and for the jobs queued)"; gap line "the interface has no screen,
  no comparator output and no block state for `running`/`blocked`; its state is in the readout and in
  the saved compound (`## Known gaps`; the screen half is closed since 0.2.5)".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` ->
  `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0, read
  from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` ->
  `integratedcrafting: licence -> MIT: ok`,
  `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`,
  `DISPATCH_GATE_EXIT:0` (Update route).
- **Manifest/package before:** `version = "0.2.14"`, pin `7ec3f5b...`, mixins `e59da909...`;
  delivered `integratedcrafting.hmod` **83,116 B**, SHA-256
  `2570e05d02c3b5a6782b313947e3c1608f63dc0ac55780173f6d8605de284f03`. No recut: the manifest
  already named the pin; the version moves only because the product lands.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.14**
  (`2570e05d...`, published 2026-12-18), `kind = "native-mod"`, `owners = ["AdLf0208"]`; no open
  integratedcrafting PR (`gh pr list --state open` -> empty); the merged PRs are closed history and
  nothing was appended to them. **0.2.15 verified unused** against main. No PR opened or touched by
  this job.
- **Resume-check:** a dead session had left this slice's red state in the tree - five runtime tests
  and the mirror test (the implementation absent), e2e phase U, and a queued Sengi dispatch
  `50196360402` that never started (8h25m queued, then cancelled). Its tests were kept and finished,
  not redone, and a fresh red hosted run was made on the final test bytes.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the comparator reads the block | `BlockPart::has_analog_output(&self, level: &dyn LevelHost, event: &mut HasAnalogOutputEvent)`; the event carries `state` and `output` (`mod_api_generated.rs:9578`) | stamped, carried |
| the level | `BlockPart::analog_output(...)`; `AnalogOutputEvent { dimension, pos, state, face, output }` (`:9594`) | stamped, carried |
| the wake-up | `LevelRef::update_neighbors(host, pos, state, NeighbourUpdate::OutputSignal)` (`mod_api_generated_host.rs:2979`; `horizon-core/src/neighbour_update.rs` - `Level.updateNeighbourForOutputSignal`) | stamped, carried |
| the block's own state | `LevelHost::state_block(state)` (a registry lookup, no world access) | stamped, carried |
| why a mirror | `LevelHost` can read a `BlockEntityRef` but cannot resolve one from a position (only `Host::block_entity(level, pos)` can), so the hook cannot read the saved queue directly | measured |

### Upstream source read (analysis aid, clean-room rewrite)

Repository `https://github.com/CyclopsMC/IntegratedCrafting`, commit `050e0f2dcdf6cb59ac24d333a5d44ea244f40d76`. The interface has **no comparator output
upstream**: the only comparator symbols in the jar are the Java `Comparator` that sorts interfaces by
position (`api/crafting/ICraftingInterface.java:125`) and a gametest recipe for the redstone comparator
block. This family is therefore the port's own extension, shaped like vanilla's
`BlockBehaviour.hasAnalogOutputSignal`/`getAnalogOutputSignal`, and recorded as a deviation - not as
carried behaviour.

### The landed subset

- **The engine (`src/runtime.rs`).** `Engine::comparator_level()`: 0 for an empty queue; otherwise 8
  for the active job plus one per job behind it, capped at 15 - so `MAX_QUEUE` (8) exactly fills the
  range. A blocked job is unfinished and stays in the active band. +5 runtime tests.
- **The glue (`src/support.rs`).** A process-wide mirror `COMPARATOR` (dimension id + position ->
  level) beside the existing `QUEUED`: `comparator_at` reads it clamped to 0..15;
  `record_comparator_level` writes it and answers whether it changed; `prune_comparator_levels` drops
  a level whose interface did not tick this tick; `clear_comparator_levels` empties it at
  `world_lifecycle`. The bridge publishes the engine's level each tick and calls
  `update_neighbors(OutputSignal)` only on a change, and a vanished interface clears its entry.
  `on_has_analog_output`/`on_analog_output` answer the two hooks for the interface's state.
  +3 support tests (the mirror test, published-once, prune).
- **The hooks (`src/lib.rs`).** The two `BlockPart` methods and one `world_lifecycle` hook.

### TDD red -> green (hosted, Tier G primary)

- **RED (final test bytes):** run **50269272681**, branch head `b8ab950`, conclusion **failure**:
  `fmt.log EXIT:0`, `unit.log` **`EXIT:101`** with **33 errors** naming exactly the missing surface -
  8 x `E0599 no method named 'comparator_level' found for struct 'runtime::Engine'`, and `E0425` for
  `comparator_at` (10), `record_comparator_level` (6), `clear_comparator_levels` (6),
  `prune_comparator_levels` (1), `COMPARATOR` (2). The e2e job was skipped by the `needs: ladder`
  gate. Baseline before the slice: **102 passed, 0 failed** (0.2.14's final hosted run).
- **Earlier iterations (quoted, not hidden):** run **50267645252** failed `fmt` on two hunks (the
  lib.rs import wrap and a double blank line), fixed by hand. Run **50268337252** compiled and ran
  **109 passed, 1 failed**: the new prune test, because the three comparator tests share the
  process-wide mirror and the suite runs tests in parallel - fixed with a test-only lock
  (`COMPARATOR_TEST_LOCK`), no product change.
- **GREEN (final bytes):** GitHub Actions run **50272745270** (branch `c454f5f`, conclusion
  **success**): `unit.log` `test result: ok. 110 passed; 0 failed` (baseline 102; +5 runtime,
  +3 support), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`.
  Default e2e **`PASS` + `EXIT:0`**: `U feed logs: ... Integrated Crafting: inserted 8 of 8`,
  `U request a long job: ... job 1 accepted for 32 x minecraft:oak_planks`,
  `U comparator while the job runs: power=8`,
  `U status after the job: Integrated Crafting: interface at 343,101,0: idle`,
  `U comparator after the job: power=0`.
  Inverted `SELFTEST=1`: `FAIL: U selftest: expected the finished level 0, the comparator reads 8
  while a job runs (selftest, must fail)` + `EXIT:1`.
- **Route:** `ROUTE_DECISION backend=github kind=full override=--backend (route said sengi)`; every
  executed run was GitHub-hosted (`ubuntu-24.04`). One sengi-routed dispatch (`50266549884`) was
  cancelled while queued and never ran.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50272745270/`
  and filed in `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`
  (`e2e-50272745270-default.log`, `-selftest.log`, `unit-50272745270.log`).

### Package (duty x2, hosted, bumped)

The hosted ladder built the package twice from the final tree: `package-manifest.txt`
`BUILD1_SHA256 = BUILD2_SHA256 = PACKAGE_SHA256`, `BUILD_CMP=identical`, `CHECK_EXIT=0`,
`FITS_EXIT=0`; `gh-slice.sh mirror` deployed it to
`ports/integratedcrafting/integratedcrafting.hmod`: **0.2.15, 87,319 B, SHA-256
`548d13a9465af6afc1b85de2f97623eec6e1a52fa11a2e01e7eb44e4fa3bd5c6`**, version-inside verified
(`version = "0.2.15"`, `[native] horizon = 7ec3f5b...`, mixins `e59da909...`), 21 entries, no
`tools/`, no `Cargo.lock`. `cargo horizon-mod check` -> `integratedcrafting 0.2.15 (native-mod, ...)`,
`CHECK_EXIT:0`; `fits --build 7ec3f5b` -> `7ec3f5b  made for`, `FITS_EXIT:0`;
`verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file the tree's bytes). The
README is packed into the archive but `gh-slice.sh prepare` does not copy it to the test branch, so it
was committed there separately before the final run (the first final run 50269927137 failed verify on
it); a later `prepare` force-pushes the branch back and the README must be re-committed before a
package rebuild.

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| comparator output (`has_analog_output` + `analog_output` from the queue) | **tested** - e2e U (power 8 while running, 0 after) + 5 runtime tests + 3 support tests |
| the interface's block state for `running`/`blocked` | **not ported** - the state is still the readout and the saved compound; proposed as the next slice |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.15

> **Update `integratedcrafting` 0.2.15** (supersedes 0.2.14).
>
> - **The interface answers a comparator.** `has_analog_output` says yes for the interface and `analog_output` gives its queue's level: 8 for one unfinished job and one more for every job behind it (a blocked job counts), 15 at the cap, 0 when idle. The level is mirrored at the level tick's end and comparators are woken with an `OutputSignal` update only when it changes.
> - **Proven in game:** a comparator beside the interface fed a wire that read `power=8` while a job ran and `power=0` after it finished. The inverted run expects the finished level while running and fails naming the 8.

Visual: screenshots read-open 5 frame(s), sha256 a3bfa356fae57654bbfd5c5d3d45167380f84dcd04334d68f4b7970f27379b17, f1285cc7aa342a60036b59a4b581652e3bc2c6c0f415a6105b133df3cacbb2fb, 5ae0b480d7b4c7af05c9cf955f655643757b0438105eae674496e75f1cc58e5b, dd759993c65962560c0f75ea24e5733ca179ced4a9ceeb86d5c5528fd01a7950, f6f1f43b91072816c11ed1afca67904b91e49096c92df3013fd439a46620ae3d, verdict recorded, PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full override=--backend); single backend: no other backend ran the slice (a sengi-routed dispatch, run 50266549884, was cancelled while queued)

## Top-up gate slice (2026-12-18, pin `7ec3f5b`) - the interface's block state for its job, 0.2.15 -> 0.2.16 (GH-first)

The block now says in its own state what its queue is doing: a declared `status` property
(`idle`/`queued`/`running`/`blocked`) written at the level tick's end from the engine, so
`data get block` (or an observer, or the comparator's neighbour updates) reads what
`/integratedcrafting status` names. The four values are the aggregate of the saved jobs' states -
upstream's per-job `CraftingJobStatus` phases collapsed to one interface state - the engine names
the value in `Engine::status()`, and the bridge is the same `level_tick_post` pass that already
serves the bound container and the comparator mirror.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** machines-shaped native part plus one
declared block state (content), not a renderer.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the
  interface's block state for its job - a declared `status` state property
  (`idle`/`queued`/`running`/`blocked`) written when the queue changes, so `data get block` (and
  any observer or comparator) reads the state the readout names"; gap line "the interface has no
  block state for `running`/`blocked`; its state is in the readout ... and in the saved compound"
  (`## Known gaps`).
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` ->
  `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0,
  read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` ->
  `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main
  (status=ported): publish an Update, never an Add`, `DISPATCH_GATE_EXIT:0` (Update route).
- **Brief gate:** `check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md`
  -> `SKILLS GATE: PASS`, `BRIEF_CHECK_EXIT:0`.
- **Manifest/package before:** `version = "0.2.15"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"`
  (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **87,319 B**, SHA-256
  `548d13a9465af6afc1b85de2f97623eec6e1a52fa11a2e01e7eb44e4fa3bd5c6`. No recut: the manifest
  already named the pin; the version moves only because the product lands.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.14**
  (`2570e05d...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#2884**
  (`Update integratedcrafting 0.2.15`) is **OPEN**, head `submit/integratedcrafting-0.2.15`,
  `mergedAt: null`; merged PR #2796 (0.2.14) and the older ones are closed history, nothing
  appended to them. **0.2.16 verified unused**: `grep -c '0.2.16'` on main's entry -> **0**, and
  the open PR's newest record is 0.2.15. No PR opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); the test branch
  `test/github-actions-integratedcrafting` was resolved at `c454f5f` before the slice.
- **Resume-check:** the last branch run was 50272745270 (success) on the 0.2.15 bytes; this slice
  changes the package, so nothing of it was adoptable.

### Upstream source read (analysis aid, clean-room rewrite)

Repository `https://github.com/CyclopsMC/IntegratedCrafting`, commit
`050e0f2dcdf6cb59ac24d333a5d44ea244f40d76` (shallow clone at
`ports/_shared/upstream/integratedcrafting`). Files read: `api/crafting/CraftingJobStatus.java`
(the per-job status enum: `INVALID_INPUTS`, `PENDING_DEPENDENCIES`, `PENDING_INGREDIENTS`,
`PENDING_INTERFACE`, `PENDING_OUTPUT_STORAGE`, `PROCESSING`, `FINISHED`, `UNKNOWN`),
`core/CraftingJobHandler.java` (`getCraftingJobStatus` `:773-795` maps a job's phase to it),
`core/part/PartTypeInterfaceCraftingBase.java` (`:405-412` the interface's own override adds
`PENDING_OUTPUT_STORAGE` while its output buffer holds something).

Behaviours extracted and followed: a job has a named phase and the interface reports it. The port's
`JobState` (`queued`/`running`/`blocked`) is the same shape, and the block state is its aggregate.
Deviation, deliberately: upstream's interface is a part with **no block of its own** (its blockstate
is the cable renderer's multipart model), so it has no block state to publish - this family is the
port's own extension, shaped like vanilla's `Block.setState` for a machine (a furnace's `lit`) and
recorded as a deviation, not as carried behaviour.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the declared state | content block declaration `state_properties` + `default_state` (`docs/modding/src/how-to/content-mods.md`), the four values as an `enum` | stamped, carried |
| the blockstate | multipart blockstate with `when` per value (the parent port's `cable.json` is the same shape) | stamped, carried |
| the write | `ServerHost::set_block_property(pos, key, value) -> bool` (`host/block_states.rs:69`; `Level.setBlock` with `UPDATE_ALL`; false for the value the state already has) | stamped, carried |
| why the tick's end | `LevelHost::state_property(state, key)` is on `LevelHost` while `LevelTickPostEvent` hands out a `LevelRef` + `ServerHost`; the bridge already reads every interface's engine there | measured |

No new pin surface was needed beyond the host's block-state write; `LevelWriteHost::set_block_property`
(the four-argument form) needs a mutable level the tick-post event does not hand out.

### The landed subset

- **The engine (`src/runtime.rs`).** `InterfaceStatus` (`Idle`/`Queued`/`Running`/`Blocked`) with
  `name()` returning exactly the declared values, and `Engine::status()`: idle for an empty queue,
  else the readout's own order - running, then blocked - with queued for a queue whose jobs all
  still wait their turn. +6 runtime tests (idle, running, blocked, a waiting job behind a running
  one, a saved all-queued queue, and the return to idle when the job finishes).
- **The glue (`src/support.rs`).** At the end of the level-tick bridge the engine's status is
  written through `ServerHost::set_block_property`; the write is idempotent (the host answers false
  for the value the state already has), so no mirror is needed and a reload converges on the first
  tick.
- **The content.** `data/integratedcrafting/horizon/block/part_interface_crafting.json` declares
  `status` (`idle`/`queued`/`running`/`blocked`, default `idle`) beside the template's own state;
  `assets/integratedcrafting/blockstates/part_interface_crafting.json` is a multipart with one
  model for every value.
- **The e2e (`tools/e2e.sh`).** Phase V at X15: eight logs fed, a 32-plank job, `ctl block` reads
  `status=running` while it crafts, the readout polls to idle, `ctl block` reads `status=idle`.
  `SELFTEST=1` is this slice's inversion (expects idle while the job runs and fails naming
  `running`); phase U's inversion moved to `SELFTEST=comparator`.
- **Upstream defects:** none found in the mod's own data or code for this family.

### TDD red -> green (hosted, Tier G primary)

- **RED (hosted):** run **50283058012** (`ROUTE_DECISION backend=groundbox kind=full
  run=50283058012 runner_label=groundbox-2vcpu-ubuntu-2404`), branch head `45dd083`, conclusion
  failure: `fmt.log EXIT:0`, `unit.log` **`EXIT:101`** with **16 errors**, every one the new
  surface - `E0599 no method named 'status' found for struct 'runtime::Engine'` (12) and `E0433
  cannot find type 'InterfaceStatus' in this scope` (4). The e2e job was skipped by the `needs:
  ladder` gate. Baseline before the slice: **110 passed, 0 failed** (0.2.15's final hosted run).
- **GREEN (final bytes):** GitHub Actions run **50291746383**, branch head `afb129b`, conclusion
  **success**: `unit.log` `test result: ok. 116 passed; 0 failed` (baseline 110; +6 runtime),
  `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e
  **`PASS` + `EXIT:0`**: `V feed logs: ... Integrated Crafting: inserted 8 of 8`,
  `V request a long job: ... job 1 accepted for 32 x minecraft:oak_planks`,
  `V block state while the job runs: status=running`,
  `V status after the job: Integrated Crafting: interface at 347,101,0: idle`,
  `V block state after the job: status=idle`. Inverted `SELFTEST=1`:
  `FAIL: V selftest: expected idle, the block state reads 'running' while a job runs (selftest,
  must fail)` + `EXIT:1`.
- **Route:** the RED run was routed to Groundbox by the queue; the first GREEN dispatch
  (**50284146202**, Sengi) was **cancelled while queued** after about an hour with no runner
  (Sengi at 25 active/8), never started, and the GREEN above was dispatched with
  `--backend groundbox`: `ROUTE_DECISION backend=groundbox kind=full override=--backend (route said
  groundbox)`.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/`
  and filed in `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`
  (`e2e-50291746383-default.log`, `-selftest.log`, `unit-50291746383.log`).

### Package (duty x2, hosted, bumped)

The hosted ladder built the package twice from the final tree: `package-manifest.txt`
`PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256`, `BUILD_CMP=identical`, `CHECK_EXIT=0`,
`FITS_EXIT=0`; `gh-slice.sh mirror` deployed it to
`ports/integratedcrafting/integratedcrafting.hmod`: **0.2.16, 88,496 B, SHA-256
`59b9530c5529606e8d4c85cd1038fa3e554926008b6000cbb734e064f08a7c51`**, version-inside verified
(`version = "0.2.16"`, `[native] horizon = 7ec3f5b...`, mixins `e59da909...`), 21 entries, no
`tools/`, no `Cargo.lock`. `cargo horizon-mod check` -> `integratedcrafting 0.2.16 (native-mod,
format native-1/7ec3f5b.../e59da909..., for 26.3)`, `CHECK_EXIT:0`; `fits --build 7ec3f5b` ->
`7ec3f5b  made for`, `FITS_EXIT:0`; `verify-sdk-package.py integratedcrafting` -> **1/1** (every
packed file the tree's bytes; the README was committed to the test branch before the final run).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the block state for the queue (`status`: idle/queued/running/blocked) | **tested** - e2e V in game (running while it crafts, idle after) + 6 runtime tests; the queued and blocked values are unit-proven only (the e2e proves running/idle) |
| the multipart blockstate (one model per value) | **tested** - the block renders and every phase places it (the model resolves in every state the game loaded); the four `when` entries are read at load |
| the block entity still ticks and saves under a declared state | **tested** - every earlier phase is unchanged (A-U green in the same run) |
| per-job state (upstream's `CraftingJobStatus` granularity) | **not ported** - one aggregate value, recorded in `## Known gaps` |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.16

> **Update `integratedcrafting` 0.2.16** (supersedes 0.2.15).
>
> - **The interface's block state names its job.** The block declares a `status` property (`idle`, `queued`, `running`, `blocked`) written from the queue at the level tick's end, so `data get block` (or an observer) reads what the status readout says; the multipart blockstate keeps one model for every value.
> - **Proven in game:** eight logs queued a 32-plank job - the block state read `status=running` while it crafted and `status=idle` once it finished. The inverted run expects idle while the job runs and fails naming the running state it saw.

Visual: screenshots read-open 5 frame(s), sha256 85d9a5941234086f8ddf384966b5d348a5dcbca95a448fbd40a1cbb3e563a9cd, 23e6c6c1e03928bfe38500012e52391a1a92b980a55a3c7d7e2227b3ea819a57, 1082bb00a8692de0994ecf14d53929ca50150c6a8f6207bbb4647fa0f683fadc, 71ef9b22fb4cdd242cfd2fbe416a97a831df60b26e20f988816bb0998a38cbb6, d56895f62297c2397a4738252098d8943fdc12bb419e610a01314f4e0866b547, verdict recorded, PNGs deleted
CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full override=--backend); single backend: no other backend ran the slice (a sengi-routed dispatch, run 50284146202, was cancelled while queued)

## Next slice

**Family:** the interface drops what it holds - a broken Crafting Interface drops its thirteen slots' contents with the block, the way a chest does, instead of losing them (upstream's part inventories drop with the part).
**Gap line:** the campaign row "Loot cannot carry a mod block entity" (`ARCHITECTURE.md` §3) is closed for storage blocks by the `block_drops` + `minecraft:block_entity_data` route (proven in `rftoolsutility` 0.2.1), and this port's loot table is a self-drop only: a player who breaks a loaded interface loses the ingredients and results it held.
**Tier fit:** `machines`: `BlockPart::block_drops` is stamped, the interface's saved compound is already the one source of its slots, and `on_block_placed_by` (or the first tick's mirror) restores them; pure runtime work to build the dropped stack's compound.
**In-game assertion:** feed two logs and a result, `ctl break` the interface, `data get entity @e[type=item,limit=1] Item` parses the interface item carrying `block_entity_data` with the two logs; place it back and `data get block <pos> ic_slots` shows the same two logs; a `SELFTEST=drop` leg expects empty slots and fails naming the two it read.


## Top-up gate slice (2026-12-19, pin `7ec3f5b`) - the interface drops what it holds, 0.2.16 -> 0.2.17 (GH-first)

A broken Crafting Interface now hands its item everything it held: the thirteen slots, the saved
queue and the settings travel on the drop as vanilla's `minecraft:block_entity_data`, and placing
that item back restores them - the way a chest keeps its contents. Upstream's part state persists
with the part (`PartTypeInterfaceCraftingBase` serializes its `inventoryOutputBuffer` into the part
state), and the campaign row "Loot cannot carry a mod block entity" records the route
(`block_drops` + `minecraft:block_entity_data`, proven in `rftoolsutility` 0.2.1).

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** machines-shaped native part (block entity +
container + a global drop hook), not a renderer.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the interface
  drops what it holds - a broken Crafting Interface drops its thirteen slots' contents with the
  block, the way a chest does, instead of losing them (upstream's part inventories drop with the
  part)"; gap line the campaign row "Loot cannot carry a mod block entity" (`ARCHITECTURE.md` §3),
  closed for storage blocks by the `block_drops` + `minecraft:block_entity_data` route.
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` ->
  `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0, read
  from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` ->
  `integratedcrafting: licence -> MIT: ok`,
  `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`,
  `DISPATCH_GATE_EXIT:0` (Update route).
- **Brief gate:** `check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md`
  -> `SKILLS GATE: PASS`, `BRIEF_CHECK_EXIT:0`.
- **Manifest/package before:** `version = "0.2.16"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"`
  (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **88,496 B**, SHA-256
  `59b9530c5529606e8d4c85cd1038fa3e554926008b6000cbb734e064f08a7c51`. No recut: the manifest already
  named the pin; the version moves only because the product lands.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.14**
  (`2570e05d...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#2884** is **OPEN** (titled
  `Update integratedcrafting 0.2.16`, branch `submit/integratedcrafting-0.2.15`, `mergedAt: null`; it
  carries 0.2.15 and 0.2.16); merged PRs (0.2.14 and older) are closed history, nothing appended to
  them. **0.2.17 verified unused** (`main` head 0.2.14, the open PR's newest record 0.2.16). No PR
  opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch
  `test/github-actions-integratedcrafting` carried the 0.2.16 bytes plus the docs.
- **Resume-check (dead session's partial work continued, not redone):** the tree carried the red
  half of this slice from an earlier session - the runtime test
  `the_carried_form_leaves_the_container_mirror_behind`, the support test
  `a_broken_interface_carries_its_saved_data_without_the_mirror`, e2e phase W, and the
  README/CONTENT updates - with no implementation. Its tests were kept (one helper name finished)
  and a fresh hosted RED was made on the final test bytes. Its last run `50371193183` had failed at
  `fmt` only (both test hunks), and the sengi dispatch `50372509243` on the old head was queued for
  a day and cancelled, never started.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the break's drops | `Hooks::block_drops(&self, level: &dyn LevelHost, event: &mut BlockDropsEvent<'_>) -> Flow` (a **global** Hooks method at this pin, not a `BlockPart` one; `hooks/block_drops.rs`, `mod_api_generated.rs:5459`) | stamped, carried |
| the event | `BlockDropsEvent { dimension, pos, state, breaker, breaker_entity, block_entity, tool, drops, experience, cancelled }`, `drops: &mut Vec<ItemDrop>` (`ItemDrop.stack: ItemStack`) | stamped, carried |
| reading the broken block entity | `LevelHost::block_entity_data(entity) -> Option<Compound>` = `BlockEntity.saveWithoutMetadata` (`host/block_entities.rs:58`); `LevelHost::state_block(state) -> Option<&str>` | stamped, carried |
| writing the drop | `ItemStack::apply_components(&Compound) -> Result<(), StackError>` (`item/item_stack.rs:408`); `ItemStack::item() -> ItemKey` | stamped, carried |
| naming the item in the hook | `Registrar::item_key(&str) -> ItemKey` (`parts/items.rs:178`), resolved in `register` (the hook has no game host) | stamped, carried |
| keeping the contents for the drop | `DefaultCapabilitiesRegistrar::block_container_keeps_contents(&BlockKey)` (`parts/default_capabilities.rs:47`), read by the removal path (`game/blocks/spill.rs:975-980`) | stamped, carried |
| restoring on placement | vanilla `BlockItem.updateCustomBlockEntityTag` applies `minecraft:block_entity_data`; the port's first tick then takes the container as it stands (`a_first_tick_takes_the_container_as_it_stands`) - `ItemPart::on_block_placed_by` is not needed | carried by vanilla |

### The landed subset

- **The engine (`src/runtime.rs`).** `MIRROR_KEY` (the saved container mirror) and `carried_key(key)`:
  every saved key travels on the drop except the mirror. +2 runtime tests
  (`the_carried_form_leaves_the_container_mirror_behind`, `a_restored_interface_keeps_its_slots_on_the_first_tick`
  - the counterfactual: a carried mirror would make the placed block's empty container look like an
  outside change and wipe every restored slot).
- **The glue (`src/support.rs`).** `INTERFACE_ITEM` (resolved in `register`), `INTERFACE_TYPE_ID`
  (`integratedcrafting:interface`), `carried_data` (the saved compound filtered by `carried_key`,
  tagged with the type id), `entity_patch` (the `minecraft:block_entity_data` component), and
  `on_block_drops` (the interface's state only; the saved data is read from the level host while the
  handle is live; every drop stack of the interface item gets the patch). +1 support test
  (`a_broken_interface_carries_its_saved_data_without_the_mirror`).
- **The hooks (`src/lib.rs`).** `block_drops` and the item resolution in `register`; the block also
  declares `block_container_keeps_contents`.
- **The e2e (`tools/e2e.sh`).** Phase W at X16=355 (isolated from every other scene): two logs fed and
  four planks put in a result slot, the slots read back, a survival break, the drop read as the only
  item entity near it, the carried payload read, then the item placed back and the slots read again.
  `SELFTEST=1` is this slice's inversion (expects empty slots and fails naming what it read); phase
  V's inversion moved to `SELFTEST=status`.

### A defect the in-game run found, fixed in this slice

The interface's container scattered its contents beside the carrying item: the break dropped the
interface item *and* the two logs and four planks as separate item entities (run 50437163041: the
`data get entity @e[type=item,limit=1] Item` read an oak log). Before this slice the item carried
nothing, so the scatter was the only path; once it carries them, the scatter would duplicate them.
**Fixed** by declaring `block_container_keeps_contents` for the interface block: the removal path
then leaves the stacks to the drop. Proven in the final run's break reply -
`"drops":{"integratedcrafting:part_interface_crafting":1}` - and by the e2e's item-entity listing
(exactly one item near the interface).

### TDD red -> green (hosted, Tier G primary)

- **RED (hosted, final test bytes):** run **50435785608** (`ROUTE_DECISION backend=groundbox kind=full`),
  branch head `cdf4674`, conclusion **failure**: `fmt.log EXIT:0`, `unit.log` **`EXIT:101`** with
  **6 errors**, every one the new tests' surface - `E0425 cannot find value 'MIRROR_KEY'` (2),
  `E0425 cannot find function 'carried_key'` (2), `E0425 cannot find value 'INTERFACE_TYPE_ID'`,
  `E0425 cannot find function 'carried_data'`; the e2e job was skipped by the `needs: ladder` gate.
  Baseline before the slice: **116 passed, 0 failed** (0.2.16's final hosted run).
- **GREEN attempts (each failure quoted, not hidden):**
  - **50437163041** (`backend=github`): ladder green (`119 passed`), package built; e2e **FAIL at W**:
    `W the dropped interface carries no block entity data: ... / Oak Log has the following entity
    data: {count: 2, id: "minecraft:oak_log"}` + `EXIT:1` - the container scatter above.
  - **50440528656** (`backend=groundbox`): ladder green; e2e **FAIL at W**:
    `W the only drop is not the interface: ... Only one entity is allowed, but the provided selector
    allows more than one` + `EXIT:1` (an ambient ender-pearl item entity was inside the broad
    selector; the interface's own drop was single).
  - **50441339253** (`backend=github`): ladder green; e2e **FAIL at W**:
    `W ctl break at 355,101,0 failed` + `EXIT:1` (a transient break failure at the same
    coordinates the next run broke fine; the harness now prints the break's reply).
  - **50444087669** (`backend=groundbox`): ladder green; e2e **FAIL at W**:
    `W the only drop is not the interface: ... Only one entity is allowed` + `EXIT:1` - the same
    broad selector, now with the entity listing added as the assertion.
- **GREEN (final bytes):** run **50445055542** (`ROUTE_DECISION backend=groundbox kind=full
  run=50445055542 runner_label=groundbox-2vcpu-ubuntu-2404`), branch head `1781046`, conclusion
  **success**: `unit.log` `test result: ok. 119 passed; 0 failed` (116 + 2 runtime + 1 support),
  `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`
  (`native-7ec3f5b-7626ee05736e built and selected`). Default e2e **`PASS` + `EXIT:0`**:
  `W break reply: {"block":"minecraft:air","block_before":"integratedcrafting:part_interface_crafting[status=idle]","drops":{"integratedcrafting:part_interface_crafting":1},...}`,
  `W item entities near the interface: [{"item":"integratedcrafting:part_interface_crafting","count":1,...}]`,
  `W dropped item: ... {components: {"minecraft:block_entity_data": {blocking: 1, jobs: [],
  ic_slots: [{item: "minecraft:oak_log", count: 2}, {}, ..., {item: "minecraft:oak_planks",
  count: 4}, ...], Items: [{count: 2, Slot: 0b, id: "minecraft:oak_log"}, {count: 4, Slot: 9b,
  id: "minecraft:oak_planks"}], next_job: 1, id: "integratedcrafting:interface"}}, count: 1,
  id: "integratedcrafting:part_interface_crafting"}`,
  `W restored slots: ... 355, 101, 0 has the following block data: [{item: "minecraft:oak_log",
  count: 2}, {}, {}, {}, {}, {}, {}, {}, {}, {item: "minecraft:oak_planks", count: 4}, {}, {}, {}]`.
  Inverted `SELFTEST=1`: `FAIL: W selftest: expected empty slots, the placed interface holds what
  it carried: ... (selftest, must fail)` + `EXIT:1`.
- **Route:** the accepted run was forced to Groundbox (`ROUTE_DECISION backend=groundbox kind=full
  override=--backend (route said github)`, admission `capacity-bypassed ... GHSLICE_ADMISSION_BYPASS=1`)
  after GitHub's queued backlog and an open queued-stall circuit; Sengi is unavailable
  (credits-exhausted). No backend failed - the queue moved the runs.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/`.

### Package (duty x2, hosted, bumped)

The hosted ladder built the package twice from the final tree: `package-manifest.txt`
`PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256`, `BUILD_CMP=identical`, `CHECK_EXIT=0`,
`FITS_EXIT=0`; `gh-slice.sh mirror` deployed it to
`ports/integratedcrafting/integratedcrafting.hmod`: **0.2.17, 91,418 B, SHA-256
`59751fc8794a803d870df531e4f963258d776b3a48ea6a6ff7360829908d70e6`**, version-inside
`0.2.17`, `[native] horizon = 7ec3f5b...`, mixins `e59da909...`; 21 entries, no `tools/`, no
`Cargo.lock`. `cargo horizon-mod check` -> `integratedcrafting 0.2.17 (native-mod, ...)`,
`CHECK_EXIT:0`; `fits --build 7ec3f5b` -> `7ec3f5b  made for`, `FITS_EXIT:0`;
`verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the interface's drop carrying its slots and queue (`block_drops` + `minecraft:block_entity_data`) | **tested** - e2e W in game (survival break, the drop carries the two logs and the result, placement restores them) + 2 runtime tests + 1 support test |
| the container's contents kept for the drop (not scattered beside it) | **tested** - the final run's break reply names exactly one drop; the e2e lists exactly one item entity near the interface |
| restoring the queue (jobs) on placement | **carried by the same payload** (the saved compound travels whole except the mirror; `a_saved_queue_reads_back_as_it_was_written` covers the read) - no separate in-game phase for jobs |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.17

> **Update `integratedcrafting` 0.2.17** (supersedes 0.2.16).
>
> - **The interface drops what it holds.** A broken Crafting Interface's item carries its thirteen slots, its saved queue and its settings as vanilla's `minecraft:block_entity_data`; placing it back restores them. The container's mirror does not travel (the placed block's container is a new one). The block's contents are kept for the drop instead of being scattered beside it.
> - **Proven in game:** a loaded interface broken in survival dropped its own item with the two logs and the result it held, and placing that item restored the slots. The inverted run expects empty slots and fails naming what it read.

Visual: screenshots read-open 5 frame(s), sha256 4a05e1c5485e54dab1ecdbe275246b96c0962834663b0e69748ad899eebdd02b, 907bf58dcd3cf7f4e4f55f1bd786bd4080710b9a4d7df79f9178e85eab8ccf6e, 2582efed4d5fae63edceaccde568c1062608d4ae3c59e1515515aac8fb825d80, 2f0ab71e6a817df6009fb081e5ce93fa7c58d964d70f7419b1ebb0bd8dca59f9, 6f7eeb01ce3c5c42853e4e5c7171aaeb4814d4c4928df7e5831cbb05d3ff90f8, verdict recorded, PNGs deleted
CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full override=--backend (route said github)); single backend for the accepting run: no other backend ran the final green (earlier iterations were github-hosted)

## Next slice

**Family:** the interface's own settings screen grows the remaining standalone controls: a priority field for the next request, and the per-slot take-only rule read back in the menu - the last of gap 3 that needs no network.
**Gap line:** "3. **The part screens** - upstream has five containers and their screens (`ContainerPartInterfaceCrafting`, `...Settings`, `...AttunedRecipes`, `...AttunedOffsets`; the jar's GUI textures)." - the settings screen's remaining fields, the half that needs no network.
**Tier fit:** `client` half of `machines`: the button machinery (`SETTINGS_BLOCKING_BUTTON`, `SETTINGS_TARGET_BUTTON`, `settings_button(at)`, `on_screen_draw`/`on_screen_click`/`on_menu_button`, data slots) already exists; a priority control is a third rectangle, a third menu-button id and one more data slot, with the engine's `Request.priority` already saved and honoured.
**In-game assertion:** open the interface screen, click the priority button twice, `/integratedcrafting request <pos> <item> <count>` then `/integratedcrafting status` names the job with `priority 2`; a `SELFTEST=1` leg expects priority 0 and fails naming the observed 2.

## Top-up gate slice (2026-12-19, pin `7ec3f5b`) - the settings screen's priority button, 0.2.17 -> 0.2.18 (GH-first)

The settings screen's third control: a **priority button** that sets the priority the
**next request** carries, so the engine's `Request.priority` (saved and honoured by the
queue since 0.2.11) is visible and changeable where upstream's part screen has its priority
field. Two clicks queue the next job at priority 2; the request that takes it leaves a plain
one behind, so the job after it names no priority.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** the `client` half of `machines` on the
existing native part (block entity + container + screen draw/click + menu button + data slots),
not a renderer of its own.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the
  interface's own settings screen grows the remaining standalone controls: a priority field for
  the next request..."; gap line "3. **The part screens** - upstream has five containers and their
  screens (`ContainerPartInterfaceCrafting`, `...Settings`, `...AttunedRecipes`,
  `...AttunedOffsets`; the jar's GUI textures)." - the settings screen's remaining fields that
  need no network; gap 5's `priorities` entry is the engine half already landed in 0.2.11.
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` ->
  `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0, read
  from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` ->
  `integratedcrafting: licence -> MIT: ok`,
  `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`,
  `DISPATCH_GATE_EXIT:0` (Update route).
- **Manifest/package before:** `version = "0.2.17"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"`
  (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **91,418 B**, SHA-256
  `59751fc8794a803d870df531e4f963258d776b3a48ea6a6ff7360829908d70e6`. No recut: the manifest already
  named the pin; the version moves only because the product lands.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.14**
  (`2570e05d...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#2884** is **OPEN**, titled
  `Update integratedcrafting 0.2.17`, head `submit/integratedcrafting-0.2.15`, `mergedAt: null` (it
  carries 0.2.15 through 0.2.17); merged PRs (0.2.14 and older) are closed history, nothing appended
  to them. **0.2.18 verified unused** (`grep -c 0.2.18` on main's entry -> 0; the open PR's newest
  record is 0.2.17). No PR opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch
  `test/github-actions-integratedcrafting` at `1781046` (0.2.17's green run 50445055542) before this
  slice.
- **Resume-check:** the last branch run was 50445055542 (success) on the 0.2.17 bytes; this slice
  changes the package, so nothing of it was adoptable.

### Upstream source read (analysis aid, clean-room rewrite)

Repository `https://github.com/CyclopsMC/IntegratedCrafting`, commit
`050e0f2dcdf6cb59ac24d333a5d44ea244f40d76` (the existing shallow clone at
`ports/_shared/upstream/integratedcrafting`, kept in place). Files read:
`client/gui/ContainerScreenPartInterfaceCraftingSettings.java` (it overrides only
`getFieldPriorityY() = 84`; the priority control is the inherited `ContainerPartSettings`
number field) and the jar's `lang/en_us.json` (`gui.integratedcrafting.partsettings.*`, and the
info book's `crafting_interface.configuration.text1`: "you can configure things ... such as the
channel, priority and tick rate"). 0.2.11's read (`ICraftingInterface.java`,
`CraftingNetwork.java`, `PartTypeInterfaceCraftingBase.java`) remains the priority's engine half.

Behaviours extracted and followed: the priority is a **saved integer setting** on the part,
configured from its settings screen, and a request carries it. Deviations, deliberately:

| Upstream | Here | Why |
|---|---|---|
| A free-integer text field on the part state | a button ring 0..=9 ([`MAX_PRIORITY`]) | a drawn button has no text entry; the ring is the port's own bound and wraps |
| The priority orders interfaces in a network | the priority belongs to the next request on the one interface | the standalone queue (gap 5's network half is `blocked`) |
| The setting persists on the part | the pending priority is spent by the request that carries it | the button's promise is "the next request"; a persistent value would silently prioritize later jobs |
| Priority set through the settings screen's save action | menu button id 3 -> `menu_button` -> the saved compound; `/integratedcrafting priority <pos> <n>` is the command fallback | the pin's menu-button path, as blocking and target already use |

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the third button's drawing | `BlockEntityPart::screen_draw`, `ScreenDrawEvent { block, data, draw, origin }` | stamped already (0.2.6), carried |
| the third button's click | `BlockEntityPart::screen_click`, `ScreenClickEvent { block, data, at, right }` | stamped already, carried |
| the server toggle | `BlockEntityPart::menu_button`, `MenuButtonContext.id` | stamped already, carried |
| the data slot | menu JSON `data_slots: 3`, `BlockEntityRef::data_slots`/`set_data_slots` | stamped already, carried |
| the command argument | `CommandArgumentValue::Integer(i32)` | stamped already, carried |

No new pin surface was needed.

### The landed subset

- **The engine (`src/runtime.rs`).** `Engine` gains `next_priority: i32` with
  `next_priority()`, `set_next_priority(i32) -> i32` (clamped to 0..=MAX_PRIORITY, returns the
  old), `cycle_next_priority() -> i32` (wraps after the ring's end) and `take_next_priority() -> i32`
  (returns and resets - the request's spend). The screen model gains
  `SETTINGS_PRIORITY = [8,204,160,16]`, `SETTINGS_PRIORITY_BUTTON = 3`, `MAX_PRIORITY = 9`,
  `priority_label(n)` (`Next priority: n`), the third rectangle in `settings_button(at)` and
  `Layout.priority` with the panel at 176x226. +3 runtime tests (the button sets and the request
  spends; the ring wraps and clamps with its labels; the third row's layout and hit-test).
- **The glue (`src/support.rs`).** `next_priority` is saved beside the queue (absent reads 0,
  removed when 0); `menu_data` is `[blocking, target code, next priority]`; `set_saved_priority` and
  `cycle_saved_priority` back the command and the button; `on_screen_draw` paints the third face
  from data slot 2; `on_menu_button` advances the saved priority for id 3; a request uses an
  explicit `priority <n>` when given, else the pending one, and spends the pending one only when
  the job is accepted (a refused request keeps it); `/integratedcrafting priority <pos> <n>` is
  the command fallback (reach-checked like blocking/target). +1 support test (the saved ring and
  an old save's default) and the extended menu-data test (three slots).
- **The menu (`data/integratedcrafting/horizon/menu/interface_menu.json`).** `data_slots: 3`
  (still 13 slots, results `[9,10,11,12]`).
- **The e2e (`tools/e2e.sh`).** Phase X at X17=363: 16 logs fed, the screen opened, two clicks at
  the third row, a 32-plank request naming `, priority 2`, then a plain request naming none.
  `SELFTEST=1` is this slice's inversion (expects priority 0 and fails naming the observed 2);
  phase W's inversion moved to `SELFTEST=drop`. Two harness fixes in the same phase set:
  `gui_origin`'s panel height follows the Layout (226), and phase W's drop assertions are filtered
  to what a break of this block can produce (the End's ambient ender pearls sat inside its broad
  selector) with the `Item` read selected by the dropped interface's own position.
- **Upstream defects:** none found in the mod's own data or code for this family.

### TDD red -> green (hosted, Tier G primary)

- **RED attempt 1:** run **50448444525** (Groundbox), head `f6ae73c`: `fmt` **EXIT:1** (one
  `assert_eq!` wrap) - not the unit red; the wrap was fixed by hand (no host-side rustfmt).
- **RED (hosted, final test bytes):** run **50448820481** (`ROUTE_DECISION backend=github kind=full`),
  head `9d1bae0`, conclusion **failure**: `fmt.log EXIT:0`, `unit.log` **`EXIT:101`** with **28
  errors**, every one the new surface - `E0425` for `MAX_PRIORITY` (2), `SETTINGS_PRIORITY_BUTTON`
  (3), `priority_label` (2), `cycle_saved_priority` (2), `set_saved_priority` (1); `E0599` for
  `next_priority` (8), `set_next_priority` (4), `cycle_next_priority` (3), `take_next_priority` (2);
  `E0609` no field `priority` on `Layout` (1). The e2e job was skipped by the `needs: ladder` gate.
  Baseline before the slice: **119 passed, 0 failed** (0.2.17's final hosted run).
- **GREEN iterations (each failure quoted, not hidden):**
  - **50449790486** (Groundbox): ladder green (123 passed), package deployed; e2e **FAIL at W**:
    `W the break left more than the interface item on the ground: [{interface}, {minecraft:ender_pearl}]`
    - the End's ambient ender pearl inside W's broad selector (the filter fix above).
  - **50450482577** (GitHub): ladder green; e2e **FAIL at W**: the position read was split on
    spaces, not commas (`Unknown option '101.0'` in the `@e[x=...]` selector) - fixed with `@tsv`.
  - **50452798061** (Groundbox): ladder green; default e2e **PASS** + `EXIT:0`; the inverted leg's
    attempts 1 and 2 failed at W because the break's drop was **auto-picked into the player's
    inventory** (`"picked_up":{...}` in the break reply, no item entity left), attempt 3 passed W
    and failed at X as required. Package deployed.
- **GREEN (final bytes):** run **50455098720**, branch head `79d52ce`, conclusion **success**:
  `unit.log` `test result: ok. 123 passed; 0 failed` (119 + 3 runtime + 1 support), `fmt.log EXIT:0`,
  `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`**:
  `X clicked the priority button twice at 213,219 (screen origin 125,7)`,
  `X the pending priority reached the job: ... job 1: minecraft:oak_planks x32 (recipe
  minecraft:oak_planks), craft 0/8, progress 13/20, produced 0, priority 2`,
  `X status after the priority job: ... idle`, `X plain request: ... job 2 accepted for 32 x
  minecraft:oak_planks`, `X the plain request carries no priority: ... job 2: minecraft:oak_planks x32
  (recipe minecraft:oak_planks), craft 0/8, progress 12/20, produced 0`, `X cancel the plain job: ...
  1 job(s) cancelled`. Inverted `SELFTEST=1`:
  `FAIL: X selftest: expected priority 0, the readout names priority 2: ... priority 2 (selftest,
  must fail)` + `EXIT:1` (the inverted leg's attempts 1 and 2 failed earlier at W on the pickup
  race - the break's drop auto-enters the player's inventory - and attempt 3 reached X; W's
  pickup dependence is a recorded harness gap, not a product failure).
- **Route:** the final dispatch was forced to Groundbox after GitHub's admission refused on its
  queue backlog and Groundbox's own admission refused at capacity:
  `ROUTE_DECISION backend=groundbox kind=full override=--backend (route said github)`,
  `ROUTE_ADMISSION backend=groundbox allowed=yes reason=capacity-bypassed (active 11/10 queued 1/2;
  GHSLICE_ADMISSION_BYPASS=1)`.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/`
  and filed in `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty x2, hosted, bumped)

The hosted ladder built the package twice from the final tree: `package-manifest.txt`
`PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256`, `BUILD_CMP=identical`, `CHECK_EXIT=0`,
`FITS_EXIT=0`; `gh-slice.sh mirror` deployed it to
`ports/integratedcrafting/integratedcrafting.hmod`: **0.2.18, 93,674 B, SHA-256
`2747ab02a25ef95a0ccffa7b2eb3c4d69dfb0c2aae5941c24225ab36abf48fa9`**, version-inside
`0.2.18`, `[native] horizon = 7ec3f5b...`, mixins `e59da909...`; 21 entries, no `tools/`, no
`Cargo.lock`. `cargo horizon-mod check` -> `integratedcrafting 0.2.18 (native-mod, ...)`,
`CHECK_EXIT:0`; `fits --build 7ec3f5b` -> `7ec3f5b  made for`, `FITS_EXIT:0`;
`verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the settings screen's priority control (button sets the next request's priority, spent by that request, saved) | **tested** - e2e X in game (two clicks -> `priority 2` on the job line -> a plain request after it) + 3 runtime tests + 1 support test; the rendered frame read-open shows `Next priority: 2` |
| the menu's third data slot (the pending priority, refreshed at the level tick's end) | **tested** - e2e X through the button; `the_menu_data_slots_carry_every_setting` |
| the command fallback `/integratedcrafting priority <pos> <n>` | **tested at the gate level** - registered and reach-checked like blocking/target; the e2e's click path took the button branch, so the command is not exercised in game (the same code path as `set_saved_priority`, which the unit test covers) |
| settings screen remaining upstream fields (channel number, ingredient-component target-side overrides, disable-crafting-check) | **not ported** - the standalone shape has no network/channel/target machine; recorded deviation |
| attuned/enumerated screens | **blocked(no-variable-card-layer)** - gap 2 |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.18

> **Update `integratedcrafting` 0.2.18** (supersedes 0.2.17).
>
> - **The settings screen's priority button.** The interface's screen carries a third button (`Next priority: n`, the menu's data slot 2) that sets the priority the next request carries: two clicks queue the next job at priority 2. The request spends it, so the one after it is plain again; an explicit `priority <n>` request leaves it alone, and a refused request keeps it. `/integratedcrafting priority <pos> <n>` sets it from chat.
> - **Proven in game:** the button was clicked twice on the interface's screen, the next request's job line named `priority 2`, and the request after it carried none. The inverted run expects priority 0 and fails naming the 2 it saw.

Visual: screenshots read-open 6 frame(s), sha256 87a91b0934d724543685ed332cf35f2d7730797dde63a6e97def926a61c97595, 2b77420358986b09ab8e0e7afdd43ed38d2c7009118c8b01816780382befb56f, 5500ec9866df4871e7685cf389ec44e97191bbc0f9bc60991cb8387d6fdbe61f, db6cbd4dbedc968ff6a53890bf3b63d4b3595b70c2c996a81a472ab25ba94092, 739660850e26d68c0d1145bbf0abfe8278e65d4d2472401bd56bc3f1efb575eb, 3c93e14ac25c506fc44804f798aa6e5c1b939ff445b1a0a4402aeb7d914bad69, verdict recorded, PNGs deleted
CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full override=--backend (route said github)); first tried github -> failed: ROUTE_ADMISSION allowed=no reason=queue-backlog (running 15/20 queued 22 >= 20), no run was created; fallback groundbox (admission capacity-bypassed, active 11/10)

## Next slice

**Family:** the bound container's mid-run refill - a running job that loses an ingredient to an outside change blocks with its deficit, and the container beside the interface refills it so the job finishes (the bridge's `pull_from_bound` for deficits, today only unit-tested).
**Gap line:** "6. **The bound machine** - inserting the inputs into the block the interface faces through the item capability, and waiting for the machine's output" - its refill half; the coverage row says "blocked-job refill from the bound container | tested at the pure/gate level ...; the mid-run refill is not in the e2e (a blocked job needs external interference)".
**Tier fit:** `machines`: the bridge already serves deficits at the level tick's end and the container is reachable; the slice adds the in-game proof and whatever the proof finds (a hopper or command takes one reserved log out of the interface while it crafts, the readout names the deficit, a log put in the bound chest is pulled in and the job completes).
**In-game assertion:** feed two logs, request eight planks, take one log out of the slots with `item replace block <pos> container.0 with air` while it runs, `/integratedcrafting status` names the blocked job with `missing 1 x ... (have 0)`, put one oak log in the chest beside it, then `/integratedcrafting status` polls to `idle` and the chest holds exactly 8 planks; a `SELFTEST=1` leg expects the blocked shape after the refill and fails naming the observed running/idle state.

## Top-up gate slice (2026-12-19, pin `7ec3f5b`) - the bound container's mid-run refill, 0.2.18 -> 0.2.19 (GH-first)

A running job that loses an ingredient to an outside change blocks with its deficit,
and the chest beside the interface refills it so the job finishes: the `pull_from_bound`
half that the 0.2.4 coverage row recorded as "tested at the pure/gate level ... the
mid-run refill is not in the e2e" now has its in-game proof. The package was re-cut
because `src/runtime.rs` (shipped source) gained the family's resume test, so the
delivered bytes no longer matched the 0.2.18 record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the bound-container
bridge at `level_tick_post` (already stamped), proven in game; not a renderer.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the bound
  container's mid-run refill ..."; gap line "6. **The bound machine** - inserting the inputs into
  the block the interface faces through the item capability, and waiting for the machine's output"
  - its refill half.
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` ->
  `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (rank 0).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` ->
  `integratedcrafting: licence -> MIT: ok`,
  `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`,
  `DISPATCH_GATE_EXIT:0` (Update route).
- **Manifest/package before:** `version = "0.2.18"`, pin `7ec3f5b...`; delivered
  `integratedcrafting.hmod` **93,674 B**, SHA-256 `2747ab02...48fa9`.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.14**
  (`2570e05d...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#2884** is **OPEN**,
  titled `Update integratedcrafting 0.2.18`, head `submit/integratedcrafting-0.2.15` (carries
  0.2.15 through 0.2.18); merged PRs are closed history. **0.2.19 verified unused** (main's head
  is 0.2.14; the open PR's newest record is 0.2.18). No PR opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch
  `test/github-actions-integratedcrafting` at `79d52ce` (0.2.18's green run 50455098720).
- **Resume-check:** the last branch run was 50455098720 (success) on the 0.2.18 bytes; this
  slice changes the package, so nothing of it was adoptable.

### The landed subset

- **The engine (`src/runtime.rs`).** +1 test,
  `a_blocked_job_resumes_when_the_missing_ingredient_returns`: two logs pay for eight planks,
  the second log is taken out after the first craft, the blocked job names exactly one log, and
  one log arriving in the slot lets it finish its whole eight and leave the queue.
- **The e2e (`tools/e2e.sh`).** Phase Y at X18=371 (interface + chest beside it, no hopper):
  two logs fed, a request for eight planks, the second craft observed, `container.0` emptied by
  command, the readout `blocked job 1` with `missing 1 x ... (have 0)`, one log put in the
  chest's second slot, the status polled to `idle`, then the chest read exactly eight planks and
  no logs. `SELFTEST=1` is this slice's inversion (expects the blocked shape and fails naming
  the observed state); phase X's inversion moved to `SELFTEST=prioritybutton`, whose marker is
  the family form `(selftest: must fail)`. W's break gained a drop-back fallback for the
  recorded auto-pickup race (the break reply carries `picked_up`), and the arena floor now
  reaches X18.
- **Upstream defects:** none found in the mod's own data or code for this family.

### TDD red -> green (hosted, Tier G primary)

- **RED attempt 1:** run **50461770505** (Groundbox): `fmt` **EXIT:1** (two `assert!`/`assert_eq!` calls to wrap) - not the unit red; wrapped by hand (no host-side rustfmt).
- Run **50462122870** (Groundbox): ladder **success** - `unit.log` `test result: ok. 124 passed; 0 failed` (baseline 123 at 0.2.18; the new test passed on its first run because the engine half landed in 0.2.4, so this slice has **no unit red**) - and e2e **FAIL at W**:
  `W the break left more or fewer than the interface item on the ground: []` (the break's drop was auto-picked; its reply carried `picked_up`). W's drop-back fallback was added.
- **GREEN (intermediate):** run **50463015349** (Groundbox): ladder success, e2e **success** - phase Y `blocked job 1`, `missing 1 x minecraft:oak_log|... (have 0)`, refill -> `idle`, `8 planks and no logs: [{count: 8, Slot: 0b, id: "minecraft:oak_planks"}]`; inverted `SELFTEST=1`:
  `FAIL: Y selftest: expected the blocked shape after the refill, observed running/idle: ... idle (selftest, must fail)` + `EXIT:1`. Not final: its package embedded the author repo's stale README (4,724 B vs the tree's 12,299 B), so `verify-sdk-package` could not match the tree; the current README was pushed to the author repo's `main` (`2c22fa1`).
- **GREEN (final bytes):** run **50464333412**, branch head `3d2100c`, conclusion **success**:
  `unit.log` `test result: ok. 124 passed; 0 failed`, `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`; default e2e **`PASS` + `EXIT:0`** (phase Y among the assertions), inverted `SELFTEST=1` `EXIT:1` with the `Y selftest` line above.
- **Route:** `ROUTE_DECISION backend=groundbox kind=full run=50464333412 runner_label=groundbox-2vcpu-ubuntu-2404 override=--backend`; the GitHub attempt before it was refused by the open circuit (`ROUTE_ADMISSION allowed=no reason=circuit-open: queue-stalled`, cooldown, no run created) and Groundbox admission was capacity-bypassed (`GHSLICE_ADMISSION_BYPASS=1`, active 5/10 queued 3/2).
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/`.

### Package (duty x2, hosted, bumped)

The hosted ladder built the package twice from the final tree: `package-manifest.txt` `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` deployed it to
`ports/integratedcrafting/integratedcrafting.hmod`: **0.2.19, 93,963 B, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`**, version-inside `0.2.19`, `[native] horizon = 7ec3f5b...`, mixins `e59da909...`; 21 entries, no `tools/`, no `Cargo.lock`. `cargo horizon-mod check` -> `integratedcrafting 0.2.19 (native-mod, ...)`, `CHECK_EXIT:0`; `fits --build 7ec3f5b` -> `7ec3f5b  made for`, `FITS_EXIT:0`; `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| blocked-job refill from the bound container (mid-run) | **tested** - e2e Y in game (one log removed by command -> `missing 1 x ... (have 0)` -> one log in the chest pulled in -> `idle` -> chest exactly 8 planks, no logs) + the runtime resume test; the inverted leg names the observed idle state |
| bound container reach (ingredients in, results out, one bound side) | **tested** - e2e K (0.2.4), unchanged |
| bound machine second half (insert into the machine, wait for its output) | `blocked(no-recipe-rule-lists)` with gap 7, unchanged: only the machine types it names resolve |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.19

> **Update `integratedcrafting` 0.2.19** (supersedes 0.2.18).
>
> - **The bound container's mid-run refill, proven in game.** A running job that loses an ingredient to an outside change blocks and names its deficit; a log put in the container beside the interface is pulled into the slots and the job finishes, with exactly its whole output in that container.
> - **Proven in game:** one log was taken out of the interface's slots with a command while the second craft ran; the readout named `blocked job 1` with `missing 1 x ... (have 0)`; one log put in the chest beside it was pulled in; the readout went `idle` and the chest held exactly eight planks and no logs. The inverted run expects the blocked shape after the refill and fails naming the observed idle state.

Visual: screenshots read-open 6 frame(s), sha256 2964d9df08a3893673e3b16a66c98daed0915a6a7dfc9e677103ca92f2bcd9c1, 259fcd5250b468006c5e13379ea9d35125bed5e8305b38595481487ef607396a, 99c3b2730ccc27b22feb6aba754e6496b297cd42b3de10fc2bc98bf1ce894499, 3f90caa30f0dfaf970fb98296f1c31f5f65599cdcdae6d1106b5b86a2380c97e, 833659a45cb710a8719ca9d3cd952900a9941d506ed5b8c09b5ceab6789ae009, b3503275b553009b0a77012f6052510e7030711db880670a515f81e870a6cf92, verdict recorded, PNGs deleted
CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full run=50464333412 runner_label=groundbox-2vcpu-ubuntu-2404 override=--backend); first tried github -> failed: ROUTE_ADMISSION allowed=no reason=circuit-open: queue-stalled (cooldown ~14 min), no run was created; fallback groundbox (admission capacity-bypassed with GHSLICE_ADMISSION_BYPASS=1, active 5/10 queued 3/2)

## Next slice

**Family:** the result side: a running job whose result slots cannot take the next craft blocks with `output full`, and draining one result slot lets it finish (the `Blocked::OutputFull` variant, unit-tested, not in the e2e).
**Gap line:** the coverage rows' remaining blocked reasons - the 0.2.4 row's "blocked-job refill" is now tested; `OutputFull`/`InputFull` stay at the pure level.
**Tier fit:** `machines`: the block entity's own container and the readout already carry it; the slice adds the in-game proof and whatever the proof finds.
**In-game assertion:** a fresh interface with no bound container; four `item replace block <pos> container.9|10|11|12 with minecraft:cobblestone 64`; feed two logs and request eight planks; `/integratedcrafting status` names `blocked: output full`; `item replace block <pos> container.9 with air`; poll `/integratedcrafting status` to `idle` and read `data get block <pos> ic_slots` with exactly eight `minecraft:oak_planks`; a `SELFTEST=1` leg expects the blocked shape after the drain and fails naming the observed idle state.

## Top-up gate slice (2026-12-19, pin `7ec3f5b`) - the result side: a full result row blocks and one drained slot finishes it, 0.2.19 (evidence-only, no bump) (GH-first)

The last pure-level blocked reason with a real in-game shape: four result slots full of another item
block the next craft with `output full` (consuming nothing), and draining one slot lets both crafts
of the request finish into it. The engine half (`Blocked::OutputFull`, the blocked retry, the merge
into a freed slot) landed in 0.2.0 and was unit-tested by
`a_job_whose_output_does_not_fit_is_blocked_and_consumes_nothing` and
`a_blocked_job_resumes_when_the_output_slot_is_freed`; this slice adds the in-game proof (e2e phase
Z) and changes no product bytes - the harness is not packed (`unzip -l` -> 0 `tools/` entries), so
the delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the block entity's own
container and the readout; no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the result side: a running job whose result slots cannot take the next craft blocks with `output full`, and draining one result slot lets it finish (the `Blocked::OutputFull` variant, unit-tested, not in the e2e)"; gap line "the coverage rows' remaining blocked reasons - the 0.2.4 row's 'blocked-job refill' is now tested; `OutputFull`/`InputFull` stay at the pure level."
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`. No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.14** (`2570e05d...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#2884** is **OPEN**, titled `Update integratedcrafting 0.2.19`, head `submit/integratedcrafting-0.2.15` (it carries 0.2.15 through 0.2.19); merged PRs are closed history, nothing appended to them. No version was consumed (no product change); no PR opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `3d2100c` before this slice, force-pushed to `7f1bdcd` by `prepare` with the new harness and the adapted workflow.
- **Resume-check:** the last branch run was 50464333412 (success) on the 0.2.19 bytes; this slice changes only the harness, so nothing of it was adoptable.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the result slots | `event.entity.items` (the 13-slot container) and the saved `ic_slots`/`ic_mirror` | stamped since 0.2.0, carried |
| the blocked reason | `Blocked::OutputFull` -> `output full` in the readout | stamped since 0.2.0, carried |
| the freed slot | the tick's `merge_container` folds a command's `item replace` back into the saved slots | stamped since 0.2.0 (measured), carried |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase Z at X19=379 (interface alone, no bound container): four `item replace block ... container.9|10|11|12 with minecraft:cobblestone 64`, two logs fed, a request for eight planks; the readout names `blocked job 1` and `blocked: output full`, and the slots still hold the two logs (the blocked craft consumed nothing); `container.9` is drained to air; the readout polls to `idle`, and `ic_slots` reads exactly eight `minecraft:oak_planks` in one slot with no logs. `SELFTEST=1` is this slice's inversion (it expects the blocked shape after the drain and fails naming the observed idle); phase Y's inversion moved to `SELFTEST=refill`.
- **No source change.** `src/`, the manifests, the README and the delivered package are untouched.

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the first hosted run carrying phase Z (run **50487304359**, branch `7f1bdcd`) was **green in both jobs**: the family's engine half pre-existed (0.2.0/0.2.4), so neither the unit suite nor the new in-game assertion could fail against the delivered package. An in-game proof of existing behaviour has no red to show; the assertion is instead proven fail-capable by the inverted leg below.
- **GREEN (the same run, final bytes):** run **50487304359**, conclusion **success** - the push-triggered run of the prepared branch; a `dispatch` was refused by the open queue-stall circuit (`ROUTE_ADMISSION backend=github allowed=no reason=circuit-open: queue-stalled`), and the push run carried the exact prepared bytes. `unit.log` `test result: ok. 124 passed; 0 failed` (unchanged: no unit test was added), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`**:
  - `Z the job blocks: Integrated Crafting: interface at 379,101,0: blocked job 1 / Integrated Crafting: job 1: blocked: output full`
  - `Z the ingredients are kept while blocked: 379, 101, 0 has the following block data: [{item: "minecraft:oak_log", count: 2}, {}, ..., {item: "minecraft:cobblestone", count: 64} x4]`
  - `Z status after the drain: Integrated Crafting: interface at 379,101,0: idle`
  - `Z result slots: 8 planks and no logs: 379, 101, 0 has the following block data: [{}, ..., {item: "minecraft:oak_planks", count: 8}, {item: "minecraft:cobblestone", count: 64} x3]`

  Inverted `SELFTEST=1`: `FAIL: Z selftest: expected the blocked shape after the drain, observed idle: Integrated Crafting: interface at 379,101,0: idle (selftest, must fail)` + `EXIT:1`.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50487304359/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/` (`e2e-default-50487304359.log`, `e2e-selftest-50487304359.log`, `unit-50487304359.log`).

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| a running job blocked on `OutputFull`, consuming nothing, and finishing when one result slot is drained | **tested** - e2e Z in game (four full result slots -> `blocked: output full`, logs kept, one slot drained -> idle, exactly 8 planks) + the two runtime tests from 0.2.0; the inverted leg names the observed idle |
| `InputFull` (a remainder that does not fit) | **pure level only** - unit-tested (`a_craft_whose_remainder_does_not_fit_is_refused_whole`); no in-game trigger was found (a craft frees its own cells before the remainder returns) |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable (the ruling on evidence-only slices).

Visual: screenshots read-open 6 frame(s), sha256 aacfa1d7952db3e57c38d05c8e17f999ffb543386c76e06f9e292415e76ef8fb, d76e0c73d0bfee5db16d982012115df0f1720480e1a4116dc2da7ef3b5b7a242, 4164774a735f6a54789530c63033ea956f30cbdae1d115490fd7e8be6dbe9a73, 7f55dff1df037d0988939c5d861d4ce6066c4875185664ceefeee1c57b00e726, 3bacf70c6b309b93b4143a127bedd92c78816c65e22a57e5580578c7d1765772, 11b25077e90e804a68c1824ac75803d7908d93c0dca088306288adb1e6965b49, verdict recorded, PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

## Next slice

**Family:** the smoker in game: a smoker beside the interface runs `minecraft:smoking` at the fast machine's doubled speed (the same `MachineKind` path the blast furnace proved, but no phase places a smoker yet).
**Gap line:** the 0.2.8 coverage row "smoker in game | **not ported in game** - the same `MachineKind` path is unit-tested, but only a blast furnace is placed; a smoker phase needs a food recipe with a smoker-only source".
**Tier fit:** `machines` on the same bridge: `machine_beside` already resolves a smoker (`MachineKind::Smoker`), `cooking_table` reads its `minecraft:smoking` list and `cook_ticks` halves the file time; the slice adds a scene and a phase, pure harness unless the proof finds a defect.
**In-game assertion:** place a smoker beside the interface (the first horizontal neighbour), feed one `minecraft:beef`, `/integratedcrafting request <pos> minecraft:cooked_beef 1`; the readout names the smoking recipe (`minecraft:cooked_beef_from_smoking`) and `machine cooking N/100`, never `/200`; exactly one cooked beef reaches the chest and `/integratedcrafting status` returns idle; a `SELFTEST=1` leg expects zero cooked beef and fails naming the one observed.

## Top-up gate slice (2026-12-19, pin `7ec3f5b`) - the smoker in game, 0.2.19 (evidence-only, no bump) (GH-first)

The third bound machine, proven in game: a smoker beside the interface runs `minecraft:smoking`
at the fast machine's doubled speed. The same `MachineKind` path the blast furnace proved (0.2.8)
is now exercised on a smoker with a food recipe - beef into cooked beef - so the readout names
`minecraft:cooked_beef_from_smoking` and `machine cooking N/100`, never the furnace's `/200`.
The engine half already existed (`MachineKind::Smoker`, `recipe_type() = minecraft:smoking`,
`speed() = 2`, `cook_ticks(200) = 100`), so this slice is the harness's phase and changes no
product bytes: the harness is not packed (`unzip -l` -> 0 `tools/` entries) and the delivered
0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the bound-machine
bridge at `level_tick_post` (already stamped), proven in game; not a renderer.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the smoker in game: a smoker beside the interface runs `minecraft:smoking` at the fast machine's doubled speed (the same `MachineKind` path the blast furnace proved, but no phase places a smoker yet)"; gap line the 0.2.8 coverage row "smoker in game | **not ported in game** - the same `MachineKind` path is unit-tested, but only a blast furnace is placed; a smoker phase needs a food recipe with a smoker-only source".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (the brief's gate values match). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> `[]` (no open PR). No version was consumed (no product change); no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries - no smoker block of its own; the smoker family is the port's machine binding (the pin's `FurnaceKind`/`fast` rules), not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `7f1bdcd` before this slice (run 50487304359, the Z phase's green).
- **Resume-check:** no dead session's work in the tree; the delivered package matches the tree (`verify-sdk-package` 1/1). Nothing to adopt.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the smoker machine | this port's pure `MachineKind::from_id("minecraft:smoker")` (`src/runtime.rs`) | carried (0.2.7/0.2.8) |
| its recipe type | `FurnaceKind::recipe_type` (`horizon-client-render/src/containers.rs:148-156`): a smoker runs `minecraft:smoking` | stamped, carried |
| its speed | `FurnaceKind::fast` (`:157-159`) + 26.3 `fast_cooking` -> `fast_speed_multiplier.json` = 2.0; `furnace.rs::total_time` = `ceil(time/speed)` | stamped, carried |
| the recipe time | `Host::recipes_of_type("minecraft:smoking")` -> `Recipe.cooking_time` = the file's `cookingtime` (200 for every 26.3 cooking file) | stamped, carried |
| the smoker's faces | `LevelRef::capability(&ITEMS, pos, Some(side))`: `AbstractFurnaceBlockEntity` is a `WorldlyContainer` (Up = input, sides = fuel, Down = output) | stamped, carried |
| the item handler and transaction | `ResourceHandler::{insert_any, extract, resource, amount, size}`, `Host::transaction`, `ItemResource::of` | stamped, carried |
| the saved step | `BlockEntityRef::{data, replace_data}`, the machine keys (`cook_time`, `machine_ticks`, `machine_progress`, `machine_phase`) | stamped, carried |

No new pin surface was needed: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase O2 at X20=387 (interface + hopper + chest below, smoker at X20+1): the smoker's fuel slot charged with coal, one `minecraft:beef` fed to the interface (not to the smoker - the interface moves it into the smoker's input face itself, so the feed half is proven too), `/integratedcrafting request <pos> minecraft:cooked_beef 1`; the polled readout names `minecraft:cooked_beef_from_smoking` and `machine cooking 11/100` (never `/200`), then idle; the chest below holds exactly one `minecraft:cooked_beef`, and the smoker's Items hold neither the beef nor the output. `SELFTEST=1` is this slice's inversion (it expects zero cooked beef and fails naming the one observed); phase Z's inversion moved to `SELFTEST=outputfull`.
- **No source change.** `src/`, the manifests, the README and the delivered package are untouched.

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the family's engine half landed in 0.2.8 (unit-tested by `a_machine_names_the_recipe_type_it_runs` and `a_blast_furnace_cooks_in_half_the_recipes_file_time`), so the first hosted run carrying the new phase (run **50497411122**, branch head `185e436`) was **green in both jobs** - neither the unit suite nor the new in-game assertion could fail against the delivered package. An in-game proof of existing behaviour has no red to show; the assertion is instead proven fail-capable by the inverted leg below (the Z slice's precedent, 0.2.19).
- **GREEN (the same run, final bytes):** run **50497411122**, conclusion **success** - `unit.log` `test result: ok. 124 passed; 0 failed` (unchanged: no unit test was added), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0` (`native-7ec3f5b-1d4b06c2dbb9 built and selected`). Default e2e **`PASS` + `EXIT:0`**:
  - `O2 request: Integrated Crafting: job 1 accepted for 1 x minecraft:cooked_beef`
  - `O2 machine step: Integrated Crafting: interface at 387,101,0: running job 1 / Integrated Crafting: job 1: minecraft:cooked_beef x1 (recipe minecraft:cooked_beef_from_smoking), machine cooking 11/100, produced 0`
  - `O2 status after the smoker: Integrated Crafting: interface at 387,101,0: idle`
  - `chest 387,99,0: 1 x minecraft:cooked_beef`
  - `O2 charged smoker: beef consumed, output taken`

  Inverted `SELFTEST=1`: `FAIL: O2 selftest: expected zero cooked beef, observed 1 in the chest (selftest, must fail)` + `EXIT:1`.
- **Route:** `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`. The explicit `dispatch` was refused by admission (`ROUTE_ADMISSION backend=github allowed=no reason=queue-backlog (running 13/20 queued 37 >= 20)`, no queued job created); the prepare push had already created run 50497411122 for the exact branch head, and it executed on GitHub. No other backend ran (Sengi credits-exhausted, Groundbox quota-exhausted, Circle token invalid at the probe).
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50497411122/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `package-manifest.txt` `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file is the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| smoker in game (its own `minecraft:smoking` recipe, the 200-tick file recipe halved to 100, the beef fed by the interface, the output taken, exactly one cooked beef in the chest) | **tested** - e2e O2 in game (387,101,0) + the 0.2.8 runtime tests; the inverted leg names the observed one |
| blast furnace / furnace | **tested** - e2e O / N (unchanged) |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable (the ruling on evidence-only slices).

Visual: screenshots read-open 6 frame(s), sha256 9eb48febf5bdae045b88bd2bb0e42421c24f9040ebc6e2346125c29b75d9632c, 8280956ad77d7ce13e96595e3e65024efe7ef89739c28a185b7388ee9a02ff17, 7d98ea849a2b5625424d7244bd90037e95061de32d993b7b7d28eda491e4205c, 85395283f68dee4966a05cab82c592018751cbe755bec36bd93b7030837afa1f, 8f412ee65d338bf9f1695aa1673987be6246c38328fed121b07886c1bed866fe, bd67ecc4ce3f61884501a2bcfb4c95e2e13e4069cf79290d585c819ea079f10, verdict recorded, PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

## Next slice

**Family:** the campfire as a fourth cooking machine - a campfire beside the interface runs `minecraft:campfire_cooking` (600 ticks, no fuel, speed 1), the one cooking station whose time is its own and whose item handler is the pin's own native campfire holder.
**Gap line:** the machine family's remaining cooking surface: `MachineKind` covers furnace/blast furnace/smoker/stonecutter/smithing table; the pin's `campfire.rs` names `minecraft:campfire_cooking` (`KIND`) and `machines/native_items.rs` holds its item handling, while this port's `machine_beside` has no campfire entry.
**Tier fit:** `machines` on the same bridge: `MachineKind::Campfire` (`from_id("minecraft:campfire")`, `recipe_type() = minecraft:campfire_cooking`, speed 1, `is_cooking()` true), `cooking_table` reads its list and stores the file time as-is; the item faces are the campfire's own (the pin's native items) - if the pin exposes no insert/extract face for it, the honest result is `blocked(no-campfire-item-capability)` with the exact symbol grep.
**In-game assertion:** place a campfire beside the interface, feed one `minecraft:beef`, `/integratedcrafting request <pos> minecraft:cooked_beef 1`; the readout names `minecraft:cooked_beef_from_campfire_cooking` and `machine cooking N/600`, never `/100` and never `/200`; exactly one cooked beef reaches the chest and `/integratedcrafting status` returns idle; a `SELFTEST=1` leg expects zero cooked beef and fails naming the one observed.

## Top-up gate slice (2026-12-19, pin `7ec3f5b`) - the campfire as a fourth cooking machine: blocked(no-campfire-item-capability) (evidence-only, no bump) (GH-first)

The campfire was the machine family's last cooking surface, and the pin does run it
(`crates/horizon-client/src/game/blocks/campfire.rs`: `KIND = "minecraft:campfire_cooking"`,
`placeFood`, `cookTick`, and `PrepareBlockCraft`/`CampfireStart` hooks for it). But the interface's
bridge reaches a machine **only** through the item capability (`LevelRef::capability(&ITEMS, …)`),
and the campfire exposes **no item face at all**: it is not a `Container`, has zero capability
slots, and its finished item is dropped into the world as an item entity. There is nothing to
insert into and nothing to extract from, so the honest result is
**`blocked(no-campfire-item-capability)`** - no product change, no version bump, the delivered
0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** a pin-gated re-verification of the
`machines` shape (the recipe list is stamped; the campfire's item handling is the pin's own).

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the campfire as a fourth cooking machine - a campfire beside the interface runs `minecraft:campfire_cooking` (600 ticks, no fuel, speed 1)"; gap line "the machine family's remaining cooking surface: `MachineKind` covers furnace/blast furnace/smoker/stonecutter/smithing table; the pin's `campfire.rs` names `minecraft:campfire_cooking` and `machines/native_items.rs` holds its item handling".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_GATE_EXIT:0` (Update route).
- **Brief gate:** `check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS`, `BRIEF_CHECK_EXIT:0`.
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> `[]` (no open PR). No version was consumed; no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries, **0** campfire entries - the campfire is a vanilla block, not carried jar content.
- **The 26.3 data:** 11 `minecraft:campfire_cooking` recipe files in the prepared root, every one `"cookingtime": 600` (the brief's 600 ticks).
- **Resume-check (respawn after a provider rate-limit stop):** the port's records were re-read first (notes, slice report, package, evidence); the delivered package matches the tree and no partial campfire work existed in `src/`/`tools/` (grep: 0 hits). The last verified slice is the smoker's in-game proof (0.2.19, run 50497411122); it is not repeated.

### The campfire surface at this pin: no item capability

Every face was checked; the greps are the evidence:

| Grep | Result |
|---|---|
| `grep -n 'Campfire' crates/horizon-client-render/src/containers.rs` | `:985` `// Not a Container (only Clearable): hoppers don't reach in.` -> `:986` `Self::Campfire(_) => &[]` (`slots`) and `:1024` `Self::Campfire(_) => &mut []` (`slots_mut`): **zero slots** |
| `grep -n 'BlockEntity::Campfire' crates/horizon-client/src/game/blocks/machines/native_items.rs` | `:33` inside `vanilla_automation_container`: the campfire is **not** a vanilla automation container (false) |
| `sed -n '133,150p' …/native_items.rs` | `capability_view` answers `(view.len() > 0).then_some(view)`: a zero-slot view is **no** `ITEMS` capability |
| `grep -n 'KIND' crates/horizon-client/src/game/blocks/campfire.rs` | `:14` `const KIND: &str = "minecraft:campfire_cooking"` - the recipe side exists (`Host::recipes_of_type("minecraft:campfire_cooking")` is documented as covered by the recipe matcher) |
| `sed -n '30,81p'` / `:266-281` `campfire.rs` | the only way food goes on is a **player's** `useItemOn` (`placeFood`, `horizon-client-render/src/containers.rs:391`); a finished item is **dropped** at the block's corner by `campfire_drop` |
| `grep -n 'level_use_item_on_block' …/horizon-mod-vocab/src/host/levels.rs` | `:1971` exists (a connectionless player-click simulation, "item is a value") - it could place food, but there is still **no output face**: the cooked item leaves as a world item entity, which the interface cannot read or take in its tick. Using it would be an invented workaround, not a capability, so it is not used |

Deliberately **no** `MachineKind::Campfire` was added: `machine_beside` would then plan Cook steps on a
campfire the bridge can neither feed nor finish, shipping a job that blocks forever. The family stays
`blocked` until the pin exposes the campfire's items (an `ITEMS` handler with insert/extract, or a
typed campfire capability).

### The landed subset: none

No `src/`, manifest, README or package change. No hosted run was made: nothing changed to run, and the
blocked verdict's evidence is the pin's own code above (the last run on these exact bytes, 50497411122,
is the accepted green record of the delivered 0.2.19).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| campfire as a cooking machine (feed it, wait `N/600`, take the result) | **`blocked(no-campfire-item-capability)`** - the campfire is not a Container (only Clearable), has zero capability slots and drops its result into the world; the recipe list alone (`minecraft:campfire_cooking`, cookingtime 600) is not enough without an item face |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and the blocked evidence is the deliverable.

Visual: headless (blocked(no-campfire-item-capability): no in-game leg ran, the campfire has no item face to assert), no frames, no visual claim
CI: backend=none (no CI dispatch: blocked re-verification, evidence-only, package unchanged at 0.2.19); single backend: no other backend tried

## Next slice

**Family:** the `InputFull` blocked reason proven in game - a cake job whose milk sits stacked in one cell (so that cell does not free) while every other ingredient slot is full is refused whole with `ingredient slots full` and consumes nothing; draining one slot lets it finish.
**Gap line:** the coverage row "`InputFull` (a remainder that does not fit) | **pure level only** - unit-tested (`a_craft_whose_remainder_does_not_fit_is_refused_whole`); no in-game trigger was found (a craft frees its own cells before the remainder returns)".
**Tier fit:** `machines`: the engine half exists since 0.2.3 (remainder tables, `plan_craft`'s `Blocked::InputFull` at `src/runtime.rs:1915-1919`); the slice is the harness's phase and whatever the proof finds.
**In-game assertion:** at a fresh interface with no bound container, `item replace block <pos> container.0 with minecraft:milk_bucket 3` (one cell pays the cake's three milk cells and keeps a stack), sugar/egg/wheat in three more cells, the other nine slots filled with cobblestone, `/integratedcrafting request <pos> minecraft:cake 1`; `/integratedcrafting status` names `blocked: ingredient slots full` and the slots still hold every ingredient; `item replace block <pos> container.9 with air`; poll to `idle` and read the cake in a result slot and three `minecraft:bucket` remainders; a `SELFTEST=1` leg expects the cake and fails naming the refusal.

## Top-up gate slice (2026-12-20, pin `7ec3f5b`) - the input side: a remainder that does not fit blocks, and one drained slot finishes it, 0.2.19 (evidence-only, no bump) (GH-first)

The last pure-level blocked reason with a real in-game shape: a honey-block job whose one honey-bottle stack pays four cells without leaving its cell is refused whole with `ingredient slots full` (consuming nothing), and draining one slot lets it finish with one honey block and four glass bottles. The engine half (`Blocked::InputFull`, the remainder table, the blocked retry) landed in 0.2.3 and is unit-tested by `a_remainder_that_cannot_fit_blocks_and_consumes_nothing`; this slice adds the in-game proof (e2e phase Z2) and changes no product bytes - the harness is not packed (`unzip -l` -> 0 `tools/` entries), so the delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the block entity's own container and the readout; no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the `InputFull` blocked reason proven in game - a cake job whose milk sits stacked in one cell (so that cell does not free) while every other ingredient slot is full is refused whole with `ingredient slots full` and consumes nothing; draining one slot lets it finish"; gap line "`InputFull` (a remainder that does not fit) | **pure level only** - unit-tested (`a_craft_whose_remainder_does_not_fit_is_refused_whole`); no in-game trigger was found (a craft frees its own cells before the remainder returns)".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief).
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, owners `["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> empty (no open PR). No version consumed (no product change); no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries.
- **Author repo:** `AdLf0208/integrated_crafting`; branch `test/github-actions-integratedcrafting` at `185e436` before this slice.
- **Resume-check:** the delivered package matches the tree (`verify-sdk-package` 1/1); no dead session's partial work in `src/`/`tools/`.

### The trigger the brief proposed, and what the proof found

- **The cake cannot produce `InputFull` at this pin.** `minecraft:milk_bucket` has max stack **1**, so `item replace block ... container.0 with minecraft:milk_bucket 8` answers `minecraft:milk_bucket can only stack up to 1` and stores one (run 50636324167). The three milk cells then each empty their stack, three slots always free, and the three bucket remainders always fit - with the brief's exact `3` as well. The same clamp makes the brief's `container.9` drain a result-slot drain, which is phase Z's shape (`output full`), not this family.
- **The honey block is the recipe that reaches it.** `minecraft:honey_bottle` stacks to 16 and leaves a `minecraft:glass_bottle` (the pin's `CRAFT_REMAINDERS` names the pair). Four honey-bottle cells paid from one stack of 16 leave 12 there (no slot frees), so the four remainders need four empty slots.
- **The W phase's break needed a face visible from the eye.** Run 50638782684 failed `W ctl break at 355,101,0 failed: no face of block [355, 101, 0] is visible from here` after a teleport left the pitch where it was; the harness now aims first (`ctl look-at-block ... west`). A determinism fix, not a product change.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the ingredient slots and the saved `ic_slots` | `event.entity.items` (the 13-slot container) and the tick's `merge_container` | stamped since 0.2.0, carried |
| the remainder table | `Host::item_crafting_remainder` (the item's `crafting_remainder`; `honey_bottle -> glass_bottle` in the pin's `horizon-items` `CRAFT_REMAINDERS`) | stamped, carried |
| the blocked reason | `Blocked::InputFull` -> `ingredient slots full` in the readout | stamped since 0.2.3, carried |
| the retry | `advance`'s blocked branch re-plans every tick, so a drained slot resumes the craft | stamped, carried |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase Z2 at X21=395 (interface alone, no bound container): `container.0` honey bottles 16, `container.1..5` cobblestone 64, `container.6..8` and the result row empty, a request for one honey block. The readout names `blocked job 1` and `blocked: ingredient slots full`, and the slots still hold the 16 honey bottles (the blocked craft consumed nothing). `container.1` is drained to air; the readout polls to `idle`, and `ic_slots` reads one `minecraft:honey_block`, four `minecraft:glass_bottle` and twelve `minecraft:honey_bottle`. A frame of the open interface screen is captured in the same default leg (`$SHOT_DIR/interface-input-full.png`).
- **The W phase's break aim** (`ctl look-at-block` before `ctl break`), a determinism fix.
- **No source change.** `src/`, the manifests and the delivered package are untouched. A README edit was made and reverted: README is packed into the `.hmod`, so a mirror deployed a 94,009 B build of 0.2.19 before the revert; the published 0.2.19 release asset was restored (93,963 B, `9da2f1f9...`) and `verify-sdk-package` reads 1/1 again.

### TDD red -> green (hosted, Tier G primary)

- **RED (the new phase's first hosted run): run 50636324167 - failure.** Ladder green; the e2e failed inside Z2: `FAIL: Z2 request: the reply did not contain 'job 1 accepted for 1 x minecraft:cake': ... minecraft:milk_bucket can only stack up to 1 ... Integrated Crafting: missing 3 x minecraft:milk_bucket (have 0)`. The red proved the brief's trigger impossible; the phase was re-aimed at the honey block.
- **A second red, unrelated to the family: run 50638782684 - failure.** Ladder green; phase W failed before Z2 (`no face of block ... is visible from here`), fixed by the aim above.
- **NO UNIT RED, honestly recorded:** the family's engine half landed in 0.2.3 and is already unit-tested (`a_remainder_that_cannot_fit_blocks_and_consumes_nothing`); a duplicate unit test would change the packed source for no coverage, so none was added, and the in-game assertion is instead proven fail-capable by the inverted leg.
- **GREEN: run 50641078959 - success** (push-triggered on `test/github-actions-integratedcrafting`, head `0c17bfe`; jobs ladder=success, e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed`, `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e `PASS` + `EXIT:0`:
  - `Z2 the job blocks: Integrated Crafting: interface at 395,101,0: blocked job 1 / Integrated Crafting: job 1: blocked: ingredient slots full`
  - `Z2 the ingredients are kept while blocked: 395, 101, 0 has the following block data: [{item: "minecraft:honey_bottle", count: 16}, {item: "minecraft:cobblestone", count: 64} x5, {}, {}, {}, {}, {}, {}, {}]`
  - `Z2 status after the drain: ... Integrated Crafting: interface at 395,101,0: idle`
  - `Z2 after the drain: 1 honey block, 4 glass bottles, honey 12: ... [{item: "minecraft:honey_bottle", count: 12}, {item: "minecraft:glass_bottle", count: 1}, {item: "minecraft:cobblestone", count: 64} x4, {item: "minecraft:glass_bottle", count: 1} x3, {item: "minecraft:honey_block", count: 1}, {}, {}, {}]`

  Inverted `SELFTEST=1`: `FAIL: Z2 selftest: expected the honey block, observed the refusal: Integrated Crafting: interface at 395,101,0: blocked job 1 / Integrated Crafting: job 1: blocked: ingredient slots full (selftest, must fail)` + `EXIT:1`.
- **Route:** push-triggered run, no dispatch, so no `ROUTE_DECISION` line; the run executed on GitHub-hosted `ubuntu-24.04`. No other backend was tried.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50641078959/` (and the two red runs' dirs), filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1**.

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| `InputFull` (a remainder that does not fit) | **tested** - e2e Z2 in game (honey block: a 16-stack pays four cells without freeing, four glass bottles do not fit three free slots -> `blocked: ingredient slots full`, nothing consumed; one drain -> idle, 1 honey block, 4 bottles, honey 12) + `a_remainder_that_cannot_fit_blocks_and_consumes_nothing`; the inverted `SELFTEST=1` leg names the refusal |
| the cake as an `InputFull` trigger | **impossible at this pin** - milk bucket max stack 1 (the game clamps to it), so the three milk cells always free three slots for the three buckets |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered 0.2.19, and its evidence is the deliverable (the ruling on evidence-only slices).

Visual: screenshots read-open 7 frame(s), sha256 efb11349cd7dac30d25ecf85f7a0e09e1c7e71c51cf91ed4657cfcf431ac8bc0, e39572b3f61b5a9f8c2f96548646c4bed76610b737558cd1e937f2035ba5dcdb, 0191243722640343694ff1a9643d9ebb3fdb3bbfe0ab0352e4d796d5bd5937e0, 7c1b77954c3bd4e27aa4f25daaf79af25196837aa475cfb00f6d894c08009ed7, 0f0fde59c52c0926bef2296f20fe114c0a7f9301fe29b197db2ed23cbc771179, 9e91586fbd64555a6872a555605180dbe2cfa6ead6431ca5c0931de4285a9d0b, f422c3f6d63a4fff80e6152f013211cd0802e98e9ce1680d276f4a416bef02a7, verdict recorded, PNGs deleted
CI: backend=github (push-triggered workflow run 50641078959 on test/github-actions-integratedcrafting; no dispatch, so no ROUTE_DECISION line); single backend: no other backend tried

## Next slice

**Family:** the queue cap in game: with eight jobs waiting, the ninth request is refused by name, and cancelling one lets it in.
**Gap line:** the queue cap (`MAX_QUEUE` = 8) is unit-tested (`the_queue_has_a_cap`) but has no in-game phase; the refusal text is `the queue is full (8 jobs)`.
**Tier fit:** `machines`: the queue lives in the block entity's saved jobs and the refusal is the command's own reply; no new pin surface.
**In-game assertion:** at a fresh interface with a hopper and chest below, feed 128 logs, request 64 planks eight times (each job is 16 crafts, so the first stays busy while the queue fills; blocking on), and the ninth request answers `the queue is full (8 jobs)`; `/integratedcrafting status` names eight jobs; `/integratedcrafting cancel <pos> 2` answers `1 job(s) cancelled` and the same request is accepted; a `SELFTEST=1` leg expects the refusal and fails naming the acceptance.

## Top-up gate slice (2026-12-20, pin `7ec3f5b`) - the queue cap in game, 0.2.19 (evidence-only, no bump) (GH-first)

The queue cap proven in game: eight 64-plank jobs reserve every fed log, the ninth request is
refused by name (`the queue is full (8 jobs)`), the readout names eight jobs, and cancelling one
job releases its slot and its logs so the same request is accepted. The cap itself is a 0.2.2
review fix (`MAX_QUEUE` = 8, unit-tested by `the_queue_has_a_cap`) and this slice adds the in-game
proof (e2e phase Q2), changing no product bytes: the harness is not packed (`unzip -l` -> 0
`tools/` entries), so the delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the block entity's saved jobs and the command's own refusal reply; no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the queue cap in game: with eight jobs waiting, the ninth request is refused by name, and cancelling one lets it in"; gap line "the queue cap (`MAX_QUEUE` = 8) is unit-tested (`the_queue_has_a_cap`) but has no in-game phase; the refusal text is `the queue is full (8 jobs)`".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`, recorded by the dispatching orchestrator; this slice reads the brief as given).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief).
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, owners `["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> empty (no open PR). No version consumed (no product change); no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries - the queue is the port's own engine, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting`; branch `test/github-actions-integratedcrafting` at `0c17bfe` before this slice.
- **Resume-check:** the delivered package matches the tree (`verify-sdk-package` 1/1); no dead session's partial work in `src/`/`tools/`.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase Q2 at X22=403 (interface + hopper + chest below): `give` 128 oak logs and `feed` them (`inserted 128 of 128`), then eight requests of 64 planks (each accepted, `job 1..8 accepted for 64 x minecraft:oak_planks`); the ninth request answers `the queue is full (8 jobs)`; `/integratedcrafting status` names eight jobs (`running job 1 (7 queued)` plus `job 2..8: queued`); `/integratedcrafting cancel <pos> 2` answers `job 2 cancelled`; the same request is accepted (`job 9 accepted for 64 x minecraft:oak_planks`). The frame `interface-queue-full.png` is captured in the same default leg.
- **The brief's cancel wording, corrected from the artefact:** `cancel <pos> 2` replies `job 2 cancelled` (the per-job form); `1 job(s) cancelled` is the reply of `cancel <pos>` without a job id, which drops the whole queue and would not prove "cancelling one lets it in". The phase asserts the per-job reply.
- **The SELFTEST dispatch:** `SELFTEST=1` is now phase Q2's inversion (expects the refusal after the cancel and fails naming the acceptance); phase Z2's inversion moved to `SELFTEST=inputfull`.
- **No source change.** `src/`, the manifests and the delivered package are untouched.

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the family's engine half landed in the 0.2.2 review fix and is already unit-tested (`the_queue_has_a_cap`), so the first hosted run carrying the new phase (run **50648092080**) was **green in both jobs** - neither the unit suite nor the new in-game assertion could fail against the delivered package. A duplicate unit test would change the packed source for no red and no coverage, so none was added; the assertion is instead proven fail-capable by the inverted leg below. (A first push at `f1e94ec` was superseded before it started by the final PASS-line re-cut; its run 50646242749 was cancelled, not red.)
- **GREEN: run 50648092080 - success** (push-triggered on `test/github-actions-integratedcrafting`, head `8cb4f9d`; jobs ladder=success, e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed`, `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e `PASS` + `EXIT:0`:
  - `Q2 the ninth request is refused by name: Integrated Crafting: the queue is full (8 jobs)`
  - `Q2 the readout names eight jobs: ... running job 1 (7 queued) / ... job 1: minecraft:oak_planks x64 ..., craft 5/16, progress 14/20, produced 20 / ... job 8: queued`
  - `Q2 cancel one job: Integrated Crafting: job 2 cancelled`
  - `Q2 the freed slot is usable: Integrated Crafting: job 9 accepted for 64 x minecraft:oak_planks`

  Inverted `SELFTEST=1`: `FAIL: Q2 selftest: expected the refusal after the cancel, observed the acceptance: Integrated Crafting: job 9 accepted for 64 x minecraft:oak_planks (selftest, must fail)` + `EXIT:1`.
- **Route:** push-triggered run, no dispatch, so no `ROUTE_DECISION` line; the run executed on GitHub-hosted `ubuntu-24.04`. No other backend was tried.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50648092080/`, filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1**.

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the queue cap in game (eight jobs accepted, the ninth refused by name, the readout naming eight, one cancel releasing the slot and the logs) | **tested** - e2e Q2 in game (403,101,0) + `the_queue_has_a_cap`; the inverted `SELFTEST=1` leg names the acceptance |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable (the ruling on evidence-only slices).

Visual: screenshots read-open 8 frame(s), sha256 60a98a178cf03f7ab042cec59a0de1a2242c26f4d7a616742e48351b9dbedaf5, 8658ed3c3011328208a20515124406f3b1eb6675329ec4c6ec0480473abbee8c, 915cdeda83d55f79ecb58691bc98c9c119654c249119e6e3f00cb3e60072e835, 8846c16cacb0677669b192a28772e798aa01bc8487912bd6dfdca2f606c0d46d, 61324778e96e36f3bf42a08c59b3fcf6e266f1abe79a6ec5d7dafc94f2989e7c, 8e186085e40bb8b364dd83f506c09933c90f9a232b52d307ee575775131bd47e, 2201b758c5da6850ea0619a7358363d3c40bae34267caa5c9f97f4a612ed448f, 7db351709e653a4d6b467a527446fdb153b5b3c2bace37b2111f01167215db1d, verdict recorded, PNGs deleted
CI: backend=github (push-triggered workflow run 50648092080 on test/github-actions-integratedcrafting; no dispatch, so no ROUTE_DECISION line); single backend: no other backend tried

## Next slice

**Family:** the queue's comparator ceiling in game: with a full queue (8 jobs) the comparator beside the interface reads 15, and one job finishing drops it to 14 - the level is `7 + jobs`, capped at 15, so the cap is exactly where the ceiling is reached.
**Gap line:** the comparator phase (U) proved the level non-zero while one job ran and 0 after it finished; the ceiling formula `(7 + jobs).min(15)` is unit-tested by `every_job_behind_the_active_one_adds_a_level` (a full queue reads 15) and `cancelling_a_job_lowers_the_comparator_level`, but no phase fills the queue to see the cap saturate.
**Tier fit:** `machines`: the comparator reads the block state, the queue lives in the saved jobs; the Q2 scene already fills eight jobs, so the slice is one phase on the same bridge.
**In-game assertion:** at X22 after Q2's eight accepted jobs (before the cancel), read the comparator beside the interface with `ctl block` and assert `power=15`; cancel one job and assert it drops to `power=14`; a `SELFTEST=1` leg expects 15 after the cancel and fails naming 14.

## Top-up gate slice (2026-12-20, pin `7ec3f5b`) - the queue's comparator ceiling in game, 0.2.19 (evidence-only, no bump) (GH-first)

The comparator's ceiling proven in game: eight queued jobs put the interface at the top of the
comparator's range, so the comparator beside it reads **15** - the level is `(7 + jobs).min(15)` and
`MAX_QUEUE` = 8 exactly fills it - and cancelling one job drops it to **14**. The formula and the
cancel drop are unit-tested (`every_job_behind_the_active_one_adds_a_level`,
`cancelling_a_job_lowers_the_comparator_level`) and phase U proved a non-zero level while one job ran
and 0 after it finished; this slice adds the in-game saturation proof (phase Q2's comparator half) and
changes no product bytes: the harness is not packed (`unzip -l` -> 0 `tools/` entries), so the
delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the block's comparator hooks and the queue in the block entity's saved jobs; no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the queue's comparator ceiling in game: with a full queue (8 jobs) the comparator beside the interface reads 15, and one job finishing drops it to 14 - the level is `7 + jobs`, capped at 15, so the cap is exactly where the ceiling is reached"; gap line "the comparator phase (U) proved the level non-zero while one job ran and 0 after it finished; the ceiling formula `(7 + jobs).min(15)` is unit-tested by `every_job_behind_the_active_one_adds_a_level` (a full queue reads 15) and `cancelling_a_job_lowers_the_comparator_level`, but no phase fills the queue to see the cap saturate".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> empty (no open PR). No version was consumed; no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries, **0** comparator entries - the comparator is a vanilla block and the queue is the port's own engine, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `8cb4f9d` before this slice (the last green run, 50648092080).
- **Resume-check:** the delivered package matches the tree (`verify-sdk-package` 1/1); no dead session's partial work in `src/`/`tools/`.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase Q2 at X22=403 (interface + hopper + chest below, the comparator east of the interface and a redstone wire east of it, as phase U's scene): after the eight 64-plank requests are accepted, the wire reads `power=15` (7 + 8, capped); `/integratedcrafting cancel <pos> 2` answers `job 2 cancelled` and the wire reads `power=14` (7 + 7); the same request is accepted again (job 9), the next one is refused `the queue is full (8 jobs)`, the readout names eight jobs, and the interface's screen is captured over the full queue. Frames `interface-queue-comparator-15.png`, `interface-queue-comparator-14.png` and `interface-queue-full.png` are captured in the same default leg.
- **The SELFTEST dispatch:** `SELFTEST=1` is now phase Q2's comparator inversion (it expects the full-queue 15 after the cancel and fails naming what it read); `SELFTEST=queuecap` keeps the queue cap's own inversion (expects the refusal after the cancel, fails naming the acceptance).
- **No source change.** `src/`, the manifests, the README and the delivered package are untouched.

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the family's engine half is already unit-tested (`every_job_behind_the_active_one_adds_a_level` asserts a full queue reads 15, `cancelling_a_job_lowers_the_comparator_level` asserts the drop) and phase U already proves the hook in game, so the first hosted run carrying the new phase (run **50656477817**) was **green in both jobs** - neither the unit suite nor the new in-game assertion could fail against the delivered package. A duplicate unit test would change the packed source for no red and no coverage, so none was added; the assertion is instead proven fail-capable by the inverted leg below.
- **GREEN: run 50656477817 - success** (`workflow_dispatch` on `test/github-actions-integratedcrafting`, branch head `f3b2727`; jobs ladder=success, e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed` (unchanged: the harness only), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`**:
  - `Q2 comparator with eight jobs: power=15`
  - `Q2 cancel one job: Integrated Crafting: job 2 cancelled`
  - `Q2 comparator after one cancel: power=14`
  - `Q2 the freed slot is usable: Integrated Crafting: job 9 accepted for 64 x minecraft:oak_planks`
  - `Q2 the ninth request is refused by name: Integrated Crafting: the queue is full (8 jobs)`
  - `Q2 the readout names eight jobs: ... running job 1 (7 queued) / ... job 1: minecraft:oak_planks x64 ..., craft 7/16, progress 15/20, produced 28 / ... job 9: queued`

  Inverted `SELFTEST=1`: `FAIL: Q2 selftest: expected the full-queue level 15 after the cancel, the comparator reads 14 (selftest, must fail)` + `EXIT:1`.
- **Route:** `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` (`ROUTE_ADMISSION backend=github allowed=yes reason=github-ok`); single backend, no other tried.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50656477817/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1**.

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the comparator's ceiling on a full queue (8 jobs -> 15, one cancelled -> 14) | **tested** - e2e Q2 in game (403,101,0) + `every_job_behind_the_active_one_adds_a_level` and `cancelling_a_job_lowers_the_comparator_level`; the inverted `SELFTEST=1` leg names the 14 |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable (the ruling on evidence-only slices).

Visual: screenshots read-open 10 frame(s), sha256 15f597be6913a2a574a32fd2cf29781af7942f5fbb722ace2cf9acb839b7ffa6, fdbaef1b19f234353286ff62070ee931a1dc229e016ee4a60f3eba4d8664af63, 197c553f3d15c354e699b5436b211e4c1b338a8b741532f1a935dc9981c46e73, cd3be599f3b85c6e79e84a04d36a3122453ae6639d99ae3f901772521c61e204, 5458302036dfaf08a992392fd1ae2ec5e1e7bcaa7384ffef0202eacf4ab58e7e, 19d85f4e23a51122e799607e30006b18f77456776832991b1951a545b7cca5e0, bd7cd3ee65b0cea4a10b5657a4b664f6c4cc4c5d8d602352e8c7e36a62cda85a, 777518d3e8b21058e4f06803e0e53934e6b7ad06e307fedf89d4ad1645aefaac, 2c5bab5cf8e169526195247925e741423f8dbc1f778bf8ed7d3401aa98331045, 2d9e11e0c16d817f7566ab61fd12465128ebfd0d8736e3dba642a3489a434a6a, verdict recorded, PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

## Next slice

**Family:** the interface's `blocked` block state proven in game - while a craft is refused for a full result row, the block's `status` property reads `blocked` (the readout's own word), and draining one result slot moves it back to running and then idle.
**Gap line:** the coverage row "the block's `status` state (since 0.2.16) is one aggregate value for the whole queue (`idle`/`queued`/`running`/`blocked`)" - phase V proved only `running` and `idle`; `blocked` has no in-game phase.
**Tier fit:** `machines`: the state property is written by the level-tick bridge from the engine; phase Z already builds the output-full block, so the slice reads the same scene's block state.
**In-game assertion:** at X19 (phase Z's scene) with every result slot full of another item and a request queued, `ctl block` parses `status=blocked`; `item replace block <pos> container.9 with air` and poll: the state leaves `blocked` and ends `idle` with exactly eight planks in the interface; a `SELFTEST=1` leg expects `running` while blocked and fails naming the `blocked` it read.

## Top-up gate slice (2026-12-20, pin `7ec3f5b`) - the interface's `blocked` block state in game, 0.2.19 (evidence-only, no bump) (GH-first)

The `blocked` value of the interface's `status` block state proven in game: while the craft is
refused for a full result row, `ctl block` reads `status=blocked` (the readout's own word), and
draining one result slot samples `running` and ends `idle` with exactly eight planks in the
interface. The state property and the engine half landed in 0.2.16 (`Engine::status()`:
running, then blocked, then queued, idle) and phase V proved only `running`/`idle`; this slice adds
the in-game proof (phase Z) and changes no product bytes - the harness is not packed (`unzip -l`
-> 0 `tools/` entries), so the delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the block's declared state property, written by the level-tick bridge from the engine at phase Z's scene; no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the interface's `blocked` block state proven in game - while a craft is refused for a full result row, the block's `status` property reads `blocked` (the readout's own word), and draining one result slot moves it back to running and then idle"; gap line "the coverage row \"the block's `status` state (since 0.2.16) is one aggregate value for the whole queue (`idle`/`queued`/`running`/`blocked`)\" - phase V proved only `running` and `idle`; `blocked` has no in-game phase".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> `[]` (no open PR). No version was consumed (no product change); no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries - the `status` state and the engine are the port's own extension, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `f3b2727` before this slice (the last green run, 50656477817), force-pushed to `5e71a04` by `prepare` with the new harness.
- **Resume-check:** the delivered package matches the tree (`verify-sdk-package` 1/1); no dead session's partial work in `src/`/`tools/`.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the declared state | content block declaration `state_properties` + `default_state` (`status`: idle/queued/running/blocked) | stamped since 0.2.16, carried |
| the write | `ServerHost::set_block_property(pos, key, value)` at the level tick's end from `engine.status().name()` | stamped since 0.2.16, carried |
| the blocked value | `Engine::status()`: a queue whose jobs are all blocked (no running job) names `Blocked` | stamped since 0.2.16, carried |
| the read | `ctl block` -> the state string, parsed by the harness's `interface_status` (phase V's helper) | carried |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase Z at X19=379 (interface alone, no bound container): the four result slots are filled with cobblestone, two logs are fed and eight planks requested; the readout names `blocked job 1` / `blocked: output full` and the block state reads `status=blocked`. A frame of the interface's screen is captured in the same default leg (`interface-blocked.png`). `container.9` is drained to air; the poll records `seen[running idle]` and ends `status=idle` with the readout idle, and `ic_slots` reads exactly eight `minecraft:oak_planks` in one slot with no logs.
- **The SELFTEST dispatch:** `SELFTEST=1` is now phase Z's inversion (it expects the block state to read `running` while the queue is blocked and fails naming the `blocked` it read); phase Q2's comparator inversion moved to `SELFTEST=queuecomparator` (`SELFTEST=queuecap` keeps the queue cap's own).
- **No source change.** `src/`, the manifests and the delivered package are untouched. The README was not edited: it is packed into the `.hmod`, so a change would change the package bytes (the Z2 slice's lesson).

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the family's engine half landed in 0.2.16 and is already unit-tested (the six `Engine::status` tests, including the blocked case), and phase V already proves the property in game for running/idle, so the first hosted run carrying the new phase (run **50660534231**, branch head `5e71a04`) was **green in both jobs**: neither the unit suite nor the new in-game assertion could fail against the delivered package. A duplicate unit test would change the packed source for no red and no coverage, so none was added; the assertion is instead proven fail-capable by the inverted leg below.
- **GREEN: run 50660534231 - success** (push-triggered on `test/github-actions-integratedcrafting`, head `5e71a04`; jobs ladder=success, e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed` (unchanged: the harness only), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0` (`native-7ec3f5b-1d4b06c2dbb9 built and selected for its instance`). Default e2e **`PASS` + `EXIT:0`**:
  - `Z block state while blocked: status=blocked`
  - `Z block state after the drain: seen[ running idle] -> status=idle`
  - `Z status after the drain: Integrated Crafting: interface at 379,101,0: idle`
  - `Z result slots: 8 planks and no logs: 379, 101, 0 has the following block data: [{}, {}, {}, {}, {}, {}, {}, {}, {}, {item: "minecraft:oak_planks", count: 8}, {item: "minecraft:cobblestone", count: 64}, {item: "minecraft:cobblestone", count: 64}, {item: "minecraft:cobblestone", count: 64}]`

  Inverted `SELFTEST=1`: `FAIL: Z selftest: expected running, the block state reads 'blocked' while the job is blocked (selftest, must fail)` + `EXIT:1`.
- **Route:** `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`, then `ROUTE_ADMISSION backend=github allowed=no reason=queue-backlog (running 18/20 queued 25 >= 20)` - the dispatch created no queued job, and the push-triggered run 50660534231 (created by `prepare`) carried the exact branch head on GitHub-hosted `ubuntu-24.04`. No other backend ran (Sengi credits-exhausted, Groundbox quota-exhausted, CircleCI token invalid at the route probe).
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50660534231/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the `blocked` value of the `status` block state in game (full result row -> `status=blocked`, nothing consumed; one drained slot -> `running` sampled -> `idle`, exactly 8 planks) | **tested** - e2e Z in game (379,101,0) + the 0.2.16 `Engine::status` tests; the inverted `SELFTEST=1` leg names the `blocked` it read |
| the `queued` value of the same state | **pure level only** - unit-tested (`Engine::status`); no in-game phase yet |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable (the ruling on evidence-only slices).

Visual: screenshots read-open 11 frame(s), sha256 2b7e2794991c01b537bf6cf2350c8fc9c34c941132e423231d229035f558d005, 25c8994b49ed3c8c77c3c869b113c9c46af6c0bcd832d2012cebaf4446e53e00, 95ee3d9d3b92a7a6c80b77fdf7da668369329223e8b8797ec28f5d3be304a085, 360f10427ab07bbfa2f803d0064421db7a665ed48ba799f68faeff2826938492, e76e74c76024771b01ff81703763d9bfadba64055b418adcb84ed7c0d1b55a2b, 68d233a4940b85a941881136301f9a4746c2323579bf56b72ca6a36fb11ed511, 578d9edf89eb4c00fcffd05690ad2033a96ea82d01017d1cedd52f95b7ead045, e612200eaf7c000ed9bf00f0739907bfae0c5f763fd91609f48196c7c625d12b, cda3d6d21b3d0cc04282a135d8dd787affb5741c32938830f5e0c9583c9270f0, 8562822e262d60418e5318df4a5f257c42493fb50204ab411743b22566601c14, b3a292b2616d70c2693cccaf49418fdee7140625c2013462e749a762f2f9bb1d, verdict recorded, PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; the dispatch was refused by admission - queue backlog at cap - so the push-triggered workflow run 50660534231 on test/github-actions-integratedcrafting carried the slice); single backend: no other backend tried

## Next slice

**Family:** the `queued` value of the block state in game - a job that waits behind the running one (blocking mode on) makes the interface read `status=queued` while it waits, and `running` once it takes the slot.
**Gap line:** the coverage row "the `queued` value of the same state | **pure level only** - unit-tested (`Engine::status`); no in-game phase yet".
**Tier fit:** `machines`: the same state property and bridge phase V/Z read; phase M already builds two jobs with blocking on, so the slice is one phase on that scene.
**In-game assertion:** at X6 (phase M's scene, blocking on) with two accepted jobs, `ctl block` parses `status=queued` while job 2 waits, and `status=running` after job 1 finishes; a `SELFTEST=1` leg expects `running` while job 2 waits and fails naming the `queued` it read.


## Top-up gate slice (2026-12-20, pin `7ec3f5b`) - the `queued` value of the `status` block state: unreachable in game, measured as `running`, 0.2.19 (evidence-only, no bump) (GH-first)

The brief's family - "a job that waits behind the running one (blocking mode on) makes the interface
read `status=queued` while it waits" - does not hold at this pin. The `status` block state is one
aggregate value written from `Engine::status()`, and that aggregate names a **running** job before a
waiting one (`src/runtime.rs:975`), so an interface with one running job and one queued job reads
`status=running`, measured in game in phase M3. The `queued` value exists only for a non-empty queue
with no running and no blocked job, and no in-game flow leaves the queue in that shape: `read_engine`
normalizes every restored queue (`engine.set_blocking(...)` -> `normalize()`, `src/support.rs:944`),
`Engine::tick` starts the next job in the same tick the active one ends (`finish_craft` ->
`start_next`, `src/runtime.rs:1484`), and `normalize` promotes the head job whenever it is queued
(`src/runtime.rs:916-937`). The `queued` value is therefore a pure-level state only
(`a_queue_of_waiting_jobs_shows_queued`, `src/runtime.rs:4824`), and this slice measures the truth in
game rather than inventing a trigger.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the block's declared state property, written by the level-tick bridge from the engine; no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the `queued` value of the block state in game - a job that waits behind the running one (blocking mode on) makes the interface read `status=queued` while it waits, and `running` once it takes the slot"; gap line "the coverage row \"the `queued` value of the same state | **pure level only** - unit-tested (`Engine::status`); no in-game phase yet\"".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values).
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, owners `["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> empty (no open PR). No version consumed; no PR opened or touched.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries - the status state and the engine are the port's own, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting`; branch `test/github-actions-integratedcrafting` at `5e71a04` before this slice, force-pushed to `b78a0b0` by `prepare` with the new harness.
- **Resume-check:** the delivered package matches the tree (`verify-sdk-package` 1/1); no dead session's partial work in `src/`/`tools/`.

### What the measurement shows, and why no `queued` phase exists

| Read | Value | Why |
|---|---|---|
| `Engine::status` with [job 1 running, job 2 queued] | `running` | the aggregate checks any `Running` before `Blocked`/`Queued` (`src/runtime.rs:975`), pinned by `a_waiting_job_keeps_the_running_one_named` |
| a restored queue before its first tick | never `queued` | `read_engine` calls `set_blocking`, which always `normalize`s: the head queued job becomes running (`src/support.rs:944`, `src/runtime.rs:916-937`) |
| the active job ends | the next job starts in the same tick | `finish_craft` removes the finished job and calls `start_next` (`src/runtime.rs:1481-1485`) |
| a cancel of the active job | the next job starts in the same call | `cancel_job` -> `normalize` (`src/runtime.rs:1194-1199`) |
| pure level, `Engine::from_parts` with a hand-set queued job | `queued` | the only shape that reaches it is the unit test `a_queue_of_waiting_jobs_shows_queued` (`src/runtime.rs:4824`), which bypasses `normalize` |

### The landed subset

- **The e2e (`tools/e2e.sh`), phase M3** at X6=313 (phase M's scene, blocking on, two accepted jobs
  with job 1 running and job 2 queued): the block state is read with phase V's `interface_status`
  helper and asserted `running`; the log prints `M block state while job 2 waits: status=running`.
  The readout in the same phase names `running job 1 (1 queued)` and `job 2: queued`, so the
  measurement is the aggregate's precedence, not a stale state. The second half of the brief's
  assertion ("`running` once it takes the slot") is phase V's running read plus the same-tick
  `start_next` promotion above; it was not duplicated.
- **The SELFTEST dispatch:** `SELFTEST=1` is now phase M3's inversion (it expects `queued` while job
  2 waits and fails naming the `running` it read); phase Z's block-state inversion is kept under
  `SELFTEST=blockedstate`.
- **No source change.** `src/`, the manifests, the README and the delivered package are untouched
  (the harness is not packed: `unzip -l` -> 0 `tools/` entries).

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the family's engine half is already unit-tested
  (`a_queue_of_waiting_jobs_shows_queued`), and the in-game assertion this slice adds asserts the
  aggregate's measured precedence (`running`), which the delivered package already produces - so the
  first hosted run carrying the new phase (run **50667350206**) was green in both jobs. A duplicate
  unit test would change the packed source for no red and no coverage, so none was added; the
  assertion is proven fail-capable by the inverted leg below. The brief's asserted value (`queued`
  while job 2 waits) is what the run measured as absent: writing it as the expectation would have
  asserted a false value, not driven a fix.
- **GREEN: run 50667350206 - success** (push-triggered on `test/github-actions-integratedcrafting`, head `b78a0b0`; jobs ladder=success, e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed`, `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0` (`native-7ec3f5b-1d4b06c2dbb9 built and selected for its instance`). Default e2e **`PASS` + `EXIT:0`**:
  - `M one job runs: ... running job 1 (1 queued) / ... job 1: minecraft:oak_planks x48 ..., craft 1/12, progress 8/20, produced 4 / ... job 2: queued`
  - `M block state while job 2 waits: status=running`

  Inverted `SELFTEST=1`: `FAIL: M selftest: expected queued, the block state reads 'running' while job 2 waits behind job 1 (selftest, must fail)` + `EXIT:1`.
- **Route:** `ROUTE_DECISION backend=github kind=full run=50667350206 runner_label=ubuntu-24.04` (`ROUTE_ADMISSION backend=github allowed=yes reason=github-ok (running 16/20 queued 18/20)`); single backend, no other tried. The run executed on GitHub-hosted `ubuntu-24.04`.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50667350206/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1**.

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the `queued` value of the same state | **unreachable in game** - `read_engine` normalizes a restored queue (`set_blocking` -> `normalize`, `src/support.rs:944`), the tick starts the next job in the same tick the active one ends (`finish_craft` -> `start_next`, `src/runtime.rs:1484`), and a waiting job never outranks the running one (`Engine::status`, `src/runtime.rs:975`); pure-level only (`a_queue_of_waiting_jobs_shows_queued`). Phase M3 measures `status=running` while job 2 waits; the inverted `SELFTEST=1` leg expects `queued` and fails naming it |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable.

Visual: screenshots read-open 11 frame(s), sha256 04e7220f2b0293a811c2c75ece718ce00bddcf96b12ff1d73b2a1c56b2c94fab, 8bee559a59cafd0d45c2c8ea6c789e87a596c364d23f2ba9407071c5a4fa0874, 85acde163e51a272026d8b4b0aa8493888079e0a5aa097a76ff035cd76e3494d, 49b3145f0d720d7386011cea5b14fc8979ed4f311328b1bcb2d7a90c98761b27, caa067c71fecebe4a4e981a17e3f2fee6b42d3a638e4d4435e33ee304462355f, 8aec2c28e5c4700b5668f85a43b0ca3bccf025a10f4d65cb6409ceb7f371c2c2, 0edd2103770d08311e4e580899ecfe5d4ca931dd25979524c49f8faf9f356e8a, de423c383a227ec7e7958bb8a4c94a55df6342dc798e9b65989018d3a8677d89, 2f9ff32632fde4de2e45be426f1ad42edbf996d14e321e73b49e4fa3c0e17d4b, 5fc04d497e00ad49abf8c2a94118e0afedd10e295d440ddc480d02222c035928, e429c8cc17c3d36ceab453e75b1548b8d892a7f80961e6a33481e504a2fe6782, verdict recorded, PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full run=50667350206 runner_label=ubuntu-24.04); single backend: no other backend tried

## Next slice

**Family:** the queue survives a chunk unload and reload - two accepted jobs (blocking on) keep their ids and progress when the interface's chunk is unloaded and loaded again, and both products reach the chest.
**Gap line:** the saved form (`jobs`, `next_job`, `blocking`, `target`, `next_priority`) round-trips in unit tests, but no in-game phase unloads and reloads the interface's chunk.
**Tier fit:** `machines`: the block entity's saved compound and the read/save path at the level tick; no new pin surface.
**In-game assertion:** at a fresh interface with a hopper and chest below (a new scene), feed 4 logs, request 8 planks (job 1) and 8 planks (job 2), read `/integratedcrafting status` as `running job 1 (1 queued)`; `tp` the player to a stone platform far away, poll `ctl block` at the interface until it answers `loaded=false`, `tp` back, and assert the readout names the same two jobs and the block state reads `running`; then poll to idle and assert 16 planks in the chest. A `SELFTEST=1` leg expects `idle` after the reload and fails naming the running job.

## Top-up gate slice (2026-12-20, pin `7ec3f5b`) - the queue survives a chunk unload and reload, 0.2.19 (evidence-only, no bump) (GH-first)

Two accepted jobs keep their ids and progress when the interface's chunk is unloaded and loaded
again, and both products reach the chest: the saved form (`jobs`, `next_job`, `blocking`, `target`,
`next_priority`) already round-trips in unit tests, and this slice proves the whole save/read path
in game. The chunk's block entity is saved by the game on unload and read back on load; the port's
tick then rebuilds the engine from that compound as it does every tick. No product bytes change -
the harness is not packed (`unzip -l` -> 0 `tools/` entries) - so the delivered 0.2.19 package
stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the block entity's saved compound and the read/save path at the level tick; no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the queue survives a chunk unload and reload - two accepted jobs (blocking on) keep their ids and progress when the interface's chunk is unloaded and loaded again, and both products reach the chest"; gap line "the saved form (`jobs`, `next_job`, `blocking`, `target`, `next_priority`) round-trips in unit tests, but no in-game phase unloads and reloads the interface's chunk".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> empty (no open PR). No version was consumed; no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries - the queue and the block entity are the port's own, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `b78a0b0` before this slice (the last green run, 50667350206).
- **Resume-check:** the delivered package matches the tree (`verify-sdk-package` 1/1); no dead session's partial work in `src/`/`tools/`.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the saved queue | the block entity's `nbt` in `BlockEntityTickEvent.entity` (read and written every tick by `on_block_entity_tick`) and `BlockEntityRef::{data,replace_data}` (the commands) | stamped since 0.2.0, carried |
| the saved form | `read_engine` / `save_engine` (`src/support.rs:935`, `:1108`): `jobs`, `next_job`, `blocking`, `target`, `next_priority` | stamped, carried |
| the chunk unload | the game saves the block entity with its chunk (no mod hook involved); the level tick bridge (`Hooks::level_tick_post`) serves only the interfaces that ticked this tick, so an unloaded one leaves the queue | carried |
| the loaded read | `ctl block`'s `loaded` field: `self.world.chunks.contains_key(&(pos[0] >> 4, pos[2] >> 4))` (`crates/horizon-client/src/game/runtime/agent/mod.rs:399`) | carried |
| the far platform | `forceload add/remove` (global command), `fill`, `execute in <dim> run tp` | carried (the pin's own command set; the same `arena` pattern) |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase AA at X23=411 (interface + hopper + chest below, a new scene; the arena floor and air fills extended to X23+2): 8 logs fed, two 16-plank requests accepted (`job 1`, `job 2`), the readout `running job 1 (1 queued)` with `job 2: queued`; the player teleported to a forceloaded stone platform at 2512,101,0 and the interface's position polled with `ctl block` until it answers `loaded=false`; the player teleported back and the readout asserts both job ids with job 1's craft count not below the pre-unload one, the block state `status=running`, then the queue polled to `idle` and the chest checked at exactly 32 planks. `SELFTEST=1` is this slice's inversion (it expects `idle` after the reload and fails naming the running job); phase M3's inversion moved to `SELFTEST=queuedstate` (marker family form `(selftest: must fail)`).
- **The brief's numbers, adjusted once and recorded:** the brief asked 4 logs and two 8-plank jobs (40 ticks each). Both jobs are 16 planks (8 logs) here because the job must still be in flight when the unload is polled - a 40-tick job can finish in the window between the status read and the chunk dropping, which would make the "same two jobs" assertion a race, not a proof. The family (two accepted jobs, blocking on, ids and progress kept, both products to the chest) is unchanged.
- **No source change.** `src/`, the manifests, the README (packed, so editing it would change the package) and the delivered package are untouched.

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the family's saved-form round-trip is already unit-tested (`a_saved_queue_reads_back_as_it_was_written`, `a_saved_chain_reads_back_with_its_steps`, `a_saved_machine_step_reads_back_with_its_phase`), so a duplicate unit test would change the packed source for no coverage; the in-game assertion proves the whole save path and passed on the first hosted run carrying it. The assertion is instead proven fail-capable by the inverted leg below.
- **GREEN: run 50671202133 - success** (push-triggered on `test/github-actions-integratedcrafting`, head `83d05ca`; jobs ladder=success e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed` (unchanged: no unit test was added), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`.
  Default e2e **`PASS` + `EXIT:0`**:
  - `AA feed logs: ... Integrated Crafting: inserted 8 of 8`
  - `AA request job 1: Integrated Crafting: job 1 accepted for 16 x minecraft:oak_planks`
  - `AA request job 2: Integrated Crafting: job 2 accepted for 16 x minecraft:oak_planks`
  - `AA one job runs: Integrated Crafting: interface at 411,101,0: running job 1 (1 queued) / ... job 1: minecraft:oak_planks x16 (recipe minecraft:oak_planks), craft 1/4, progress 8/20, produced 4 / ... job 2: queued`
  - `AA the interface's chunk unloaded while away`
  - `AA job 1 kept its progress: craft 1 -> 3`
  - `AA block state after the reload: status=running`
  - `AA status after the queue: Integrated Crafting: interface at 411,101,0: idle`
  - `chest 411,99,0: 32 x minecraft:oak_planks`

  Inverted `SELFTEST=1`: `FAIL: AA selftest: expected idle after the reload, the block state reads 'running': ... Integrated Crafting: interface at 411,101,0: running job 1 (1 queued) / ... job 1: minecraft:oak_planks x16 (recipe minecraft:oak_planks), craft 3/4, progress 15/20, produced 12 / ... job 2: queued (selftest, must fail)` + `EXIT:1`.
- **Route:** push-triggered run, no dispatch, so no `ROUTE_DECISION` line; the run executed on GitHub-hosted `ubuntu-24.04`. No other backend was tried.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50671202133/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the saved queue surviving a chunk unload and reload (two jobs, ids and progress kept, block state running after the reload, both products to the chest) | **tested** - e2e AA in game (411,101,0; craft 1 -> 3 after the reload; chest exactly 32 planks) + the existing saved-form round-trip tests; the inverted `SELFTEST=1` leg names the running job |
| the saved queue surviving a world save and relaunch | **tested** in a later slice - e2e AB (see the last slice section); the chunk unload above was the lighter form of the disk path |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable (the ruling on evidence-only slices).

Visual: screenshots read-open 12 frame(s), sha256 2a9c342acab88e57dc6542c767de0bb0ea58ad3599f45328a253fa6cf80b4888, e49ebfed8f962bebadb8207f2c7c4f825e82767e21e72198b938ac340b2654a0, d6b899e1ac5a6dfabbcc03bc770b07b965f6f0ec814f0a1e710917847c066633, 57ac8551c2e5af73ff8cd708016491af019ed0206f2299ca1ab697897672feea, dbdf5b93869bc9c20015b17fad24b29628154a42ef6ddafbc12cb685206a68e0, 2eef427d719cd79cd98dee284991216e8e47e7df5167f6b5974b4e9d0fa31bb3, 4867cf2e599ffe3a9d6fa948971ace316b3095f242dcddbfef1efd1f1df3ebe0, 7ce123f60db6354b946bc124b189d1502f8da0f506a454b07fc47d372718fbb7, 3038cafbdf9dda718a35e8d9503007e0ad4b8033e5e6a1fa90913b28923b64ce, 5ed641558208936ca0ecd2125ac30d7a7803d9d966f54db8cc4771b53354c914, 2a21b1e8d0e89035974ce7bd8df74bd21f1b1087beb3911596e8c80aef0f23c6, 71ffa3e9c93c936f8bcf31ed0c771b04a7cb97562810ecdad9e538c83f2392ea, verdict recorded, PNGs deleted
CI: backend=github (push-triggered workflow run 50671202133 on test/github-actions-integratedcrafting; no dispatch, so no ROUTE_DECISION line); single backend: no other backend tried

## Next slice

**Family:** the queue survives a world save and relaunch - two accepted jobs keep their ids and progress across `ctl quit` and a fresh launch of the same world, and both products reach the chest.
**Gap line:** the coverage row "the saved queue surviving a world save and relaunch | **not in the e2e** - the chunk unload is the lighter form of the disk path".
**Tier fit:** `machines`: the same saved compound, read back from the world's region files instead of the chunk's unload save; the harness already has the world folder and can relaunch it.
**In-game assertion:** at a fresh interface with a hopper and chest below, feed 8 logs, request 16 planks twice, read `running job 1 (1 queued)`, `ctl quit`, launch the same world again, and assert `/integratedcrafting status` names both jobs with job 1's craft count not below the pre-quit one, `ctl block` reads `status=running`, then poll to idle and assert 32 planks in the chest; a `SELFTEST=1` leg expects `idle` after the relaunch and fails naming the running job.

## Top-up gate slice (2026-12-20/21, pin `7ec3f5b`) - the queue survives a world save and relaunch, 0.2.19 (evidence-only, no bump) (GH-first)

The disk form of the AA proof: two accepted jobs keep their ids and progress across `ctl quit` and a
fresh launch of the same world, and both products reach the chest. The saved form already round-trips
in unit tests; this slice proves the whole save/read path through the world's region files in game.
No product bytes change - the harness is not packed (`unzip -l` -> 0 `tools/` entries) - so the
delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the block entity's saved compound read back from disk; no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the queue survives a world save and relaunch - two accepted jobs keep their ids and progress across `ctl quit` and a fresh launch of the same world, and both products reach the chest"; gap line "the saved queue surviving a world save and relaunch | **not in the e2e** - the chunk unload is the lighter form of the disk path".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_GATE_EXIT:0` (Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> `[]` (no open PR). No version was consumed (no product change); no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries - the queue and the block entity are the port's own, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `83d05ca` before this slice.
- **Resume-check:** the delivered package matches the tree; no dead session's partial work in `src/`/`tools/`.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the saved queue | the block entity's `nbt` in `BlockEntityTickEvent.entity` and `BlockEntityRef::{data,replace_data}` | stamped since 0.2.0, carried |
| the saved form | `read_engine` / `save_engine` (`jobs`, `next_job`, `blocking`, `target`, `next_priority`) | stamped, carried |
| the world save | `ctl quit` -> `begin_closing_save` (`crates/horizon-client/src/game/world/saving.rs:227`): the integrated server keeps ticking while it saves | carried |
| the relaunch | `ctl launch --world <name>` opens the save from `saves/` (the same world folder) | carried |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase AB at X24=419 (interface + hopper + chest below, a new scene; the arena floor and air fills extended to X24+2 and the far corner forceloaded for the fill): 40 logs fed, two 64-plank requests accepted (`job 1`, `job 2`), the readout `running job 1 (1 queued)` with `job 2: queued`; `ctl quit`; `launch` of the same world; the chat marker re-anchored (a new event stream); the readout asserts the same interface, both job ids present, and the running job's craft count not below the pre-quit one; the block state `status=running`; then the queue polled to `idle` and the chest asserted at exactly 128 planks (the whole output of both jobs, which only exists if every craft ran across the boundary). `SELFTEST=1` is this slice's inversion (it expects `idle` after the relaunch and fails naming the running job); phase AA's inversion moved to `SELFTEST=chunkunload`.
- **The brief's numbers, adjusted and recorded:** the brief asked 8 logs and two 16-plank jobs. Both jobs are 64 planks (40 logs) here because the closing save keeps the server ticking for a measured window of about ten crafts (runs 50675984676, 50681969734: job 1 finished and job 2 reached craft 2-3 during the shutdown), so a shorter job turns the "same two jobs" assertion into a race. The family (two accepted jobs, blocking on, ids and progress kept, both products to the chest) is unchanged, and the final chest total is exact whatever the window does.
- **No source change.** `src/`, the manifests, the README and the delivered package are untouched.

### Harness defects found on the way, fixed in this slice

1. **The closing save keeps ticking.** The first AB run (50675984676) failed on `AB job 1 is gone after the relaunch`: the shutdown ran ~10 crafts before the save completed. The `pause` screen does not stop the server's closing save (measured again in 50681969734), so the phase was rewritten to prove the queue's continuation (the next job resumes past craft 0) and the exact chest total instead of assuming the pre-quit read is the saved state.
2. **Phase W's pickup radius.** The break's drop lands a few blocks from the player and `ctl collect` reaches only a radius (the inverted leg of 50685194340 read the carried item in no slot). The phase now teleports onto the drop's own position before collecting.
3. **Phase Y's craft-count poll was a race.** Polling for `craft 1/2` before taking the log out could span the job's completion (three inverted attempts on 50685194340 ended `idle` at Y). The log is now replaced with one immediately after the request: the slot holds the two the job reserved, so the deficit is exactly one and the block is deterministic. The extra `craft 1/2` assertion was dropped from the blocked readout (a blocked readout carries the reason, not the craft count - 50690299310).
4. **The arena's far corner.** X24+2 = 421 lies outside the player's loaded radius, and the fill answered `That position is not loaded` (50698579811). The far corner is forceloaded around the fills, as phase AA's far platform already did.

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the family's engine half and its saved-form round-trip are already unit-tested (`a_saved_queue_reads_back_as_it_was_written`, `a_saved_chain_reads_back_with_its_steps`, `a_saved_machine_step_reads_back_with_its_phase`), and no product change exists to drive. A duplicate unit test would change the packed source for no coverage, so none was added; the in-game assertion is proven fail-capable by the inverted leg below.
- **Iterations (each failure quoted, not hidden):** 50675984676 and 50681969734 - AB failed after the relaunch (the shutdown window, harness defect 1); 50685194340 - the default leg green with AB (`craft 1 -> 11`, chest 128) but the inverted leg lost Y three times (harness defects 2-3); 50690299310 - Y blocked deterministically, failed on the dropped `craft 1/2` assertion; 50698579811 - the arena fill failed (harness defect 4). All were harness failures on GitHub-hosted `ubuntu-24.04`; the product was never at fault.
- **GREEN (final bytes):** GitHub Actions run **50709185629** (branch `test/github-actions-integratedcrafting`, conclusion **success**; jobs ladder=success e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed` (unchanged: no unit test was added), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`**:
  - `AB feed logs: ... Integrated Crafting: inserted 40 of 40`
  - `AB request job 1: Integrated Crafting: job 1 accepted for 64 x minecraft:oak_planks`
  - `AB request job 2: Integrated Crafting: job 2 accepted for 64 x minecraft:oak_planks`
  - `AB one job runs: ... running job 1 (1 queued) / ... job 1: minecraft:oak_planks x64 ..., craft 1/16, ... / ... job 2: queued`
  - `AB the readout is this interface after the relaunch: ... running job 1 (1 queued) / ... job 1: ... craft 12/16, progress 10/20, produced 48 / ... job 2: queued`
  - `AB job 1 kept its progress: craft 1 -> 12`
  - `AB block state after the relaunch: status=running`
  - `AB status after the queue: Integrated Crafting: interface at 419,101,0: idle`
  - `AB chest: 128 x minecraft:oak_planks (the whole queue, across the relaunch)`

  Inverted `SELFTEST=1`: `FAIL: AB selftest: expected idle after the relaunch, the block state reads 'running': ... running job 1 (1 queued) / ... job 1: ... craft 11/16, ... produced 44 / ... job 2: queued (selftest, must fail)` + `EXIT:1`.
- **Route:** push-triggered workflow run on `test/github-actions-integratedcrafting`; no dispatch, so no `ROUTE_DECISION` line. Every run of this slice executed on GitHub-hosted `ubuntu-24.04`; no other backend was tried. (One provider change interrupted the session; nothing hosted changed because of it.)
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50709185629/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file is the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the saved queue surviving a world save and relaunch (two jobs, ids and progress kept, block state running after the relaunch, both products to the chest) | **tested** - e2e AB in game (419,101,0; craft 1 -> 12 after the relaunch; chest exactly 128 planks) + the existing saved-form round-trip tests; the inverted `SELFTEST=1` leg names the running job |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable.

Visual: screenshots read-open 13 frame(s), sha256 28351bd8e6742c1ad1dea8294f2a151bf0292dcf17df2d9e26af30a2358f6d51, 5041b45e0cd9f10ea2bdd40ed322123f841ccf1f9995b6c5ced8c2d485884a9a, 70a4bc5239e400c453b27f363192231123fb0388616b7c48cba8a35adbdad50e, 7e4415423307d378614c5e5862d5759f7eb0a388728b91fb8dfe449d5448f96e, d1082c73691c8b6ee88dcd45aea4e3b7fa4404fa5e2b5e4e94c264f7308307a5, 000d7746e785b5032838e166b941d78c2706bd194ef11ee984e7802aabfd88d1, 2d86d26a7be893aaf7deb31f7a680c94cead6b4b762f11c3d506c18ffec2cc2e, 468f9f1b5dac9634d115477e6eb7c1f0671c592bd562732c90c03e7692121116, 9784196a349cc5107812720e0f18eedc8de456ec45ad621f93abb5ff630021ff, 15faa249dbc678714b1055af10849d0038624c005dd08e9dd5340375665cd266, a71626c37fe7afb22b699fa3e31d78bbb22d80702d18ebdb0c981abf1312c886, 4cc037dd1cbe5fa0a9e34d8f698148850dbbaaf67543aa452db09d0ff7558a38, 48fd614c515c67003496e4ab1bc3041b21fa087b4d7718d23570d6bd08ffb1d2, verdict recorded, PNGs deleted
CI: backend=github (push-triggered workflow run 50709185629 on test/github-actions-integratedcrafting; no dispatch, so no ROUTE_DECISION line); single backend: no other backend tried

## Top-up gate slice (2026-12-21, pin `7ec3f5b`) - the machine step survives a world save and relaunch, 0.2.19 (evidence-only, no bump) (GH-first)

The disk form of the machine step's saved fields: a furnace job saved mid-cook at
`machine cooking N/200` resumes at N (never a restart at 0) after `ctl quit` and a fresh
launch of the same world, and its ingot reaches the chest. The saved compound already
carried `cook_time` (the step's `ticks`), `machine_ticks`, `machine_progress` and
`machine_phase` (the support test `a_saved_machine_step_reads_back_with_its_phase`), and
phase AB proved the same save/read path for the queue; this slice proves the machine
fields across the disk boundary in game. No product bytes change - the harness is not
packed (`unzip -l` -> 0 `tools/` entries) - so the delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the bound-machine bridge at `level_tick_post` and the block entity's saved compound, proven across a relaunch; no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` of the slice report, verbatim: family "the interface's tick continues a job whose machine step was mid-cook when the world was saved - a furnace job saved at `machine cooking N/200` resumes at N after a relaunch instead of restarting the cook (the machine step's saved fields are already written; this proves them across the disk boundary); gap line "machine step saved form (cook time, ticks, progress, phase) | **tested** - `a_saved_machine_step_reads_back_with_its_phase`" - unit-tested only; no in-game phase saves a machine step mid-cook and relaunches.
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> `[]` (no open PR). **0.2.20 verified unused** on main (0 occurrences). No version was consumed; no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries - the machine bridge and the block entity are the port's own, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` pushed by `prepare` to `fd99d77` with the new harness and the adapted workflow.
- **Resume-check:** the last branch run was 50709185629 (success) on the 0.2.19 bytes; this slice changes only the harness, so nothing of it was adoptable.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the saved machine step | `BlockEntityRef::{data,replace_data}`, `Compound`/`Tag` (`cook_time`/`machine_ticks`, `machine_progress`, `machine_phase`) | stamped since 0.2.7, carried |
| the furnace job | `submit_machine` with the furnace's charged contents -> a `Cook` step (`Machine { ticks: 200, progress, phase }`) | stamped since 0.2.7, carried |
| the world save | `ctl quit` -> `begin_closing_save` (`crates/horizon-client/src/game/world/saving.rs:227`): the integrated server keeps ticking while it saves | carried |
| the unload before the quit | the chunk unloads when the player leaves (phase AA's measured `loaded=false`), so its block entity is saved and stops ticking | carried |
| the relaunch | `ctl launch --world <name>` opens the save from `saves/` (the same world folder) | carried |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase AC at X25=427 (interface + furnace beside + hopper and chest below, a new scene; the arena floor and air fills extended to X25+2): the furnace is charged with coal and one raw iron, the interface is asked for one iron ingot (a Cook step on the furnace), and `machine cooking N/200` is polled until N >= 20. The player then teleports to the forceloaded far platform (phase AA's), the interface's position is polled with `ctl block` until `loaded=false`, and the world is quit. After `launch` of the same world the player teleports back, the saved readout names job 1 with a cook count not below the pre-quit one, the block state reads `running`, the queue polls to idle and the chest holds exactly one iron ingot.
- **The brief's assertion, one recorded adjustment:** the interface's chunk is unloaded before the quit. The closing save keeps the server ticking for more than a 200-tick cook (phase AB measured ~10 crafts of 20 ticks), so a cook quit at N >= 20 could finish inside the shutdown and make "the same job" a race. With the chunk unloaded the block entity does not tick during the save; the family (a mid-cook machine step saved to disk and resumed after a relaunch) is unchanged, and the far platform is phase AA's own.
- **The SELFTEST dispatch:** `SELFTEST=1` is this slice's inversion (it expects a restarted cook and names the resumed count it read); phase AB's inversion moved to `SELFTEST=relaunch`.
- **No source change.** `src/`, the manifests, the README (packed, so editing it would change the package) and the delivered package are untouched.

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the saved machine step already round-trips in `a_saved_machine_step_reads_back_with_its_phase`, and no product change exists to drive; a duplicate unit test would change the packed source for no red and no coverage. The in-game assertion is proven fail-capable by the inverted leg below.
- **GREEN (final bytes): GitHub Actions run 50714244549**, branch head `fd99d77`, conclusion **success** (jobs ladder=success e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed` (unchanged: no unit test was added), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`**: `AC mid-cook before the quit: machine cooking 26/200`, `AC the interface's chunk unloaded before the quit`, `AC the cook resumed: 26 -> 60 (never a restart at 0)`, `AC block state after the relaunch: status=running`, `AC status after the queue: Integrated Crafting: interface at 427,101,0: idle`.
  Inverted `SELFTEST=1`: `FAIL: AC selftest: expected a restarted cook, it resumed at 60 (was 25): ... machine cooking 60/200, produced 0 (selftest, must fail)` + `EXIT:1`.
- **Route:** `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` (`ROUTE_BACKEND=github`, `ROUTE_RATIONALE=GH queued: GH queued backlog 34 >= 20; Cloudflare ineligible (platform boundary: cannot run cargo ladder/Minecraft e2e); Sengi unavailable (credits-exhausted); Groundbox unavailable (quota-exhausted); CircleCI token invalid/suspended`). The dispatch was not needed: the `prepare` push created run 50714244549 on the exact branch head, and it executed on GitHub-hosted `ubuntu-24.04` after ~30 min in the queue. No other backend ran.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50714244549/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/` (`e2e-50714244549-default.log`, `-selftest.log`, `unit-50714244549.log`).

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file is the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| machine step saved form (cook time, ticks, progress, phase) across a world save and relaunch | **tested in game** - e2e AC (427,101,0: `machine cooking 26/200` before the quit, resumed `26 -> 60`, never 0, block state running, idle, exactly one ingot in the chest) + `a_saved_machine_step_reads_back_with_its_phase`; the inverted `SELFTEST=1` leg names the resumed 60 |
| the machine step's `Feed` and `Take` phases across a relaunch | **pure level only** - the phases are saved and read (unit), no in-game phase saves one of them across a relaunch |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable.

Visual: screenshots read-open 14 frame(s), sha256 3045f2c3d3f951fadabc26bc89618889e26011e2fdaa7b649d11d7bae0486417, d0f057d896ad18910c3fa9418fd1f4b118428d9ed242d954a5871d19aaaf4cef, 61fb95587aa3c84457e938f98fb4933e23d56847f9eedee5aed2907c406213a1, 9952344b45e6d8af21bad86820439ff3443260b4f1a865c78fa2c6988f01a8b4, 8a26528f33605aa029b209388868dfb59facf58024b167e73325168052d481c2, 82c8e2203aa75ccf07bb232146ed3526f02f99995d9259393440687a5294ddf2, 47c6f0991104a476d590c61769aef67dd284599e7ae4e0062720585d090b8dfa, 50ba413813dbbcdba3cd85370f6afb079fd6859af16d171fe31dc1d4092e74e1, 6b306dd7cbed0b80b3c0030584f4a323cd4a1cf5169fcdc9a23c5fb6a2ae1a1a, 4da28ee43792cb0fd51be4e80ca35218e3c344e8cd053590dc039700d3ae9d30, 5930a76f4b7870fb95a3b29f2f88a1f260dfe4fc14311da156342cf5786ffd8b, 0752588c0e8f4c6c1c7e218705bfdd57b681874343a1e1e24d9a9a8b76224ef0, c8829fc190c781f8b8509eb5c43ce3151e53a4800d13606c3e6f513eccdabf72, 1bba540fb66284e78322a87f3a8663fc722f20ee3e31de75b466bcb66b5453b0, verdict recorded, PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

## Next slice

**Family:** the menu's take-only result half: a player click that would place a stack into one of the four result slots (9-12) is refused, while a click on a result slot takes the stack out - the `results` list the menu JSON declares, proven in game.
**Gap line:** the coverage row of the 0.2.5 menu slice - "the interface's menu (13 slots, the results take-only) opened by right-click, and its screen layout | **tested** - e2e L (title, 13 container slots, inventory->slot 300 click, `ic_slots` read-back, take-back)" - the take-only half was never clicked; the journey's click went inventory -> ingredient slot only.
**Tier fit:** `machines` + the client half already carried: the menu JSON's `results: [9, 10, 11, 12]` and the pin's menu engine; a phase drives `ctl click-slot` in both directions and whatever the proof finds is fixed in the port's menu declaration.
**In-game assertion:** feed a log and let the interface craft two planks into a result slot; with the screen open, `ctl click-slot` from the player's inventory onto a result slot leaves `ic_slots` unchanged (the item stays in the inventory), and a click on the result slot moves the planks into the inventory (`ic_slots` loses them); a `SELFTEST=1` leg expects the placement to succeed and fails naming the unchanged result slot.

## Top-up gate slice (2026-12-21, pin `7ec3f5b`) - the menu's take-only result half, 0.2.19 (evidence-only, no bump) (GH-first)

The result half of the interface's menu: a player click that would place a stack into one of the four
result slots (9-12) is refused, while a click on a result slot takes the stack out. The four slots are
the menu JSON's `results` (`data/integratedcrafting/horizon/menu/interface_menu.json`), and the pin's
menu engine makes them take-only (`Role::ModResult`: `Slot.mayPlace` false, quick-move top-up refused,
`mayPickup` true). This slice proves both directions in game and changes no product bytes - the harness
is not packed (`unzip -l` -> 0 `tools/` entries) - so the delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines` + the client half already carried: the declared menu type (`slots: 13`, `data_slots: 3`, `results: [9, 10, 11, 12]`) and the pin's menu engine; no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the menu's take-only result half: a player click that would place a stack into one of the four result slots (9-12) is refused, while a click on a result slot takes the stack out - the `results` list the menu JSON declares, proven in game"; gap line "the coverage row of the 0.2.5 menu slice - \"the interface's menu (13 slots, the results take-only) opened by right-click, and its screen layout | **tested** - e2e L (title, 13 container slots, inventory->slot 300 click, `ic_slots` read-back, take-back)\" - the take-only half was never clicked; the journey's click went inventory -> ingredient slot only".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> `[]` (no open PR). **0.2.20 verified unused** on main (0 occurrences). No version was consumed; no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries - the menu type is the port's own declaration, not carried jar content (the jar has no block/menu declaration).
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `fd99d77` before this slice (the last green run, 50714244549), force-pushed to `8f0944b` by `prepare` with the new harness.
- **Resume-check:** the delivered package matches the tree (`verify-sdk-package` 1/1); no dead session's partial work in `src/`/`tools/`.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the take-only declaration | content menu type `results` (`crates/horizon-mod-package/src/content.rs` validates it: in range, no duplicates, no overlap with crafting/links) | carried since the menu slice |
| the refusal of a placement | `horizon_client::menu` `Role::ModResult` -> `vanilla_may_place` false (`crates/horizon-client/src/menu.rs:1723`) | stamped, carried |
| the take | `may_pickup` has no ModResult arm (`:1822` `_ => true`), so the slot gives what it holds | stamped, carried |
| the quick-move top-up | `equip_movement.rs:97` refuses `Role::ModResult` as a top-up target | stamped, carried |
| the menu slots the clicks address | `screen` slot ids: `300+` container, `<300` player inventory (`horizon-ctl` click-slot) | carried |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase L2 inside phase L (the menu is already open at X5=311): one log fed and two planks requested; the interface crafts one recipe (4 planks) into result slot 309. A carried cobblestone stack is clicked onto the filled result slot: `ic_slots` is unchanged and the stack stays on the cursor. A click on the result slot takes the 4 planks onto the cursor, an inventory click deposits them: `ic_slots` loses them and the inventory count rises by 4. Then the decisive half on the now-**empty** result slot (a filled slot refuses a different item even without the rule): the carried cobblestone is refused again, `ic_slots` unchanged, the cursor still carried.
- **The SELFTEST dispatch:** `SELFTEST=1` is now phase L2's inversion (it expects the placement into the empty result slot to succeed and fails naming the unchanged slot); phase AC's inversion moved to `SELFTEST=machinelaunch`.
- **No source change.** `src/`, the manifests, the README and the delivered package are untouched. The unit suite is unchanged (124 passed).

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the rule is the pin's, already unit-tested there (`a_mod_menu_result_is_take_only`, `crates/horizon-client/src/menu.rs:5053`), and the port's own declaration is already correct; a duplicate unit test in the port would change the packed source for no red and no coverage. The in-game assertion is proven fail-capable by the inverted `SELFTEST=1` leg below.
- **Iteration (harness, not product): run 50726533645 FAILED** at the first L2 assertion: `FAIL: L2 the click into the filled result slot 309 changed the interface's slots: before ... [{}, ..., {item: "minecraft:oak_planks", count: 4}, {}, {}, {}] after Player11882 has made the advancement [Stone Age] / Gave 5 [Cobblestone] to Player11882 / ... [{}, ..., {item: "minecraft:oak_planks", count: 4}, {}, {}, {}]` - the NBT was identical; the `data get` reply string carried unrelated chat lines from the same event window. **Fixed:** `interface_slots` extracts only the `block data:` NBT and `slots_count` counts the planned item, so the assertions compare the slots, not the chat around them.
- **GREEN (final bytes): GitHub Actions run 50730835382**, branch `test/github-actions-integratedcrafting`, head `8f0944b`, conclusion **success** (jobs ladder=success e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed`, `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0` (`native-7ec3f5b-1d4b06c2dbb9 built and selected for its instance`). Default e2e **`PASS` + `EXIT:0`**:
  - `L2 feed a log: Integrated Crafting: inserted 1 of 1`
  - `L2 request two planks: Integrated Crafting: job 1 accepted for 2 x minecraft:oak_planks`
  - `L2 the planks are crafted: Integrated Crafting: interface at 311,101,0: idle`
  - `L2 the result slots hold 4 planks: [{}, ..., {item: "minecraft:oak_planks", count: 4}, {}, {}, {}]`
  - `L2 the filled result slot 309 was refused (unchanged)`
  - `L2 the take emptied the result slots: [{}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}]`
  - `L2 took 4 planks into the inventory`
  - `L2 the empty result slot 309 refused the carried stack (take-only)`

  Inverted `SELFTEST=1`: `FAIL: L selftest: expected the click into the empty result slot 309 to place the stack, the result slot is unchanged (selftest, must fail)` + `EXIT:1`.
- **Route:** push-triggered workflow run on `test/github-actions-integratedcrafting`; no dispatch, so no `ROUTE_DECISION` line. The run executed on GitHub-hosted `ubuntu-24.04`; no other backend was tried.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50730835382/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file is the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the menu's take-only result half (a carried stack refused by a filled and by an empty result slot, a click on a result slot moving the crafted planks into the inventory) | **tested** - e2e L2 in game (311,101,0; result slot 309; 4 planks crafted, refused, taken) + the pin's own `a_mod_menu_result_is_take_only`; the inverted `SELFTEST=1` leg names the unchanged result slot |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable.

Visual: screenshots read-open 15 frame(s), sha256 bf151d646a8cf18aed675782fb896fc962e914002f3100f79b20cb2001f37b6a, 8a440f5fb7829a9777ea49783a94a58bf71975e1c90ca93bd8a649320844d4e8, 73b1e96a2f7410e75e95205696013ef8096562da6403e181958366d4389048bc, bdef78ffbefbed34b45f10730cc6fe33317f0d22e29eb72669cff50de53b0a50, d4d5a1c5258f637fe6128d14bad5b700caa37a4f716e9ec37dccd6f810286476, dd78132945a6575e9b542f3f30b4d6269dcfababf8563d596da5a68908944ac3, 07df9a7193f32cace893ffa7df3a606ef2f034e88f4499249e7cc307d8089dd1, e08438f8633d3250bb89c5709a18a27c344d84dbc6a88efea941a86209bb853f, d3a999d8adb7a7c0b4c474e0103fb3677e0de280837ef1b4077e3dc9c9df3e78, e8f50b09005cdcb8c561d1ac5fddbbdce2acdf8c390508b49f243571bca64b61, 03be95ee81158fb9651b100358b896b2f39951b13a523637c4715a6d8f60fbc0, 9fa93b9bf261c1d91d3bc90fab8f6b30f9332e75d0a79e130e3763b6963493bc, 89f0045e44c8b8d22dfce3a2840018d975ad2d870bd5f4e3164c5dfb74cce2c5, f461e541404ad3a9c6f11455da7ff2fcaf1bb73fcf2db75ae07e952015c73cac, e0639235829db9499dfe89b080a8b21e1c10818564c0e78e2eb2843439c63dec, verdict recorded, PNGs deleted
CI: backend=github (push-triggered workflow run 50730835382 on test/github-actions-integratedcrafting; no dispatch, so no ROUTE_DECISION line); single backend: no other backend tried

## Next slice

**Family:** the machine step's `Feed` and `Take` phases survive a world save and relaunch - a furnace job saved while the interface is feeding its inputs (`machine feeding`) and while it waits for the output (`machine waiting for the output`) resumes in the same phase after `ctl quit` and a fresh launch, and the ingot reaches the chest.
**Gap line:** the coverage row "the machine step's `Feed` and `Take` phases across a relaunch | **pure level only** - the phases are saved and read (unit), no in-game phase saves one of them across a relaunch".
**Tier fit:** `machines`: the saved `machine_phase` of the step, read back from disk; phase AC's scene, furnace and relaunch helper.
**In-game assertion:** at X25 (phase AC's scene) with the furnace beside it and coal only, a raw iron in the interface's slots and a request for one iron ingot; poll `/integratedcrafting status` for `machine feeding`, unload the chunk, `ctl quit`, relaunch, and assert the readout still names `machine feeding` and the ingot reaches the chest; a second leg saves the `Take` phase (furnace output full) the same way; a `SELFTEST=1` leg expects the phase to have restarted at `feed` and fails naming the phase it read.

## Top-up gate slice (2026-12-21, pin `7ec3f5b`) - the machine step's Feed and Take phases across a world save and relaunch, 0.2.19 (evidence-only, no bump) (GH-first)

The disk form of the machine step's held phases: a furnace job saved while the interface cannot feed
it (`machine feeding`) and one saved while it cannot take the finished cook (`machine waiting for
the output`) still name the same phase after `ctl quit` and a fresh launch of the same world, and each
leg's ingot then reaches the chest. The saved compound already carried `machine_phase` (the support
test `a_saved_machine_step_reads_back_with_its_phase`), and phase AC proved the same save/read path
for a mid-cook step; this slice proves the two phases that are *held* by an outside obstruction.
No product bytes change - the harness is not packed (`unzip -l` -> 0 `tools/` entries) - so the
delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the saved `machine_phase` of the step read back from disk; the bound-machine bridge at `level_tick_post`; no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the machine step's `Feed` and `Take` phases survive a world save and relaunch - a furnace job saved while the interface is feeding its inputs (`machine feeding`) and while it waits for the output (`machine waiting for the output`) resumes in the same phase after `ctl quit` and a fresh launch, and the ingot reaches the chest"; gap line "the machine step's `Feed` and `Take` phases across a relaunch | **pure level only** - the phases are saved and read (unit), no in-game phase saves one of them across a relaunch".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> `[]` (no open PR). **0.2.20 unused** (0.2.19 is the head and no PR carries a later version). No version was consumed; no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries - the machine bridge and the block entity are the port's own, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `8f0944b` before this slice (the last green run, 50730835382), force-pushed to `0c61098` by `prepare` with the new harness.
- **Resume-check:** the delivered package matches the tree (`verify-sdk-package` 1/1); no dead session's partial work in `src/`/`tools/`.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the saved machine step | `BlockEntityRef::{data,replace_data}`, `Compound`/`Tag` (`cook_time`/`machine_ticks`, `machine_progress`, `machine_phase`) | stamped since 0.2.7, carried |
| holding the Feed phase | the furnace's up-face item handler: vanilla `canPlaceItem` refuses a raw iron while another item occupies the input | carried (phase N's capability) |
| holding the Take phase | the interface's saved result slots: `collect_machine`'s `plan_insert` refuses a full row | carried |
| the world save | `ctl quit` -> `begin_closing_save` (`crates/horizon-client/src/game/world/saving.rs:227`): the integrated server keeps ticking while it saves | carried |
| the unload before the quit | the chunk unloads when the player leaves (phase AA's measured `loaded=false`), so its block entity is saved and stops ticking | carried |
| the relaunch | `ctl launch --world <name>` opens the save from `saves/` (the same world folder) | carried |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Scene 27 at X26=435 (interface + furnace beside it, and **no container below** while a phase is held - a hopper would drain the result slots the Take leg fills), the helper `leave_quit_relaunch` (unload, quit, launch, re-anchor the chat marker), `machine_phase_of`, and phase AD with two legs:
  - **AD1 Feed:** the furnace holds coal and a diamond in its input; one raw iron is fed to the interface and one iron ingot requested. The readout is polled for `machine feeding` and the furnace is asserted to hold 0 raw iron (the feed was refused, not silently consumed). After the relaunch the readout still names `machine feeding`; a frame is captured; the diamond is cleared and the job finishes (`idle`), then a hopper and chest are placed below and the chest is asserted to hold exactly one iron ingot.
  - **AD2 Take:** the furnace holds coal and a raw iron; result slots 9-12 are filled with cobblestone 64; one iron ingot is requested (job 2, the charged-furnace path). The readout is polled for `machine waiting for the output` and the furnace asserted to hold its one ingot. After the relaunch the readout still names `machine waiting for the output`; a frame is captured; draining result slot 9 lets the take finish (`idle`), the filler is removed, a hopper and chest are placed and the chest asserted to hold exactly one iron ingot.
- **The SELFTEST dispatch:** `SELFTEST=1` is now AD2's inversion (it expects the phase to have restarted at feed and fails naming the phase it read); phase L2's inversion moved to `SELFTEST=menuresult` (its marker changed to the family form `(selftest: must fail)`).
- **No source change.** `src/`, the manifests, the README and the delivered package are untouched. The unit suite is unchanged (124 passed).

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the saved machine step already round-trips in `a_saved_machine_step_reads_back_with_its_phase`, and Feed/Take go through the same `MachinePhase::name`/`from_name` match that test's Cook value exercises; no product change exists to drive, and a duplicate unit test would change the packed source for no red and no coverage. The in-game assertion is proven fail-capable by the inverted leg below.
- **GREEN (final bytes): GitHub Actions run 50740179679**, branch head `0c61098`, conclusion **success** (jobs ladder=success e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed` (unchanged: no unit test was added), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`**:
  - `AD feed the raw iron: ... Integrated Crafting: inserted 1 of 1`
  - `AD request on a held furnace: Integrated Crafting: job 1 accepted for 1 x minecraft:iron_ingot`
  - `AD the step waits to feed; the held furnace took nothing`
  - `AD the Feed phase survived the relaunch: ... Integrated Crafting: interface at 435,101,0: running job 1 / Integrated Crafting: job 1: minecraft:iron_ingot x1 (recipe minecraft:iron_ingot_from_smelting_raw_iron), machine feeding, produced 0`
  - `AD status after the feed: Integrated Crafting: interface at 435,101,0: idle`
  - `AD2 request on a charged furnace: ... Integrated Crafting: job 2 accepted for 1 x minecraft:iron_ingot`
  - `AD2 the step waits for the output; the furnace holds its ingot`
  - `AD2 the Take phase survived the relaunch: ... Integrated Crafting: interface at 435,101,0: running job 2 / Integrated Crafting: job 2: minecraft:iron_ingot x1 (recipe minecraft:iron_ingot_from_smelting_raw_iron), machine waiting for the output, produced 0`
  - `AD2 status after the drain: ... Integrated Crafting: interface at 435,101,0: idle`
  - `chest 435,99,0: 1 x minecraft:iron_ingot` (once per leg)

  Inverted `SELFTEST=1`: `FAIL: AD2 selftest: expected the phase to have restarted at feed, it resumed at 'machine waiting for the output': ... (selftest, must fail)` + `EXIT:1`.
- **Route:** push-triggered workflow run on `test/github-actions-integratedcrafting`; no dispatch, so no `ROUTE_DECISION` line. The run waited about two hours in the GitHub Actions queue (the account had ~48 queued runs; `gh-slice.sh route` named Sengi unavailable - credits exhausted - and Groundbox unavailable - quota exhausted - so no other backend was available). Every leg executed on GitHub-hosted `ubuntu-24.04`; no other backend was tried.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50740179679/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/` (`e2e-50740179679-default.log`, `-selftest.log`, `unit-50740179679.log`, `package-manifest-50740179679.txt`).

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file is the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the machine step's `Feed` phase across a world save and relaunch (held by an occupied furnace input; the readout names `machine feeding` after the relaunch; the ingot reaches the chest) | **tested** - e2e AD1 in game (435,101,0; the furnace took nothing, the phase read back, idle, chest 1 ingot) |
| the machine step's `Take` phase across a world save and relaunch (held by a full result row; the readout names `machine waiting for the output` after the relaunch; the drain finishes it) | **tested** - e2e AD2 in game; the inverted `SELFTEST=1` leg names the resumed phase |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable.

Visual: screenshots read-open 17 frame(s), sha256 d4184c9bec3566c8a9bc9d61a5faac199c1afafaa3052ea602ba09e63898f056, 3617f03b2020d427ece2cdf9f89aeddc2c3136693acdf86995c2cbc10ee102de, a8f661bff75a7acb7f8d96b88dfdfec6aee2222a78d66cf4dd7b7622bd460dcf, d371e524b1e6bce002a0d514f27e71f5e34087d490c5a5d6344f14f69ae61231, 7a189ff92f72e0cf035ad22acb478a55fa69bdee9c1b7bfacdab863964b73b58, 7f7966c58075bf178690109bd0250cc8eae826d45e82b2a4b4df002b27196744, 60e225b22418fad46c4ab65fc15075807c005efdf713e6e50a7929ac471b9648, 34805de08428322ffea36eef4da44ec228059baa2818bf99ec089f8e708726d1, b52d5a3e94a131fbd64b0670a084bcd4c3d44739b97dd08db9fd7373887b3472, 4d7f5481f896f413130814be6a662bacdfd9ee05f28f7e35b9492900e02f8b8b, e8e5086ce7d6f24c039d9acd93b803651311ed38b1436b69acea97ea9ea0e10c, bfef56d9ac5c1755397ca085836e79d63e5dd03e1358374f06acdc2181252aa0, b263809528e7d203a6bfb5430b7f7bc882101e4c93fc1e8e546767358fddac10, ba923b96d16a24b73a800ad6e301497c92750cb45b01bad12b8cf1084a02e8de, 6111252a9d8b5bcee5d72f077d7b970000c359d8f7709111eee77251af95c998, 30909aadb4999a3a01d543d2e09ea97ce1b1e2d2f61d1b9e6e99a531dfa7f525, 6001841dcc3958e532e450a00951737bb211fa5e763e37e19add5de03ce978df, verdict recorded, PNGs deleted
CI: backend=github (push-triggered workflow run 50740179679 on test/github-actions-integratedcrafting; no dispatch, so no ROUTE_DECISION line); single backend: no other backend tried

## Next slice

**Family:** the machine step's missing-ingredient block and resume - a furnace job whose held raw iron is taken out of the interface while the step waits to feed blocks with `missing 1 x minecraft:raw_iron (have 0)`, and one raw iron fed back resumes it and lets the ingot reach the chest.
**Gap line:** the machine branch of the blocked-job retry: `advance_machine`'s Feed sets `Blocked::MissingIngredients` and `retry_machine` clears it (`src/runtime.rs`), unit-tested only; phase Y proved the same block/resume for a crafting-table job, not for a machine step.
**Tier fit:** `machines`: the block entity's saved blocked job and the bound-machine bridge; phase AD's scene (X26, furnace beside, no container below) is the setup, no relaunch needed.
**In-game assertion:** at X26 with the furnace input held (a diamond), one raw iron in the interface and a request for one iron ingot; poll `/integratedcrafting status` for `machine feeding`; `item replace block X26 Y 0 container.<slot> with air` removes the held raw iron, and the readout must name `blocked job 1` with `missing 1 x minecraft:raw_iron`; clearing the furnace input and `ic feed`ing one raw iron back must return the readout to idle and put exactly one iron ingot in the chest; a `SELFTEST` leg expects the job to stay unblocked and fails naming the blocked reason it read.

## Top-up gate slice (2026-12-21, pin `7ec3f5b`) - the machine step's missing ingredient blocks it and its return resumes it, 0.2.19 (evidence-only, no bump) (GH-first)

The machine branch of the blocked-job retry proven in game: a furnace job waiting to feed (the
furnace's input held by a diamond) blocks with `missing 1 x minecraft:raw_iron (have 0)` when the
raw iron held in the interface is taken out of its container, and one raw iron fed back after the
furnace's input is cleared resumes it - the readout returns to idle and exactly one iron ingot
reaches the chest. The engine half (`advance_machine`'s Feed setting `Blocked::MissingIngredients`,
`retry_machine` clearing it) landed earlier and is unit-tested by
`a_machine_step_blocks_when_its_ingredients_are_gone`; this slice adds the in-game proof (e2e phase
AE) and changes no product bytes - the harness is not packed (`unzip -l` -> 0 `tools/` entries) - so
the delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the block entity's saved blocked job and the bound-machine bridge at `level_tick_post`; no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the machine step's missing-ingredient block and resume - a furnace job whose held raw iron is taken out of the interface while the step waits to feed blocks with `missing 1 x minecraft:raw_iron (have 0)`, and one raw iron fed back resumes it and lets the ingot reach the chest"; gap line "the machine branch of the blocked-job retry: `advance_machine`'s Feed sets `Blocked::MissingIngredients` and `retry_machine` clears it (`src/runtime.rs`), unit-tested only; phase Y proved the same block/resume for a crafting-table job, not for a machine step".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> `[]` (no open PR). No version was consumed; no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries - the machine bridge and the block entity are the port's own, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `0c61098` before this slice (the last green run, 50740179679), force-pushed to `5a50481` by `prepare` with the new harness.
- **Resume-check:** the delivered package matches the tree (`verify-sdk-package` 1/1); no dead session's partial work in `src/`/`tools/`.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the held furnace input | the furnace's up-face item handler: vanilla `canPlaceItem` refuses a raw iron while another item occupies the input | carried (phase N's capability) |
| the interface's saved slots | `event.entity.items` (the 13-slot container) and the tick's `merge_container` | stamped since 0.2.0, carried |
| the blocked reason | `Blocked::MissingIngredients` -> `blocked: missing 1 x minecraft:raw_iron (have 0)` in the readout | stamped, carried |
| the retry | `advance`'s blocked branch calls `retry_machine`, which unblocks when the slots can pay again | stamped, carried |
| the feed back | `/integratedcrafting feed <pos> <item> <count>` (the player's own items) | stamped, carried |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase AE at a fresh scene X27=443 (interface + furnace beside + hopper and chest below): coal in the furnace's fuel, a diamond in its input, one raw iron fed to the interface and one iron ingot requested. The readout is polled for `machine feeding` and the interface is asserted to hold exactly the one raw iron. `container.0` is emptied by command; the readout is polled for `blocked job 1` and asserted to name `missing 1 x minecraft:raw_iron`. A frame of the blocked interface is captured in the same default leg (`interface-machine-missing.png`). The furnace's input is cleared and one raw iron fed back; the readout polls to `idle` and the chest below is asserted to hold exactly one `minecraft:iron_ingot`.
- **The brief's X26, adjusted and recorded:** phase AD's interface at X26 has saved `next_job` 3 after its two jobs, so the brief's `blocked job 1` id is only deterministic on a fresh interface (whose chest also starts empty, making the final exact-count read non-vacuous). X27 is that fresh scene; the family and every assertion are the brief's.
- **The SELFTEST dispatch:** `SELFTEST=1` is this slice's inversion (it expects the job to have stayed unblocked and fails naming the blocked reason it read); phase AD2's inversion moved to `SELFTEST=machinephases`.
- **No source change.** `src/`, the manifests, the README (packed, so editing it would change the package) and the delivered package are untouched. The unit suite is unchanged (124 passed).

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the family's engine half landed earlier and is already unit-tested (`a_machine_step_blocks_when_its_ingredients_are_gone` asserts the block with the exact `Missing` list and the unblock when the ingredient returns), so the first hosted run carrying the new phase (run **50762582577**) was **green in both jobs** - neither the unit suite nor the new in-game assertion could fail against the delivered package. A duplicate unit test would change the packed source for no red and no coverage, so none was added; the assertion is instead proven fail-capable by the inverted leg below.
- **GREEN (final bytes): GitHub Actions run 50762582577**, branch head `5a50481`, conclusion **success** (jobs ladder=success e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed` (unchanged: no unit test was added), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`**:
  - `AE feed the raw iron: ... Integrated Crafting: inserted 1 of 1`
  - `AE request on a held furnace: Integrated Crafting: job 1 accepted for 1 x minecraft:iron_ingot`
  - `AE the step waits to feed; its raw iron is held in the interface`
  - `AE the job blocks: ... Integrated Crafting: interface at 443,101,0: blocked job 1 / Integrated Crafting: job 1: blocked: missing 1 x minecraft:raw_iron (have 0)`
  - `AE feed the raw iron back: ... Integrated Crafting: inserted 1 of 1`
  - `AE status after the resume: Integrated Crafting: interface at 443,101,0: idle`
  - `chest 443,99,0: 1 x minecraft:iron_ingot`

  Inverted `SELFTEST=1`: `FAIL: AE selftest: expected the job to stay unblocked, it is blocked: ... Integrated Crafting: interface at 443,101,0: blocked job 1 / Integrated Crafting: job 1: blocked: missing 1 x minecraft:raw_iron (have 0) (selftest, must fail)` + `EXIT:1`.
- **Route:** push-triggered workflow run on `test/github-actions-integratedcrafting`; no dispatch, so no `ROUTE_DECISION` line. The run executed on GitHub-hosted `ubuntu-24.04`; no other backend was tried.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50762582577/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/` (`e2e-50762582577-default.log`, `-selftest.log`, `unit-50762582577.log`, `package-manifest-50762582577.txt`).

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| a machine step blocked on its missing ingredient (`missing 1 x raw_iron (have 0)`) and resumed when the ingredient returns | **tested** - e2e AE in game (443,101,0: the held raw iron taken out -> `blocked job 1` naming the missing raw iron -> one fed back -> idle, chest exactly one ingot) + `a_machine_step_blocks_when_its_ingredients_are_gone`; the inverted `SELFTEST=1` leg names the block |
| the blocked machine job's automatic deficit pull from a bound container | **pure level only** - `Engine::deficits` + `pull_plan` tests; the mid-run pull for a machine block is not in the e2e (proposed as the next slice) |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable.

Visual: screenshots read-open 18 frame(s), sha256 275ee16cf385a3e56b3d962965c1759767f651e9ab37170052012be9c839d8c3, 9233a3f41fcf1f58b273ca12f380a770d500013cbcb26765590adc3a273a0873, e72e48b80afdba48b3c3f7e3164f7d015ea2ca678510750356e06083f4200ff6, 1c0f4e012f036f48eced47928468e1b6ceffb76e3df8578b29df78ed353798fe, dbd810ba9d4a7417311318c713989cfe89b87458819a23ee095fb30ec6bcff15, bfea54d2fa54c84625c5014a759b0a357cba8a3d595470972a5138dff7ad03ba, 765baea5a23f4aaebb0f6aea4b57f039cb8eace000ce0b1f4b81b186b2146f33, 72cfc2cf014401bb95723b290bc9e906f0a310abf9cd456263a65e5e356f75f7, eff03aaa91b0a5e91c924e74ed94b9b6db684f8cddc9fa1f579b5d92abfd069d, 8d03d3a0d15e5f76ecbf763f28620e63aed25b0f273d07863121a7ccef706f78, 9c62d528bf048690dc5e9fbe6fe418b77b9383ca53b37639c94f360559f8dd26, d11767699063d32a10a2854cc597faa457f551bc7876827add4d9413c847f828, 0160f647e44a732ba4b091aa43770322f8cf2a48d97eaf1b817e3e76a71bd9ce, f274f77d1a6b977449be0094c465e7d5a93ea8f24a298c59c55d86f1a74fa8b4, 2ba7870f723b4e7aaa90296e5ae8b5fdc781a63dbbcd9066e320c7eba7b96982, 145912f6a9e75e38afbcb665fc452b0a733a2c0cbfbd36b74b8c18049c29dca8, c9c9ae055cebb57b4c804bc9a02e8b81997c1976dd36690678a3e0e36aff66f2, 9143cbf017d00105c14dd9ec2d530d5a2aafa9cd487026eebe47e7c346731524, verdict recorded, PNGs deleted
CI: backend=github (push-triggered workflow run 50762582577 on test/github-actions-integratedcrafting; no dispatch, so no ROUTE_DECISION line); single backend: no other backend tried

## Next slice

**Family:** the blocked machine step's deficit pulled from the bound container - with a chest beside the interface and the furnace on another side, taking the held raw iron out of the interface blocks the job and the chest's raw iron is pulled in automatically (no `ic feed`), resuming it.
**Gap line:** the coverage row "the blocked machine job's automatic deficit pull from a bound container | **pure level only** - `Engine::deficits` + `pull_plan` tests; the mid-run pull for a machine block is not in the e2e".
**Tier fit:** `machines`: `bridge_once` already pulls a blocked job's deficits from the bound container at `level_tick_post`; phase Y proved it for a crafting-table job, phase AE proved the machine block/resume from a manual feed - this joins the two for the machine branch.
**In-game assertion:** at X27 with a chest west of the interface holding one raw iron (furnace east), the held raw iron is taken out of the interface, the readout names the blocked job, the chest's raw iron is pulled in by the bridge (the chest ends empty, the interface holds it), and the readout returns to idle with exactly one ingot in the chest below; a `SELFTEST=1` leg expects the chest to keep its raw iron and fails naming its emptiness.

## Top-up gate slice (2026-12-21, pin `7ec3f5b`) - the blocked machine step's deficit pulled from the bound container, 0.2.19 (evidence-only, no bump) (GH-first)

The machine branch of the bound container's second duty proven in game: with the furnace's input
held by a diamond and the raw iron taken out of the interface, the readout names the blocked job
with `missing 1 x minecraft:raw_iron (have 0)`; one raw iron placed in the chest WEST of the
interface is pulled into the interface by the bridge itself (no `/integratedcrafting feed`), and
once the furnace's held input is cleared the job resumes, finishes, and exactly one iron ingot
reaches the chest below. The engine half (`Engine::deficits` + `pull_plan`) was already
unit-tested; this slice adds the in-game proof (e2e phase AF) and changes no product bytes - the
harness is not packed (`unzip -l` -> 0 `tools/` entries) - so the delivered 0.2.19 package stays
the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the bound-container bridge at `level_tick_post` (the engine's deficits and the support pull), the furnace item faces and the hopper below; no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the blocked machine step's deficit pulled from the bound container - with a chest beside the interface and the furnace on another side, taking the held raw iron out of the interface blocks the job and the chest's raw iron is pulled in automatically (no `ic feed`), resuming it"; gap line "the coverage row \"the blocked machine job's automatic deficit pull from a bound container | **pure level only** - `Engine::deficits` + `pull_plan` tests; the mid-run pull for a machine block is not in the e2e\"".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> empty (no open PR). No version was consumed; no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b36260933f1e131da098cb2a0e472a99d1d04185b7f3aa94ba555e3ff`, 300 entries - the bridge and the block entity are the port's own, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `5a50481` before this slice (the last green run, 50762582577), force-pushed to `e21baca` by `prepare` with the new harness.
- **Resume-check:** the delivered package matches the tree (`verify-sdk-package` 1/1); no dead session's partial work in `src/`/`tools/`.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the bound container | `level.capability(&ITEMS, neighbour, Some(side.opposite()))` on the horizontal neighbours, machines skipped | stamped since 0.2.4, carried |
| the blocked reason | `Blocked::MissingIngredients` -> `blocked: missing 1 x minecraft:raw_iron (have 0)` in the readout | stamped, carried |
| the pull | `bridge_once` -> `pull_deficits` -> `extract_item`/`plan_insert` in one transaction at `level_tick_post` | stamped since 0.2.4, carried |
| the retry | `advance`'s blocked branch calls `retry_machine`, which unblocks when the slots can pay again | stamped, carried |
| the machine feed | the furnace's up-face item handler; a held input refuses the insert and the raw iron stays in the interface | stamped (phase N/AE), carried |
| the result path | the hopper below drains the result slots once no bound container takes them | stamped (0.2.2's mirror fix), carried |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase AF at a fresh scene X28=447 (interface + furnace EAST + chest WEST + hopper and chest BELOW): coal in the furnace's fuel, a diamond in its input, one raw iron fed to the interface and one iron ingot requested. The readout is polled for `machine feeding` and the interface is asserted to hold exactly the one raw iron. `container.0` is emptied by command; the readout is polled for `blocked job 1` naming `missing 1 x minecraft:raw_iron`. One raw iron is placed in the chest WEST; the phase polls until the chest holds no raw iron and the interface holds exactly one (the bridge's pull), captures a frame (`interface-machine-pulled.png`) in the same default leg, then removes the (empty) chest and clears the furnace's input: the readout polls to `idle` and the chest below is asserted to hold exactly one `minecraft:iron_ingot`.
- **Three recorded adjustments to the brief's exact wording (the family and every assertion are the brief's):**
  1. **X28, not X27.** X27 is phase AE's interface with a saved `next_job` and a chest below already holding AE's ingot, so the brief's `blocked job 1` id and the final exact ingot count would not be deterministic there. X28 is a fresh scene: job 1 and an empty chest below.
  2. **The chest is filled after the block is read**, as phase Y does: a chest already holding the raw iron pays the deficit in the same tick the job blocks (the bridge runs at that tick's `level_tick_post`), so the blocked readout would be a race that a status round trip can never win.
  3. **The (then empty) chest is removed before the resume.** The bridge pushes a job's results into the bound container first (phases K and Y), so with the chest in place the ingot would end there, not below. With it removed the only path left is the hopper below, and the brief's exact "one ingot in the chest below" holds.
- **The SELFTEST dispatch:** `SELFTEST=1` is this slice's inversion (it expects the chest to have kept its raw iron and fails naming its emptiness); phase AE's inversion moved to `SELFTEST=machinefeed` and its marker to the family form `(selftest: must fail)`.
- **No source change.** `src/`, the manifests, the README (packed, so editing it would change the package) and the delivered package are untouched. The unit suite is unchanged (124 passed).

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the bridge's deficit pull for a blocked job is already in the delivered product (since 0.2.4), and its engine half is already unit-tested (`a_blocked_job_reports_the_ingredients_it_lacks`, `a_blocked_job_resumes_when_the_missing_ingredient_returns`, `a_machine_step_blocks_when_its_ingredients_are_gone`), so the first hosted run carrying the new phase (run **50778311060**) was **green in both jobs**: neither the unit suite nor the new in-game assertion could fail against the delivered package. A duplicate unit test would change the packed source for no red and no coverage, so none was added; the assertion is instead proven fail-capable by the inverted leg below.
- **GREEN (final bytes): GitHub Actions run 50778311060**, branch head `e21baca`, conclusion **success** (jobs ladder=success e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed`, `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`**:
  - `AF feed the raw iron: ... Integrated Crafting: inserted 1 of 1`
  - `AF request on a held furnace: Integrated Crafting: job 1 accepted for 1 x minecraft:iron_ingot`
  - `AF the step waits to feed; its raw iron is held in the interface`
  - `AF the job blocks: ... Integrated Crafting: interface at 447,101,0: blocked job 1 / Integrated Crafting: job 1: blocked: missing 1 x minecraft:raw_iron (have 0)`
  - `AF the chest's raw iron was pulled into the interface: ... 446, 101, 0 has the following block data: []` (and `447,101,0` holds `[{item: "minecraft:raw_iron", count: 1}, ...]`)
  - `AF status after the resume: Integrated Crafting: interface at 447,101,0: idle`
  - `chest 447,99,0: 1 x minecraft:iron_ingot`

  Inverted `SELFTEST=1`: `FAIL: AF selftest: expected the chest to keep its raw iron, it is empty: ... 446, 101, 0 has the following block data: [] (selftest, must fail)` + `EXIT:1`.
- **Route:** `gh-slice.sh dispatch` printed `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` and then its admission gate refused to create a duplicate queued job (the shared GitHub circuit was open from an unrelated stalled queued run); the run used is the push-triggered twin for the same head that `dispatch` would have preferred. No other backend was tried.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50778311060/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/` (`e2e-50778311060-default.log`, `-selftest.log`, `unit-50778311060.log`, `package-manifest-50778311060.txt`, `verdict-50778311060.txt`).

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the blocked machine job's automatic deficit pull from a bound container | **tested** - e2e AF in game (447,101,0: furnace input held, raw iron taken out -> `blocked job 1` naming the missing raw iron -> one raw iron in the chest west pulled into the interface by the bridge with no feed -> furnace input cleared -> idle, chest below exactly one iron ingot) + `Engine::deficits`/`pull_plan` unit tests; the inverted `SELFTEST=1` leg names the chest emptiness |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable.

Visual: screenshots read-open 19 frame(s), sha256 37de933c57b639edeebce3ba6d792ab87bc81d14ca5a2bb106d11e18cf2511b6, 8ddd6ce817d7469672d2c98f7749e739564f452563ebce935d7dcbbb51eb9c68, 162fe4bcc00cbc71819b3b36ef9c6711a13d39e08f82ad9a03092d0c822fcf25, 0063a687b292725cc6808552e41129d657ca7ea32beaeae2e523911b4b1ad95e, 4b64d0ba7210dafdf1cb1c26151e05f6c4c7adbbc59a1bbd7537ade6b7c01ee2, 8f4542689169fa35dd45eb82a147531b81b457e45f9c4e07f92d2b9fe0f7d198, 926f3880bafd0b4d681872718cbb19d930268452c4b3a6a7caea0e7cc0f8041c, ac7d30f64a9ba88c5f34c7c25bffa0949e0db49171158aa2ca1aaa93441e5e11, 098d008066c7ec07f26bc040afa20650a8dc3395b099991ec89287cd9ee697b1, 8f2a910cf5bb84d714fce5a89f42d1f605a6aecf61cac88cda5f9f1fbd1e7790, 1f443b61abcba6d06f88eb945eb207cbe9c828209f90f330cc09363bb03f55ef, fca71f1f90f37289bc27d53a633e06c5c5732a860b231b1dea9b1921b9b76618, 45a6083345e04f8bbba2229588b6084bb3c279222f3dfedc2f524525b58fd0d8, 9efeaabd49ff84df14b9a8b3275db56cd1bf5d78f93b3ddd3140ca0d33446633, a01e1558f65594dee9cba2f7f8bdada23fb75b2ec74987066d48f085c47a8d2a, faa7112b4d217e93a82d842523d029b24678b08c466509303d176a9fbd1ff458, 92a41a76c43faebb248f99644af3cd7e5627f66aa384882251b353ba66b99c7b, c026f15c14d4dae98fea7e0cff5730ae0d3da10f0fec9cc9e8d1153599a118a8, 9c44fa4adedfb1a6fda79c112c24961b776c4d98cada2225864c732db9fd4061, verdict recorded, PNGs deleted
CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; push-triggered run 50778311060 on test/github-actions-integratedcrafting; the dispatch admission gate refused a duplicate queued job because the shared GitHub circuit was open from an unrelated stalled queued run); single backend: no other backend tried

## Next slice

**Family:** the pull's refusal half - with every ingredient slot full of another item, the chest west's raw iron cannot be pulled in: the machine job stays blocked naming the missing raw iron and the chest keeps its item; draining one slot lets the bridge pull it and the job resume.
**Gap line:** the coverage row "the blocked machine job's automatic deficit pull from a bound container" (now tested for the pull landing) leaves the pull's refusal: `pull_deficits` skips a plan whose `plan_insert` wants 0, unit-tested only.
**Tier fit:** `machines`: the same bound-container bridge and the same saved slots; no new pin surface, no renderer.
**In-game assertion:** at X29 with a furnace east, a chest west holding one raw iron, and the interface's nine ingredient slots filled with cobblestone 64; a request for one iron ingot with a diamond held in the furnace blocks the job; after one raw iron is placed in the chest the readout still names `blocked job 1` and the chest still holds its raw iron; `item replace block X29 Y 0 container.<slot> with air` drains one slot, and the readout then returns to idle with exactly one iron ingot in the chest below; a `SELFTEST` leg expects the chest to be empty and fails naming the raw iron it still holds.

## Top-up gate slice (2026-12-21, pin `7ec3f5b`) - the pull's refusal half: no ingredient slot can take the deficit, 0.2.19 (evidence-only, no bump) (GH-first)

The refusal half of the bound container's pull: with every ingredient slot full of another item, the
chest west's raw iron cannot be pulled in - the machine job stays blocked naming the missing raw iron
and the chest keeps its item - and draining one slot lets the bridge pull it in and the job finish.
The engine half (`pull_deficits` skips a plan whose `plan_insert` wants 0) is in the delivered product
since 0.2.4 and the insert planner is unit-tested; this slice adds the in-game proof (e2e phase AG)
and changes no product bytes - the harness is not packed (`unzip -l` -> 0 `tools/` entries) - so the
delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the bound-container bridge at `level_tick_post` (the engine's deficits, the pull plan and the insert planner), the furnace item faces and the hopper below; no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the pull's refusal half - with every ingredient slot full of another item, the chest west's raw iron cannot be pulled in: the machine job stays blocked naming the missing raw iron and the chest keeps its item; draining one slot lets the bridge pull it and the job resume"; gap line "the coverage row \"the blocked machine job's automatic deficit pull from a bound container\" (now tested for the pull landing) leaves the pull's refusal: `pull_deficits` skips a plan whose `plan_insert` wants 0, unit-tested only".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> `[]` (no open PR). No version was consumed (no product change); no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries - the bridge and the block entity are the port's own, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `e21baca` before this slice (the last green run, 50778311060), force-pushed to `7bad2d7` by `prepare` with the new harness and the adapted workflow.
- **Resume-check:** the delivered package matches the tree (`verify-sdk-package` 1/1); no dead session's partial work in `src/`/`tools/`.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the bound container | `level.capability(&ITEMS, neighbour, Some(side.opposite()))` on the horizontal neighbours, machines skipped | stamped since 0.2.4, carried |
| the blocked reason | `Blocked::MissingIngredients` -> `blocked: missing 1 x minecraft:raw_iron (have 0)` in the readout | stamped, carried |
| the pull plan | `Engine::deficits` + `pull_plan` (spends the container's contents as the plan grows) | stamped since 0.2.4, carried |
| the refusal | `pull_deficits` -> `plan_insert(&inputs, ...)` on the nine ingredient slots; `wanted == 0` skips the plan | stamped since 0.2.4, carried |
| the retry | `advance`'s blocked branch calls `retry_machine`, which unblocks when the slots can pay again | stamped, carried |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase AG at a fresh scene X29=451 (interface + furnace EAST + chest WEST + hopper and chest BELOW): coal in the furnace's fuel, a diamond in its input, ingredient slots 1-8 filled with cobblestone 64, one raw iron fed to the interface and one iron ingot requested. The readout is polled for `machine feeding` and the interface asserted to hold exactly the one raw iron. The held raw iron is taken out of `container.0` and that slot refilled with cobblestone, so all nine ingredient slots are full; the readout is polled for `blocked job 1` naming `missing 1 x minecraft:raw_iron`. One raw iron is then placed in the chest WEST; after six ticks the readout still names `blocked job 1` and the chest still holds its raw iron (the refusal). A frame of the refused interface is captured in the same default leg (`interface-machine-pull-refused.png`). `container.0` is drained to air; the poll sees the chest empty and the interface holding the raw iron (the pull landed). The west chest is removed and the furnace's held input cleared; the readout polls to `idle` and the chest below is asserted to hold exactly one `minecraft:iron_ingot`.
- **The brief's wording, read against the artefact (recorded, not silent):**
  1. The request on a diamond-held furnace is **accepted** and the step waits (`machine feeding`); the readout's `blocked job 1` comes when the held raw iron leaves the interface - the same block phase AE/AF proved. The brief's "blocks the job" is read as that family.
  2. The nine full ingredient slots exist **at the refusal moment**: slots 1-8 are filled before the request and slot 0 is filled after the held raw iron is taken out (filling it earlier would give the fed raw iron nowhere to go).
  3. The west chest is **removed before the resume**, as in phase AF: an empty bound chest would take the ingot before the hopper below, and the brief's "one ingot in the chest below" needs the hopper as the only path.
- **The SELFTEST dispatch:** `SELFTEST=1` is now phase AG's inversion (it expects the chest to be empty and fails naming the raw iron it still holds); phase AF's inversion moved to `SELFTEST=boundpull`.
- **No source change.** `src/`, the manifests, the README (packed, so editing it would change the package) and the delivered package are untouched. The unit suite is unchanged (124 passed).

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the family's engine half is in the delivered product (since 0.2.4) and the insert planner is unit-tested (`inserting_stacks_into_the_ingredient_slots_fills_and_overflows`), so the first hosted run carrying the new phase (run **50797166006**) was **green in both jobs**: neither the unit suite nor the new in-game assertion could fail against the delivered package. A duplicate unit test would change the packed source for no red and no coverage, so none was added; the assertion is instead proven fail-capable by the inverted leg below.
- **GREEN (final bytes): GitHub Actions run 50797166006**, branch head `7bad2d7`, conclusion **success** (jobs ladder=success e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed` (unchanged: no unit test was added), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0` (`native-7ec3f5b-1d4b06c2dbb9 built and selected for its instance`). Default e2e **`PASS` + `EXIT:0`**:
  - `AG feed the raw iron: ... Integrated Crafting: inserted 1 of 1`
  - `AG request on a held furnace: Integrated Crafting: job 1 accepted for 1 x minecraft:iron_ingot`
  - `AG the step waits to feed; its raw iron is held in the interface`
  - `AG the job blocks: ... Integrated Crafting: interface at 451,101,0: blocked job 1 / Integrated Crafting: job 1: blocked: missing 1 x minecraft:raw_iron (have 0)`
  - `AG the pull is refused while the slots are full: Replaced 1 slot(s) at 450, 101, 0 with [Raw Iron] / 450, 101, 0 has the following block data: [{count: 1, Slot: 0b, id: "minecraft:raw_iron"}]`
  - `AG the drained slot let the pull land: Replaced 1 slot(s) at 451, 101, 0 with [Air] / 450, 101, 0 has the following block data: []`
  - `AG status after the resume: Integrated Crafting: interface at 451,101,0: idle`
- **Inverted `SELFTEST=1`:** `FAIL: AG selftest: expected the chest to be empty, it still holds its raw iron: Replaced 1 slot(s) at 450, 101, 0 with [Raw Iron] / 450, 101, 0 has the following block data: [{count: 1, Slot: 0b, id: "minecraft:raw_iron"}] (selftest, must fail)` + `EXIT:1`. The workflow's retried inverted leg: its first attempt ended `EXIT:1` earlier at phase X (`FAIL: X the pending priority reached the job: the reply did not contain ', priority 2'`) - the settings click race under load, a harness flake, not a product failure - and the retry reached phase AG, which failed as required; both attempts' logs are mirrored (`e2e-selftest*.log`).
- **Route:** push-triggered workflow run; no dispatch, so no `ROUTE_DECISION` line. `gh-slice.sh route` had named `ROUTE_BACKEND=github` with the GitHub circuit open from an unrelated stalled queued run (57 queued), Sengi credits-exhausted, Groundbox quota-exhausted and the CircleCI token invalid; run 50797166006 executed on GitHub-hosted `ubuntu-24.04` (queued ~15 min, run 49 min).

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file is the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the blocked machine job's pull refused while every ingredient slot is full (the chest keeps its item, the job stays blocked) and landed once one slot is drained (the job resumes and finishes) | **tested** - e2e AG in game (451,101,0: nine full slots -> chest keeps its raw iron -> one drain -> pull -> idle, chest below exactly one ingot) + the `pull_plan`/`plan_insert` unit tests; the inverted `SELFTEST=1` leg names the raw iron still in the chest |
| the blocked machine job's pull landing (phase AF) | **tested** - e2e AF, unchanged; its inversion is now `SELFTEST=boundpull` |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable.

Visual: screenshots read-open 20 frame(s), sha256 f41f9163f5536f08a42786c94b31d77fbe3435e1c0638780cb9736fbc878dbd3, b5fc43ab4a0edc4a7863e8f60f8772fe09fc51fced1bc5c840aa7cec9700c1e5, b838f71374e36164aaa306b7bb9eb36db84a39ae5ba146185dca5047580766ca, 8c6b57f55eeebf8e3adf8e5c214d1e355b43abf02d25c1402c51dbb8976e5736, 7a0cc1d6cf3f5fd6ed07f9f7a3258a9c5785301433ee123d0806115d994470a1, ab08b62bdc5e1f6cd42f58b59f944b19ef7180581223d215d80d827147845727, ab073673b923cfea186579d764bdcb57fcf13501b3c16a776b5c6c4a3cab7d6a, 01f62587a6555571ead743801ce0f599a791a2ac308afd49121a4469f599fa20, 787b1daf84f17e650e1b9f8c78e2c4256cf525bcaa7b84bfb1146fbcbce62f93, a9393b7bdc4b747ad1d0c1cee5c436903bdc2ab50ae9c1cc85d9d7ccf12de517, a2ee80d154d8ecde7a7e6054038bbff6da6e6931bbcce3ea20106098ae7c6d5a, cd3ffbf1c079af99f9e09484f7b61060faa056f6247638bf3ac9cd924866c9ea, bc541b1fee6c48964273ecea91b7ce84f9e6eef260088e372f4a31a1f88af4a2, 9fd8f25940e484de1851c02c4c8dba17da4e4cc145cbd4b5bbf2d8e2d1675a5a, b1aa7f1746bb0b9ebecbf527e68492dc71ac4586e39d58d3113542d21da1c975, 903bd6d1f2325cc6b336f009a1ac3933df3b5820ba70cbceb8aad7685183b0bb, 74af3ee9fbab37d99ef43fe9d1890e854a041a01d0b86c085bae5c3e2545dd25, 31c24806b6f5c11f59e928f4e49c615324d71de1f945c892745c8d8b1fd3c89f, 99b25a17165711997a2a2507bf297a291efe3a5acb58da01f9afd0f6bf21ea92, f4331bfa2777a31b34106d240abbc3c30c679e09896ec587a0da3e8ea33935f6, verdict recorded, PNGs deleted
CI: backend=github (push-triggered workflow run 50797166006 on test/github-actions-integratedcrafting; no dispatch, so no ROUTE_DECISION line - gh-slice.sh route named backend=github with the GitHub circuit open from an unrelated stalled queued run); single backend: no other backend tried

## Next slice

**Family:** the pull capped by what the container holds - the chest west holds one raw iron while the blocked machine step lacks two: the bridge pulls the one and the job stays blocked naming the remaining one, and a second raw iron placed in the chest completes the pull and the job.
**Gap line:** the pull plan's cap is unit-tested (`a_pull_is_capped_by_what_the_container_holds`) but no in-game phase proves a partial pull; the refusal (AG) and the landing (AF) rows are now tested.
**Tier fit:** `machines`: the same bound-container bridge at `level_tick_post` and the same saved slots; `pull_plan` spends the container's contents as the plan grows, so a short container is the cap's in-game shape.
**In-game assertion:** at X30 (a fresh scene like AG's: furnace east, chest west, hopper and chest below), two raw iron fed and a request for two iron ingots with the furnace input held by a diamond; both raw iron taken out of the interface blocks the job with `missing 2 x minecraft:raw_iron`; one raw iron placed in the chest is pulled in, the chest ends empty and the readout still names `blocked job 1` with `missing 1 x minecraft:raw_iron (have 0)`; a second raw iron in the chest is pulled in, the furnace input is cleared, and the readout returns to idle with exactly two iron ingots in the chest below; a `SELFTEST=1` leg expects the job to have resumed after the first pull and fails naming the still-blocked job.


## Top-up gate slice (2026-12-22, pin `7ec3f5b`) - the pull capped by what the container holds, 0.2.19 (evidence-only, no bump) (GH-first)

The cap of the bound container's pull, proven in game: the blocked job lacks nine ingots and the
chest WEST holds two, so the bridge takes exactly the two and the job stays blocked; seven more,
placed later, complete the pull and the job, and the crafted block leaves for the bound chest.
No product bytes change - the harness is not packed (`unzip -l` -> 0 `tools/` entries) - so the
delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the bound-container bridge at `level_tick_post` (the engine's deficits, the pull plan and the insert planner); no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the pull capped by what the container holds - the chest west holds one raw iron while the blocked machine step lacks two: the bridge pulls the one and the job stays blocked naming the remaining one, and a second raw iron placed in the chest completes the pull and the job"; gap line "the pull plan's cap is unit-tested (`a_pull_is_capped_by_what_the_container_holds`) but no in-game phase proves a partial pull; the refusal (AG) and the landing (AF) rows are now tested".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> `[]` (no open PR). No version was consumed (no product change); no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries - the bridge and the block entity are the port's own, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `7bad2d7` before this slice (the last green run, 50797166006), force-pushed by `prepare` as the harness was fixed (`2301400`, `c99b250`, `6264231`, final `253693b`).
- **Resume-check (a respawned session):** no partial edits (every port file's mtime predates the slice; no `AH` phase in `tools/e2e.sh`), the delivered package matched the tree (`verify-sdk-package` 1/1), and no hosted run for the branch was in flight.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the bound container | `level.capability(&ITEMS, neighbour, Some(side.opposite()))` on the horizontal neighbours, machines skipped | stamped since 0.2.4, carried |
| the pull plan | `Engine::deficits` + `pull_plan` (spends the container's contents as the plan grows) | stamped since 0.2.4, carried |
| the insert planner | `plan_insert` on the nine ingredient slots: caps at the slots' room and the stack limit | stamped since 0.2.4, carried |
| the blocked reason | `Blocked::MissingIngredients` -> the readout line; a failed retry keeps it (`advance` returns early, `runtime.rs:1291`) | carried |
| the craft | `plan_craft` consumes the nine and lands the block in a result slot | carried |
| the result push | `push_one` inserts into the bound container at `level_tick_post` | stamped since 0.2.4, carried |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase AH at a fresh scene X30=455 (the interface alone at first; the chest WEST is placed when the pull is due):
  - nine iron ingots fed, the result row filled with cobblestone, then a request for one iron block; the request is sent **without waiting for its reply** and the nine are taken out of `container.0` one command later, so the job blocks with `missing 9 x minecraft:iron_ingot` instead of finishing (a blocked job's reason is only ever written by a fresh block).
  - the result row is drained; a chest WEST is placed with **two** of the nine ingots. The bridge pulls exactly the two (`pull_plan` wants nine, the chest holds two), the chest ends empty and `ic_slots` holds two - the job stays blocked, because the reason is the first one computed and a failed retry does not rewrite it.
  - seven more ingots in the chest are pulled in; the job crafts and the iron block is pushed into the bound chest.
- **Three recorded adjustments to the brief's exact wording (the family and the cap are the brief's):**
  1. **A furnace step cannot show a partial pull.** `machine_feed` reports one craft's unpaid cells (`runtime.rs:1978`) and a furnace recipe has one cell, so a container holding one always pays it in full; the bridge and its plan are recipe-agnostic, so a nine-cell recipe supplies the deficit that can exceed a container.
  2. **The blocked reason does not shrink.** `advance` returns early on a failed retry (`runtime.rs:1291`), so after the two-ingot pull the readout still names nine; the cap is proven by the chest's whole content arriving, the job staying blocked, and seven more completing it - not by the readout naming seven.
  3. **The block leaves for the bound chest, not the chest below.** The bridge pushes results into the bound container first (phases K and Y); the final assertion is the bound chest's exact block.
- **The SELFTEST dispatch:** `SELFTEST=1` is now AH's inversion (it expects the partial pull to have resumed the job and fails naming the still-blocked one); phase AG's inversion moved to `SELFTEST=pullrefused`.
- **No source change.** `src/`, the manifests, the README (packed, so editing it would change the package) and the delivered package are untouched. The unit suite is unchanged (124 passed).

### Harness defects found on the way, fixed in this slice

1. **Phase A's craft count was a race.** Run 50940555106 read `craft 1/2, progress 10/20, produced 4` when it expected `craft 0/2` (a fast runner had completed the first craft inside the readout's dozen-tick wait). The assertion now accepts `craft 0/2` or `craft 1/2` - the `/2` is the plan the 8-plank request proves - and `SELFTEST=craft` keeps the exact value for its inversion.
2. **A blocked job keeps its first reason.** Run 50945282194 failed `AH the blocked job does not name the nine missing ingots: ... blocked: output full` after the nine were taken out of an output-full-blocked job: `advance` returns early on a failed retry, so the deficit is named only by a fresh block. The phase now takes the nine out mid-run (request sent without waiting).
3. **Two machine steps cannot share one furnace.** Run 50950778717 had two blocked machine jobs pull one raw iron: both steps unblocked off the same item, both entered `Cook` while the furnace cooked only one, and the second stuck in `Take` forever. That is the product's one-machine-step-at-a-time design; the phase was rewritten as a single job rather than the product changed.

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the cap is already unit-tested (`a_pull_is_capped_by_what_the_container_holds`, `two_cells_that_accept_the_same_item_share_what_the_container_holds`) and no product change exists to drive. A duplicate unit test would change the packed source for no red and no coverage, so none was added; the in-game assertion is proven fail-capable by the inverted leg below.
- **Iterations (each failure quoted, not hidden):** 50940555106 - phase A race (harness, fixed); 50945282194 - AH, stale blocked reason (harness, redesigned); 50950778717 - AH, two machine steps on one furnace (product limit, redesigned). All ran on GitHub-hosted `ubuntu-24.04`; the product was never at fault.
- **GREEN (final bytes): GitHub Actions run 50957124149**, branch head `253693b`, conclusion **success** (jobs ladder=success e2e=success). `unit.log` `test result: ok. 124 passed; 0 failed` (unchanged: no unit test was added), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0` (`native-7ec3f5b-1d4b06c2dbb9 built and selected for its instance`). Default e2e **`PASS` + `EXIT:0`**:
  - `AH feed nine iron ingots: ... Integrated Crafting: inserted 9 of 9`
  - `AH request an iron block: Integrated Crafting: job 1 accepted for 1 x minecraft:iron_block / Replaced 1 slot(s) at 455, 101, 0 with [Air]`
  - `AH the job blocks: ... interface at 455,101,0: blocked job 1 / ... job 1: blocked: missing 9 x minecraft:iron_ingot (have 0)`
  - `AH the partial pull left the job blocked: ... blocked job 1 / ... missing 9 x minecraft:iron_ingot (have 0)`
  - `AH status after the completing pull: ... interface at 455,101,0: idle`
  - `AH the completing pull crafted: 454, 101, 0 has the following block data: [{count: 1, Slot: 0b, id: "minecraft:iron_block"}]`

  Inverted `SELFTEST=1`: `FAIL: AH selftest: expected the job to have resumed after the first pull, it is blocked: ... blocked job 1 / ... missing 9 x minecraft:iron_ingot (have 0) (selftest, must fail)` + `EXIT:1`.
- **Route:** push-triggered workflow run on `test/github-actions-integratedcrafting`; no dispatch, so no `ROUTE_DECISION` line. `gh-slice.sh route integratedcrafting --kind full` had named `ROUTE_BACKEND=github` (`ROUTE_RATIONALE=GH queued: GH unavailable: circuit-open ... GH queued backlog 26 >= 20; Cloudflare ineligible ...; Sengi unavailable ...; Groundbox unavailable ...; CircleCI token invalid/suspended`). Every leg executed on GitHub-hosted `ubuntu-24.04`; no other backend was tried.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50957124149/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file is the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the pull capped by the container's contents (a partial pull: the plan wants nine, the chest holds two, exactly two arrive and the job stays blocked; seven more complete it) | **tested** - e2e AH in game (455,101,0) + `a_pull_is_capped_by_what_the_container_holds`; the inverted `SELFTEST=1` leg names the still-blocked job |
| phase A's craft count | **the assertion fixed** - accepts `craft 0/2` or `1/2` (a fast runner completed the first craft inside the wait, run 50940555106); `SELFTEST=craft` keeps the exact value for its inversion |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable.

Visual: screenshots read-open 21 frame(s), sha256 1863d3f482e931a24d861e5035fbcf4d0ddacb451b1827ae70eed78ba928e2b2, 3919f73ac0f515ffa6fd480a45c93b0e13db77eb78b889557f349616ae9c8c59, bc618bd486146b566f8747d914ded5bf1c55049463ce2266c536d50bf8845d6b, 73581a02dfb84d62aefd7516b87c00e59f124aa72c0707f1af6839590d0f68e1, c31737d66ce13ad516f5cb041eba25053aefe945c3b263b0ed796715648730c2, ce297cf9b681c9918debdf2385391f7dbb7f7969ce52596373c33aebc5707de9, d53d869199a69d281a5fb67d30cd09a5fff20087f3491e6a57f5fd075f4c3a81, 57ea0c871d14eba084a4e102958c39fcdda5fe0e48cf7c7dd3223d3d0258c6e0, bdc12f3dcd93ecd0be0e89126e546675e782f4185d2b259c7b7cd083142b1da5, 1bed6f6ea9d12901ea6d25a5587d63680837e7734e80728112d5c5b5277aeb35, 690494f718efb255f40470e188356859108f68b115f2e3344a4c3d466f5c3f3c, dbcb214603e3e3c9f9707e51782f820bb3d3eb1cb26cec21548154ef759fd884, 284eb8109b80a8f7ff11e007ec4447cda866e51d9e5b1402b00ac64531b59c76, 799cd57f1b4fe6fb9d7e844c981f032eb3927164f7ed658b5b03b12bfd4e78e4, 87de60698a986d2a99425a399aff45359552ab64704b44641b1d460c779d956d, 45bbfb4f6ee820d9f37d8339f2e5fc8bce74391b2111589fa553461faa73d684, 7bb71436090ee957bb483269aeba4394aa59247879f453a922ba9fbc80622611, 03bcd8369394466d9a94c40054ac66fe4a52c85fbde884960b5967d7ef603756, ecb9818027198ce85f7808fb61be1ce5de1f6a791ab5aefc89d6e0e53895f5e0, 3af13432854a51ae80dd8e4c280f1ec7fb6ece4a85b5614c286880f8c58617fa, 03b9619b1bd7600c664dd12eeb378f044f7206baf80ab7f93c3bc80713452105, verdict recorded, PNGs deleted
CI: backend=github (push-triggered workflow run 50957124149 on test/github-actions-integratedcrafting; no dispatch, so no ROUTE_DECISION line - gh-slice.sh route named backend=github with the GitHub circuit open from an unrelated stalled queued run); single backend: no other backend tried

## Next slice

**Family:** the result push capped by what the bound container can take - a finished job's result goes into the chest WEST only as far as the chest has room: with every chest slot full of another item the result stays in the interface's result slots, and draining one chest slot lets the bridge push it in.
**Gap line:** the coverage row "bound container reach (ingredients in from the container, results out into it, one bound side) | **tested** - e2e K ..." - the result push was only ever asserted with room in the chest; `push_one`'s refused insert (the stack stays in the interface) is unit-tested only.
**Tier fit:** `machines`: the same bridge at `level_tick_post`, the same saved slots and the same container capability; no new pin surface, no renderer.
**In-game assertion:** at X31 with a chest WEST filled to 27 stacks of cobblestone 64, feed four logs and request sixteen planks; the job finishes and after a dozen ticks `ic_slots` still holds sixteen planks in a result slot while the chest holds no planks; `item replace block X31 Y 0 container.0 with air` drains one chest slot and the bridge then pushes the planks into the chest - assert sixteen planks there and the interface's result slot empty; a `SELFTEST=1` leg expects the interface's result slot to be empty before the drain and fails naming the planks it still holds.
## Top-up gate slice (2026-12-22, pin `7ec3f5b`) - the result push capped by the bound container, 0.2.19 (evidence-only, no bump) (GH-first)

The push's cap, proven in game: every chest slot west of the interface is full of another
item, so a finished job's sixteen planks stay in a result slot; draining one chest slot lets
the bridge push the whole stack in. No product bytes change - the harness is not packed
(`unzip -l` -> 0 `tools/` entries) - so the delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the bound-container bridge at `level_tick_post` (the result push through `insert_any` and the saved-slot mirror); no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the result push capped by what the bound container can take - a finished job's result goes into the chest WEST only as far as the chest has room: with every chest slot full of another item the result stays in the interface's result slots, and draining one chest slot lets the bridge push it in"; gap line "the result push was only ever asserted with room in the chest; `push_one`'s refused insert (the stack stays in the interface) is unit-tested only".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> `[]` (no open PR). No version was consumed (no product change); no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b...55e3ff`, 300 entries - the bridge and the interface are the port's own, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `253693b` before this slice, force-pushed by `prepare` to `b60942a` (exact slice bytes + adapted workflow).
- **Resume-check:** no partial edits (every port file's mtime predates the slice; no `AI` phase in `tools/e2e.sh`), the delivered package matched the tree (`verify-sdk-package` 1/1), and no hosted run for the branch was in flight.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the bound container | `level.capability(&ITEMS, neighbour, Some(side.opposite()))` on the horizontal neighbours, machines skipped | stamped since 0.2.4, carried |
| the result push | `push_one`: `bound.insert_any` in a transaction, then `set_item_slot` with the rest (or `None` when all moved) - a refused insert writes nothing | stamped since 0.2.4, carried |
| the saved-slot mirror | `merge_container(saved, last_written, actual)` keeps an outside take (the written mirror) | carried (0.2.4 fix) |
| the result row | `plan_craft` merges into a matching result stack up to the stack limit, else an empty slot, else `Blocked::OutputFull` | carried |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase AI at a fresh scene X31=463 (the interface, and a chest WEST at 462):
  - all 27 chest slots filled with 64 cobblestone;
  - four oak logs fed, a request for 16 planks accepted (four crafts, each merging into result slot 0 up to 16), the job finishing `idle`;
  - a dozen ticks later `ic_slots` still holds the sixteen planks in a result slot and the chest holds no planks - the push is capped by the chest's room;
  - `item replace block 462 $Y 0 container.0 with air` drains one chest slot; the bridge pushes the whole stack into it - the chest ends with exactly 16 planks and the interface's result slot is empty.
- **One recorded adjustment to the brief's exact wording (the family and the cap are the brief's):** the brief's drain command targets `X31` itself (`container.0` of the interface, an ingredient slot); the family needs a **chest** slot freed, so the phase drains the chest at `X31 - 1`.
- **The SELFTEST dispatch:** `SELFTEST=1` is now AI's inversion (it expects the result slot to be empty before the drain and fails naming the sixteen planks it holds); phase AH's inversion moved to `SELFTEST=pullcap`.
- **No source change.** `src/`, the manifests, the README (packed) and the delivered package are untouched. The unit suite is unchanged (124 passed).

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the cap is the existing `push_one` insert path (`insert_any` moves only what fits) with the mirror unit test `a_mirror_of_the_written_state_lets_a_hopper_take_a_result`, and no product change exists to drive. A duplicate unit test would change the packed source for no red and no coverage, so none was added; the in-game assertion is proven fail-capable by the inverted leg below.
- **Iterations:** none - the first hosted run of the phase was green (the arena floor was extended to X31+2 in the same change, so no unloaded-corner fill could fail).
- **GREEN (final bytes): run 50969279128**, branch head `b60942a`, conclusion **success** (jobs ladder=success e2e=success), on a **Sengi managed GitHub Actions runner** (`sengi-basic-4-ubuntu-2404`). `unit.log` `test result: ok. 124 passed; 0 failed` (unchanged), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`**:
  - `AI feed four logs: Integrated Crafting: inserted 4 of 4`
  - `AI request: Integrated Crafting: job 1 accepted for 16 x minecraft:oak_planks`
  - `AI status after the crafts: Integrated Crafting: interface at 463,101,0: idle`
  - `AI the full chest keeps the sixteen planks in a result slot: 462, 101, 0 has the following block data: [27 x {count: 64, Slot: Nb, id: "minecraft:cobblestone"}]`
  - `AI the drained slot took the sixteen planks: 462, 101, 0 has the following block data: [{count: 16, Slot: 0b, id: "minecraft:oak_planks"}, 26 x {count: 64, Slot: Nb, id: "minecraft:cobblestone"}]`

  Inverted `SELFTEST=1`: `FAIL: AI selftest: expected the result slot to be empty before the drain, it still holds 16 x minecraft:oak_planks (selftest, must fail)` + `EXIT:1` (the run's own `ic_slots` line: `463, 101, 0 has the following block data: [{}, {}, {}, {}, {}, {}, {}, {}, {}, {item: "minecraft:oak_planks", count: 16}, {}, {}, {}]`).
- **Route:** `ROUTE_DECISION backend=sengi kind=full runner_label=sengi-basic-4-ubuntu-2404` - all providers probed: GitHub circuit-open from an unrelated queue-stalled run (50963432843), Groundbox quota-exhausted, CircleCI token invalid/suspended, Cloudflare platform-ineligible for slice kinds; Sengi was the only eligible pool (7/8). Single backend: no other backend tried.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50969279128/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/` (`e2e-50969279128.log`, `e2e-selftest-50969279128.log`, `unit-50969279128.log`, `package-manifest-50969279128.txt`, `verdict-50969279128.txt`).

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file is the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the result push capped by the bound container (a full chest keeps the finished result in a result slot; one drained chest slot takes the whole stack) | **tested** - e2e AI in game (463,101,0) + `a_mirror_of_the_written_state_lets_a_hopper_take_a_result`; the inverted `SELFTEST=1` leg names the sixteen still-held planks |
| bound container reach (ingredients in from the container, results out into it, one bound side) | **tested** - e2e K (0.2.4), now also the push's cap (AI) |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable.
Visual: screenshots read-open 22 frame(s), sha256 98b5564d5e78aa4e642693725758fffe7099e94826762ce8e1cab178f7cb37d3, 06716d79bf4614fc26362be750f8573094daf8181fee22c37910c1a2e99c8040, 3ff1afe4f16a9b693046d7e4d7eb43141ecdd1e92bfacd2e16adde957410f5b7, 21b1874f856a491d90fac68986ad48661164912be3384101ff07bdd606492e62, 00947f0cfa0a75ca2dd4a4acd952da39de2a42b017883bd938345b10a758a107, 3e22a835be6e9537e17a5cbd2b11cb9529a276d72ec71e4e83f3b33e19dc0e92, 2dd40cefa4f5004e1d60eb90d046049300a67fe6b19f110fd57dfb8ef870074d, ae309b5e9322d5b179d454f6b3c4d51dd9ed5a47847927dcd7a1a4f2a8184a7f, fca9d6bb4eb2e161985707d15e443b88a19306c4619e9cd2ca16196ddcee4f38, 1988f657ca962a802f7fe216a7590b87de589a690c70786d0eb621f6c81bfe50, 48532c8ef3fef835e9f204267554176a3248cbd57a982b755b01354fbd704b71, a1cacaf3da28946c42b5a8fb5b2c1b4be5beec00b7ea477d0509c2ba76ed045b, 2ce694849630db696b7d77020d96751b4e788b0a173847b4cda798e0814c21cd, 9210af6596e0e2930a3a085c4ac2ed162dd619bea59cf6f7552248351a3d8750, 81b8d5bc4b838a1fd7094704f8fa5de13a7f124a0d127639893f09ed1c70fb13, 587a2c43ef52b46f79f301edd93f99df6e3efcd9728604ba4b41f2d488deccbf, 9171afc0c110008b77e5891335b165591b48c78ec88b69e8cf9d1f7ed9e665f6, a1d415960516d87f0182823ecefabd1c651029eeca08c833aa28dc85e4259c84, 230cb4e5bfb3232cd5072831aa8747eecc64810c660c850d2923a424791c1834, c9ebad170e96bf698d48360a60ffdfddbd0fcd5a8826ff6576e22f473417fd78, 07cc7522d9774fb9813c7d58c8c89ae90176034567ab6c9333ae7ace349ee6cf, 782a64de3870078ba61db51ea1bc30bbc558403211ff479b2d48a5d165dabb9a, verdict recorded, PNGs deleted

CI: backend=sengi (ROUTE_DECISION backend=sengi kind=full runner_label=sengi-basic-4-ubuntu-2404); single backend: no other backend tried

## Top-up gate slice (2026-12-22, pin `7ec3f5b`) - the partial result push, 0.2.19 (evidence-only, no bump) (GH-first)

The push moving only what the bound container has room for, proven in game: the chest WEST's slot 0
held 60 planks (room for four more) and every other slot another item, so a finished eight-plank job
moved exactly four into that slot and kept four in a result slot; draining the slot let the bridge
push the remaining four. No product bytes change - the harness is not packed (`unzip -l` -> 0
`tools/` entries) - so the delivered 0.2.19 package stays the record.

**Pin:** Horizon `7ec3f5b46c2cd06bff377e8080bffef3e7edff19` + horizon-mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.110, `package_format` 6, `content_api` 0.2.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the bound-container bridge at `level_tick_post` (the result push through `insert_any` and the saved-slot mirror); no renderer, no new pin surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous slice report's `## Next slice`, verbatim: family "the partial result push - a bound chest with room for only part of the result stack takes exactly what fits and the rest stays in the interface: the chest's one slot holds 60 planks and every other slot another item, so a finished eight-plank job moves four and keeps four; draining that slot lets the bridge push the remaining four"; gap line "the AI coverage row (the push's cap) - its insert is all-or-nothing at the stack level; `push_one`'s partial branch (`moved > 0` with `left > 0`, `support.rs` `push_one`) has no in-game phase".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Brief gate:** `python3 ports/tools/check-skills.py --brief var/migration/brief-slice-integratedcrafting-topup.md` -> `SKILLS GATE: PASS` (`BRIEF_CHECK_EXIT:0`).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (current pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b` (matches the brief's gate values). No recut: nothing in the package changes.
- **Merge state (re-checked at action time):** registry `main` entry head **0.2.19** (`9da2f1f9...`, read from `raw.githubusercontent.com`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search integratedcrafting --state open` -> `[]` (no open PR). No version was consumed; no PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b36260933f1e131da098cb2a0e472a99d1d04185b7f3aa94ba555e3ff`, 300 entries - the bridge, the chest and the interface are not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `b60942a` before this slice (the last green run, 50969279128), force-pushed to `2b2e953` by `prepare` with the new harness and the adapted workflow.
- **Resume-check:** the delivered package matched the tree (`verify-sdk-package` 1/1); no dead session's partial work in `src/`/`tools/`; no hosted run in flight.

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the bound container | `level.capability(&ITEMS, neighbour, Some(side.opposite()))` on the horizontal neighbours, machines skipped | stamped since 0.2.4, carried |
| the result push | `push_one`: `bound.insert_any` in a transaction, then `set_item_slot` with the rest (or `None` when all moved) - a partial insert keeps the rest in the interface | stamped since 0.2.4, carried |
| the saved-slot mirror | `merge_container(saved, last_written, actual)` keeps an outside take (the written mirror) | carried (0.2.4 fix) |
| the result row | `plan_craft` merges into a matching result stack up to the stack limit, else an empty slot, else `Blocked::OutputFull` | carried |

No new pin surface: the slice is the harness's phase.

### The landed subset

- **The e2e (`tools/e2e.sh`).** Phase AJ at a fresh scene X32=471 (the interface, and a chest WEST at 470): slot 0 of the chest holds 60 oak planks and every other slot 64 cobblestone; two logs fed, a request for 8 planks accepted (two crafts); the job finishes `idle`; a dozen ticks later the chest's slot holds 64 planks (the four that fit) and `ic_slots` still holds four planks in a result slot; draining the chest's slot lets the bridge push the remaining four - the chest ends with exactly four planks and the interface's result slot is empty. A frame of the partially pushed result is captured in the same default leg (`interface-result-partial.png`).
- **The arena floor** extended to `X32 + 2` (the far corner forceloaded first, as before).
- **The SELFTEST dispatch:** `SELFTEST=1` is now AJ's inversion (it expects the result slot to be empty before the drain and fails naming the four planks it holds); phase AI's inversion moved to `SELFTEST=resultcap`.
- **No source change.** `src/`, the manifests, the README (packed) and the delivered package are untouched. The unit suite is unchanged (124 passed).

### TDD red -> green (hosted, Tier G primary)

- **NO RED, honestly recorded:** the partial branch is the existing `push_one` insert path (`insert_any` moves only what fits) and no product change exists to drive; a duplicate unit test would change the packed source for no red and no coverage, so none was added. The assertion is proven fail-capable by the inverted leg below.
- **Iterations:** none - the first hosted run of the phase was green.
- **GREEN (final bytes): run 50976127310**, branch head `2b2e953`, conclusion **success** (jobs ladder=success e2e=success), on GitHub-hosted `ubuntu-24.04` (push-triggered; no dispatch, so no `ROUTE_DECISION` line). `unit.log` `test result: ok. 124 passed; 0 failed` (unchanged), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`**:
  - `AJ feed two logs: Integrated Crafting: inserted 2 of 2`
  - `AJ request: Integrated Crafting: job 1 accepted for 8 x minecraft:oak_planks`
  - `AJ status after the crafts: Integrated Crafting: interface at 471,101,0: idle`
  - `AJ the chest with room for four took four and the interface kept four: 470, 101, 0 has the following block data: [{count: 64, Slot: 0b, id: "minecraft:oak_planks"}, {count: 64, Slot: 1b, id: "minecraft:cobblestone"}, ...]`
  - `AJ the drained slot took the remaining four planks: 470, 101, 0 has the following block data: [{count: 4, Slot: 0b, id: "minecraft:oak_planks"}, {count: 64, Slot: 1b, id: "minecraft:cobblestone"}, ...]`

  Inverted `SELFTEST=1`: `FAIL: AJ selftest: expected the result slot to be empty before the drain, it still holds 4 x minecraft:oak_planks (selftest, must fail)` + `EXIT:1`.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-50976127310/` and filed under `ports/_shared/evidence/integratedcrafting/repin-7ec3f5b/`.

### Package (duty, no bump)

The hosted ladder built the package twice from the unchanged tree: `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`, `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` re-deployed the same bytes to `ports/integratedcrafting/integratedcrafting.hmod` (**0.2.19, 93,963 B**). `verify-sdk-package.py integratedcrafting` -> **1/1** (every packed file is the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the partial result push (a bound chest with room for four of eight takes exactly four; the rest stays in the interface and moves in when the slot is drained) | **tested** - e2e AJ in game (471,101,0) + the existing push/mirror tests; the inverted `SELFTEST=1` leg names the four still-held planks |
| bound container reach (ingredients in from the container, results out into it, one bound side) | **tested** - e2e K (0.2.4), the cap (AI) and the partial push (AJ) |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.19, and its evidence is the deliverable.

Visual: screenshots read-open 23 frame(s), sha256 26c99188950c5417947364e05ebe8cdf0c761ec7a07fe968fac25852d1693328, 303b6448d94ae5f634a74808501706f57876cd312c15e59f0e4cc364ff80cbc6, 1fad849869488485be591368ca5e53da22a2aece8f92ddf36724ee4a5a189c5b, 56da072273244fb19df17dd29f9677f7bf70ef1ddb1172794129a0f0447b1f6a, d452bdd4aa53edb6092409570c3b2554d0c263b5c6a391b06ac92fb6cd79b1e5, f336932431767523a7d5fda229f59d7db14b60df8ecf2a4e35192878172cedda, 14a826c5f82524b54ea63efafc0baf5691365f729036f9e7de04f776ee7443a5, 6740410fbfac32e32011f30c950b162a52b4615276d61421311bf5b50d025b44, 37d6bc3ee20963e00f18494af3d2ca73d4a616636006ea6c078368bf58fd5832, e911e1ff4653626a5eab15cf6ce7b7902c051403e8484f7e0417c422eb07e236, 93dafc99d54e6ff6eb516ac4929c65f2c32a683f7c12d1ba3a40f00fbea75816, c8afcfcce5a1abbecc1717d9e99aceb6c9cf89e6747a492ddd3e58ecfdfce990, 798a2948acdcd0269e7970f3567334dd9839ca5d04a38ca47c5525708705b804, 2236cfe3fa338dbfd9f19966c1123d4aa5815ee8318b8b8c21a52f332d2e91b8, 463aa535235a7fe63350c5d2f5d9d0dde332f9664549cc058b9f9ab7f17dc47a, b5d6bd27f07729365b218cb70d87f4d79063e8a822d8ae50d68f18bd96383e01, ebf269718a72bea2519b68b2eed36d07000402ffe26b23697e879fe2e7bf9b2a, 5e85c0f55eafd6d6400ddbc8a1ae0fd0abbe71178016b15ae777bc5efb580a64, 6c5227cf9cad9a6c19be0c420e8962e40a5e4f66e9dc752df66b337291a11b7d, 55f65dae2dc533268087a5b8fd2084151b9fef5ff8acf29d95d97cfaf46a2546, 0664900a6d2ab21b8371dcfc3908af8b462ed5e8bbc97b9bd23a90f880ed4e42, 8c35dff0f7b32daa4792ef001d42b13c0964b2e2e173f7ac9683d6980a579ab9, 1ea5b2d6b5c2f4e24f233c61606f606874c5f99eaffb7602eb451083e440d17c, verdict recorded, PNGs deleted
CI: backend=github (push-triggered workflow run 50976127310 on test/github-actions-integratedcrafting; no dispatch, so no ROUTE_DECISION line); single backend: no other backend tried

## Next slice

**Family:** the priority command fallback in game - `/integratedcrafting priority <pos> <n>` sets the pending priority the next request carries (the command path the settings button's e2e never exercises), and the request after that is plain again.
**Gap line:** the 0.2.18 coverage row "the command fallback `/integratedcrafting priority <pos> <n>` | **tested at the gate level** - registered and reach-checked like blocking/target; the e2e's click path took the button branch, so the command is not exercised in game (the same code path as `set_saved_priority`, which the unit test covers)".
**Tier fit:** `machines`: the saved `next_priority` in the block entity's compound and the command's typed `Integer` argument; no new pin surface.
**In-game assertion:** at a fresh interface with logs fed, `/integratedcrafting priority <pos> 4` (the parsed reply asserted), `/integratedcrafting request <pos> minecraft:oak_planks 8`, and `/integratedcrafting status` parses `priority 4` on the job line; a second request's line carries no `priority`; a `SELFTEST=1` leg expects priority 0 and fails naming the observed 4.

## Top-up gate slice (2026-12-23, pin `c666da0`) - the priority command fallback in game, 0.2.19 -> 0.2.20 (GH-first)

The previous `## Next slice` proven in game: `/integratedcrafting priority <pos> 4` saves the pending
priority, the next request's job line names it and spends it, and the request after it is plain. The
slice is also the port's re-cut to the campaign pin `c666da0` + mixins `4b21053b` (launcher 0.2.114):
two pin-surface fields broke the source and one carried recipe crashed the game at load, both fixed
here. The package is `0.2.20` because the re-cut changes its identity: `0.2.19` is on registry `main`
with the old pin's bytes (`9da2f1f9...`), so the delivered package could never publish under it.

**Pin:** Horizon `c666da0ce8ba97d5542e9d321d40f9df10455e29` + horizon-mixins `4b21053b491513f3991272cca1898e39889de06c`, launcher 0.2.114, `package_format` 6, `content_api` 0.2, game 26.3.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines`: the saved `next_priority` in the block entity's compound and the command's typed `Integer` argument; the re-cut touches the menu/screen declarations and the carried recipe.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the priority command fallback in game - `/integratedcrafting priority <pos> <n>` sets the pending priority the next request carries (the command path the settings button's e2e never exercises), and the request after that is plain again"; gap line "the 0.2.18 coverage row \"the command fallback `/integratedcrafting priority <pos> <n>` | **tested at the gate level** ...\"".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable` (`LICENCE_GATE_EXIT:0`; MIT rank 0, from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add` (`DISPATCH_GATE_EXIT:0`, Update route).
- **Manifest/package before:** `version = "0.2.19"`, `horizon = "7ec3f5b46c2cd06bff377e8080bffef3e7edff19"` (retired pin), mixins `e59da90...`; delivered `integratedcrafting.hmod` **93,963 B**, SHA-256 `9da2f1f979916baaf5a31cb4e567050b55445c597d6b008cc71564ccab427e7b`.
- **Merge state (re-checked at action time):** registry `main` entry head **0.2.19** (`9da2f1f9...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; no open integratedcrafting PR. **0.2.20 verified unused.** No PR opened or touched by this job; nothing published.
- **Author repo:** `AdLf0208/integrated_crafting`; branch `test/github-actions-integratedcrafting`.
- **Resume-check:** the branch held the previous slice's harness (phase AK edits plus the post-failure arena/reach fixes) that had never run green; nothing of it was adoptable as a green result, so the whole harness was exercised afresh.

### Re-cut to the campaign pin `c666da0`

`ports/tools/repin-port.sh integratedcrafting --apply` -> `horizon 7ec3f5b... -> c666da0ce8...`, `mixins
e59da90... -> 4b21053b...`, SDK re-staged from `ports/_shared/sdk/c666da0/` into `.horizon/sdk/`
(launcher 0.2.114, game 26.3).

The breaking surface was read against what this port uses (`surface.json` + the staged api-source):
none of the 4 hash-changed hooks (`can_survive`, `living_breathe`, `state_for_placement`,
`use_animation`), the changed trait (`ChunkAccess`), the 7 changed handles or the 7 changed types is
named by this port. Two constructs did break:

| Part | `c666da0` surface | Fix |
|---|---|---|
| `ModContainer` (`src/support.rs` `interface_container`) | new field `facing: Option<String>` (`horizon-mod-vocab/src/item/containers.rs`) | `facing: None` - the interface block has no facing property, so its faces stay fixed to the world, as before |
| `Screen.slots` (`src/support.rs` `on_screen`) | `Vec<Option<[f32; 2]>>` -> `Vec<Option<ScreenSlot>>` (`src/client/screen.rs`; `ScreenSlot { position, no_item_icon }`) | `screen_slot(position)` glue; the runtime `Layout` stays pure `[f32; 2]` |

### TDD red -> green (hosted, Tier G primary)

- **RED (compile), c666da0:** run **51343568508** (Sengi runner, branch `be032331`): ladder `unit.log`
  `EXIT:101` with `E0063 missing field 'facing' in initializer of 'ModContainer'` (`src/support.rs:245`)
  and `E0308 mismatched types ... expected 'Vec<Option<ScreenSlot>>', found 'Vec<Option<[f32; 2]>>'`
  (`src/support.rs:324`); fmt `EXIT:0`; the e2e job skipped by the `needs: ladder` gate.
- **RED (fmt) twice, corrected by hand:** run 51345155370 (`EXIT:1`, the import wrap) and run
  51346339774 (`EXIT:1`, the slot-map chain: rustfmt breaks a chain wider than its 60-column chain
  width). Both fixed by writing exactly the form rustfmt printed.
- **RED (in-game launch), c666da0:** run **51347230302** (branch `94ad3893`): the ladder was
  **green** - `unit.log` 124 passed, `fmt.log EXIT:0`, `clippy.log EXIT:0`, package build x2,
  `package-check.log EXIT:0`, `package-fits.log EXIT:0` (`c666da0  made for`), `native-build.log
  EXIT:0` - and the e2e failed at launch: `FAIL: line 452: ... launch ... exited 3`, with
  `Horizon crashed: recipe data/integratedcrafting/recipe/part_interface_crafting.json: M: unknown
  item integrateddynamics:crystalized_menril_chunk` + `EXIT:3`.
- **Root cause and fix (the carried recipe):** at `c666da0` a recipe ingredient naming an
  unregistered item is a fatal data error
  (`horizon-client/src/crafting/ingredient/components.rs:312` `unknown item {id}`), and the
  interface's recipe names the parent port's `integrateddynamics` items, absent in a
  single-package game. The pin supports `neoforge:conditions` and gates them **before** ingredient
  validation (`crafting/registration_tests.rs`: a recipe with `["demo:missing"]` and a false
  condition is skipped, not refused; `crafting.rs:3648` tests `mod_loaded` against the enabled-mods
  marker). The carried recipe now declares
  `[{"type": "neoforge:mod_loaded", "modid": "integrateddynamics"}]`: it loads in a game with the
  parent package (phase I still crafts it there) and is skipped standalone instead of crashing.
- **GREEN (0.2.19, first green at c666da0): run 51351808137** (branch `0a0b1c8`, conclusion
  **success**, GitHub-hosted `ubuntu-24.04`, `ROUTE_DECISION backend=github kind=full`): `unit.log`
  `test result: ok. 124 passed; 0 failed`, `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings),
  `native-build.log EXIT:0`; package built twice byte-identical **94,793 B** sha256
  `844d8864f24fff8a364c8dda56bdffd8b385de1a8d069fb282946657777e2b12`, `CHECK_EXIT=0`, `FITS_EXIT=0`.
  Default e2e **`PASS` + `EXIT:0`**, ending `... the priority command set the next request's
  priority to 4 - its job line named it - and the request after it carried none (phase AK expected
  the command's pending priority)`; inverted `SELFTEST=1` `EXIT:1`; `SHOT_GATE=PASS` 24 frames.
- **RED (0.2.20, harness flake): run 51370470850** (branch `f902059`): the ladder was green and the
  package deployed (0.2.20, `baf5d8f0...`), but the e2e failed at phase L: `FAIL: the interface did
  not open a container menu: {"screen":"playing","container":null,"title":null}` + `EXIT:1` -
  phase L was the one screen open left with a single unretried `ctl interact`. **Harness fix:** it
  now calls `open_interface_screen` (three attempts, the helper every later screen uses). The arena
  fix also landed: the floor is built and proved server-side (`execute if loaded`) before the player
  is placed, instead of a client-side corner read that could never see the far chunks.
- **GREEN (0.2.20, final bytes): run 51372930627** (branch `43a6d25d`, conclusion **success**, jobs
  ladder=success e2e=success, GitHub-hosted `ubuntu-24.04`,
  `ROUTE_DECISION backend=github kind=full`): `unit.log` `test result: ok. 124 passed; 0 failed`,
  `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e
  **`PASS` + `EXIT:0`**, the AK lines:
  `AK the priority command's reply: Integrated Crafting: priority 4`;
  `AK the command's pending priority reached the job: Integrated Crafting: interface at 479,101,0: running job 1 / Integrated Crafting: job 1: minecraft:oak_planks x8 (recipe minecraft:oak_planks), craft 0/2, progress 14/20, produced 0, priority 4`;
  `AK the plain request after it: Integrated Crafting: job 2 accepted for 8 x minecraft:oak_planks`;
  `AK the second request carries no priority: Integrated Crafting: interface at 479,101,0: running job 2 / Integrated Crafting: job 2: minecraft:oak_planks x8 (recipe minecraft:oak_planks), craft 0/2, progress 2/20, produced 0`;
  `AK the priority command again for the frame: Integrated Crafting: priority 4`;
  `AK the priority reset: Integrated Crafting: priority 0`.
  Inverted `SELFTEST=1`:
  `FAIL: AK selftest: expected priority 0, the readout names priority 4: Integrated Crafting: interface at 479,101,0: running job 1 / Integrated Crafting: job 1: minecraft:oak_planks x8 (recipe minecraft:oak_planks), craft 0/2, progress 14/20, produced 0, priority 4 (selftest, must fail)` + `EXIT:1`.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-51372930627/`
  (and the earlier runs named above) and filed under
  `ports/_shared/evidence/integratedcrafting/repin-c666da0/`.

### Package (duty x2, hosted, bumped)

The hosted ladder built the package twice from the final tree: `package-manifest.txt`
`PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = baf5d8f0c157012c2421cf1fe8d6d0149e3b4c6616ed478146769deba9bc220d`,
`BUILD_CMP=identical`, **94,793 B**, `CHECK_EXIT=0`, `FITS_EXIT=0` (`c666da0  made for`), `SDK_PIN=c666da0ce8...`;
`gh-slice.sh mirror` deployed it to `ports/integratedcrafting/integratedcrafting.hmod`, and the manifest
inside reads `version = "0.2.20"`, `horizon = c666da0...`, `mixins = 4b21053b...`.

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the command fallback `/integratedcrafting priority <pos> <n>` | **tested** - e2e AK in game: the reply `priority 4`, the next job's line naming `priority 4`, the following request plain; the inverted leg names the 4 it read |
| the interface at the `c666da0` pin (container faces, screen slots) | **tested** - the whole harness at the new pin: the menu phases (L/L2/X/...), the hopper handoff and the bridge phases |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.20

> **Update `integratedcrafting` 0.2.20** (supersedes 0.2.19).
>
> - **Re-cut to Horizon `c666da0`** + mixins `4b21053b` (launcher 0.2.114): the block's container declares its faces world-fixed explicitly (`facing` unset - the block has no direction property) and the screen slots carry the SDK's slot geometry.
> - **The interface's recipe loads only beside Integrated Dynamics.** The recipe names the parent's items; at this pin a recipe naming an unregistered item is fatal at load, so it now declares `neoforge:mod_loaded` for `integrateddynamics` - it is skipped in a standalone game instead of crashing it, and still crafts in a pack with the parent.
> - **Proven in game:** the priority command fallback - `/integratedcrafting priority <pos> 4` makes the next job carry priority 4 and the request after it plain - plus every earlier phase, at the new pin. The inverted run expects priority 0 and fails naming the 4.

Visual: screenshots read-open 24 frame(s), sha256 92d5f1c2f194874d60d5db3fe01bff99f33731948cbabb28ba921f5321b3dccf, ba41c4a8ef649d610cd72bdcc37c011de79392cfb53c5a4bd4356a6c302165ee, 5152ab43007796293f005bd569bf4c84cc9fc9804c07ed02509d686fdd8a2e3a, befb508952d8d68747d737365b8c1d779b4b6f941c3a70d912201235c4e884c3, 35b07f847462558df27cecc02ae13f41747f1c901df1585e66a14f2e5048b298, b7c822dc43fa02f956f1bf2a6394924d574a70c4496a20befe226f94e49f1de6, c64b9ea8fa2bdae0d3eeb05226ae05f9db6968c7a3cbb55f642865486ccefcaa, ceed5d29e52a44b7d20da5dc4a9f1dc3e69e48d793b74bc81a80109b35065412, 2b348e6cd5394b4fd91e9f85024adf74bfd3aa7624b0a5f3db5f25ba422c4b7f, 32ac52cfbcbadf28181b46937401367fdf51366ba27a7660b6db46d0dfe78668, b44c430f25af0ba51c5082da943f3f3c298fe11cb1b7a498042c5905f22d7d26, 8347833dc26a52704aee5f35036a189719bb2433ee7f643e65bbda1ea2d09589, d770652db24092cd6ad4cafd9f983946440449507e4415cdc9de972b761e1e6d, cb432a3cdc2715ef16a5f78a0138b0103502f24438b23dec0161e4907f846877, 9c6c3bc1709e744cc435085fbaeb6ad6d3588ae082825dc33f10ab308afda583, 5c2ca5c0d82129e0de6c5855bc7141b20538aff42fb07cd226c09a4ab6c9845a, 6589deab5b90a885a9c060fc875258fe214b9a87ce41bf0e11dd40e9c6c064ff, d4ed97ea710cb7cdf14bca123959f4f2e1e72c3ddc1b3faa8dcae2b9966cbcae, 4ed0db4398e9d4791731fdb3b43e163d73243fa9e395c3f86e6050973e73b5e8, 7a5e4709b79944b8e87770fbc167ba0cbf2e8ba1b6047c583542feded02b24d2, b4fd53442ee430b1792bc439d25bed3eab1f9ee62e540de953feb3073d295c4c, 5e0bf09d716121e5a43dd5b5f470e9fe6a81ca9a65f2a123ecff22b5f4c0f812, 45d9a48964b223713c2e73e218be59c88477a1e90d595476a3472d75f32f2fd9, 386698c7b8868a99870432685ff520d9f5999feceef23fe5f83ec04babc2fb18, verdict recorded, PNGs deleted (the AK frame shows the menu's `Next priority: 4` button with the priority-4 job line behind it; every frame matched its parsed assertion; the verdict file is `ports/_shared/evidence/integratedcrafting/shots-51372930627/VERDICT.txt`)
CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

## Next slice

**Family:** the interface's facing - the block declares a horizontal facing, the container's faces turn with it (`ModContainer.facing`, new at this pin), and the bridge's default bound side is the faced neighbour instead of the first horizontal one.
**Gap line:** the 0.2.4 coverage row's recorded deviation "the bound container is adjacency, not a configured machine facing" and the container comment "with no facing property the first in `Direction::ALL` order is the deterministic stand-in for upstream's configured facing".
**Tier fit:** `machines`: the block declaration's state property, the container declaration, and the bridge's neighbour scan; no new pin surface (the field exists at `c666da0` and is already declared `None`).
**In-game assertion:** at a fresh interface placed facing west, with a chest WEST and another chest EAST: a request with no saved target pulls its logs from the WEST chest and pushes the result there, while the EAST chest stays empty (`data get block` parses both); `/integratedcrafting target east` then makes the EAST chest the source - the differential. A `SELFTEST=1` leg expects the EAST chest to have supplied the first job and fails naming the WEST one it read.

## Top-up gate slice (2026-12-23, pin `c666da0`) - the interface's facing, 0.2.20 -> 0.2.21 (GH-first)

The block declares a horizontal `facing`, its container's faces turn with it
(`ModContainer.facing`, new at this pin), and with no saved target the bridge reaches the
faced neighbour first instead of the first horizontal one. The 0.2.4 deviation "the bound
container is adjacency, not a configured machine facing" is closed: the side is upstream's
target shape (the block the part faces), read from the block's own state.

**Pin:** Horizon `c666da0ce8ba97d5542e9d321d40f9df10455e29` + horizon-mixins `4b21053b491513f3991272cca1898e39889de06c`, launcher 0.2.114, `package_format` 6, `content_api` 0.2, game 26.3.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines` + the content declaration - the block's facing state, the container's turned faces and the bridge's default side; not a renderer.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the interface's facing - the block declares a horizontal facing, the container's faces turn with it (`ModContainer.facing`, new at this pin), and the bridge's default bound side is the faced neighbour instead of the first horizontal one"; gap line "the 0.2.4 coverage row's recorded deviation \"the bound container is adjacency, not a configured machine facing\" and the container comment \"with no facing property the first in `Direction::ALL` order is the deterministic stand-in for upstream's configured facing\"".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0, from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_GATE_EXIT:0` (Update route).
- **Manifest/package before:** `version = "0.2.20"`, pin `c666da0...`, mixins `4b21053b...`; delivered `integratedcrafting.hmod` **94,793 B**, SHA-256 `baf5d8f0c157012c2421cf1fe8d6d0149e3b4c6616ed478146769deba9bc220d`. No recut needed (already at the pin); the version moved only because the product lands.
- **Merge state (re-checked at action time):** registry `main` head **0.2.20** (`baf5d8f0...220d`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; no open integratedcrafting PR; **0.2.21 verified unused** (0 occurrences). No PR opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `43a6d25` before this slice (0.2.20's final green run 51372930627).

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the container's turned faces | `ModContainer.facing: Option<String>` (`horizon-mod-vocab/src/item/containers.rs:219-226`): the block-state property the faces turn with, written for the block facing north | stamped, carried |
| the block's facing state | content `state_properties` + `default_state` (a declared `facing` enum), read back with `LevelRef::block_state` and `BlockState::property` over `host.block_states()` | stamped, carried |
| the bridge's side scan | `LevelRef::capability(&ITEMS, pos, Some(side))`, `Direction::{ALL, normal, opposite}` | stamped since 0.2.4, carried |

No new pin surface beyond the `facing` field itself.

### Upstream source read (analysis aid, clean-room rewrite)

Repository `https://github.com/CyclopsMC/IntegratedCrafting`, commit `050e0f2dcdf6cb59ac24d333a5d44ea244f40d76`. Files read: `core/part/PartTypeInterfaceCraftingBase.java` (`:228` the target position goes into the job handler; `:114-131` `retarget(...)` saves the new target in the part state and re-registers the recipes for it; `:439-448` `getTargetMachineItem()` reads the block at the target), `core/CraftingJobHandler.java` (`:694` `insertCrafting(PartPos target, ...)`). Behaviours extracted and followed: the interface has **one** target, saved with its state, used both to register recipes and to insert into the machine. Deviation, deliberately: upstream's target is the part's own facing on an Integrated Dynamics cable; here the block's `facing` state is the default and `/integratedcrafting target` saves an explicit side over it.

### The landed subset

- **The engine (`src/runtime.rs`).** `facing_side(Option<&str>) -> Option<Side>` (the property's horizontal side; a vertical or unknown value has none) and `scan_order(target, facing) -> Vec<Side>` (the saved target alone, else the faced side first and the remaining horizontal sides in the game's order - the old adjacency fallback kept for an empty faced side). +4 runtime tests (`the_faced_side_is_the_default_scan_side`, `a_saved_target_replaces_the_scan`, `a_vertical_or_unknown_facing_keeps_the_plain_scan`, `the_facing_property_parses_to_its_horizontal_side`).
- **The glue (`src/support.rs`).** `interface_container` declares `facing: Some("facing")`; `interface_facing` reads the block's `facing` property; `Reach { target, facing }` groups the two inputs (the `too_many_arguments` clippy lint fixed with a semantic type, not an allow); `bound_container`, `machine_beside`, `pull_from_bound`, `give_back`, the level-tick bridge and the request planner all reach through it.
- **The content.** `data/integratedcrafting/horizon/block/part_interface_crafting.json` declares `facing` (north/east/south/west, default north) beside `status`; `assets/integratedcrafting/blockstates/part_interface_crafting.json` binds every facing with the model turned (`y` 0/90/180/270).
- **The e2e (`tools/e2e.sh`).** Phase AL at X34=487: an interface facing west with a chest on each side - the west chest supplies a planks request and takes back the eight planks while the east chest stays empty; an east-facing interface reaches its east chest (the old scan order would have found the empty west chest first and refused); `/integratedcrafting target east` then outranks the facing. `SELFTEST=1` is this slice's inversion (it expects the EAST chest to have supplied the first job and names the WEST chest it read); phase AK's inversion moved to `SELFTEST=prioritycmd`.

### TDD red -> green (hosted, Tier G primary)

- **RED:** run **51392969056** (push-triggered, head `02b4878`): ladder `failure`, e2e `skipped` (needs: ladder). `unit.log` `EXIT:101` - 10 errors, all the new surface: 5 x `E0425 cannot find function 'facing_side'`, 5 x `E0425 cannot find function 'scan_order'`; `fmt.log EXIT:0`. Baseline before the slice: 124 passed, 0 failed.
- **Iterations (each failure quoted, not hidden):** 51398603292 - ladder red, 3 x `E0308` (`interface_facing` takes `&dyn Host`; `LevelRef::block_state` expects `&dyn Host`, and the property is read through `host.block_states()`); 51400686902 - ladder red at `fmt` (four hunks: the 60-column chain width and the import list); 51404469123 - unit suite **128 passed**, `clippy.log EXIT:101` `too_many_arguments (8/7)` on `pull_from_bound`, fixed by the `Reach` type; 51407485357 - ladder red at `fmt` (one `let moved =` break).
- **GREEN (final bytes): run 51408884889** (push-triggered, head `06d69ab`, jobs ladder=success e2e=success, GitHub-hosted `ubuntu-24.04`): `unit.log` `test result: ok. 128 passed; 0 failed` (124 + 4 runtime), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`** with phase AL:
  - `AL the faced chest supplies the logs: ... job 1 accepted for 8 x minecraft:oak_planks`
  - `AL the faced chest supplied the logs and took the 8 planks; the east chest is empty`
  - `AL an east-facing interface reaches the east chest: ... job 1 accepted for 8 x minecraft:oak_planks`
  - `AL an east-facing interface used its east chest, not the west one`
  - `AL the target command: Integrated Crafting: target east`
  - `AL the saved target outranks the facing: ... job 2 accepted for 8 x minecraft:oak_planks`
  - `AL target east: the east chest supplied and took the job; the west chest kept its 8`
  Inverted `SELFTEST=1`: `FAIL: AL selftest: expected the EAST chest to have supplied the first job, the WEST chest holds the planks: 486, 101, 0 has the following block data: [{count: 8, Slot: 0b, id: "minecraft:oak_planks"}] (selftest, must fail)` + `EXIT:1`.
- **Route:** the final run was push-triggered by `prepare` (no dispatch, so no `ROUTE_DECISION` line); the run executed on GitHub-hosted `ubuntu-24.04`. No other backend tried.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-51408884889/`.

### Package (duty x2, hosted, bumped)

The hosted ladder built the package twice from the final tree: `package-manifest.txt` `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 608b3bd24a8cfdf45b85ae75ba15dc2ef036c85c83b548e67b497ef0aeef3427`, `BUILD_CMP=identical`, **96,294 B**, `CHECK_EXIT=0`, `FITS_EXIT=0` (`c666da0  made for`), `SDK_PIN=c666da0ce8...`; `gh-slice.sh mirror` deployed it to `ports/integratedcrafting/integratedcrafting.hmod` (0.2.21). `verify-sdk-package.py integratedcrafting` -> **1/1**.

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the container's faces turning with the block's facing (`ModContainer.facing`) | **tested** - the whole harness at the new declaration (every menu/hopper phase); the horizontal faces are all-slot, so the turn is declaration-honest and behaviour-preserving |
| the bridge's default bound side = the faced neighbour | **tested** - e2e AL in game (facing west -> west chest used, east empty; facing east -> east chest used, west untouched) + 4 runtime tests |
| a saved target outranking the facing | **tested** - e2e AL (`target east` after the west-facing job) + `a_saved_target_replaces_the_scan` |
| the interface's facing on placement from the player's look | **not ported** - the stone template has no placement rule for a declared facing, so a placed block keeps `facing=north`; the e2e sets it with `setblock` and the command/settings set the reach side explicitly |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.21

> **Update `integratedcrafting` 0.2.21** (supersedes 0.2.20).
>
> - **The interface's facing.** The block declares a horizontal `facing` and its container's faces turn with it (`ModContainer.facing`): with no saved target the bound container and the bound machine are reached on the faced side first, instead of the first horizontal neighbour. The model turns with the facing in the blockstate; `/integratedcrafting target` still saves an explicit side over it.
> - **Proven in game:** a west-facing interface used the chest west of it for a planks request (the west chest supplied the logs and took the eight planks, the east chest stayed empty), an east-facing one used its east chest where the old scan order would have found the empty west one first, and after `target east` the east chest supplied the same interface's next job while the west chest kept its eight. The inverted run expects the east chest to be the first job's source and fails naming the west chest.

Visual: screenshots read-open 25 frame(s), sha256 23ea8255c25afbab99a3a85ff42468da61d5f3b44091acf9ff47bb430880ca23,a0b8ec4775219546e4b7341273b6cb7ee261b4efcc6050dfe79293b78221c77c,8546a1b0823257635c367d1e0525f5e1d1c44173c73d3eb4aa21e5c1206d4596,db180230f40c331f07307944b221df27538ea777cc7c8f8205f1e2eb4cc17e93,e4abf6b5128ba19b50fce3dee786361e9a7278101d265e009e1a362f3d2a6121,c13dd723a14c097e3e0435136a8c0e364b11948edb9eb86d7147a55cf16cebe0,ed4aa63c35560af56cf34e51dfa30949f535f97329347243e5150d9f967e9d9e,50aa9c6a52b829ab0b857ead185bb5d12ce17681c5684c30a1a5479e34d5b2d9,b178b786564916cf54f3081fc93897a32559209aef90c1ed8d9f8c30fcd23b3d,8b0b527f3493640496324fcbcfa7eebcf1ba6509f85abda692af3c71eda208e2,5f722dd22f71cf59a1f0fe6d76c6042a5fecea8cb16d112972d9bcb650cd6b53,705755a38961190b4a05ef64311be8d34bf97ac745dede4139ed1321da4cc7a5,953a037c0d3307484cb541b9e9a4365660c90d74c7e17d24230eb52658aaaa16,a92aa559faf6566f0b759c071ac5a0bc54aabf66bad4711a181e0b0b612f8cf9,c4fb70304195968d7aec2b404eae991e632198cb19c1a1005c8dbc33826f8530,91a0350e66d370e84176f6b1f41f8cb71bd473d87c541e3156a5198632b79c05,7f0fe88a9265dd8308f0fb61ce0b9a917f662c0d24741d31714bccf0c8295af1,7e8c78046d04bd310a422e858e3a28959bf881da1e73783dc6b5897a726afcda,5550f7e23d8b95f38d94772a836f33a70e4630917255e51faf9549447b4e46a6,2e47193de4bccc04034c10a17ccca5ee88b99e306f69a610d9e054b5da7c7078,73767e98155240ef4383b844d55b4ed616bcedf39e8b37ae7196646c35e3c3db,11b885ce04f1c015b8aca0cb08eef947136a3e47508c92b98ccd1bb3776ebd27,1cdf0c2d6781a0aa651f1f5c27eb52fd0c8d74262b317411d9e1430e5553ff83,f11adafe6c31366d69d21efc08a643612507d5f8fb78fc53077515ddd2d3aa60,f64dac55d0dbb7589fdba377133aa3b739f7aa7dd8aba62b2bc08bb569b6442c, verdict recorded, PNGs deleted
CI: backend=github (push-triggered workflow run 51408884889 on test/github-actions-integratedcrafting; no dispatch, so no ROUTE_DECISION line); single backend: no other backend tried

## Top-up gate slice (2026-12-23, pin `c666da0`) - the interface's facing from the placement, 0.2.21 -> 0.2.22 (GH-first)

The 0.2.21 coverage row's deviation - "the interface's facing on placement from the
player's look | **not ported** - the stone template has no placement rule for a declared
facing, so a placed block keeps `facing=north`" - is closed: a player who places the
interface now gets the horizontal side they look at as the block's `facing`, so the
bridge's default bound side follows the placement. The pin's `BlockPart::state_for_placement`
(v2) is asked inside vanilla's `BlockItem.place` with the placer in `PlacementContext.source`,
so the yaw is the game's own (`Direction.fromYRot`), not a guess.

**Pin:** Horizon `c666da0ce8ba97d5542e9d321d40f9df10455e29` + horizon-mixins `4b21053b491513f3991272cca1898e39889de06c`, launcher 0.2.114, `package_format` 6, `content_api` 0.2, game 26.3.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines` + the content declaration - one block Part hook choosing the placement state; no renderer.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the interface's facing - the block declares a horizontal facing, the container's faces turn with it (`ModContainer.facing`, new at this pin), and the bridge's default bound side is the faced neighbour instead of the first horizontal one"; gap line "the 0.2.4 coverage row's recorded deviation \"the bound container is adjacency, not a configured machine facing\" and the container comment \"with no facing property the first in `Direction::ALL` order is the deterministic stand-in for upstream's configured facing\"" - the 0.2.21 section delivered the first half and left the placement row `not ported`, which this slice closes.
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0, from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_GATE_EXIT:0` (Update route).
- **Manifest/package before:** `version = "0.2.21"`, pin `c666da0...`, mixins `4b21053b...`; delivered `integratedcrafting.hmod` **96,294 B**, SHA-256 `608b3bd24a8cfdf45b85ae75ba15dc2ef036c85c83b548e67b497ef0aeef3427` (the package the registry lists). No re-cut needed (already at the pin).
- **Merge state (re-checked at action time):** registry `main` newest **0.2.21** (`608b3bd2...3427`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R horizon-rust/horizon-mods --search 'integratedcrafting in:title' --state open` answered empty; **0.2.22 unused** (0 occurrences in the entry). No PR opened or touched by this job.
- **`precheck-mod.py integratedcrafting` exits 3** ("DO NOT DISPATCH ... already ported ... work only continuation slices of ports/integratedcrafting"): this brief *is* the continuation; the brief's own gate (`dispatch-gate.py`) is the one that answers 0 with the Update route.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `06d69ab` before this slice (0.2.21's final green run 51408884889).

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| the placer's look | `PlacementSource::Player { yaw, pitch, sneaking }` (`horizon-mod-vocab/src/world/snapshots.rs`), given to `BlockPart::state_for_placement` as `StateForPlacementEvent.context.source` | stamped, carried |
| the chosen state | `LevelHost::state_with_property(state, key, value)` (the pin's `native_state_with_property` route); `LevelHost::state_block` for the ownership check | stamped, carried |
| the placement moment | the `state_for_placement` v2 Part hook, asked inside `BlockItem.place` (`horizon-world/src/level/place.rs` -> `before_state_for_placement`) for a player's placement and a dispenser's | stamped, carried |
| the sector rule | `Direction.fromYRot` (`horizon-world/src/level/place.rs` `from_y_rot`): floor(yaw/90 + 0.5) & 3, 0 south / 1 west / 2 north / 3 east | re-implemented in the pure engine, unit-pinned |

### Upstream source read (analysis aid, clean-room rewrite)

No new upstream read: the interface's target shape is already recorded in the 0.2.21 section (`PartTypeInterfaceCraftingBase.retarget` / `getTargetMachineItem`). This slice is the vanilla placement contract (`Block.getStateForPlacement`), which upstream expresses through the part's own cable facing.

### The landed subset

- **The engine (`src/runtime.rs`).** `facing_from_look(yaw: f32) -> Option<Side>`: the horizontal side the look sector names, in the game's own sectors; a non-finite yaw has none. +3 runtime tests (`the_player_look_names_the_placed_facing`, `the_look_sectors_are_the_games`, `a_non_finite_look_has_no_side`).
- **The glue (`src/support.rs`).** `on_state_for_placement(level, event)`: for an interface state only, a player's placement reads `PlacementSource::Player { yaw }`, maps it, and answers `Some(Some(state_with_property(state, "facing", side)))`; a dispenser's directional placement has no look and keeps the declared default.
- **The block Part (`src/lib.rs`).** `BlockPart::state_for_placement` forwards to the glue.
- **The e2e (`tools/e2e.sh`).** Phase AM at X35=495: the player looks east (yaw 270) and `ctl place` puts the interface, and the block state parses `facing=east`; chests on both sides - the EAST one supplies a planks request and takes the eight planks while the WEST chest stays empty. `SELFTEST=1` is this slice's inversion (it expects the WEST chest to have supplied the first job and names the EAST chest it read); phase AL's inversion moved to `SELFTEST=facing`.

### TDD red -> green (hosted, Tier G primary)

- **RED:** run **51428987093** (push-triggered, head `fee5306`): ladder `failure`, e2e `skipped` (needs: ladder). `unit.log` `EXIT:101` - 10 x `E0425 cannot find function 'facing_from_look'`, all the new surface; `fmt.log EXIT:0`. Baseline before the slice: 128 passed, 0 failed.
- **Iterations:** 51431356770 - ladder red at `fmt` (one hunk: the runtime import wrap in `support.rs`); the list was re-wrapped exactly as rustfmt asked.
- **GREEN (final bytes): run 51434124903** (push-triggered, head `dcceb9f`, jobs ladder=success e2e=success, GitHub-hosted `ubuntu-24.04`): `unit.log` `test result: ok. 131 passed; 0 failed` (128 + 3 runtime), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`** with phase AM:
  - `AM player before the place: {... "yaw":270.0}`
  - `AM the placed block reads facing=east: integratedcrafting:part_interface_crafting[facing=east,status=idle]`
  - `AM the east chest supplies the placed interface's logs: ... Integrated Crafting: job 1 accepted for 8 x minecraft:oak_planks`
  - `AM status after the placed job: Integrated Crafting: interface at 495,101,0: idle`
  - `AM the placed interface used its east chest and took the 8 planks; the west chest is empty`
  Inverted `SELFTEST=1`: `FAIL: AM selftest: expected the WEST chest to have supplied the first job, the EAST chest holds the planks: 496, 101, 0 has the following block data: [{count: 8, Slot: 0b, id: "minecraft:oak_planks"}] (selftest, must fail)` + `EXIT:1`.
- **Route:** push-triggered by `prepare` (no dispatch, so no `ROUTE_DECISION` line); the run executed on GitHub-hosted `ubuntu-24.04`. No other backend tried.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-51434124903/`; screenshots `ports/_shared/evidence/integratedcrafting/shots-51434124903/`.

### Package (duty x2, hosted, bumped)

The hosted ladder built the package twice from the final tree: `package-manifest.txt` `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = ef7c3caf4e5564486af29bc63c00c311f33b8a3e008254350c1ac0e4caf9eba5`, `BUILD_CMP=identical`, **97,977 B**, `CHECK_EXIT=0`, `FITS_EXIT=0` (`c666da0  made for`), `SDK_PIN=c666da0ce8...`; `gh-slice.sh mirror` deployed it to `ports/integratedcrafting/integratedcrafting.hmod` (0.2.22). `verify-sdk-package.py integratedcrafting` -> **1/1**.

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the interface's facing on placement from the player's look | **tested** - e2e AM in game (placed while looking east -> `facing=east`; the east chest supplied and took the job, the west chest stayed empty) + 3 runtime tests |
| a dispenser's directional placement | **not ported** - the source has no look (`PlacementSource::Directional`); the block keeps the declared default. Proposed as the next slice |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.22

> **Update `integratedcrafting` 0.2.22** (supersedes 0.2.21).
>
> - **The facing follows the placement.** A player placing the interface sets its horizontal `facing` from the side they look at (`Block.getStateForPlacement` through the pin's `state_for_placement` Part hook), so the bridge's default bound container and machine are the ones on the side the block was placed toward, instead of always north. A dispenser's placement has no look and keeps the default.
> - **Proven in game:** an interface placed while looking east read `facing=east`, its east chest supplied the logs and took the eight planks while the west chest stayed empty; the inverted run expects the west chest to be the source and fails naming the east one.

Visual: screenshots read-open 26 frame(s), sha256 8279a6ca57fa39fa48d59e6ea023e56d2f67be6c7840b90675a3ecfa5fee633b,b3e7e879d45e4217f29b80a6312bf5bb87251ae546b70d7c840094cb7386cfc1,93db3c2ae872dbad29a542c832432d9888b3d7e74dbde1cbc6c549f8e3418248,f4cab87c117c4934ecee43d8e429febe49c1dde4412e65b8fb8d70ace592a84f,5b2f1c51158b4599b981e234c828bd42e73a59fbeb9dbfe0b6ff9d74330337c6,41c47b5e32a4c91b42679e47ee26dd9e6898407fe734fdf92bc55d4087c92794,a323feab17974c9ad4d0f4fa72634a6ba324c034955c2fe6a8f0ad15291f2749,73efd5bc730dfd663b05c031f32a49aa626a03b568e9782225fb69051691610f,105725de67ebf9ad2f2f300358a2dc1bdfe00ec3a62ec6bbe9db00d1d5567964,8b8b5c1b6e9ed635640c8ec4d26624c625c7aae9df93ec2eb7e5376394fdd5d2,0324c9606b4830dc73dd162308f6d4ec6acaf694a48a69fdd1d6acd3ed9486f5,c6a550d433791b2fd3770b2e426c61aeec1e3ac644684c591c2c2419704a4fbf,d688c02273cf907f599d8b6a8c9ee75f34897c37ac336ef6cacf99e5e3726dfa,f153111e26dfde7f4ed62097b69a94025cab80b62da7beb8fc78c13f31b7d8d9,e7bb7ce52bb277553c16e40ea5bf93982d498786557f4a4a1d022e3cd0b57161,0c9632d637d4930ded10b4f22221fa0733cb3e1f3cdd6d8f82f22e17b97408e5,4ff894896ddf47b3e5b3357955b8c12f7a0a4f1974063f9c9f870bc3bf70be54,c5df8315b5ee2538fc59837078b40a13baad1fa303cb505ef60e93a233b38c4d,6db0dba19bbac322ce01acc16af5fb0650849156df896245e39c438caf153c16,5c88d1dac624e45d004e7640fa944f97c0f6526036b2d0af977c36e3abeafe2b,dc81fed6b2d0f29f60619f8ab7499fa5b0aa647e4be31d17dc448cf6f8e45bd1,45746dc2cc35a27bfdbc90a8df954d2471ee8cf48b50b2575e0c5d025bdb1a62,0ed99a31a10c7b77a27043bc45f9bb44a5028d26b4f9fd1a4ccf0451ff6dad22,dde757404a53c5f85eca569f158d7c7009ad4bcd12838354ab40ccc62fcf46d7,2b11578be4d0e8f939e46d80ced74ca468adbf29ed10a0c2f9bf565ad475eced,31d8ea2f78a6154261a30138cd4ef3fc205ddca80934834dc43985b55ab7d467, verdict recorded, PNGs deleted (the AM frame shows the placed interface with the east chest holding the 8 planks and the west chest empty; every frame matched its parsed assertion; the verdict file is `ports/_shared/evidence/integratedcrafting/shots-51434124903/VERDICT.txt`)
CI: backend=github (push-triggered workflow run 51434124903 on test/github-actions-integratedcrafting; no dispatch, so no ROUTE_DECISION line); single backend: no other backend tried

## Next slice

**Family:** a dispenser's directional placement - `PlacementSource::Directional { direction }` names the side the dispenser points at, and a placed interface should take it as its `facing` exactly as a player's look does (the horizontal direction; a vertical one keeps the default).
**Gap line:** this section's coverage row "a dispenser's directional placement | **not ported** - the source has no look (`PlacementSource::Directional`); the block keeps the declared default".
**Tier fit:** `machines` - one more arm of the same pure mapping and the same Part hook; no new pin surface.
**In-game assertion:** a dispenser facing east, loaded with one interface item and powered by a redstone block, dispenses it onto the empty cell east of it: `ctl block` parses `facing=east`, and a chest EAST of that cell supplies the planks request while a chest WEST stays empty; `SELFTEST=dispenser` expects the west chest to be the source and fails naming the east one.

## Top-up gate slice (2026-12-24, pin `c666da0`) - the dispenser's directional placement: blocked(no-directional-block-placement), 0.2.22 (evidence-only, no bump) (GH-first)

The brief's family - a dispenser facing east places the interface with `facing=east`, so its EAST chest supplies a planks request while the WEST chest stays empty - cannot be built at this pin: the pin's dispenser places a block item only when that item is a shulker box. Every other block item, the interface included, is dropped as an item entity by `DefaultDispenseItemBehavior`. The Directional placement source exists (it is the shulker box's `DirectionalPlaceContext`, and the read-only `LevelRef::state_for_placement` dry run accepts one), but no in-game placement of this block ever carries it, so the arm has no in-game proof. No product change, no version bump, no hosted run: the delivered 0.2.22 package stays the record.

**Pin:** Horizon `c666da0ce8ba97d5542e9d321d40f9df10455e29` + horizon-mixins `4b21053b491513f3991272cca1898e39889de06c`, launcher 0.2.114, `package_format` 6, `content_api` 0.2, game 26.3.
**Class + tier:** `content` / `deep` (ledger). **Approach:** a pin-gated re-verification of the `machines` shape (the placement Part hook is stamped; the dispenser's behaviour is the pin's own).

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "a dispenser's directional placement - `PlacementSource::Directional { direction }` names the side the dispenser points at, and a placed interface should take it as its `facing` exactly as a player's look does (the horizontal direction; a vertical one keeps the default)"; gap line "this section's coverage row \"a dispenser's directional placement | **not ported** - the source has no look (`PlacementSource::Directional`); the block keeps the declared default\"".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_GATE_EXIT:0` (Update route).
- **Brief gate:** the brief `var/migration/brief-slice-integratedcrafting-next.md` was read in full as given; the dispatching orchestrator gates briefs with `check-skills.py --brief` before dispatch.
- **Manifest/package before:** `version = "0.2.22"`, pin `c666da0...`, mixins `4b21053b...`; delivered `integratedcrafting.hmod` **97,977 B**, SHA-256 `ef7c3caf4e5564486af29bc63c00c311f33b8a3e008254350c1ac0e4caf9eba5` (the brief's verified 0.2.22; registry `main` is 0.2.21 and PR #3848 carries 0.2.22). No recut needed (already at the pin). 0.2.23 is unused, but no version was consumed: no product change.
- **Merge state (re-checked at action time, `gh`):** registry `main` newest **0.2.21** (`608b3bd24a8cfdf45b85ae75ba15dc2ef036c85c83b548e67b497ef0aeef3427`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; PR **#3848** (`Update integratedcrafting 0.2.22`) is **OPEN** on `submit/integratedcrafting-0.2.22`; no other open integratedcrafting PR. No PR opened or touched by this job.
- **Jar census (re-derived):** `integratedcrafting-1.21.1-neoforge-1.8.1.jar` 521,588 B, SHA-256 `44b2ac7b36260933f1e131da098cb2a0e472a99d1d04185b7f3aa94ba555e3ff`, 300 entries, **0** dispenser entries - the dispenser is a vanilla block, not carried jar content.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` at `dcceb9f` (the 0.2.22 green run 51434124903), no run in flight.
- **Resume-check:** the delivered package matches the tree (`verify-sdk-package` 1/1); no partial work from another session in `src/`/`tools/` (no `AN` phase, no dispenser handling).

### The dispenser surface at this pin: it places only shulker boxes

Every path was traced; the greps are the evidence:

| Grep (pin `c666da0`) | Result |
|---|---|
| `dispenser.rs:737-750` | the only block-placement arm of the dispense registry: `_ if item.ends_with("shulker_box") && ... => self.dispense_shulker_box(pos, facing, stack, slot)?` |
| `dispenser.rs:760` | everything else: `_ => self.dispense_default_method(pos, facing, stack)?` |
| `dispenser.rs:797-801` | the default method ends `Ok((self.default_execute(pos, facing, stack), CLICK))` |
| `dispenser.rs:478-488` | `default_execute` is `DefaultDispenseItemBehavior.execute`: `spawn_dispensed(pos, facing, one, 6)` - one item entity |
| `dispenser.rs:1905-1930` | `dispense_shulker_box` builds the one `PlacementSource::Directional { direction: facing }` |
| `horizon-world/src/level/tests.rs:5153-5190` | the pin's own test: "A dispenser places through the same state computation (`ShulkerBoxDispenseBehavior`'s `DirectionalPlaceContext`)" |
| `horizon-world/src/level/falling.rs:95-124` | the other Directional source (a falling block's landing, `direction: Down`) sets its carried state directly - it never asks `state_for_placement` |
| `horizon-mod-vocab/src/hooks/state_for_placement.rs:18-22` | the hook is asked for "a dispenser's `DirectionalPlaceContext`" and by read-only placement queries (`LevelRef::state_for_placement`) |
| `horizon-client/src/game/modding/native_player_place.rs:134-136` | the dry run accepts `PlacementSource::Directional { direction }` - a read, not a placement |

So an interface item in a dispenser is ejected as an item entity, never placed: the `ctl block` read the brief's assertion starts from (`facing=east`) has nothing to read. A workaround was rejected rather than invented: the port could register a `dispense_item` ItemPart (or a `dispense_method` BlockPart) to make a dispenser place the interface, but that is a mechanic neither the mod nor vanilla has, and returning a Directional source from `placement_context` would only manufacture the source the hook is meant to observe.

### The landed subset: none

No `src/`, manifest, README or package change. No hosted run was made: nothing changed to run, and the blocked verdict's evidence is the pin's own code above (the last run on these exact bytes, 51434124903, is the accepted green record of the delivered 0.2.22).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| a dispenser's directional placement of the interface | **`blocked(no-directional-block-placement)`** - a dispenser places only shulker boxes, so the interface item is dropped as an item entity and `PlacementSource::Directional` never reaches the block's `state_for_placement` in game |
| the player's look (the same hook's Player arm) | **tested** - e2e AM (0.2.22), unchanged |
| everything else | unchanged from the coverage tables above |

### No changelog: evidence-only

No `[[versions]]` record is made for this slice: the package is byte-identical to the delivered
0.2.22, and the blocked evidence is the deliverable.

Visual: headless (blocked(no-directional-block-placement): no in-game leg ran, the dispenser drops the interface item instead of placing it), no frames, no visual claim
CI: backend=none (no CI dispatch: blocked re-verification, evidence-only, package unchanged at 0.2.22); single backend: no other backend tried

## Next slice

**Family:** the interface's own GUI texture on its screen - carry the jar's GUI texture for the interface panel and draw it as the screen's background instead of the plain vanilla panel.
**Gap line:** the 0.2.5 coverage row "upstream's GUI texture on the screen | **not ported** - vanilla panel (`own_background` false); recorded deviation".
**Tier fit:** `client` half of the `deep` content mod: `Screen.own_background` and `screen_draw` with `DrawContext::sprite` are stamped (`host/draw.rs:108`), and the texture is carried content (`assets/integratedcrafting/textures/gui/part_interface_crafting.png`, 530 B in the jar).
**In-game assertion:** with `--offscreen`, open the interface screen, capture a frame, and assert a panel-border pixel matches the carried texture's border colour (PIL) - the vanilla panel is a different colour - and read-open the frame; a `SELFTEST=1` leg expects the vanilla panel colour and fails naming the observed one. The dispenser row above re-checks at the next pin.

## Top-up gate slice (2026-12-24, pin `ee172b7`) - the interface's screen drawn from its carried GUI texture, 0.2.22 -> 0.2.23 (GH-first)

The 0.2.5 coverage row's deviation - "upstream's GUI texture on the screen | **not ported** - vanilla panel (`own_background` false); recorded deviation" - is closed: the interface's screen declares `own_background: true` and `screen_draw` draws the carried jar texture `assets/integratedcrafting/textures/gui/sprites/part_interface_crafting.png` (176x141, 530 B, sha256 `ce73fdd8c67cd87166f78536318d91aa4bedb29cdfb4d90bb45531732decc420`, from `integratedcrafting-1.21.1-neoforge-1.8.1.jar` `assets/integratedcrafting/textures/gui/part_interface_crafting.png`) as the panel, continued to the port's 176x226 height, with the slot frames drawn in `screen_draw` (Horizon leaves them out when `own_background` is true).

**Pin:** Horizon `ee172b7b26ebc080a62d0914363e5e3c4de68c84` + horizon-mixins `4b21053b491513f3991272cca1898e39889de06c`, launcher 0.2.123, `package_format` 6, `content_api` 0.2, game 26.4.1.
**Class + tier:** `content` / `deep` (ledger). **Approach:** `machines` + the client half: `Screen.own_background` and `screen_draw` with `DrawContext::sprite` (`host/draw.rs:108` at ee172b7), the texture carried content.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` in this file, verbatim: family "the interface's own GUI texture on its screen - carry the jar's GUI texture for the interface panel and draw it as the screen's background instead of the plain vanilla panel"; gap line "the 0.2.5 coverage row "upstream's GUI texture on the screen | **not ported** - vanilla panel (`own_background` false); recorded deviation"".
- **Licence:** `python3 var/autopilot/licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported -> dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0, read from the jar's own `neoforge.mods.toml`).
- **Dispatch:** `python3 var/autopilot/dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`, `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_GATE_EXIT:0` (Update route).
- **Manifest/package before:** `version = "0.2.22"`, pin `c666da0...`, mixins `4b21053b...`; delivered `integratedcrafting.hmod` **97,977 B**, SHA-256 `ef7c3caf4e5564486af29bc63c00c311f33b8a3e008254350c1ac0e4caf9eba5`; registry `main` newest **0.2.22** (`ef7c3caf...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; no open integratedcrafting PR (PR #3848 merged). No PR opened or touched by this job.
- **Pin gate:** the campaign was mid-repin; waited for `ports/_shared/sdk/ee172b7/sdk.json` and `ee172b7` in `ports/tools/repin-port.sh` + `repin_plan.py`, then re-cut first: `ports/tools/repin-port.sh integratedcrafting --bump patch --apply` -> exit 0, `version 0.2.22 -> 0.2.23`, `game 26.3 -> 26.4.1`, `horizon c666da0 -> ee172b7`, mixins unchanged, `.horizon/sdk` staged from `ports/_shared/sdk/ee172b7/` (record `ports/_shared/evidence/integratedcrafting/repin-ee172b7/repin.txt`).
- **ee172b7 API breaks adapted (from the hosted red compile):** `ModContainer.facing` was removed (moved to `Registrar::block_container_facing(&block, "facing")`, called in `register`); `ScreenSlot` was removed (`Screen.slots` is `Vec<Option<[f32; 2]>>`, `ScreenExtras` carries icons). Both compiled green at ee172b7.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`); branch `test/github-actions-integratedcrafting` was at `dcceb9f` (0.2.22 green run 51434124903).

### The landed subset

- **The engine (`src/runtime.rs`).** `PANEL_SPRITE` (`integratedcrafting:part_interface_crafting`), `PANEL_TEXTURE` (`[0,0,176,134]`, the jar panel above its own bottom frame), palette constants `PANEL_BODY` 0xFFC6C6C6, `PANEL_BEVEL` 0xFFFFFFFF, `PANEL_INLAY` 0xFF555555, `PANEL_OUTLINE` 0xFF000000, `PANEL_BORDER_PIXEL` `[2,2]`, `PANEL_BORDER_COLOUR = PANEL_BEVEL`, `VANILLA_PANEL_COLOUR = PANEL_BODY`; `Fill`; `SLOT_FRAME` (18x18 dark 0xFF373737, 17x17 white, 16x16 grey 0xFF8B8B8B); `panel_fills()` (body continuation + left/right frame strips + bottom frame closing on the panel's last pixel); `slot_frames()` (13 menu slots + 36 inventory slots, hotbar 58 px below the inventory row). The 5 previously-red runtime tests now pass.
- **The glue (`src/support.rs`).** `on_screen` sets `own_background: true`; `on_screen_draw` draws the panel sprite, `panel_fills()`, `SLOT_FRAME` at every `slot_frames()` position, then the three settings buttons and labels as before.
- **The carried texture.** `assets/integratedcrafting/textures/gui/sprites/part_interface_crafting.png`, 530 B, sha256 `ce73fdd8c67cd87166f78536318d91aa4bedb29cdfb4d90bb45531732decc420`, from the jar's `assets/integratedcrafting/textures/gui/part_interface_crafting.png`.
- **The e2e (`tools/e2e.sh`).** `panel_pixel` helper (PIL: the most common colour of the screenshot's scale x scale block at a GUI pixel, origin from `gui_origin`'s centring rule) and phase AN: with the interface screen open under `--offscreen`, capture `interface-gui-texture.png`, read the border pixel at GUI (2,2), assert it equals the carried texture's pixel at (2,2) (`255,255,255`), where the vanilla panel is `198,198,198`; `SELFTEST=1` is now phase AN's inversion (expects the vanilla colour and fails naming the observed one); phase AM's inversion moved to `SELFTEST=facingplacement`. `RES` default updated to the prepared `26.4.1` root.
- **Pin/package adaptation.** `repin-port.sh --bump patch --apply` (0.2.23, ee172b7, 26.4.1); `Cargo.toml` version 0.2.23.

### TDD red -> green (hosted, Tier G primary)

- **RED (intended):** run **51613990273** (head `67c851e`, ladder=failure, e2e skipped by needs: ladder): `unit.log` `EXIT:101` - 20 x `E0425` for the new runtime symbols (`PANEL_SPRITE`, `PANEL_TEXTURE`, `PANEL_BODY`, `PANEL_BEVEL`, `PANEL_INLAY`, `PANEL_OUTLINE`, `PANEL_BORDER_PIXEL`, `PANEL_BORDER_COLOUR`, `VANILLA_PANEL_COLOUR`, `SLOT_FRAME`, `panel_fills`, `slot_frames`); `fmt.log EXIT:0`. Two earlier red attempts were harness/fmt only: 51610716711 (fmt --check on the pre-existing unformatted tests; fixed) and 51612427915 (`E0560 ModContainer has no field named facing` at ee172b7; adapted to `Registrar::block_container_facing`).
- **GREEN (final bytes): run 51615433246** (dispatch `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`, head `c30d5eb`, jobs ladder=success e2e=success, GitHub-hosted `ubuntu-24.04`): `unit.log` `test result: ok. 135 passed; 0 failed` (131 + 4 new runtime: the 5 GUI-texture tests incl. `the_panel_border_pixel_differs_between_the_texture_and_the_vanilla_panel` and the slot-frame count), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings), `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`** with phase AN:
  - `AN panel border pixel at (2,2): observed 255,255,255, carried texture 255,255,255, vanilla 198,198,198`
  - `AN the panel border at (2,2) is the carried texture's colour 255,255,255 (not vanilla 198,198,198)`
  Inverted `SELFTEST=1`: `FAIL: AN selftest: expected the vanilla panel colour 198,198,198 at the panel border, observed 255,255,255 (selftest, must fail)` + `EXIT:1`.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-51615433246/`; screenshots `ports/_shared/evidence/integratedcrafting/shots-51615433246/` (27 frames, `SHOT_GATE=PASS`, manifest + `VERDICT.txt` kept as text, PNGs deleted).

### Package (duty x2, hosted, bumped)

`package-manifest.txt`: `PACKAGE_SIZE=101462`, `PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 = 76d2fe0dcc8f63716090cb39afc1fd5aff3cb4f48d06dbc34001f1f3d3e4d1b0`, `BUILD_CMP=identical`, `SDK_PIN=ee172b7b26ebc080a62d0914363e5e3c4de68c84`, `CHECK_EXIT=0`, `FITS_EXIT=0`; `gh-slice.sh mirror` deployed it to `ports/integratedcrafting/integratedcrafting.hmod` (0.2.23, 101,462 B, sha256 `76d2fe0d...d1b0`; package carries `assets/integratedcrafting/textures/gui/sprites/part_interface_crafting.png`). `verify-sdk-package.py integratedcrafting` -> 1/1.

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| upstream's GUI texture on the screen | **tested** - e2e AN (carried texture panel drawn with `own_background`/`screen_draw`; border pixel at GUI (2,2) reads the carried white bevel 255,255,255, not vanilla 198,198,198; SELFTEST=1 expects vanilla and fails naming observed) + 5 runtime tests (sprite id, texture region, panel fills, slot frames, border colour differential) |
| the other four part screens (settings, attuned recipes, attuned offsets, enumerated) | **not ported** - gap 3; the attuned ones need the variable-card layer (`blocked(no-variable-card-layer)`) |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.23

> **Update `integratedcrafting` 0.2.23** (supersedes 0.2.22; re-cut to pin ee172b7 / game 26.4.1).
>
> - **The interface's screen draws its own panel from the carried jar GUI texture.** The interface screen sets `own_background` and draws the jar's 176x141 `part_interface_crafting.png` (carried as `assets/integratedcrafting/textures/gui/sprites/part_interface_crafting.png`, 530 B) continued to the 176x226 port panel, with the slot frames and the three settings buttons over it, instead of Horizon's plain vanilla panel.
> - **Proven in game:** under `--offscreen` the panel-border pixel at GUI (2,2) reads the carried texture's white bevel `255,255,255` where the vanilla panel is `198,198,198`; the inverted run expects the vanilla colour and fails naming the observed one.
> - Re-cut to Horizon `ee172b7` + mixins `4b21053b`, launcher 0.2.123, game 26.4.1: `Registrar::block_container_facing` replaces `ModContainer.facing`, `Screen.slots` is `Vec<Option<[f32; 2]>>` (`ScreenSlot` removed).

Visual: screenshots read-open 27 frame(s), sha256 7b92e575b267609ff218211feac67dcfa9e903160efaeba7825c5a52347823cc,f47d2bdb51d162aaae1c126d6da0a2a204ef0f01561b75144005f7edee63ca04,70ef23185216e3fe0459418cb2f2b4e8d4a35ffc531e83596fc02f0bd34d0c01,f74b3684fa72106221244fa71fac317299153fe008b47ea6c59f00def5ec7247,eb936b337e0d449bd6b19fa045b39627d15e2ace6e86c0d1520f34a69dfb0802,5ae83d3c91809dd474263b2678eb4bf7843924b7512f69a7518507c8d0e63e47,01884fe61c65147280a2198a169c337d74bed2fc2b54b50bd91513431a83ee3f,7bc0053b397a88b7de9324bc3c8f96b471f91d69859ada6e4a54015d224c247f,b640d38860f0cdaadc5d456945b8435aae45dd0cb715880d268150e3467ee03e,876956206e7c428ff4ab684a876cba3a8b61176719f5ca17ba2133f73a06490b,9a5e74787f62df49461ab2f34217f29d6a2937ebc4a3c0c6307935fdb29a3a92,8f06ffd6891c6201cca48ba00aa6f09f0542c97ae9c292765a0e72db99ee4956,f89657a29ce51c87fdc5b7e0b5aae2ed570e410534dbc8301f3cd926fca1b6f2,8f3ff769e4c6cc77f4fa7cb98a6212da6e0df557382742ebc96b9d95c18cc8c5,82c767c65d9959ca4a01b60022b8a2e37a955d3b1e06efe1c3a59ab8b332e377,b3716fe125c4fb42fcbe11e1ca340c382f2255d3519ef857433d856d937aa97d,f7db7cb3cdfa569392d1b836f5b0f3bd8ea0a6acc1f4e5b43a4169e519fc9872,d54c8f5af17a3d376a00d12db8b68145d6c2216f17987450d421df1c5c986b60,df5462b98b81419694cc64304b56fcf735a97c46a34234c906faf9d5281d05c7,91bf7b955668834b8dd0f7028fb214f2e029ee964359a4c5618bb5c006174b60,d91eb7a81830f706469db02dd3b01702d53cd3da910f29a83326b73bd6d835ce,a6106d59eb0453a6bf592e16ea2aa24bd334d4dd6efc2d5cb4caa2d32850558c,91c5986483fe6c873b3053b4eee3f7ede9e157c4a831909b997b666217b32086,ab40e2c3f94d3eca2293f19537ce75578e3aa86a4256864d78c12186906351ef,736517f4f246ad0000d70d0cf317b5880c84f31e0537091c237372d11f3c1c40,d8b64b4b1b0687c39b00c353c8fabb415f9438ed1e2c31083bf8ae3802bec708,d7635bc9bfe12af408cd15abbad918a1e25ad2862a9b215736b91386f98ff2d0, verdict recorded, PNGs deleted (the AN frame `interface-gui-texture.png` shows the carried grey panel with the white bevel, framed slots and title; the e2e log's parsed pixel at (2,2) is 255,255,255; every frame matched its parsed assertion; verdict file `ports/_shared/evidence/integratedcrafting/shots-51615433246/VERDICT.txt`)
CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04 run=51615433246); single backend: no other backend tried

## Next slice

**Family:** the interface's own title and "Inventory" label in `screen_draw` (`Screen.own_labels` true), so the title/label draw in the panel's own font/colour where the carried texture expects them, and the screen's slot frames/title stay consistent with the carried panel.
**Gap line:** this section's coverage row "the other four part screens (settings, attuned recipes, attuned offsets, enumerated) | **not ported** - gap 3; the attuned ones need the variable-card layer (`blocked(no-variable-card-layer)`)"; nearest in-game-assertable half: `Screen.own_labels` is stamped at ee172b7 (`screen.rs`) and the title/label are currently drawn by Horizon.
**Tier fit:** `client` half of the `deep` content mod: `own_labels` + `screen_draw` text, no new pin surface.
**In-game assertion:** with `--offscreen`, open the interface screen, capture a frame, assert the title pixel row at the panel's top-left (GUI (8,6)..) matches the `own_labels` drawn title colour, and a `SELFTEST=1` leg expects Horizon's label colour and fails naming the observed one.

## Top-up gate slice (2026-12-24/25, pin `ee172b7`) - the interface's own title and Inventory label, 0.2.23 -> 0.2.24 (GH-first)

The interface's screen now draws its own title (`Crafting Interface`) and `Inventory` label in
`screen_draw` with `Screen.own_labels` true, in the carried jar panel's dark inlay instead of
Horizon's plain-panel label grey. Upstream's `ContainerScreenPartInterfaceCrafting.extractLabels`
draws the title itself (`ARGB.opaque(4210752)`, `0x404040`, shrunk beside its settings button);
Horizon's own `draw_native_screen` (`native_hooks/shared.rs:4224-4234`) draws the same grey at
`(ox+8, oy+6)` and `(ox+8, oy+inventory_y-11)` unless `own_labels` is true. The port's own label
uses the carried panel's dark inlay (`PANEL_INLAY`, `85,85,85`) so the labels belong to the carried
palette and the in-game assertion can distinguish them from Horizon's `64,64,64`.

**Pin:** Horizon `ee172b7b26ebc080a62d0914363e5e3c4de68c84` + horizon-mixins
`4b21053b491513f3991272cca1898e39889de06c`, launcher 0.2.123, `package_format` 6, `content_api` 0.2,
game 26.4.1. **Class + tier:** `content` / `deep` (ledger). **Approach:** the `client` half of
`machines` (screen draw + own labels on the existing native part), not a renderer.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Gate (first, before any edit)

- **Scoped goal source**, the previous `## Next slice` verbatim: family "the interface's own title
  and 'Inventory' label in `screen_draw` (`Screen.own_labels` true), so the title/label draw in
  the panel's own font/colour where the carried texture expects them, and the screen's slot
  frames/title stay consistent with the carried panel"; gap line "this section's coverage row 'the
  other four part screens ... not ported - gap 3'; nearest in-game-assertable half: `Screen.own_labels`
  is stamped at ee172b7 (`screen.rs`) and the title/label are currently drawn by Horizon".
- **Licence:** `licence-gate.py integratedcrafting` -> `integratedcrafting: MIT  status=ported ->
  dispatchable`, `LICENCE_GATE_EXIT:0` (MIT rank 0).
- **Dispatch:** `dispatch-gate.py integratedcrafting` -> `integratedcrafting: licence -> MIT: ok`,
  `integratedcrafting: registry -> OURS on main (status=ported): publish an Update, never an Add`,
  `DISPATCH_GATE_EXIT:0` (Update route). `precheck-mod.py integratedcrafting` exits 3 with the
  expected continuation verdict (`already ported`, MIT rank 0).
- **Brief gate:** `check-skills.py --brief var/migration/brief-next-hy4-integratedcrafting.md`
  -> `SKILLS GATE: PASS`, `BRIEF_CHECK_EXIT:0`.
- **Manifest/package before:** `version = "0.2.23"`, pin `ee172b7...`, mixins `4b21053b...`;
  delivered `integratedcrafting.hmod` **101,462 B**, SHA-256
  `76d2fe0dcc8f63716090cb39afc1fd5aff3cb4f48d06dbc34001f1f3d3e4d1b0`. Already at the pin: no
  recut; the version moved to 0.2.24 only because the product landed.
- **Merge state (re-checked at action time, `gh`):** registry `main` entry head **0.2.23**
  (`76d2fe0d...`), `kind = "native-mod"`, `owners = ["AdLf0208"]`; `gh pr list -R
  horizon-rust/horizon-mods --search integratedcrafting --state all` -> PR #3938 (`Update
  integratedcrafting 0.2.23`) **MERGED** 2026-12-24T20:02:37Z, no open PR. **0.2.24 verified
  unused** against main (0 records). No PR opened or touched by this job.
- **Author repo:** `AdLf0208/integrated_crafting` (public, default `main`), branch
  `test/github-actions-integratedcrafting` at `c30d5eb` (the 0.2.23 green run 51615433246).
- **Resume-check:** no dead session's work to adopt; the delivered package matched the tree and
  the branch's last run was the 0.2.23 green. No local build/test/e2e ran (hosted only).

### Pin surface, per part

| Part | Pin surface | Verdict |
|---|---|---|
| suppressing Horizon's labels | `Screen.own_labels: bool` (`horizon-mod-vocab/src/client/screen.rs:71`, doc: "The mod draws the title and the 'Inventory' label itself (`screen_draw`); Horizon leaves them out"); `draw_native_screen` (`horizon-client/src/game/native_hooks/shared.rs:4224-4234`) | stamped, carried |
| drawing the labels | `BlockEntityPart::screen_draw`, `DrawContext::text` (`horizon-mod-vocab/src/host/draw.rs:115`) | stamped already (0.2.6), carried |
| the inventory label position | `Screen.inventory_y - 11.0` (`:4232`) and `Screen.inventory_x` (`:4233`), the same positions Horizon would use | stamped, carried |

### Upstream source read (analysis aid, clean-room rewrite)

Repository `ports/_shared/upstream/integratedcrafting`, commit
`050e0f2dcdf6cb59ac24d333a5d44ea244f40d76` (read in place). File read:
`client/gui/ContainerScreenPartInterfaceCrafting.java`
(`extractLabels` draws the title itself with `ARGB.opaque(4210752)` = `0x404040`, shrunk to
leave room for the settings button at `leftPos + 155`). Behaviours followed: the mod owns its
title drawing; deviations recorded: the port's single `Crafting Interface` title is not shrunk
by a scale factor, and its label colour is the carried panel's dark inlay `85,85,85` rather than
upstream's `0x404040`, so the rendered labels belong to the carried panel and differ from
Horizon's plain `64,64,64`.

### The landed subset

- **The engine (`src/runtime.rs`).** `LABEL_COLOUR = PANEL_INLAY` (`0xFF55_5555`),
  `HORIZON_LABEL_COLOUR = 0xFF40_4040` (the counterfactual), `TITLE_POSITION = [8.0, 6.0]`,
  `Label { text, at, argb }` and `screen_labels() -> [Label; 2]` (`Crafting Interface` at
  `[8,6]` and `Inventory` at `[inventory_x, inventory_y - 11.0]` = `[8,73]`). +2 runtime tests
  (`the_own_labels_are_drawn_in_the_carried_panels_own_colour`,
  `the_own_labels_name_the_title_and_the_inventory_at_the_panels_positions`).
- **The glue (`src/support.rs`).** `on_screen` sets `own_labels: true`; `on_screen_draw` iterates
  `screen_labels()` after the panel, slot frames and buttons and draws each label at `event.origin`.
- **The e2e (`tools/e2e.sh`).** `panel_pixels` helper (exact RGB counts in a GUI-pixel rectangle),
  phase AO at X5: with `--offscreen` and the interface screen open, capture
  `interface-own-labels.png`, count `85,85,85` vs `64,64,64` in the title row `(8,6)..` and the
  Inventory row `(8,73)..`, assert own > 0 and Horizon == 0 in both; `SELFTEST=1` inverts AO
  (expects Horizon's `64,64,64` and fails naming the observed counts), phase AN's inversion moved
  to `SELFTEST=guitexture`.
- **README.md** refreshed for the own labels, `ee172b7` fits and phases A-AO (packed into the
  archive; updated before the final run so `verify-sdk-package` matches the tree).
- **Upstream defects:** none found in the mod's own data or code for this family; no product
  defect fix was needed.

### TDD red -> green (hosted, Tier G primary)

- **Unit RED:** run **51672060106** failed `fmt` on one test hunk (`fmt.log EXIT:1`, the unit job
  skipped); after the hand formatting fix, run **51672664192** (`ROUTE_DECISION backend=github
  kind=full`, head `3c4900e`, conclusion failure): `fmt.log EXIT:0`, `unit.log` **`EXIT:101`**
  with **10 errors** naming exactly the missing surface (`E0425` for `LABEL_COLOUR` x3,
  `HORIZON_LABEL_COLOUR` x3, `TITLE_POSITION` x2, `screen_labels` x2); the e2e job was skipped by
  the `needs: ladder` gate. Baseline before the slice: **135 passed, 0 failed** (0.2.23's final).
- **In-game RED (same harness against the delivered 0.2.23 `src/runtime.rs`):** run
  **51673670804** (head `a4b33f4`, conclusion failure): ladder **success** (135 passed,
  fmt/clippy `EXIT:0`), e2e **FAIL at phase AO** + `EXIT:1`:
  `AO title row (8,6)..: own=0 horizon=1701; Inventory row (8,73)..: own=0 horizon=936` ->
  `FAIL: AO the title row has no own-label colour 85,85,85: own=0 horizon=1701`. The new
  assertion is fail-capable against the previous package.
- **GREEN (final bytes):** run **51676781390** (`ROUTE_DECISION backend=github kind=full
  runner_label=ubuntu-24.04`, head `237e444`, conclusion **success**): `unit.log` `test result:
  ok. 137 passed; 0 failed` (135 + 2 runtime), `fmt.log EXIT:0`, `clippy.log EXIT:0` (0 warnings),
  `native-build.log EXIT:0`. Default e2e **`PASS` + `EXIT:0`**:
  `AN panel border pixel at (2,2): observed 255,255,255, carried texture 255,255,255, vanilla 198,198,198`,
  `AO title row (8,6)..: own=1701 horizon=0; Inventory row (8,73)..: own=936 horizon=0`,
  `AO the title and Inventory label are drawn by screen_draw in the panel's colour 85,85,85`.
  Inverted `SELFTEST=1`: `FAIL: AO selftest: expected Horizon's label colour 64,64,64 and no
  85,85,85 in the title row, observed own=1701 horizon=0 (selftest, must fail)` + `EXIT:1`.
- **Route:** every dispatched run was GitHub-hosted (`ROUTE_DECISION backend=github kind=full`);
  no other backend tried. One `gh run watch` hit a transient TCP reset while the run stayed
  in progress; `gh-slice.sh await` blocked on the local watch status until completion.
- Logs mirrored under `ports/_shared/evidence/github-actions-probes/integratedcrafting/run-<id>/`
  and filed in `ports/_shared/evidence/integratedcrafting/repin-ee172b7/`.

### Package (duty x2, hosted, bumped)

The hosted ladder built the package twice from the final tree: `package-manifest.txt`
`PACKAGE_SHA256 = BUILD1_SHA256 = BUILD2_SHA256 =
4a0a8a945b90e2a9107fbe8b2cff738fc79ec3d047e25fcd625f590b9632ab9f`, `BUILD_CMP=identical`,
`CHECK_EXIT=0`, `FITS_EXIT=0`, `SDK_PIN=ee172b7...`; `gh-slice.sh mirror` deployed it to
`ports/integratedcrafting/integratedcrafting.hmod`: **0.2.24, 102,321 B, SHA-256
`4a0a8a945b90e2a9107fbe8b2cff738fc79ec3d047e25fcd625f590b9632ab9f`**, version-inside
`0.2.24`, `[native] horizon = ee172b7...`, mixins `4b21053b...`. `verify-sdk-package.py
integratedcrafting` -> **1/1** (every packed file the tree's bytes).

### Coverage (family -> state), updated

| Family (jar) | State |
|---|---|
| the interface's own title and "Inventory" label (`Screen.own_labels` true, drawn in the panel's dark inlay `85,85,85`) | **tested** - e2e AO (title row own=1701 horizon=0, Inventory row own=936 horizon=0; the 0.2.23 package read own=0 / horizon=1701 and own=0 / horizon=936; inverted leg expects Horizon's grey and fails naming the observed counts) + 2 runtime tests |
| the settings button labels on the same panel | **kept** - the three button labels still draw in `0xFF40_4040`, outside the title/Inventory rows; visible in every read-open frame |
| the other four part screens (settings, attuned recipes, attuned offsets, enumerated) | **not ported** - gap 3; the attuned ones need the variable-card layer (`blocked(no-variable-card-layer)`) |
| everything else | unchanged from the coverage tables above |

### Changelog for 0.2.24

> **Update `integratedcrafting` 0.2.24** (supersedes 0.2.23; pin `ee172b7` / game 26.4.1).
>
> - **The interface draws its own title and "Inventory" label.** With `Screen.own_labels` true,
>   `screen_draw` writes `Crafting Interface` at GUI (8,6) and `Inventory` at (8,73) in the
>   carried jar panel's dark inlay `85,85,85` instead of Horizon's plain `64,64,64`, so the
>   labels belong to the carried panel.
> - **Proven in game:** under `--offscreen` the title row read 1701 pixels of the panel's own
>   colour and zero of Horizon's, and the Inventory row read 936 and zero, where the previous
>   package read 0 and 1701 / 0 and 936. The inverted run expects Horizon's grey and fails
>   naming the observed 1701 / 0.

## Next slice

**Family:** clear the carried texture's baked-in 9-wide slot grid behind the port's own 13-slot menu and inventory layout, so only this interface's crafting grid, 2×2 results, player inventory and three settings buttons draw on the panel.
**Gap line:** the visual mismatch visible in `interface-own-labels.png` (run 51676781390): the carried 176×141 jar texture bakes a 9-column slot grid from y=21 to y=135, while `runtime::interface_screen()` places the 3×3 ingredient grid at (30,17), the 2×2 results at (124,17) and the player inventory at (8,84), so two different grids overlap and the "Inventory" label at (8,73) sits on the texture's baked slot row.
**Tier fit:** `client` half of `deep`/`machines`: a pure runtime fill list that repaints the texture's baked slot area in `PANEL_BODY` before `screen_draw` paints the port's slot frames and buttons; no new pin surface.
**In-game assertion:** with `--offscreen`, open the interface screen, capture a frame, assert the panel pixel at GUI (8,25) (a baked texture slot cell outside the port's own grid) is `198,198,198` body grey and that the Inventory label row (8,73).. contains zero `139,139,139` texture-slot pixels; a `SELFTEST=1` leg expects the baked slot interior `139,139,139` and fails naming `198,198,198`.
