# Integrated Crafting → Horizon

A Horizon port of **Integrated Crafting 1.8.1** (`CyclopsMC/IntegratedCrafting`,
**MIT**), Minecraft 1.21.1 NeoForge, from the exact ATM10 pack jar.

**The port is the crafting-job engine and its interface block.** A **Crafting
Interface** accepts a request for *N* of an item, resolves it against the game's
own crafting recipes, keeps that recipe for the job's life, holds the ingredients
in its own slots, crafts one recipe at a time, blocks with the reason when it
cannot continue, and reports its queue through `/integratedcrafting status`.

What the slices add up to:

- **the job dependency graph**: a request whose ingredient is itself craftable
  plans that dependency first — one log becomes planks, the planks become four
  sticks — and the acceptance reply names the whole chain (bounded at eight
  steps, a cycle refused with its deficit);
- **crafting remainders**: a consumed item that leaves something behind (a milk
  bucket leaves a bucket) returns to an empty ingredient slot when the craft
  completes;
- **the bound container**: a container beside the interface is reached through
  the pin's `horizon:items` capability at the level tick's end — a request the
  slots cannot pay takes its missing ingredients from it, finished results are
  pushed back into it, and a blocked job refills from it;
- **the bound machine**: a furnace, blast furnace or smoker beside the
  interface runs its own cooking recipe type for it (`minecraft:smelting`,
  `minecraft:blasting`, `minecraft:smoking`) at the machine's own speed (the
  fast machines cook a 200-tick file recipe in 100 ticks) — the interface
  feeds the machine's input face from its own slots, waits that time and takes
  the output into its result slots. A furnace already holding the ingredients
  is only waited for; a request the machine cannot run stays an ordinary
  craft;
- **the stonecutter's recipes**: a stonecutter beside the interface contributes
  its `minecraft:stonecutting` recipes — rule-shaped, one input and a fixed
  result — and the interface runs them in its own slots, naming the recipe in
  the readout. The stonecutter's recipe is checked before the crafting table's,
  as upstream's process override is;
- **the smithing table's recipes**: a smithing table beside the interface
  contributes its `minecraft:smithing` transform recipes — three cells
  (template, base, addition) and the result template's item (a diamond sword
  and a netherite ingot under an upgrade template make a netherite sword) — and
  the interface runs them in its own slots, naming the recipe in the readout.
  The trim form has no fixed result this engine can name and is not carried;
- **the interface's menu and screen**: right-clicking the interface opens its
  container menu (thirteen slots: the nine ingredient cells as a crafting grid,
  the four results as a take-only 2×2), so a click in the menu moves the very
  stacks the engine reads;
