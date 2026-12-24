# Content inventory — Integrated Crafting for Horizon

One flat `.hmod` carries content and code together (`api = "0.2"`, `package_format` 6,
`[native]` at Horizon `c666da0…` + mixins `4b21053b…`, game 26.3). Every id below is in the
`integratedcrafting` namespace, and the package's `horizon-mod.toml` is the only identity.

## Registries

| Kind | Id | What it is |
|---|---|---|
| Block | `integratedcrafting:part_interface_crafting` | The Crafting Interface: a part-shaped plate block with a 13-slot block entity (9 ingredient slots, 4 result slots) and a declared `status` state (`idle`/`queued`/`running`/`blocked`) written from the queue at the level tick's end |
| Item | `integratedcrafting:part_interface_crafting` | The block's item, in the creative tab and the self-drop loot table |
| Block entity type | `interface` (declared by the port) | Holds the saved job queue (`jobs`, `next_job`), the blocking mode (`blocking`), the target side (`target`), the priority the next request carries (`next_priority`), the slots (`ic_slots`) and the container mirror (`ic_mirror`) |
| Creative tab | `integratedcrafting:integratedcrafting` | The mod's own tab holding the interface |
| Menu type | `integratedcrafting:interface_menu` | `data/integratedcrafting/horizon/menu/interface_menu.json`: 13 slots, the four results take-only (`results: [9, 10, 11, 12]`), three data slots (0 the blocking mode, 1 on / 0 off; 1 the saved target, 0 the scan and `n` the side at `Side::ALL[n - 1]`; 2 the priority the next request carries); opened by right-clicking the interface |
| Recipe | `integratedcrafting:part_interface_crafting` | 3×3: `I C I / V M W / I C I` — 4 iron ingots (`#c:ingots/iron`), 2 crafting tables, 2 `integrateddynamics:cable`, 1 `integrateddynamics:crystalized_menril_chunk` |
| Loot table | `integratedcrafting:blocks/part_interface_crafting` | Self-drop of the interface; the `block_drops` hook puts the block entity's saved compound (minus the container mirror) on the drop as `minecraft:block_entity_data`, so placement restores the slots and the queue |
| Item tag | `#c:ingots/iron` | Declared by the port (26.3 ships no `c:` tags), values `["minecraft:iron_ingot"]` |

## Assets

| File | What it is |
|---|---|
| `assets/integratedcrafting/blockstates/part_interface_crafting.json` | Multipart: one model for each `status` value (`idle`, `queued`, `running`, `blocked`) |
| `assets/integratedcrafting/models/block/part_interface_crafting.json` | The jar's ten-cube plate geometry |
| `assets/integratedcrafting/models/item/part_interface_crafting.json` | The item model (the block model) |
| `assets/integratedcrafting/textures/part/interface_crafting.png` | The carried texture, byte-identical to the jar's |
| `assets/integratedcrafting/lang/en_us.json` | Display names for the block and the tab |

## Code (native half, `src/`)

| File | What it is |
|---|---|
| `src/lib.rs` | The one `#[mod_api::horizon_mod] impl Hooks` (register, level tick post, world lifecycle, commands) and the interface's `BlockPart` (block interaction, menu, comparator output, the carried drop) / `BlockEntityPart` (tick, screen, screen draw/click, menu button) |
| `src/runtime.rs` | The pure, unit-tested engine: job queue, blocking mode, dependency chain planner, machine steps (feed/cook/take), the machine kinds and their recipe types and speeds, remainder tables, deficits, the container pull plan, the comparator level, the interface status (the block state's value), the menu layout and the three settings buttons (their rings, labels and data-slot codes); no game types |
| `src/support.rs` | The glue: the saved queue/slots/blocking mode, pending priority and machine phases, the container mirror, the crafting, cooking, stonecutting and smithing recipe tables (selected by the machine beside the interface), the bound-container and bound-machine bridge, the comparator mirror, the block state's `status` write, the menu open, screen draw/click and the three settings buttons (blocking, target and priority), the target side (saved, shown in the readout, and scanned by the bridge instead of the adjacency guess), and the `/integratedcrafting` commands (status, request with an optional priority, cancel all or one job by id, feed, blocking, target, priority) |

The network half (a part on an Integrated Dynamics cable, its storage and recipe list) is not
carried: `blocked(no-parent-network-attachment-api)`. The variable-card layer and the
attuned/enumerated variants are not carried: `blocked(no-variable-card-layer)`. One screen (the
crafting interface's) is carried; upstream's other four part screens are gap 3. The
full list is in `notes.md`.