- **the blocking mode and its settings button**: the interface's screen carries
  a `Blocking: ON/OFF` button (the menu's data slot 0) that flips the engine's
  saved blocking mode, and `/integratedcrafting blocking <pos> on|off` sets it;
  with blocking on one job runs and the rest queue, with it off every accepted
  job advances each tick;
- **job priorities**: a request may carry a priority (`… <count> priority <n>`),
  the queue is ordered by priority (highest first, then the lowest id), the
  priority is saved with the job and named in the readout, and a later
  higher-priority request takes the slot from the running one, which keeps its
  progress and resumes afterwards;
- **per-job cancel**: `/integratedcrafting cancel <pos> <job>` drops one job
  by its id (upstream's `ICraftingInterface.cancelCraftingJob`), keeping the
  others and releasing the ingredients it reserved, so the next request can
  use them; `cancel <pos>` still drops every unfinished job;
- **the configured target side**: `/integratedcrafting target <pos> <side>`
  saves which neighbour the bound container and the bound machine are reached
  on (upstream's target is the block the part faces; the interface block has
  no facing of its own), the readout names it, and with nothing saved the old
  adjacency scan stands;
- **the target button**: the interface's screen carries a second settings
  button (`Target: auto` or the saved side's name, the menu's data slot 1)
  that advances the saved target through the game's six sides and back to the
  adjacency scan, so the setting the command writes is visible and changeable
  where upstream's part screen has its side control;
- **the priority button**: the screen's third settings button
  (`Next priority: n`, the menu's data slot 2) sets the priority the next
  request carries - two clicks queue the next job at priority 2 - and the
  request spends it, so the one after it is plain again;
- **the comparator output**: a comparator beside the interface reads a level for
  its queue (`analog_output`): 8 for one unfinished job and one more for every
  job behind it (a blocked job is unfinished too), capped at 15, and 0 when the
  queue is empty. The interface mirrors the level at the level tick's end and
  wakes the comparators beside it with an `OutputSignal` update when the level
  changes without a block-state change;
- **the block state**: the interface block declares a `status` property
  (`idle`/`queued`/`running`/`blocked`) that the level tick's end writes from the
  engine, so `data get block` (or an observer) reads what the readout names:
  `running` while a job crafts, `idle` once the queue is empty;
- **the interface's own drop**: a broken interface carries its thirteen slots,
  its saved queue and its settings on its item as vanilla's
  `minecraft:block_entity_data`, and placing that item back restores them - the
  way a chest keeps its contents. The container mirror is not carried: it
  describes the container the broken block had, and the placed block's is a new
  empty one.

The network half is the recorded gap: upstream the interface is a part on an
Integrated Dynamics cable that pulls its ingredients from the network's storage
and inserts them into a bound machine. This pin has **no cross-mod API**, so a
part cannot join the parent's network — see `notes.md`,
`blocked(no-parent-network-attachment-api)`. What remains is the mod's job
engine, run standalone over the interface's own container.

What is not here: the variable-card layer, the other four part screens, the
attuned and enumerated variants, the crafting writer's aspects, distributed
jobs, fluids and energy, and the terminals integration.

## The package

One flat `.hmod` (Horizon mod API 0.2), content and code together:

```text
integratedcrafting.hmod
  horizon-mod.toml   the manifest and the only identity
  Cargo.toml         horizon-mod-api from .horizon/sdk/ (fetched, never shipped)
  src/lib.rs         the one #[mod_api::horizon_mod] impl Hooks + the interface's Part
  src/runtime.rs     the pure job engine, chain planner, machine steps, layout and their tests
  src/support.rs     the glue: the saved queue, the slots, the recipe table, the
                     bound-container/machine bridge, the menu and screen, the commands
  assets/integratedcrafting/   the interface's blockstate, models, texture, lang
  data/integratedcrafting/     the block, menu, creative tab, loot table and recipe
  LICENSE, LICENSE-NOTICE.md
```

## Commands

| Command | What it does |
|---|---|
| `/integratedcrafting status <x> <y> <z>` | the readout: queue, the running job's step, craft and progress, the blocked reason |
| `/integratedcrafting request <x> <y> <z> <item> <count>` | resolve the item's recipe (and its dependencies) and queue a job (refused, with the deficit, when the slots cannot pay) |
| `/integratedcrafting request <x> <y> <z> <item> <count> priority <n>` | the same request at a priority: the queue runs the highest first |
| `/integratedcrafting cancel <x> <y> <z>` | drop every unfinished job; the ingredients stay in the slots |
| `/integratedcrafting cancel <x> <y> <z> <job>` | drop one job by its id, keeping the others and releasing what it reserved |
| `/integratedcrafting feed <x> <y> <z> <item> <count>` | move items from your own inventory into the ingredient slots, as a hopper above the interface does (you must be within 6 blocks; nothing is created) |
| `/integratedcrafting blocking <x> <y> <z> <on\|off>` | set the blocking mode the screen's settings button also toggles (you must be within 6 blocks) |
| `/integratedcrafting target <x> <y> <z> <side>` | save the side (`down`, `up`, `north`, `south`, `west`, `east`) the bound container and the bound machine are reached on; the readout names it (you must be within 6 blocks) |
| `/integratedcrafting priority <x> <y> <z> <n>` | set the priority (0..9) the next request carries, the setting the screen's third button advances (you must be within 6 blocks) |

Hoppers are the ordinary route: a hopper above fills the nine ingredient slots,
hoppers below and beside take the four result slots. Right-clicking the
interface opens its menu, the screen's `Blocking: ON/OFF` button toggles the
blocking mode, its `Target: …` button advances the saved side, its
`Next priority: …` button sets the priority the next request carries, the panel
is drawn from the carried jar GUI texture with its own title and "Inventory"
label, and the neighbour on the saved target side (or, with nothing saved, the
first horizontal one) is the bound container or machine.

## Building, checking and running

The slice pipeline is hosted: `ports/tools/gh-slice.sh` prepares
`test/github-actions-<mod>` in the author repository and runs the ladder and the
in-game scenario there (see `ports/_shared/github-actions-pipeline.md`). The
package itself is built with the launcher's `cargo horizon-mod`:

```sh
rm -f Cargo.lock
cargo horizon-mod build
cargo horizon-mod check integratedcrafting.hmod
cargo horizon-mod fits integratedcrafting.hmod --build ee172b7
```

The in-game scenario is `tools/e2e.sh` (phases A–AO; `SELFTEST=1` inverts this
slice's own-title/label assertion, `SELFTEST=guitexture` the carried panel's, `SELFTEST=drop` the interface drop's,
`SELFTEST=status` the block state's,
`SELFTEST=comparator` the comparator's,
`SELFTEST=targetbutton` the settings screen's target
button, `SELFTEST=target` the configured target side,
`SELFTEST=cancel|priority|smithing|stonecutting|blast|machine|blocking|craft|dependency|remainders|bound|menu`
the earlier ones). It proves, in a real world, the interface's placement and
state, jobs A–F, the dependency chain, the loot table (with an unknown-table
differential), the cake's remainders, the bound container, the menu and screen,
the blocking mode and its button, the target button (a saved west side advanced
to east by one click, and a second click clearing it back to the scan), the bound
machine (a charged furnace waited
for and taken, then fed through its input face) and its second recipe type (a
charged blast furnace running `minecraft:blasting`, the readout naming 100
ticks, never the furnace's 200), the stonecutter's rule-shaped recipe (two
stone fed, one brick in the chest, the readout naming the stonecutting recipe),
the smithing table's transform, priorities, per-job cancel, the configured
target side (a west chest supplying a planks job while the furnace east is
hidden from a cooking request), the comparator (a comparator beside the
interface feeding a wire: the wire carries a non-zero power while a job runs and
0 after it finished), the block state (the interface's `status` property
reads `running` while a job crafts and `idle` after it finished), and the
interface's own drop (a loaded interface broken in survival drops its item
carrying `minecraft:block_entity_data`, and placing it back restores the slots
it held), and the priority button (two clicks queue the next request at
priority 2, and the request after it carries none) — and, in a game with the
parent port installed
(`PARENT_ITEMS=1`), the package's own carried recipe, crafted through the
interface. The evidence and the ladder are in `notes.md` and `VALIDATION.md`.

The jar is evidence at
`ports/_shared/licence-cache/integratedcrafting-1.21.1-neoforge-1.8.1.jar`
(SHA-256 in `LICENSE-NOTICE.md`).

**Local-only** until the maintainer approves publishing (ARCHITECTURE.md §8).
