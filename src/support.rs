// Game-side glue for Integrated Crafting slice 1.
//
// The interface is one block with one block entity: the block entity's saved compound
// holds the job queue, and its declared item container holds the ingredients and the
// results. Every tick rebuilds the pure engine from the compound, advances it once,
// and writes it back; a tick that changes nothing answers `Unchanged`, so an idle
// interface does not dirty its chunk.
//
// The engine never touches the game: this module resolves a request's recipe once, at
// submission (upstream keeps a running job's recipe even when the recipe changes, so a
// job stores its own resolved ingredient cells), converts the block entity's item
// stacks into the engine's counting model and back, and prints the readout.
//
// Unlike upstream, the ingredients are not pulled from an Integrated Dynamics network
// (no cross-mod API exists at this pin): they come from this block's own input slots,
// and the results stay in its output slots. `notes.md` records that gap by name.
use mod_api::{
    AnalogOutputEvent, BlockDropsEvent, BlockEntityEvent, BlockEntityTickEvent,
    BlockEntityTickReply, BlockState, Command, CommandArgumentValue, CommandInvocation,
    CommandSource, Compound, Direction, ENTITY_ITEMS, Flow, HasAnalogOutputEvent, Host,
    HostBlockStates, HostTransaction, ITEMS, Identifier, InteractionResult, ItemKey, ItemResource,
    ItemStack, LevelHost, LevelRef, MenuButtonEvent, ModContainer, NeighbourUpdate,
    PlacementSource, PlayerRef, RegisterCommandsEvent, RunModCommandEvent, Screen,
    ScreenClickEvent, ScreenDrawEvent, ScreenEvent, ServerHost, StateForPlacementEvent, Tag, Text,
    Transaction, UseItemOnEvent, UseWithoutItemEvent,
};

use crate::INTERFACE;
use crate::runtime::{
    Blocked, DEFAULT_OUTPUT_LIMIT, Engine, INPUT_SLOTS, Job, JobState, MENU_SLOTS, MIRROR_KEY,
    Machine, MachineAction, MachineKind, MachinePhase, Missing, OUTPUT_SLOTS, PANEL_SPRITE,
    PANEL_TEXTURE, REACH_BLOCKS, Recipe, Refusal, Request, SETTINGS_BLOCKING_BUTTON,
    SETTINGS_BUTTON, SETTINGS_PRIORITY, SETTINGS_PRIORITY_BUTTON, SETTINGS_TARGET,
    SETTINGS_TARGET_BUTTON, SLOT_FRAME, Side, Sink, Stack, Step, Storage, blocking_label,
    carried_key, facing_from_look, facing_side, ingredients_held, machine_feed, merge_container,
    panel_fills, priority_label, pull_plan, scan_order, screen_labels, settings_button,
    slot_frames, smithing_output, target_code, target_cycle, target_from_code, target_label,
    within_reach,
};

/// Every slot of the interface's container.
pub(crate) const SLOTS: usize = MENU_SLOTS;

/// The interface's menu, as the content declares it
/// (`data/integratedcrafting/horizon/menu/interface_menu.json`): the thirteen slots of
/// its container, of which the four results are take-only.
pub(crate) const MENU: &str = "integratedcrafting:interface_menu";

/// The block entity's saved key for the job list.
const JOBS_TAG: &str = "jobs";
/// The block entity's saved key for the next job's id.
const NEXT_TAG: &str = "next_job";
/// The block entity's saved key for the blocking mode: 1 runs one job at a time
/// (upstream's default), 0 lets every accepted job advance.
const BLOCKING_TAG: &str = "blocking";
/// The block entity's saved key for the target side: the neighbour the bound container
/// and the bound machine are reached on, as a side name. Absent, the bridge scans.
const TARGET_TAG: &str = "target";
/// The block entity's saved key for the priority the next request carries: set by the
/// settings screen's button, spent by the request that takes it. Absent reads 0.
const NEXT_PRIORITY_TAG: &str = "next_priority";
/// The interface block's state property naming the queue's state, declared in
/// `data/integratedcrafting/horizon/block/part_interface_crafting.json` with the four
/// values [`Engine::status`] names.
const STATUS_PROPERTY: &str = "status";
/// The interface block's horizontal facing state property, declared in
/// `data/integratedcrafting/horizon/block/part_interface_crafting.json`: the side the
/// block faces, which the container turns with (`Registrar::block_container_facing`)
/// and which the
/// bridge reaches its neighbour on when no target is saved.
pub(crate) const FACING_PROPERTY: &str = "facing";
/// The block entity's saved key for its 13 slots (the one place a command and the tick agree).
/// Not `items`: that name is the block entity's own container storage, and a payload carrying it
/// does not come back through `replace_data`.
const ITEMS_TAG: &str = "ic_slots";

/// The block entity type the interface's saved data belongs to, as
/// `declare_block_entity_type("interface", …)` names it: the mod's id and `interface`.
/// A `minecraft:block_entity_data` payload loads only into the type it names.
const INTERFACE_TYPE_ID: &str = "integratedcrafting:interface";

/// `minecraft:block_entity_data`: the vanilla component a placed block item's block entity
/// is loaded from (`BlockItem.updateCustomBlockEntityTag`).
const BLOCK_ENTITY_DATA: &str = "minecraft:block_entity_data";

/// The interface item, resolved in `register`: the global `block_drops` hook has no game
/// host, so the one drop it may write to cannot be named from inside it.
static INTERFACE_ITEM: std::sync::OnceLock<ItemKey> = std::sync::OnceLock::new();

/// Interfaces whose block entity ticked this tick, queued for the level tick's end
/// ([`on_level_tick_post`]): the moment the block entity is back in the world and a
/// neighbouring container can be reached through the pin's `horizon:items` capability.
///
/// Keyed by the dimension's id and the position, so an interface of another level that
/// happens to share coordinates is not served by this level's pass.
static QUEUED: std::sync::Mutex<Vec<(&'static str, [i32; 3])>> = std::sync::Mutex::new(Vec::new());

/// The item handler of a neighbouring block, as the pin's `horizon:items` capability answers it.
type Items = mod_api::Capability<dyn mod_api::ResourceHandler<ItemResource>>;

/// A comparator level per interface: the dimension's id and the position.
type ComparatorLevels = std::collections::HashMap<(String, [i32; 3]), i32>;

/// The comparator level each interface last published, keyed by the dimension's id and the
/// position.
///
/// The `analog_output` hook is a block hook: it gets a read-only [`LevelHost`], the state and
/// the position, and cannot reach the block entity that holds the queue ([`LevelHost`] reads a
/// block entity only through an existing [`mod_api::BlockEntityRef`], and only a `Host` can
/// resolve one from a position). The level tick's end already reads every interface's engine,
/// so it mirrors [`Engine::comparator_level`] here and wakes the comparators beside it with a
/// [`NeighbourUpdate::OutputSignal`] update when the level changes - a signal that changes
/// without a state change.
static COMPARATOR: std::sync::LazyLock<std::sync::Mutex<ComparatorLevels>> =
    std::sync::LazyLock::new(|| std::sync::Mutex::new(std::collections::HashMap::new()));

/// Drop every mirrored level: a world opened or closed, so the positions belong to it.
pub(crate) fn clear_comparator_levels() {
    COMPARATOR
        .lock()
        .expect("the comparator mirror lock is never poisoned: nothing panics holding it")
        .clear();
}

/// The level a comparator reads at `pos` in `dimension`, or 0 for an interface that has not
/// ticked there yet. A comparator level is a redstone strength, so it is clamped.
fn comparator_at(dimension: &str, pos: [i32; 3]) -> i32 {
    COMPARATOR
        .lock()
        .expect("the comparator mirror lock is never poisoned: nothing panics holding it")
        .get(&(dimension.to_owned(), pos))
        .copied()
        .unwrap_or(0)
        .clamp(0, 15)
}

/// Mirror an interface's level; answers whether it changed (the caller wakes the comparators
/// only then).
fn record_comparator_level(dimension: &str, pos: [i32; 3], level: i32) -> bool {
    let level = level.clamp(0, 15);
    let previous = COMPARATOR
        .lock()
        .expect("the comparator mirror lock is never poisoned: nothing panics holding it")
        .insert((dimension.to_owned(), pos), level);
    previous != Some(level)
}

/// Drop this level's mirrored entries whose interface did not tick: a removed interface must
/// not leave a comparator reading its old queue.
fn prune_comparator_levels(dimension: &str, positions: &[[i32; 3]]) {
    COMPARATOR
        .lock()
        .expect("the comparator mirror lock is never poisoned: nothing panics holding it")
        .retain(|(at, pos), _| at != dimension || positions.contains(pos));
}

/// Whether `state` is the interface's own state.
fn is_interface(level: &dyn LevelHost, state: mod_api::BlockState) -> bool {
    level.state_block(state) == Some(INTERFACE)
}

/// `BlockBehaviour.hasAnalogOutputSignal`: comparators read the interface.
pub(crate) fn on_has_analog_output(level: &dyn LevelHost, event: &mut HasAnalogOutputEvent) {
    if is_interface(level, event.state) {
        event.output = true;
    }
}

/// `BlockBehaviour.getAnalogOutputSignal`: the level the interface's queue mirrors.
pub(crate) fn on_analog_output(level: &dyn LevelHost, event: &mut AnalogOutputEvent) {
    if !is_interface(level, event.state) {
        return;
    }
    event.output = comparator_at(
        event.dimension.key().id(),
        [event.pos.x, event.pos.y, event.pos.z],
    );
}

/// A placed interface gets a block entity for its job queue
/// (`EntityBlock.newBlockEntity`).
pub(crate) fn on_block_entity(event: &mut BlockEntityEvent<'_>) -> Option<Compound> {
    (event.block == INTERFACE).then(Compound::new)
}

/// `Block.getStateForPlacement`: a placed interface takes the horizontal side the
/// placing player looks at as its `facing`, so the bridge's default bound side
/// follows the placement instead of staying north.
///
/// The pin's `state_for_placement` Part hook is asked with vanilla's placement
/// context, whose source is the placer: a player's yaw names the looked side in the
/// game's own sectors. A dispenser's directional placement has no look, so it keeps
/// the declared default.
pub(crate) fn on_state_for_placement(
    level: &dyn LevelHost,
    event: &mut StateForPlacementEvent<'_>,
) -> Option<Option<BlockState>> {
    if !is_interface(level, event.state) {
        return None;
    }
    let PlacementSource::Player { yaw, .. } = event.context.source else {
        return None;
    };
    let facing = facing_from_look(yaw)?;
    let state = level.state_with_property(event.state, FACING_PROPERTY, facing.name())?;
    Some(Some(state))
}

/// Remember the interface's item key for [`on_block_drops`].
pub(crate) fn remember_interface_item(item: ItemKey) {
    let _ = INTERFACE_ITEM.set(item);
}

/// The `minecraft:block_entity_data` payload a broken interface's item carries: its saved
/// compound, tagged with the block entity type it belongs to, minus the container mirror
/// (the placed block's container is a new one; see [`carried_key`]).
fn carried_data(saved: &Compound) -> Compound {
    let mut payload = Compound::new();
    for (key, value) in saved {
        if carried_key(key.to_string_lossy().as_ref()) {
            payload.insert(key.clone(), value.clone());
        }
    }
    put(&mut payload, "id", Tag::String(INTERFACE_TYPE_ID.into()));
    payload
}

/// The component patch that puts `saved` on a dropped interface's item, as vanilla's
/// `minecraft:block_entity_data`.
fn entity_patch(saved: &Compound) -> Compound {
    let mut patch = Compound::new();
    put(
        &mut patch,
        BLOCK_ENTITY_DATA,
        Tag::Compound(carried_data(saved)),
    );
    patch
}

/// `BlockDropsEvent` (`Hooks::block_drops`): a broken interface's own item carries what it
/// held - its slots and its queue - as vanilla's `minecraft:block_entity_data`, so placing the
/// item restores them the way a chest's contents come back. The campaign row "Loot cannot
/// carry a mod block entity" records this route (`rftoolsutility` 0.2.1 proved it in game).
///
/// The event's block entity handle is stale once it ends, so the saved data is read from the
/// level host now; the drop's stack is the only thing written.
pub(crate) fn on_block_drops(level: &dyn LevelHost, event: &mut BlockDropsEvent<'_>) {
    if level.state_block(event.state) != Some(INTERFACE) {
        return;
    }
    let Some(entity) = event.block_entity else {
        return;
    };
    let Some(saved) = level.block_entity_data(entity) else {
        return;
    };
    let Some(item) = INTERFACE_ITEM.get() else {
        return;
    };
    let patch = entity_patch(&saved);
    for drop in event.drops.iter_mut() {
        if drop.stack.item() == *item {
            let _ = drop.stack.apply_components(&patch);
        }
    }
}

/// The interface's item slots: hoppers above it fill the ingredient slots, hoppers
/// below and beside it take the results, and every face sees the whole container.
///
/// The order is the engine's: slots `0..INPUT_SLOTS` are the ingredients, the rest the
/// results.
pub(crate) fn interface_container() -> ModContainer {
    let all: Vec<usize> = (0..SLOTS).collect();
    let inputs: Vec<usize> = (0..INPUT_SLOTS).collect();
    let outputs: Vec<usize> = (INPUT_SLOTS..SLOTS).collect();
    ModContainer {
        slots: SLOTS,
        // `Direction` order: down, up, north, south, west, east.
        faces: [
            outputs.clone(),
            inputs.clone(),
            all.clone(),
            all.clone(),
            all.clone(),
            all,
        ],
        inputs,
        outputs,
        menu: Some(MENU.to_owned()),
    }
}

/// A right-click on the interface opens its menu: the screen's slots and the block's
/// container are the same thirteen slots, so a click in the menu moves the very items
/// the engine reads.
///
/// Sneaking lets the held item act instead, as it does on a chest: a block held over
/// the interface is placed rather than the menu opened.
pub(crate) fn on_use_item_on(
    host: &mut dyn ServerHost,
    event: &mut UseItemOnEvent<'_>,
) -> Option<InteractionResult> {
    let click = event.click;
    let sneaking = host
        .player(click.player)
        .and_then(|player| player.entity().is_shift_key_down(&*host))
        .unwrap_or(false);
    if sneaking {
        return None;
    }
    open_interface_menu(host, click.player, click.pos, click.dimension.key().id())
}

/// The same for an empty hand (`BlockBehaviour.useWithoutItem`, which a hand with no
/// item reaches).
pub(crate) fn on_use_without_item(
    host: &mut dyn ServerHost,
    event: &mut UseWithoutItemEvent<'_>,
) -> Option<InteractionResult> {
    let click = event.click;
    open_interface_menu(host, click.player, click.pos, click.dimension.key().id())
}

/// Open the interface's menu for the player who clicked it, when the block at `pos` is
/// the interface. `None` leaves the click to the template (nothing else of ours runs it).
fn open_interface_menu(
    host: &mut dyn ServerHost,
    player_uuid: u128,
    pos: [i32; 3],
    dimension: &str,
) -> Option<InteractionResult> {
    let level = host.level(dimension)?;
    let name = level.block(&*host, pos).map(|key| key.id(&*host))?;
    if name != INTERFACE {
        return None;
    }
    let entity = host.block_entity(level, pos)?;
    let player: PlayerRef = host.player(player_uuid)?;
    match player.open_menu(host, entity) {
        Ok(true) => Some(InteractionResult::Success),
        _ => None,
    }
}

/// The interface's screen: the thirteen slots of its menu, at the places the runtime's
/// own layout gives them, on the carried GUI texture panel with the player inventory below.
pub(crate) fn on_screen(event: &mut ScreenEvent<'_>) -> Option<Screen> {
    if event.block != INTERFACE {
        return None;
    }
    let layout = crate::runtime::interface_screen();
    Some(Screen {
        width: layout.width,
        height: layout.height,
        // The runtime's layout is pure pixel geometry; the SDK's screen takes the slot
        // positions directly (empty-slot icons live in `ScreenExtras`, which this menu
        // does not use).
        slots: layout.slots,
        inventory_x: layout.inventory_x,
        inventory_y: layout.inventory_y,
        // The carried jar texture is the background and the port draws its own title
        // and "Inventory" label; `on_screen_draw` draws them all.
        own_background: true,
        own_labels: true,
        ..Screen::default()
    })
}

/// The interface's screen: the carried GUI texture as its panel, its thirteen slots'
/// frames, the title and "Inventory" label in the panel's own colour, and the three
/// settings buttons over it, from the blocking mode at the menu's data slot 0, the
/// target side at slot 1 and the pending priority at slot 2.
pub(crate) fn on_screen_draw(event: &mut ScreenDrawEvent<'_>) {
    if event.block != INTERFACE {
        return;
    }
    let blocking = event.data.first().copied().unwrap_or(1) != 0;
    let target = target_from_code(event.data.get(1).copied().unwrap_or(0));
    let priority = event.data.get(2).copied().unwrap_or(0);
    let [ox, oy] = event.origin;
    {
        let draw = &mut *event.draw;
        let [x, y, w, h] = PANEL_TEXTURE;
        // The carried jar panel (176 wide, its top rows above the bottom frame), then
        // the fills that continue its body and frame down to the port's taller screen,
        // then the frames of every slot the menu and the player inventory show.
        let _ = draw.sprite(PANEL_SPRITE, [x, y, w, h], [ox + x, oy + y, w, h], None);
        for fill in panel_fills() {
            let [fx, fy, fw, fh] = fill.rect;
            draw.fill([ox + fx, oy + fy, fw, fh], fill.argb);
        }
        for [sx, sy] in slot_frames() {
            for frame in SLOT_FRAME {
                let [fx, fy, fw, fh] = frame.rect;
                draw.fill([ox + sx + fx, oy + sy + fy, fw, fh], frame.argb);
            }
        }
    }
    let buttons = [
        (SETTINGS_BUTTON, blocking_label(blocking).to_owned()),
        (SETTINGS_TARGET, target_label(target)),
        (SETTINGS_PRIORITY, priority_label(priority)),
    ];
    for ([x, y, w, h], label) in buttons {
        let draw = &mut *event.draw;
        // The vanilla button face: a dark frame, the grey face, the label.
        draw.fill([ox + x, oy + y, w, h], 0xFF37_3737);
        draw.fill([ox + x + 1.0, oy + y + 1.0, w - 2.0, h - 2.0], 0xFF8B_8B8B);
        draw.fill([ox + x + 2.0, oy + y + 2.0, w - 4.0, h - 4.0], 0xFFC6_C6C6);
        draw.text(&label, [ox + x + 4.0, oy + y + 4.0], 0xFF40_4040, false);
    }
    // With `own_labels` true Horizon leaves out the title and the "Inventory" label;
    // draw them in the carried panel's own colour where its plain body expects them.
    for label in screen_labels() {
        event.draw.text(
            label.text,
            [ox + label.at[0], oy + label.at[1]],
            label.argb,
            false,
        );
    }
}

/// A press on a settings button names its menu button id; Horizon sends it to the
/// server, where [`on_menu_button`] applies it.
pub(crate) fn on_screen_click(event: &mut ScreenClickEvent<'_>) -> Option<i32> {
    if event.block != INTERFACE {
        return None;
    }
    settings_button(event.at)
}

/// The server's answer to a menu button: the blocking button flips the blocking mode in
/// the interface's saved compound, the target button advances the saved target side and the
/// priority button advances the priority the next request carries. The next tick reads it
/// and the next data-slot sync redraws the labels.
pub(crate) fn on_menu_button(event: &mut MenuButtonEvent<'_>) {
    let id = event.context.id;
    if id != SETTINGS_BLOCKING_BUTTON
        && id != SETTINGS_TARGET_BUTTON
        && id != SETTINGS_PRIORITY_BUTTON
    {
        return;
    }
    let mut data = std::mem::take(&mut event.entity.nbt);
    if id == SETTINGS_BLOCKING_BUTTON {
        set_saved_blocking(&mut data, None);
    } else if id == SETTINGS_TARGET_BUTTON {
        cycle_saved_target(&mut data);
    } else {
        cycle_saved_priority(&mut data);
    }
    event.entity.nbt = data;
}

/// A registration the game refused is a mod bug, not a runtime condition.
pub(crate) fn warn_refused(error: impl std::fmt::Display) {
    eprintln!(
        "Integrated Crafting: the interface's block entity part was refused: {error} -- the interface will not run a job"
    );
}

/// One server tick: fold in what a hopper changed, advance the queue, and save the slots back.
///
/// The 13 slots live in the block entity's **saved compound** (`ic_slots`, `ic_mirror`), because
/// that is the one place a command and the tick agree on. Measured in game: a command's
/// `BlockEntityRef::set_item_slot` write never reached the tick's `event.entity.items`, so a feed
/// was wiped on the next tick, and a command's `replace_data` *inside* a transaction was rolled
/// back by it. The tick mirrors the saved slots into the container the hoppers reach and folds a
/// hopper's change back with [`merge_container`] — for the ingredient **and** the result slots,
/// and against the state the interface itself last wrote (the mirror), so a hopper that drains a
/// result is not handed the same stack again every tick.
pub(crate) fn on_block_entity_tick(
    host: &mut dyn ServerHost,
    event: &mut BlockEntityTickEvent<'_>,
) {
    queue_interface(host, event.pos);
    let saved = read_storage(&event.entity.nbt);
    let mirror = read_mirror(&event.entity.nbt);
    let container = storage_of(host, &event.entity.items);
    let merged_inputs = merge_container(&saved.inputs, &mirror.inputs, &container.inputs);
    let merged_outputs = merge_container(&saved.outputs, &mirror.outputs, &container.outputs);
    let mut storage = Storage::new(merged_inputs, merged_outputs);
    let mut engine = read_engine(&Tag::Compound(event.entity.nbt.clone()));
    let events = engine.tick(&mut storage);
    // The container's copy is refreshed from the saved slots whether or not a craft ran, so a
    // hopper never reads a copy the interface no longer believes.
    let container_before = event.entity.items.clone();
    let items = items_of(host, &storage, &container_before);
    let items_changed = items != container_before;
    let mut data = event.entity.nbt.clone();
    save_engine(&mut data, &engine);
    let written: Vec<Option<Stack>> = storage
        .inputs
        .iter()
        .chain(storage.outputs.iter())
        .cloned()
        .collect();
    write_items(&mut data, &storage.inputs, &storage.outputs, &written);
    let data_changed = data != event.entity.nbt;
    if events.is_empty() && !items_changed && !data_changed {
        // A waiting job whose ingredients and slots have not changed yet.
        *event.reply = BlockEntityTickReply::Unchanged;
        return;
    }
    if items_changed {
        event.entity.items = items;
    }
    if data_changed {
        event.entity.nbt = data;
    }
}

/// Record that the interface at `pos` ticked, for this level's tick-end pass.
///
/// The block entity's own tick cannot reach a neighbour: [`BlockEntityTickEvent`] carries
/// no level (measured at this pin, `generated/mod_api_generated.rs`: `reply`, `pos`,
/// `entity` only), and a block entity is out of the world during its own tick anyway. The
/// level's `level_tick_post` is the first moment with both the level and the entity.
fn queue_interface(host: &dyn Host, pos: [i32; 3]) {
    let entry = (host.dimension(), pos);
    let mut queued = QUEUED
        .lock()
        .expect("the interface queue lock is never poisoned: nothing panics holding it");
    if !queued.contains(&entry) {
        queued.push(entry);
    }
}

/// Take this level's queued positions out of the queue.
fn take_queued(dimension: &'static str) -> Vec<[i32; 3]> {
    let mut queued = QUEUED
        .lock()
        .expect("the interface queue lock is never poisoned: nothing panics holding it");
    let mine: Vec<[i32; 3]> = queued
        .iter()
        .filter(|(at, _)| *at == dimension)
        .map(|(_, pos)| *pos)
        .collect();
    queued.retain(|(at, _)| *at != dimension);
    mine
}

/// After a level tick: for every interface that ticked in this level, reach the container
/// beside it and exchange items with it.
///
/// This is the first half of the bound machine: the interface's results leave through the
/// pin's `horizon:items` capability into the neighbour, and a job that blocked on missing
/// ingredients fetches exactly those from it. The interface's own saved slots are not
/// written here: moving items through its container makes the next block entity tick's
/// mirror comparison fold the change into them (the same path a hopper takes).
pub(crate) fn on_level_tick_post(host: &mut dyn ServerHost, level: LevelRef) {
    let dimension = host.dimension();
    let positions = take_queued(dimension);
    // An interface that no longer ticks (broken, unloaded) must not leave its old level
    // beside a comparator: only the positions served this tick keep an entry.
    prune_comparator_levels(dimension, &positions);
    for pos in positions {
        bridge_once(host, level, pos);
    }
}

/// One interface's exchange with its bound container or machine: run the machine step
/// the engine asks for, push finished results out, then fetch what a blocked job lacks.
fn bridge_once(host: &mut dyn ServerHost, level: LevelRef, pos: [i32; 3]) {
    let entity = interface_at(&*host, level, pos);
    let Some(entity) = entity else {
        // Nothing is there any more: drop any level the mirror still holds for it.
        record_comparator_level(host.dimension(), pos, 0);
        return;
    };
    let mut data = entity.data(&*host).unwrap_or_default();
    let mut engine = read_engine(&Tag::Compound(data.clone()));
    // The comparator mirror: `analog_output` cannot reach this block entity, so the
    // level is published here and the comparators beside it are told to re-read it.
    if record_comparator_level(host.dimension(), pos, engine.comparator_level())
        && let Some(state) = level.block_state(&*host, pos)
    {
        let _ = level.update_neighbors(host, pos, state, NeighbourUpdate::OutputSignal);
    }
    // The settings buttons read the blocking mode and the target side from the menu's
    // data slots; menu data is transient (a menu open or a load starts it empty), so it
    // is refreshed here whenever it differs. `set_data_slots` broadcasts only a real
    // change.
    let wanted = menu_data(&engine);
    if entity
        .data_slots(&*host)
        .is_none_or(|slots| slots.as_slice() != wanted.as_slice())
    {
        let _ = entity.set_data_slots(host, wanted);
    }
    let mut engine_changed = false;
    let reach = Reach {
        target: engine.target(),
        facing: interface_facing(&*host, level, pos),
    };
    if let Some((machine, _)) = machine_beside(&*host, level, pos, reach)
        && let Some(action) = engine.machine_action()
    {
        engine_changed = run_machine(host, level, machine, action, &mut engine, &mut data);
    }
    let deficits = engine.deficits();
    let results: Vec<(u32, ItemStack)> = (INPUT_SLOTS..SLOTS)
        .filter_map(|index| {
            entity
                .item_slot(&*host, index as u32)
                .ok()
                .flatten()
                .filter(|stack| stack.count() > 0)
                .map(|stack| (index as u32, stack))
        })
        .collect();
    let bound = if results.is_empty() && deficits.is_empty() {
        None
    } else {
        bound_container(host, level, pos, reach)
    };
    if let Some((_side, bound)) = bound {
        for (index, stack) in results {
            push_one(host, &bound, entity, index, &stack);
        }
        if !deficits.is_empty() {
            pull_deficits(host, &bound, entity, &deficits);
        }
    }
    if engine_changed {
        save_engine(&mut data, &engine);
        let _ = entity.replace_data(host, data);
    }
    // The block's `status` property names what the queue is doing, so a `data get
    // block` (or an observer) reads what the readout says. The write is idempotent -
    // the host answers false for the value the state already has - so it runs every
    // tick and needs no mirror of its own.
    let _ = host.set_block_property(pos, STATUS_PROPERTY, engine.status().name());
}

/// Run the action the engine asked of the interface's machine step. Answers whether the
/// engine changed and must be saved.
///
/// The interface's own slots are written into the saved compound (`ic_slots`), never into
/// the container directly: the next block entity tick mirrors a saved change into the
/// container, and the mirror comparison keeps it. Measured: a `set_item_slot` written from
/// this tick-end bridge did not survive to the next tick (run 49936008788: the collected
/// ingot left the furnace and appeared nowhere).
fn run_machine(
    host: &mut dyn ServerHost,
    level: LevelRef,
    machine: [i32; 3],
    action: MachineAction,
    engine: &mut Engine,
    data: &mut Compound,
) -> bool {
    match action {
        MachineAction::Feed { job, step } => {
            feed_machine(host, level, machine, job, step, engine, data)
        }
        MachineAction::Collect { job, step } => {
            collect_machine(host, level, machine, job, step, engine, data)
        }
    }
}

/// Move a machine step's ingredients from the interface's saved slots into the machine's
/// input face, then tell the engine it may cook. A machine already holding the recipe (a
/// pre-charged furnace, or a leftover from the previous craft) is only marked fed.
fn feed_machine(
    host: &mut dyn ServerHost,
    level: LevelRef,
    machine: [i32; 3],
    job: u32,
    step: usize,
    engine: &mut Engine,
    data: &mut Compound,
) -> bool {
    let Some(recipe) = engine
        .jobs()
        .iter()
        .find(|entry| entry.id == job)
        .and_then(|entry| entry.steps.get(step))
        .map(|entry| entry.recipe.clone())
    else {
        return false;
    };
    let Some(input) = level.capability(&mut *host, &ITEMS, machine, Some(Direction::Up)) else {
        return false;
    };
    if ingredients_held(&contents(host, &input), &recipe.ingredients) {
        return engine.machine_fed(job, step);
    }
    let saved = read_storage(data);
    let Ok(moves) = machine_feed(&recipe, &saved.inputs) else {
        return false;
    };
    let mut after = saved.inputs.clone();
    let moved = host
        .transaction(|host, tx| -> Result<bool, ()> {
            let mut any = false;
            for (slot, stack) in &moves {
                let Some(key) = item_key(host, &stack.item) else {
                    continue;
                };
                let Some(package) = ItemStack::new(key, stack.count) else {
                    continue;
                };
                let resource = ItemResource::of(&package);
                let inserted = input.insert_any(host, tx, &resource, stack.count);
                if inserted == 0 {
                    continue;
                }
                any = true;
                let slot = &mut after[*slot];
                let left = slot.as_ref().map(|held| held.count).unwrap_or(0) - inserted;
                *slot = (left > 0).then(|| Stack::new(stack.item.clone(), left));
            }
            Ok(any)
        })
        .unwrap_or(false);
    if !moved {
        return false;
    }
    write_slots(data, &after, &saved.outputs);
    engine.machine_fed(job, step)
}

/// Take a machine step's output from the machine's output face into the interface's saved
/// result slots, then tell the engine the craft finished. The machine loses the output
/// only when the whole craft comes out.
fn collect_machine(
    host: &mut dyn ServerHost,
    level: LevelRef,
    machine: [i32; 3],
    job: u32,
    step: usize,
    engine: &mut Engine,
    data: &mut Compound,
) -> bool {
    let Some((output, count, limit)) = engine
        .jobs()
        .iter()
        .find(|entry| entry.id == job)
        .and_then(|entry| entry.steps.get(step))
        .map(|entry| {
            (
                entry.recipe.output.clone(),
                entry.recipe.output_count,
                entry.limit,
            )
        })
    else {
        return false;
    };
    let Some(output_face) = level.capability(&mut *host, &ITEMS, machine, Some(Direction::Down))
    else {
        return false;
    };
    let saved = read_storage(data);
    let (after, inserted) = plan_insert(&saved.outputs, &output, count, limit);
    if inserted < count {
        // The result slots cannot take the craft yet: wait, the machine keeps its output.
        return false;
    }
    let taken = host
        .transaction(|host, tx| -> Result<u32, ()> {
            let got = extract_item(host, tx, &output_face, &output, count);
            if got < count {
                return Err(());
            }
            Ok(got)
        })
        .unwrap_or(0);
    if taken < count {
        return false;
    }
    write_slots(data, &saved.inputs, &after);
    engine.machine_collected(job, step)
}

/// The one bound container: the neighbour on the saved target side - or, with
/// nothing saved, on the block's faced side - that answers the pin's `horizon:items`
/// capability with slots, and the side it is on.
///
/// Upstream's target is the block the part faces; here the saved side is the player's
/// word for it (`/integratedcrafting target`) and the block's own `facing` property is
/// the default. Only horizontal sides are tried (the up and down faces are the
/// interface's own ingredient and result ports for hoppers), and a machine is not a
/// container here: its items belong to a machine step ([`run_machine`]), and pushing a
/// result into its fuel face would be wrong.
fn bound_container(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    reach: Reach,
) -> Option<(Direction, Items)> {
    for side in reach.sides() {
        let [dx, dy, dz] = side.normal();
        let neighbour = [pos[0] + dx, pos[1] + dy, pos[2] + dz];
        if let Some(block) = level.block(&*host, neighbour) {
            let id = block.id(&*host);
            if id == INTERFACE || is_machine(&id) {
                continue;
            }
        }
        if let Some(handler) =
            level.capability(&mut *host, &ITEMS, neighbour, Some(side.opposite()))
            && handler.size(&mut *host) > 0
        {
            return Some((side, handler));
        }
    }
    None
}

/// The machine on the saved target side - or, with nothing saved, on the block's faced
/// side first - that is one of the machines the interface binds to (a furnace-like
/// cooking machine, a stonecutter or a smithing table), and which of them it is. Its
/// position is returned for the item capability (taken per face: a furnace's top is its
/// input, its sides fuel, its bottom the output) and its kind for the recipe type it runs.
fn machine_beside(
    host: &dyn Host,
    level: LevelRef,
    pos: [i32; 3],
    reach: Reach,
) -> Option<([i32; 3], MachineKind)> {
    for side in reach.sides() {
        let [dx, dy, dz] = side.normal();
        let neighbour = [pos[0] + dx, pos[1] + dy, pos[2] + dz];
        if let Some(block) = level.block(host, neighbour)
            && let Some(kind) = MachineKind::from_id(&block.id(host))
        {
            return Some((neighbour, kind));
        }
    }
    None
}

/// Whether a block id is a machine the interface binds to: a furnace-like
/// cooking machine (input on top, fuel on the sides, output below, vanilla's
/// `AbstractFurnaceBlock` item handler), a stonecutter or a smithing table
/// (whose recipes the interface runs itself).
fn is_machine(id: &str) -> bool {
    MachineKind::from_id(id).is_some()
}

/// A container's contents by item id, every slot's amount summed.
fn contents(host: &mut dyn ServerHost, handler: &Items) -> Vec<(String, u32)> {
    let mut held: Vec<(String, u32)> = Vec::new();
    for index in 0..handler.size(host) {
        let Some(resource) = handler.resource(host, index) else {
            continue;
        };
        let id = resource.item().id(&*host);
        let amount = handler.amount(host, index);
        if amount == 0 {
            continue;
        }
        match held.iter_mut().find(|(item, _)| *item == id) {
            Some((_, count)) => *count = count.saturating_add(amount),
            None => held.push((id, amount)),
        }
    }
    held
}

/// What the machine beside the interface holds, by item id: the contents of its input
/// face (a furnace's top is its input). Empty when the face exposes nothing.
fn machine_contents(
    host: &mut dyn ServerHost,
    level: LevelRef,
    machine: [i32; 3],
) -> Vec<(String, u32)> {
    let Some(handler) = level.capability(&mut *host, &ITEMS, machine, Some(Direction::Up)) else {
        return Vec::new();
    };
    contents(host, &handler)
}

/// Take up to `amount` of `item` out of a container, slot by slot, in `tx`: how much came out.
///
/// Each slot's own [`ItemResource`] is used for its extraction, so a stack with components is
/// moved as exactly what it is.
fn extract_item(
    host: &mut dyn ServerHost,
    tx: &Transaction,
    handler: &Items,
    item: &str,
    amount: u32,
) -> u32 {
    let mut taken = 0;
    for index in 0..handler.size(host) {
        if taken == amount {
            break;
        }
        let Some(resource) = handler.resource(host, index) else {
            continue;
        };
        if resource.item().id(&*host) != item {
            continue;
        }
        taken += handler.extract(host, tx, index, &resource, amount - taken);
    }
    taken
}

/// Move one of the interface's result stacks into the bound container, taking it out of the
/// interface's own container in the same transaction: a failure can never leave an item in both
/// places, and a partial insert keeps the rest in the interface.
fn push_one(
    host: &mut dyn ServerHost,
    bound: &Items,
    entity: mod_api::BlockEntityRef,
    index: u32,
    stack: &ItemStack,
) {
    let resource = ItemResource::of(stack);
    let _ = host.transaction(|host, tx| -> Result<(), ()> {
        let moved = bound.insert_any(host, tx, &resource, stack.count());
        if moved > 0 {
            let left = stack.count() - moved;
            let rest = (left > 0).then(|| {
                let mut rest = stack.clone();
                let _ = rest.set_count(left);
                rest
            });
            entity
                .set_item_slot(host, tx, index, rest)
                .map_err(|_| ())?;
        }
        Ok(())
    });
}

/// Fetch what blocked jobs lack from the bound container into the interface's ingredient
/// slots, in the same transaction as the writes to those slots.
fn pull_deficits(
    host: &mut dyn ServerHost,
    bound: &Items,
    entity: mod_api::BlockEntityRef,
    deficits: &[Missing],
) {
    let available = contents(host, bound);
    let plan = pull_plan(deficits, &available);
    for (item, amount) in plan {
        let Some(key) = item_key(host, &item) else {
            continue;
        };
        let limit = host.max_stack_size(key).unwrap_or(DEFAULT_OUTPUT_LIMIT);
        let inputs = container_inputs(host, entity);
        let (_, wanted) = plan_insert(&inputs, &item, amount, limit);
        if wanted == 0 {
            continue;
        }
        let _ = host.transaction(|host, tx| -> Result<(), ()> {
            let got = extract_item(host, tx, bound, &item, wanted);
            if got == 0 {
                return Ok(());
            }
            let (after, inserted) = plan_insert(&inputs, &item, got, limit);
            debug_assert_eq!(inserted, got, "the insert was planned against these slots");
            for (slot, entry) in after.iter().enumerate() {
                if *entry == inputs[slot] {
                    continue;
                }
                let stack = match entry {
                    Some(entry) => {
                        let Some(key) = item_key(host, &entry.item) else {
                            return Err(());
                        };
                        Some(ItemStack::new(key, entry.count).ok_or(())?)
                    }
                    None => None,
                };
                entity
                    .set_item_slot(host, tx, slot as u32, stack)
                    .map_err(|_| ())?;
            }
            Ok(())
        });
    }
}

/// The interface's ingredient slots as its container holds them.
fn container_inputs(
    host: &mut dyn ServerHost,
    entity: mod_api::BlockEntityRef,
) -> Vec<Option<Stack>> {
    (0..INPUT_SLOTS)
        .map(|index| {
            entity
                .item_slot(&*host, index as u32)
                .ok()
                .flatten()
                .map(|stack| Stack::new(stack.item().id(&*host), stack.count()))
        })
        .collect()
}

/// An item id's key in this game.
fn item_key(host: &dyn Host, item: &str) -> Option<mod_api::ItemKey> {
    host.item_key(&Identifier::parse_namespaced(item)?)
}

/// Read the queue out of a block entity's saved compound; an interface nobody has
/// used yet holds an empty compound and gives an empty queue. A save from before the
/// blocking mode existed runs one job at a time, upstream's default.
fn read_engine(data: &Tag) -> Engine {
    let jobs: Vec<Job> = match data.get(JOBS_TAG) {
        Some(Tag::List(jobs)) => jobs.iter().filter_map(read_job).collect(),
        _ => Vec::new(),
    };
    let next = int(data, NEXT_TAG)
        .unwrap_or(1)
        .clamp(1, i64::from(i32::MAX)) as u32;
    let mut engine = Engine::from_parts(jobs, next);
    engine.set_blocking(int(data, BLOCKING_TAG).unwrap_or(1) != 0);
    engine.set_target(
        string(data, TARGET_TAG)
            .as_deref()
            .and_then(Side::from_name),
    );
    engine.set_next_priority(
        int(data, NEXT_PRIORITY_TAG)
            .unwrap_or(0)
            .clamp(0, i64::from(i32::MAX)) as i32,
    );
    engine
}

/// One job from its saved compound; `None` for anything malformed (a job this build
/// cannot read is dropped rather than trusted with the slots).
///
/// The chain is saved as its `steps`; a compound written by 0.2.1 has the single recipe's
/// `cells` at the top level instead, and is read as a one-step job so an upgrade keeps the
/// jobs an interface was already running.
fn read_job(tag: &Tag) -> Option<Job> {
    let steps = match tag.get("steps") {
        Some(Tag::List(steps)) => {
            let steps: Vec<Step> = steps.iter().map(read_step).collect::<Option<Vec<_>>>()?;
            if steps.is_empty() {
                return None;
            }
            steps
        }
        _ => vec![read_legacy_step(tag)?],
    };
    let recipe = steps.last()?.recipe.clone();
    let blocked = match string(tag, "blocked").as_deref() {
        Some("output-full") => Some(Blocked::OutputFull),
        Some("input-full") => Some(Blocked::InputFull),
        Some("missing") => Some(Blocked::MissingIngredients(read_missing(tag))),
        _ => None,
    };
    Some(Job {
        id: count(tag, "id")?,
        priority: int(tag, "priority")
            .unwrap_or(0)
            .clamp(i64::from(i32::MIN), i64::from(i32::MAX)) as i32,
        recipe,
        output_limit: count(tag, "limit")?.max(1),
        requested: count(tag, "requested")?,
        produced: count(tag, "produced")?,
        steps,
        state: JobState::from_name(&string(tag, "state")?)?,
        blocked,
    })
}

/// One step of a saved chain.
fn read_step(tag: &Tag) -> Option<Step> {
    let mut recipe = Recipe::new(
        string(tag, "recipe")?,
        read_cells(tag)?,
        string(tag, "out")?,
        count(tag, "out_count")?,
    )
    .with_remainders(read_remainders(tag));
    if let Some(ticks) = count(tag, "cook_time") {
        recipe = recipe.with_cooking_time(ticks);
    }
    let machine = match (
        count(tag, "machine_ticks"),
        count(tag, "machine_progress"),
        string(tag, "machine_phase").and_then(|name| MachinePhase::from_name(&name)),
    ) {
        (Some(ticks), Some(progress), Some(phase)) => Some(Machine {
            ticks,
            progress,
            phase,
        }),
        _ => None,
    };
    Some(Step {
        recipe,
        crafts_needed: count(tag, "crafts_needed")?,
        crafts: count(tag, "crafts")?,
        progress: count(tag, "progress")?,
        sink: Sink::from_name(&string(tag, "sink")?)?,
        limit: count(tag, "limit")?.max(1),
        machine,
    })
}

/// What a step's recipe leaves behind, as saved: one compound per consumed item.
/// A malformed entry is dropped, as a malformed job is: the step still runs, it just
/// returns no remainder for that item.
fn read_remainders(tag: &Tag) -> Vec<(String, String, u32)> {
    let Some(Tag::List(entries)) = tag.get("remainders") else {
        return Vec::new();
    };
    entries
        .iter()
        .filter_map(|entry| {
            let consumed = string(entry, "in")?;
            let left = string(entry, "out")?;
            let count = count(entry, "count")?;
            (count > 0).then_some((consumed, left, count))
        })
        .collect()
}

/// A one-step job as 0.2.1 saved it: the recipe and its progress at the top level of the job.
fn read_legacy_step(tag: &Tag) -> Option<Step> {
    Some(Step {
        recipe: Recipe::new(
            string(tag, "recipe")?,
            read_cells(tag)?,
            string(tag, "out")?,
            count(tag, "out_count")?,
        ),
        crafts_needed: count(tag, "crafts_needed")?,
        crafts: count(tag, "crafts")?,
        progress: count(tag, "progress")?,
        sink: Sink::Results,
        limit: count(tag, "limit")?.max(1),
        machine: None,
    })
}

/// A recipe's ingredient cells as saved: a list of lists of item ids. Empty, or a cell that
/// names no item, is not a recipe this engine can run.
fn read_cells(tag: &Tag) -> Option<Vec<Vec<String>>> {
    let Tag::List(cells) = tag.get("cells")? else {
        return None;
    };
    let cells: Vec<Vec<String>> = cells
        .iter()
        .map(|cell| match cell {
            Tag::List(ids) => Some(ids.iter().filter_map(string_of).collect::<Vec<String>>()),
            _ => None,
        })
        .collect::<Option<Vec<Vec<String>>>>()?;
    (!cells.is_empty() && cells.iter().all(|cell| !cell.is_empty())).then_some(cells)
}

/// The saved missing ingredients of a blocked job.
fn read_missing(tag: &Tag) -> Vec<Missing> {
    let Some(Tag::List(missing)) = tag.get("missing") else {
        return Vec::new();
    };
    missing
        .iter()
        .filter_map(|one| {
            let candidates = match one.get("candidates") {
                Some(Tag::List(ids)) => ids.iter().filter_map(string_of).collect(),
                _ => return None,
            };
            Some(Missing {
                candidates,
                needed: count(one, "needed").unwrap_or(0),
                have: count(one, "have").unwrap_or(0),
            })
        })
        .collect()
}

/// Write the queue into the block entity's saved compound, leaving every other key alone: a
/// payload that replaced the whole compound would drop the interface's slots, which live beside
/// the queue (measured in game: the request after a feed wiped the items).
fn save_engine(data: &mut Compound, engine: &Engine) {
    put(
        data,
        JOBS_TAG,
        Tag::List(engine.jobs().iter().map(write_job).collect()),
    );
    put(data, NEXT_TAG, Tag::Int(engine.next_id() as i32));
    put(
        data,
        BLOCKING_TAG,
        Tag::Int(if engine.blocking() { 1 } else { 0 }),
    );
    if let Some(side) = engine.target() {
        put(data, TARGET_TAG, Tag::String(side.name().into()));
    } else {
        remove(data, TARGET_TAG);
    }
    if engine.next_priority() == 0 {
        remove(data, NEXT_PRIORITY_TAG);
    } else {
        put(data, NEXT_PRIORITY_TAG, Tag::Int(engine.next_priority()));
    }
}

/// The menu data slots: the blocking mode at slot 0, the target side's code at slot 1 and
/// the priority the next request carries at slot 2.
fn menu_data(engine: &Engine) -> Vec<i32> {
    let blocking = if engine.blocking() { 1 } else { 0 };
    vec![
        blocking,
        target_code(engine.target()),
        engine.next_priority(),
    ]
}

/// Set the blocking mode in a block entity's saved compound: `Some(mode)` from the command,
/// `None` flips what is saved (the settings button). The mode before the change is returned.
fn set_saved_blocking(data: &mut Compound, blocking: Option<bool>) -> bool {
    let mut engine = read_engine(&Tag::Compound(data.clone()));
    let before = engine.blocking();
    engine.set_blocking(blocking.unwrap_or(!before));
    save_engine(data, &engine);
    before
}

/// Set the target side in a block entity's saved compound; the side before the change is
/// returned. Like the blocking mode, the setting lives beside the queue.
fn set_saved_target(data: &mut Compound, target: Option<Side>) -> Option<Side> {
    let mut engine = read_engine(&Tag::Compound(data.clone()));
    let before = engine.set_target(target);
    save_engine(data, &engine);
    before
}

/// Advance the saved target side to the next one in the button's ring (the last side
/// clears back to the adjacency scan); the new target is returned.
fn cycle_saved_target(data: &mut Compound) -> Option<Side> {
    let mut engine = read_engine(&Tag::Compound(data.clone()));
    let next = target_cycle(engine.target());
    engine.set_target(next);
    save_engine(data, &engine);
    next
}

/// Set the priority the next request carries in a block entity's saved compound; the
/// priority before the change is returned.
fn set_saved_priority(data: &mut Compound, priority: i32) -> i32 {
    let mut engine = read_engine(&Tag::Compound(data.clone()));
    let before = engine.set_next_priority(priority);
    save_engine(data, &engine);
    before
}

/// Advance the pending priority to the next value of the button's ring; the new priority
/// is returned.
fn cycle_saved_priority(data: &mut Compound) -> i32 {
    let mut engine = read_engine(&Tag::Compound(data.clone()));
    let next = engine.cycle_next_priority();
    save_engine(data, &engine);
    next
}

/// The game's direction for a saved side.
fn direction_of(side: Side) -> Direction {
    match side {
        Side::Down => Direction::Down,
        Side::Up => Direction::Up,
        Side::North => Direction::North,
        Side::South => Direction::South,
        Side::West => Direction::West,
        Side::East => Direction::East,
    }
}

/// The side the interface block faces, from its `facing` state property: the default
/// the bridge reaches its neighbour on when no target is saved. `None` when the state
/// cannot be read or the property is absent or not a horizontal direction.
///
/// `LevelRef::block_state` takes a `Host` and the property is read through the
/// host's block-state metadata service: the level-tick event hands out no
/// `LevelHost` of its own.
fn interface_facing(host: &dyn Host, level: LevelRef, pos: [i32; 3]) -> Option<Side> {
    let state = level.block_state(host, pos)?;
    let states = host.block_states();
    let facing = state.property(&states, FACING_PROPERTY).ok().flatten();
    facing_side(facing)
}

/// Where a bridge may reach a neighbour: the player's saved target side, and the
/// block's own facing (the default side when nothing is saved).
#[derive(Clone, Copy, Debug, Default)]
struct Reach {
    target: Option<Side>,
    facing: Option<Side>,
}

impl Reach {
    /// The side to try, in order: the saved target alone, else the faced side first
    /// and the remaining horizontal sides in the game's order (the old adjacency
    /// fallback, which has always been the first horizontal neighbour that answers).
    fn sides(self) -> Vec<Direction> {
        scan_order(self.target, self.facing)
            .into_iter()
            .map(direction_of)
            .collect()
    }
}

/// One job as the block entity saves it.
fn write_job(job: &Job) -> Tag {
    let mut data = Compound::new();
    data.insert("id".into(), Tag::Int(job.id as i32));
    data.insert("priority".into(), Tag::Int(job.priority));
    data.insert("recipe".into(), Tag::String(job.recipe.id.as_str().into()));
    data.insert("out".into(), Tag::String(job.recipe.output.as_str().into()));
    data.insert("out_count".into(), Tag::Int(job.recipe.output_count as i32));
    data.insert("limit".into(), Tag::Int(job.output_limit as i32));
    data.insert("requested".into(), Tag::Int(job.requested as i32));
    data.insert("produced".into(), Tag::Int(job.produced as i32));
    data.insert("state".into(), Tag::String(job.state.name().into()));
    data.insert(
        "steps".into(),
        Tag::List(job.steps.iter().map(write_step).collect()),
    );
    match &job.blocked {
        Some(Blocked::OutputFull) => {
            data.insert("blocked".into(), Tag::String("output-full".into()));
        }
        Some(Blocked::InputFull) => {
            data.insert("blocked".into(), Tag::String("input-full".into()));
        }
        Some(Blocked::MissingIngredients(missing)) => {
            data.insert("blocked".into(), Tag::String("missing".into()));
            let entries = missing
                .iter()
                .map(|one| {
                    let mut entry = Compound::new();
                    let ids = one
                        .candidates
                        .iter()
                        .map(|id| Tag::String(id.as_str().into()))
                        .collect();
                    entry.insert("candidates".into(), Tag::List(ids));
                    entry.insert("needed".into(), Tag::Int(one.needed as i32));
                    entry.insert("have".into(), Tag::Int(one.have as i32));
                    Tag::Compound(entry)
                })
                .collect();
            data.insert("missing".into(), Tag::List(entries));
        }
        None => {}
    }
    Tag::Compound(data)
}

/// One step of a job's chain as the block entity saves it.
fn write_step(step: &Step) -> Tag {
    let mut data = Compound::new();
    data.insert("recipe".into(), Tag::String(step.recipe.id.as_str().into()));
    data.insert(
        "out".into(),
        Tag::String(step.recipe.output.as_str().into()),
    );
    data.insert(
        "out_count".into(),
        Tag::Int(step.recipe.output_count as i32),
    );
    data.insert("limit".into(), Tag::Int(step.limit as i32));
    data.insert("crafts_needed".into(), Tag::Int(step.crafts_needed as i32));
    data.insert("crafts".into(), Tag::Int(step.crafts as i32));
    data.insert("progress".into(), Tag::Int(step.progress as i32));
    data.insert("sink".into(), Tag::String(step.sink.name().into()));
    let cells = step
        .recipe
        .ingredients
        .iter()
        .map(|cell| {
            Tag::List(
                cell.iter()
                    .map(|id| Tag::String(id.as_str().into()))
                    .collect(),
            )
        })
        .collect();
    data.insert("cells".into(), Tag::List(cells));
    let remainders = step
        .recipe
        .remainders
        .iter()
        .map(|(consumed, left, count)| {
            let mut entry = Compound::new();
            put(&mut entry, "in", Tag::String(consumed.as_str().into()));
            put(&mut entry, "out", Tag::String(left.as_str().into()));
            put(&mut entry, "count", Tag::Int(*count as i32));
            Tag::Compound(entry)
        })
        .collect();
    data.insert("remainders".into(), Tag::List(remainders));
    if let Some(ticks) = step.recipe.cooking_time {
        data.insert("cook_time".into(), Tag::Int(ticks as i32));
    }
    if let Some(machine) = &step.machine {
        data.insert("machine_ticks".into(), Tag::Int(machine.ticks as i32));
        data.insert("machine_progress".into(), Tag::Int(machine.progress as i32));
        data.insert(
            "machine_phase".into(),
            Tag::String(machine.phase.name().into()),
        );
    }
    Tag::Compound(data)
}

/// A `String` tag's text.
fn string_of(tag: &Tag) -> Option<String> {
    match tag {
        Tag::String(text) => Some(text.to_string_lossy()),
        _ => None,
    }
}

/// A text field of a compound.
fn string(tag: &Tag, key: &str) -> Option<String> {
    tag.get(key).and_then(string_of)
}

/// An integer field of a compound, as an unsigned count.
fn count(tag: &Tag, key: &str) -> Option<u32> {
    let value = int(tag, key)?;
    u32::try_from(value).ok()
}

/// An integer field of a compound.
fn int(tag: &Tag, key: &str) -> Option<i64> {
    match tag.get(key) {
        Some(Tag::Int(value)) => Some(i64::from(*value)),
        Some(Tag::Long(value)) => Some(*value),
        Some(Tag::Short(value)) => Some(i64::from(*value)),
        Some(Tag::Byte(value)) => Some(i64::from(*value)),
        _ => None,
    }
}

/// The interface's slots as the engine's counting model: the first
/// [`INPUT_SLOTS`] are the ingredients, the rest the results.
fn storage_of(host: &dyn Host, items: &[Option<ItemStack>]) -> Storage {
    let model = |slot: &Option<ItemStack>| {
        slot.as_ref()
            .map(|stack| Stack::new(stack.item().id(host), stack.count()))
    };
    let split = INPUT_SLOTS.min(items.len());
    let inputs = items[..split].iter().map(model).collect();
    let outputs = items[split..].iter().map(model).collect();
    Storage::new(inputs, outputs)
}

/// The slots after the engine ran, keeping every stack's components: a stack the
/// engine only counted keeps its own item data and takes the new count.
fn items_of(
    host: &dyn Host,
    storage: &Storage,
    original: &[Option<ItemStack>],
) -> Vec<Option<ItemStack>> {
    let mut items = Vec::with_capacity(SLOTS);
    let model = storage.inputs.iter().chain(storage.outputs.iter());
    for (slot, wanted) in model.enumerate() {
        items.push(rebuild(host, wanted, original.get(slot)));
    }
    items
}

/// One slot's stack: the original stack when the item is the same, else a fresh one.
fn rebuild(
    host: &dyn Host,
    wanted: &Option<Stack>,
    original: Option<&Option<ItemStack>>,
) -> Option<ItemStack> {
    let wanted = wanted.as_ref()?;
    if let Some(Some(original)) = original
        && original.item().id(host) == wanted.item
    {
        let mut stack = original.clone();
        let _ = stack.set_count(wanted.count);
        return Some(stack);
    }
    let key = host.item_key(&Identifier::parse_namespaced(&wanted.item)?)?;
    ItemStack::new(key, wanted.count)
}

/// Declare `/integratedcrafting status|request|cancel|feed`.
pub(crate) fn on_register_commands(
    _host: &mut dyn ServerHost,
    event: &mut RegisterCommandsEvent<'_>,
) {
    event
        .commands
        .push(Command::new("integratedcrafting status <pos:block_pos>"));
    event.commands.push(Command::new(
        "integratedcrafting request <pos:block_pos> <item:item> <count:integer>",
    ));
    // The same request at a priority: the queue runs the highest first (upstream's
    // interfaces are ordered by their saved part priority).
    event.commands.push(Command::new(
        "integratedcrafting request <pos:block_pos> <item:item> <count:integer> priority <priority:integer>",
    ));
    event
        .commands
        .push(Command::new("integratedcrafting cancel <pos:block_pos>"));
    // The same cancel for one job: upstream cancels a crafting job by its id
    // (`ICraftingInterface.cancelCraftingJob`), not only the whole queue.
    event.commands.push(Command::new(
        "integratedcrafting cancel <pos:block_pos> <job:integer>",
    ));
    event.commands.push(Command::new(
        "integratedcrafting feed <pos:block_pos> <item:item> <count:integer>",
    ));
    event.commands.push(Command::new(
        "integratedcrafting blocking <pos:block_pos> <mode:integratedcrafting:mode>",
    ));
    // The priority the next request carries: the setting the screen's third button advances.
    event.commands.push(Command::new(
        "integratedcrafting priority <pos:block_pos> <priority:integer>",
    ));
    // The neighbour the bridge talks to: upstream's target is the block the part faces;
    // the block's facing is the default, and this command saves an explicit side over it.
    event.commands.push(Command::new(
        "integratedcrafting target <pos:block_pos> <side:integratedcrafting:side>",
    ));
}

/// Run `/integratedcrafting status <x> <y> <z>` (the readout), `request <x> <y> <z>
/// <item> <count>` (submit a crafting job), `cancel <x> <y> <z>` (drop every job this
/// interface still holds) or `feed <x> <y> <z> <item> <count>` (put items into the
/// input slots as a hopper above the interface does; the part's own screen is out of
/// this slice).
pub(crate) fn on_run_mod_command(
    host: &mut dyn ServerHost,
    event: &mut RunModCommandEvent<'_>,
) -> Flow {
    let invocation = event.command;
    let mut literals = invocation.literals.iter().map(String::as_str);
    if literals.next() != Some("integratedcrafting") {
        return Flow::Continue;
    }
    let Some(subcommand) = literals.next() else {
        return Flow::Continue;
    };
    let Some(dimension) = invocation.dimension.id(host) else {
        reply(host, "Integrated Crafting: that dimension is not known.");
        return Flow::Cancel;
    };
    let Some(level) = host.level(&dimension) else {
        reply(host, "Integrated Crafting: that dimension is not loaded.");
        return Flow::Cancel;
    };
    let Some(pos) = block_pos(invocation, "pos") else {
        reply(host, "Usage: /integratedcrafting <subcommand> <x> <y> <z>");
        return Flow::Cancel;
    };
    // `status` is a readout of this mod's own block; the three that change an interface act on it
    // as an ordinary interaction does, so a player must be within reach of it. The console, a
    // command block and a function are the server's own hand and act anywhere (and `feed` from
    // one of those has no inventory to take from, so it is refused there for that reason).
    let player = match event.source {
        CommandSource::Player { player, .. } => Some(*player),
        _ => None,
    };
    if matches!(
        subcommand,
        "request" | "cancel" | "feed" | "blocking" | "target" | "priority"
    ) && let Some(player) = player
        && !player
            .entity()
            .position(&*host)
            .is_some_and(|at| within_reach(at, pos, REACH_BLOCKS))
    {
        reply(
            host,
            &format!("Integrated Crafting: stand within {REACH_BLOCKS} blocks of the interface."),
        );
        return Flow::Cancel;
    }
    match subcommand {
        "status" => status(host, level, pos),
        "request" => request(host, level, pos, invocation),
        "cancel" => cancel(host, level, pos, invocation),
        "feed" => feed(host, level, pos, invocation, player),
        "blocking" => blocking(host, level, pos, invocation),
        "target" => target(host, level, pos, invocation),
        "priority" => priority(host, level, pos, invocation),
        _ => reply(
            host,
            "Usage: /integratedcrafting status|request|cancel|feed|blocking|target|priority <x> <y> <z> ...",
        ),
    }
    Flow::Cancel
}

/// `/integratedcrafting status`: the queue's readout, byte for byte the engine's.
fn status(host: &mut dyn ServerHost, level: LevelRef, pos: [i32; 3]) {
    let Some(entity) = interface_at(host, level, pos) else {
        reply(host, "Integrated Crafting: no crafting interface there.");
        return;
    };
    let engine = read_engine(&Tag::Compound(entity.data(&*host).unwrap_or_default()));
    for line in engine.readout(pos) {
        reply(host, &line);
    }
}

/// `/integratedcrafting request`: resolve the item's crafting recipe and queue a job.
fn request(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    invocation: &CommandInvocation,
) {
    let Some(entity) = interface_at(host, level, pos) else {
        reply(host, "Integrated Crafting: no crafting interface there.");
        return;
    };
    let Some(item) = item_arg(invocation, "item") else {
        reply(
            host,
            "Usage: /integratedcrafting request <x> <y> <z> <item> <count> [priority <n>]",
        );
        return;
    };
    let Some(wanted) = count_arg(invocation, "count") else {
        reply(
            host,
            "Integrated Crafting: the count must be a positive number.",
        );
        return;
    };
    // The explicit `priority <n>` of the second usage wins; absent, the request carries
    // the pending priority the settings screen's button set (and spends it).
    let explicit_priority = invocation.argument("priority").is_some();
    let output = item.item().id(&*host);
    let mut data = entity.data(&*host).unwrap_or_default();
    let mut storage = read_storage(&data);
    let mut engine = read_engine(&Tag::Compound(data.clone()));
    let priority = if explicit_priority {
        priority_arg(invocation)
    } else {
        engine.next_priority()
    };
    let request = Request::new(output.clone(), wanted).with_priority(priority);
    let reach = Reach {
        target: engine.target(),
        facing: interface_facing(&*host, level, pos),
    };
    let machine = machine_beside(&*host, level, pos, reach);
    // The machine's own recipes come first: upstream checks a target's process
    // override before the crafting table and returns its result, so with a
    // stonecutter beside it its recipe is the one a request resolves to.
    let mut table = match machine {
        Some((_, kind)) => machine_table(&*host, kind),
        None => Vec::new(),
    };
    table.extend(crafting_table(&*host));
    if Engine::recipe_for(&table, &output).is_none() {
        reply(
            host,
            &format!("Integrated Crafting: no crafting recipe makes {output}"),
        );
        return;
    }
    // Only a cooking machine can already hold a recipe: a stonecutter has no
    // process of its own to wait for.
    let charged = match machine {
        Some((at, kind)) if kind.is_cooking() => machine_contents(host, level, at),
        _ => Vec::new(),
    };
    let limit = host
        .max_stack_size(item.item())
        .unwrap_or(DEFAULT_OUTPUT_LIMIT);
    let mut pulled: Vec<(String, u32)> = Vec::new();
    let accepted = loop {
        let attempt = if machine.is_some() {
            engine.submit_machine(&table, &storage, &request, limit, &charged)
        } else {
            engine.submit(&table, &storage, &request, limit)
        };
        match attempt {
            Ok(id) => break Some(id),
            Err(Refusal::MissingIngredients(missing)) => {
                // The first half of the bound machine: what the request lacks is taken from
                // the container beside the interface, and the request is retried against the
                // larger slots. Nothing is taken when no container answers.
                let moved =
                    pull_from_bound(host, level, pos, reach, &missing, &mut storage, &mut pulled);
                if moved == 0 {
                    reply(
                        host,
                        &format!(
                            "Integrated Crafting: {}",
                            Refusal::MissingIngredients(missing).line(&output)
                        ),
                    );
                    break None;
                }
            }
            Err(refusal) => {
                reply(
                    host,
                    &format!("Integrated Crafting: {}", refusal.line(&output)),
                );
                break None;
            }
        }
    };
    if let Some(id) = accepted {
        // What the job's items leave behind (a milk bucket leaves a bucket) is read
        // once, from the game's item data, and kept with the job as its recipe is:
        // the engine returns it to the slots on each craft.
        engine.resolve_remainders(id, |item| {
            let key = host.item_key(&Identifier::parse_namespaced(item)?)?;
            let stack = ItemStack::new(key, 1)?;
            let left = host.item_crafting_remainder(&stack)?;
            Some(Stack::new(left.item().id(&*host), left.count()))
        });
        // A chain names every step, so the acceptance reply says what the interface is going
        // to make first; a plain request keeps the line it always had.
        let plan = engine
            .jobs()
            .iter()
            .find(|job| job.id == id)
            .filter(|job| job.steps.len() > 1)
            .map(|job| {
                job.steps
                    .iter()
                    .map(|step| format!("{}x {}", step.crafts_needed, step.recipe.id))
                    .collect::<Vec<_>>()
                    .join(", ")
            });
        let line = match plan {
            Some(plan) => format!(
                "Integrated Crafting: job {id} accepted for {wanted} x {output} (crafts: {plan})"
            ),
            None => format!("Integrated Crafting: job {id} accepted for {wanted} x {output}"),
        };
        reply(host, &line);
        write_slots(&mut data, &storage.inputs, &storage.outputs);
        if !explicit_priority {
            // The pending priority is spent by the request that carried it: the next one
            // is plain again. A refused request never reaches this point, so it keeps it.
            engine.take_next_priority();
        }
    }
    save_engine(&mut data, &engine);
    if entity.replace_data(host, data).is_err() {
        // The slots refused the write: every item taken from the bound container goes back,
        // so a failed save never costs items.
        give_back(host, level, pos, reach, &pulled);
        reply(
            host,
            "Integrated Crafting: the interface refused its job data.",
        );
    }
}

/// Take what a refused request lacks out of the interface's bound container, into its saved
/// ingredient slots: how many items moved. Every item taken is recorded in `pulled`, so a
/// failed write can put it back.
///
/// The amount is capped by what the ingredient slots can hold, and the container is charged
/// only for that, so a full grid never loses items.
fn pull_from_bound(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    reach: Reach,
    missing: &[Missing],
    storage: &mut Storage,
    pulled: &mut Vec<(String, u32)>,
) -> u32 {
    let Some((_side, bound)) = bound_container(host, level, pos, reach) else {
        return 0;
    };
    let available = contents(host, &bound);
    let plan = pull_plan(missing, &available);
    let mut moved = 0;
    for (item, amount) in plan {
        let Some(key) = item_key(&*host, &item) else {
            continue;
        };
        let limit = host.max_stack_size(key).unwrap_or(DEFAULT_OUTPUT_LIMIT);
        let (_, wanted) = plan_insert(&storage.inputs, &item, amount, limit);
        if wanted == 0 {
            continue;
        }
        let got = host
            .transaction(|host, tx| Ok::<u32, ()>(extract_item(host, tx, &bound, &item, wanted)))
            .unwrap_or(0);
        if got == 0 {
            continue;
        }
        let (after, inserted) = plan_insert(&storage.inputs, &item, got, limit);
        debug_assert_eq!(inserted, got, "the pull was planned against these slots");
        storage.inputs = after;
        moved += got;
        match pulled.iter_mut().find(|(known, _)| *known == item) {
            Some((_, count)) => *count += got,
            None => pulled.push((item, got)),
        }
    }
    moved
}

/// Put items taken from the bound container back into it, when the interface's write failed.
fn give_back(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    reach: Reach,
    pulled: &[(String, u32)],
) {
    if pulled.is_empty() {
        return;
    }
    let Some((_side, bound)) = bound_container(host, level, pos, reach) else {
        return;
    };
    for (item, amount) in pulled {
        let Some(key) = item_key(&*host, item) else {
            continue;
        };
        let Some(stack) = ItemStack::new(key, *amount) else {
            continue;
        };
        let resource = ItemResource::of(&stack);
        let _ = host
            .transaction(|host, tx| Ok::<u32, ()>(bound.insert_any(host, tx, &resource, *amount)));
    }
}

/// `/integratedcrafting blocking`: set the blocking mode (one job at a time, or every job
/// advancing), the setting the interface's screen button toggles.
fn blocking(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    invocation: &CommandInvocation,
) {
    let Some(entity) = interface_at(host, level, pos) else {
        reply(host, "Integrated Crafting: no crafting interface there.");
        return;
    };
    let mode = match invocation.argument("mode") {
        Some(CommandArgumentValue::Custom { value, .. }) if value == "on" => true,
        Some(CommandArgumentValue::Custom { value, .. }) if value == "off" => false,
        _ => {
            reply(
                host,
                "Usage: /integratedcrafting blocking <x> <y> <z> on|off",
            );
            return;
        }
    };
    let mut data = entity.data(&*host).unwrap_or_default();
    set_saved_blocking(&mut data, Some(mode));
    if entity.replace_data(host, data).is_err() {
        reply(
            host,
            "Integrated Crafting: the interface refused its job data.",
        );
        return;
    }
    reply(
        host,
        &format!(
            "Integrated Crafting: blocking {}",
            if mode { "on" } else { "off" }
        ),
    );
}

/// `/integratedcrafting target`: name the side the bound container and the bound machine
/// are reached on (upstream's target, the block the part faces). The block's own
/// `facing` is the default; this saves the player's explicit side over it.
fn target(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    invocation: &CommandInvocation,
) {
    let Some(entity) = interface_at(host, level, pos) else {
        reply(host, "Integrated Crafting: no crafting interface there.");
        return;
    };
    let Some(side) = target_arg(invocation) else {
        reply(
            host,
            "Usage: /integratedcrafting target <x> <y> <z> down|up|north|south|west|east",
        );
        return;
    };
    let mut data = entity.data(&*host).unwrap_or_default();
    set_saved_target(&mut data, Some(side));
    if entity.replace_data(host, data).is_err() {
        reply(
            host,
            "Integrated Crafting: the interface refused its job data.",
        );
        return;
    }
    reply(
        host,
        &format!("Integrated Crafting: target {}", side.name()),
    );
}

/// `/integratedcrafting priority`: set the priority the next request carries, the setting
/// the interface's screen button advances (0..=9, the button's ring).
fn priority(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    invocation: &CommandInvocation,
) {
    let Some(entity) = interface_at(host, level, pos) else {
        reply(host, "Integrated Crafting: no crafting interface there.");
        return;
    };
    let value = match invocation.argument("priority") {
        Some(CommandArgumentValue::Integer(value)) => *value,
        _ => {
            reply(
                host,
                "Usage: /integratedcrafting priority <x> <y> <z> <priority>",
            );
            return;
        }
    };
    let mut data = entity.data(&*host).unwrap_or_default();
    set_saved_priority(&mut data, value);
    if entity.replace_data(host, data).is_err() {
        reply(
            host,
            "Integrated Crafting: the interface refused its job data.",
        );
        return;
    }
    // Read back what was saved: the engine clamps the value to the button's ring.
    let saved_data = entity.data(&*host).unwrap_or_default();
    let saved = read_engine(&Tag::Compound(saved_data)).next_priority();
    reply(host, &format!("Integrated Crafting: priority {saved}"));
}

/// `/integratedcrafting cancel`: drop every job, or the one job an id names, and report
/// what was dropped.
fn cancel(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    invocation: &CommandInvocation,
) {
    let Some(entity) = interface_at(host, level, pos) else {
        reply(host, "Integrated Crafting: no crafting interface there.");
        return;
    };
    let mut engine = read_engine(&Tag::Compound(entity.data(&*host).unwrap_or_default()));
    let Some(argument) = invocation.argument("job") else {
        let dropped = engine.cancel();
        save(host, entity, &engine);
        reply(
            host,
            &format!("Integrated Crafting: {dropped} job(s) cancelled"),
        );
        return;
    };
    let Some(id) = job_id(argument) else {
        reply(
            host,
            "Integrated Crafting: a job id is a whole number, one or more.",
        );
        return;
    };
    match engine.cancel_job(id) {
        Some(id) => {
            save(host, entity, &engine);
            reply(host, &format!("Integrated Crafting: job {id} cancelled"));
        }
        // Nothing changed, so nothing is saved: the queue is the one that was read.
        None => reply(
            host,
            &format!("Integrated Crafting: no job {id} in the queue"),
        ),
    }
}

/// `/integratedcrafting feed`: move items from the acting player's inventory into the input slots,
/// as a hopper above the interface does — the items are the player's, and nothing is created. The
/// inventory extraction and the slot writes share one transaction, so a slot the game refuses
/// never costs the player an item, and an item that left the inventory always lands in a slot.
fn feed(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    invocation: &CommandInvocation,
    player: Option<PlayerRef>,
) {
    let Some(entity) = interface_at(host, level, pos) else {
        reply(host, "Integrated Crafting: no crafting interface there.");
        return;
    };
    let Some(item) = item_arg(invocation, "item") else {
        reply(
            host,
            "Usage: /integratedcrafting feed <x> <y> <z> <item> <count>",
        );
        return;
    };
    let Some(wanted) = count_arg(invocation, "count") else {
        reply(
            host,
            "Integrated Crafting: the count must be a positive number.",
        );
        return;
    };
    let Some(player) = player else {
        reply(
            host,
            "Integrated Crafting: /feed moves items out of the player's inventory, so it needs a player.",
        );
        return;
    };
    let key = item.item();
    let resource = ItemResource::of(item);
    let data = entity.data(&*host).unwrap_or_default();
    let saved = read_storage(&data);
    let (id, limit) = {
        let read: &dyn Host = &*host;
        (
            key.id(read),
            read.max_stack_size(key).unwrap_or(DEFAULT_OUTPUT_LIMIT),
        )
    };
    let model = saved.inputs.clone();
    let Some(source) = player.entity().capability(host, &ENTITY_ITEMS, ()) else {
        reply(
            host,
            "Integrated Crafting: that player's inventory is not reachable.",
        );
        return;
    };
    let mut available = 0u32;
    for index in 0..source.size(host) {
        if source
            .resource(host, index)
            .is_some_and(|held| held.item() == key)
        {
            available += source.amount(host, index);
        }
    }
    if available == 0 {
        reply(
            host,
            &format!("Integrated Crafting: the player holds no {id} to feed."),
        );
        return;
    }
    // The player's own items are the cost: never more than they hold.
    let wanted = wanted.min(available);
    let (planned, inserted) = plan_insert(&model, &id, wanted, limit);
    if inserted == 0 {
        reply(
            host,
            "Integrated Crafting: the input slots refused the items.",
        );
        return;
    }
    let mut after = data.clone();
    // The feed changes the saved slots only. The mirror stays what the interface last wrote into
    // the container, so the next tick sees that container as unchanged and keeps the fed items.
    write_slots(&mut after, &planned, &saved.outputs);
    // The player is charged first, then the slots are written: a `replace_data` that followed a
    // transaction on the same block entity was rolled back by it at this pin (measured in game),
    // and charging first means a refused write hands the items back instead of duplicating them.
    let taken = host
        .transaction(|host, tx| {
            let mut taken = 0;
            for index in 0..source.size(host) {
                if taken == inserted {
                    break;
                }
                let Some(held) = source.resource(host, index) else {
                    continue;
                };
                if held.item() != key {
                    continue;
                }
                taken += source.extract(host, tx, index, &resource, inserted - taken);
            }
            // Not enough in the inventory: nothing moves and nothing is created.
            Ok::<u32, ()>(taken)
        })
        .unwrap_or(0);
    if taken != inserted {
        let _ = host.transaction(|host, tx| {
            let mut left = taken;
            for index in 0..source.size(host) {
                if left == 0 {
                    break;
                }
                if source
                    .resource(host, index)
                    .is_some_and(|held| held.item() == key)
                {
                    left -= source.insert(host, tx, index, &resource, left);
                }
            }
            Ok::<(), ()>(())
        });
        reply(
            host,
            "Integrated Crafting: the player does not hold that many.",
        );
        return;
    }
    let written = entity.replace_data(host, after).is_ok();
    if !written {
        // Hand the items back: the slots refused the write, so nothing may be kept.
        let _ = host.transaction(|host, tx| {
            let mut left = inserted;
            for index in 0..source.size(host) {
                if left == 0 {
                    break;
                }
                if source
                    .resource(host, index)
                    .is_some_and(|held| held.item() == key)
                {
                    left -= source.insert(host, tx, index, &resource, left);
                }
            }
            Ok::<(), ()>(())
        });
    }
    let outcome = written.then_some(()).ok_or(());
    match outcome {
        Ok(()) => reply(
            host,
            &format!("Integrated Crafting: inserted {inserted} of {wanted}"),
        ),
        Err(_) => reply(
            host,
            "Integrated Crafting: the interface refused the items.",
        ),
    }
}

/// The interface's 13 slots as its saved compound holds them: the first [`INPUT_SLOTS`] are the
/// ingredients, the rest the results.
fn read_storage(data: &Compound) -> Storage {
    split_slots(read_slots(data, ITEMS_TAG))
}

/// What the interface last wrote into its container, in the same layout.
fn read_mirror(data: &Compound) -> Storage {
    split_slots(read_slots(data, MIRROR_KEY))
}

/// `SLOTS` saved slots split into the engine's ingredient and result lists.
fn split_slots(all: Vec<Option<Stack>>) -> Storage {
    let mut inputs: Vec<Option<Stack>> = all.iter().take(INPUT_SLOTS).cloned().collect();
    inputs.resize(INPUT_SLOTS, None);
    let mut outputs: Vec<Option<Stack>> = all
        .into_iter()
        .skip(INPUT_SLOTS)
        .take(OUTPUT_SLOTS)
        .collect();
    outputs.resize(OUTPUT_SLOTS, None);
    Storage::new(inputs, outputs)
}

/// One slot list of a saved compound, `SLOTS` entries long: a list of compounds, each holding
/// `item` and `count`; an empty slot is a compound without them. A shorter or longer list is
/// padded or cut, so a damaged save behaves as empty slots rather than shifting the grid.
fn read_slots(data: &Compound, key: &str) -> Vec<Option<Stack>> {
    let mut slots: Vec<Option<Stack>> = Vec::with_capacity(SLOTS);
    if let Some(Tag::List(list)) = field(data, key) {
        for entry in list.iter() {
            slots.push(match entry {
                Tag::Compound(fields) => field_string(fields, "item")
                    .zip(field_count(fields, "count"))
                    .filter(|(_, count)| *count > 0)
                    .map(|(item, count)| Stack::new(item, count)),
                _ => None,
            });
        }
    }
    slots.resize(SLOTS, None);
    slots.truncate(SLOTS);
    slots
}

/// A compound's field, by name. The key type is UTF-16 and the API does not export it, so a key
/// is taken from `Tag::String`'s own payload (the same conversion a mod's NBT string uses, with no
/// name needed) — the shape moderndynamics' save code uses.
fn field<'a>(data: &'a Compound, name: &str) -> Option<&'a Tag> {
    let Tag::String(key) = Tag::String(name.into()) else {
        return None;
    };
    data.get(&key)
}

/// Insert `value` into a compound under `name`.
fn put(data: &mut Compound, name: &str, value: Tag) {
    if let Tag::String(key) = Tag::String(name.into()) {
        data.insert(key, value);
    }
}

/// Drop a field of a compound, by the same key conversion [`put`] writes with.
fn remove(data: &mut Compound, name: &str) {
    if let Tag::String(key) = Tag::String(name.into()) {
        data.remove(&key);
    }
}

/// A text field of a nested compound.
fn field_string(fields: &Compound, key: &str) -> Option<String> {
    string_of(field(fields, key)?)
}

/// An unsigned integer field of a nested compound.
fn field_count(fields: &Compound, key: &str) -> Option<u32> {
    match field(fields, key) {
        Some(Tag::Int(value)) => u32::try_from(*value).ok(),
        Some(Tag::Long(value)) => u32::try_from(*value).ok(),
        _ => None,
    }
}

/// Write the interface's slots into its saved compound, and the mirror of the state they were
/// written to.
///
/// The mirror is **what the interface last wrote into its container**, not what the container
/// happened to show before the write. A hopper that takes a result then differs from the mirror and
/// wins, so the saved slots lose the item; a mirror holding the pre-write state instead re-inserts
/// the same stack every tick and a hopper under the interface duplicates the job's output (measured
/// in game: an eight-plank job left twelve planks in the chest, and a one-interface craft left four
/// interfaces — fixed in 0.2.2, pinned by the exact chest counts in `tools/e2e.sh` phases B, G, I).
fn write_items(
    data: &mut Compound,
    inputs: &[Option<Stack>],
    outputs: &[Option<Stack>],
    written: &[Option<Stack>],
) {
    write_slots(data, inputs, outputs);
    let mirror: Vec<Tag> = written.iter().map(slot_tag).collect();
    put(data, MIRROR_KEY, Tag::List(mirror));
}

/// Write only the interface's slots, leaving the container mirror as it stands: what a command
/// that changes the saved slots (a feed) does, because it does not touch the container itself.
fn write_slots(data: &mut Compound, inputs: &[Option<Stack>], outputs: &[Option<Stack>]) {
    let slots: Vec<Tag> = inputs.iter().chain(outputs.iter()).map(slot_tag).collect();
    put(data, ITEMS_TAG, Tag::List(slots));
}

/// One slot as its saved compound: `item` and `count`, or an empty compound.
fn slot_tag(slot: &Option<Stack>) -> Tag {
    let Some(stack) = slot else {
        return Tag::Compound(Compound::new());
    };
    let mut fields = Compound::new();
    put(&mut fields, "item", Tag::String(stack.item.as_str().into()));
    put(&mut fields, "count", Tag::Int(stack.count as i32));
    Tag::Compound(fields)
}

/// Every `minecraft:crafting` recipe the game has, with each ingredient cell as its item ids.
///
/// The engine needs the whole table, not just the requested output's recipes: an ingredient cell
/// can name any item of a tag, and any of those may itself be craftable, so the dependency planner
/// asks this table for a recipe of a cell's candidate. It is built once per request (a command,
/// never a tick). A recipe's cells are deduplicated and sorted so the saved job and its readout do
/// not depend on a set's iteration order. `Ingredient::item_keys` is the exact,
/// component-independent membership; a custom predicate it cannot enumerate falls back to the
/// ingredient's display order, which a job then matches by item id alone.
fn crafting_table(host: &dyn Host) -> Vec<Recipe> {
    let mut table = Vec::new();
    for recipe in host.recipes_of_type("minecraft:crafting").iter() {
        let Some(result) = recipe.results.first() else {
            continue;
        };
        let Some(cells) = recipe_cells(host, &recipe.ingredients) else {
            continue;
        };
        table.push(Recipe::new(
            recipe.id.clone(),
            cells,
            result.item().id(host),
            result.count(),
        ));
    }
    table
}

/// The cooking recipes `machine` runs, as the engine's table: the same cells as
/// [`crafting_table`], with the cooking time the machine takes for them so a machine
/// step can run and time it.
///
/// The recipe type is the machine's own (`minecraft:smelting` for a furnace,
/// `minecraft:blasting` for a blast furnace, `minecraft:smoking` for a smoker), and the
/// time is the file's `cookingtime` divided by the machine's speed: 26.3's files all say
/// 200 and the fast machines cook at 2× (the pin's `FurnaceKind` and `furnace.rs::total_time`).
fn cooking_table(host: &dyn Host, machine: MachineKind) -> Vec<Recipe> {
    let mut table = Vec::new();
    for recipe in host.recipes_of_type(machine.recipe_type()).iter() {
        let Some(result) = recipe.results.first() else {
            continue;
        };
        let Some(ticks) = recipe.cooking_time else {
            continue;
        };
        let Some(cells) = recipe_cells(host, &recipe.ingredients) else {
            continue;
        };
        table.push(
            Recipe::new(
                recipe.id.clone(),
                cells,
                result.item().id(host),
                result.count(),
            )
            .with_cooking_time(machine.cook_ticks(ticks)),
        );
    }
    table
}

/// The recipes `machine` contributes to a request's table: cooking recipes for
/// a furnace-like machine, stonecutting recipes for a stonecutter and smithing
/// recipes for a smithing table.
fn machine_table(host: &dyn Host, machine: MachineKind) -> Vec<Recipe> {
    match machine {
        MachineKind::Furnace | MachineKind::BlastFurnace | MachineKind::Smoker => {
            cooking_table(host, machine)
        }
        MachineKind::Stonecutter => stonecutting_table(host),
        MachineKind::SmithingTable => smithing_table(host),
    }
}

/// The stonecutting recipes, as the engine's table.
///
/// A stonecutting recipe is rule-shaped: the pin exposes no `ingredients`/`results`
/// lists for it, only `rule: Some(RecipeRule::Stonecutting { input, result })` (the
/// same resolved input and fixed result the game uses). One input cell and the fixed
/// result are exactly the engine's `Recipe`, so the craft runs as an ordinary one in
/// the interface's own slots: upstream's stonecutter process override finds the
/// matching recipe and adds its result to the sink without inserting into the block.
fn stonecutting_table(host: &dyn Host) -> Vec<Recipe> {
    let mut table = Vec::new();
    for recipe in host.recipes_of_type("minecraft:stonecutting").iter() {
        let Some(mod_api::RecipeRule::Stonecutting { input, result }) = recipe.rule.as_ref() else {
            continue;
        };
        if result.count() == 0 {
            continue;
        }
        let Some(cells) = recipe_cells(host, std::slice::from_ref(input)) else {
            continue;
        };
        table.push(Recipe::new(
            recipe.id.clone(),
            cells,
            result.item().id(host),
            result.count(),
        ));
    }
    table
}

/// The smithing recipes, as the engine's table.
///
/// A smithing transform is rule-shaped: the pin exposes no `ingredients`/`results`
/// lists for it, only `rule: Some(RecipeRule::SmithingTransform { template, base,
/// addition, result })`. The three slots are template, base and addition (an absent
/// optional slot contributes no cell: the engine cannot require an empty slot, a
/// recorded deviation), and the output is the result template's item - or the
/// base's when it names none - with its count. The craft runs as an ordinary one in
/// the interface's own slots: upstream's smithing table process override assembles
/// the result and adds it to the sink without inserting into the block. The trim
/// form has no fixed result (the base keeps its item and gains a trim component),
/// so it is not a recipe this engine can name; it is skipped and recorded.
fn smithing_table(host: &dyn Host) -> Vec<Recipe> {
    let mut table = Vec::new();
    for recipe in host.recipes_of_type("minecraft:smithing").iter() {
        let Some(mod_api::RecipeRule::SmithingTransform {
            template,
            base,
            addition,
            result,
        }) = recipe.rule.as_ref()
        else {
            continue;
        };
        let mut ingredients: Vec<mod_api::Ingredient> = Vec::new();
        if let Some(template) = template {
            ingredients.push(template.clone());
        }
        ingredients.push(base.clone());
        if let Some(addition) = addition {
            ingredients.push(addition.clone());
        }
        let Some(cells) = recipe_cells(host, &ingredients) else {
            continue;
        };
        let base_ids: Vec<String> = match base.item_keys(host) {
            Ok(keys) => keys.iter().map(|key| key.id(host)).collect(),
            Err(_) => base.order.clone(),
        };
        let base_refs: Vec<&str> = base_ids.iter().map(String::as_str).collect();
        let Some((output, count)) =
            smithing_output(result.item.as_deref(), &base_refs, result.count)
        else {
            continue;
        };
        table.push(Recipe::new(recipe.id.clone(), cells, output, count));
    }
    table
}

/// A recipe's ingredient cells as the engine's table: each cell the item ids that fit it,
/// sorted and deduplicated so a saved job and its readout do not depend on a set's order.
/// `Ingredient::item_keys` is the exact, component-independent membership; a custom
/// predicate it cannot enumerate falls back to the ingredient's display order, which a job
/// then matches by item id alone. `None` when the recipe has a cell nothing fits.
fn recipe_cells(host: &dyn Host, ingredients: &[mod_api::Ingredient]) -> Option<Vec<Vec<String>>> {
    if ingredients.is_empty() {
        return None;
    }
    let mut cells = Vec::with_capacity(ingredients.len());
    for ingredient in ingredients {
        let mut ids: Vec<String> = match ingredient.item_keys(host) {
            Ok(keys) => keys.iter().map(|key| key.id(host)).collect(),
            Err(_) => ingredient.order.clone(),
        };
        ids.sort_unstable();
        ids.dedup();
        if ids.is_empty() {
            return None;
        }
        cells.push(ids);
    }
    Some(cells)
}

/// Insert `count` of `item` into the ingredient slots: existing stacks of it first, then
/// empty slots. The slots after the insert and how many went in are returned.
fn plan_insert(
    inputs: &[Option<Stack>],
    item: &str,
    count: u32,
    limit: u32,
) -> (Vec<Option<Stack>>, u32) {
    let mut planned = inputs.to_vec();
    let mut remaining = count;
    for slot in &mut planned {
        let Some(stack) = slot else {
            continue;
        };
        if stack.item != item || stack.count >= limit {
            continue;
        }
        let add = (limit - stack.count).min(remaining);
        stack.count += add;
        remaining -= add;
        if remaining == 0 {
            return (planned, count);
        }
    }
    while remaining > 0 {
        let Some(empty) = planned.iter().position(Option::is_none) else {
            break;
        };
        let add = limit.min(remaining);
        planned[empty] = Some(Stack::new(item.to_owned(), add));
        remaining -= add;
    }
    (planned, count - remaining)
}

/// The queue written back into the block entity's saved compound, beside its slots.
fn save(host: &mut dyn ServerHost, entity: mod_api::BlockEntityRef, engine: &Engine) {
    let mut data = entity.data(&*host).unwrap_or_default();
    save_engine(&mut data, engine);
    if let Err(error) = entity.replace_data(host, data) {
        reply(
            host,
            &format!("Integrated Crafting: the interface refused its job data ({error:?})"),
        );
    }
}

/// The block entity of the interface at `pos`, or `None` for another block.
fn interface_at(
    host: &dyn Host,
    level: LevelRef,
    pos: [i32; 3],
) -> Option<mod_api::BlockEntityRef> {
    let block = level.block(host, pos)?;
    if block.id(host) != INTERFACE {
        return None;
    }
    host.block_entity(level, pos)
}

/// An `item` argument.
fn item_arg<'a>(invocation: &'a CommandInvocation, name: &str) -> Option<&'a ItemStack> {
    match invocation.argument(name) {
        Some(CommandArgumentValue::Item(stack)) => Some(stack),
        _ => None,
    }
}

/// A positive `integer` argument.
fn count_arg(invocation: &CommandInvocation, name: &str) -> Option<u32> {
    match invocation.argument(name) {
        Some(CommandArgumentValue::Integer(value)) => u32::try_from(*value).ok().filter(|n| *n > 0),
        _ => None,
    }
}

/// A job id from an `integer` argument: a whole number, one or more (ids start at 1).
fn job_id(argument: &CommandArgumentValue) -> Option<u32> {
    match argument {
        CommandArgumentValue::Integer(value) => u32::try_from(*value).ok().filter(|id| *id > 0),
        _ => None,
    }
}

/// The request's optional priority: the integer a `priority <n>` usage carries, and 0 for a
/// usage without it.
fn priority_arg(invocation: &CommandInvocation) -> i32 {
    match invocation.argument("priority") {
        Some(CommandArgumentValue::Integer(value)) => *value,
        _ => 0,
    }
}

/// A `side` argument: one of the six named sides.
fn target_arg(invocation: &CommandInvocation) -> Option<Side> {
    match invocation.argument("side") {
        Some(CommandArgumentValue::Custom { value, .. }) => Side::from_name(value),
        _ => None,
    }
}

/// A `block_pos` argument by name.
fn block_pos(invocation: &CommandInvocation, name: &str) -> Option<[i32; 3]> {
    match invocation.argument(name) {
        Some(CommandArgumentValue::BlockPos(pos)) => Some(*pos),
        _ => None,
    }
}

/// Answer a command's source, as the console or chat would.
fn reply(host: &mut dyn ServerHost, line: &str) {
    let _ = host.commands().feedback(Text::literal(line));
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The comparator tests share one process-wide mirror: they take this lock so one
    /// test's clear cannot drop another's entries (the suite runs its tests in parallel).
    static COMPARATOR_TEST_LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());

    fn comparator_test_guard() -> std::sync::MutexGuard<'static, ()> {
        COMPARATOR_TEST_LOCK
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
    }

    #[test]
    fn the_saved_slots_round_trip() {
        let mut data = Compound::new();
        let inputs = vec![
            Some(Stack::new("minecraft:oak_log", 2)),
            None,
            Some(Stack::new("minecraft:stick", 7)),
            None,
            None,
            None,
            None,
            None,
            None,
        ];
        let outputs = vec![
            Some(Stack::new("minecraft:oak_planks", 4)),
            None,
            None,
            None,
        ];
        write_items(&mut data, &inputs, &outputs, &[]);
        let storage = read_storage(&data);
        assert_eq!(storage.inputs, inputs, "the ingredients come back");
        assert_eq!(storage.outputs, outputs, "the results come back");
        assert_eq!(
            read_mirror(&data).inputs,
            vec![None; INPUT_SLOTS],
            "the mirror records what the container showed: nothing, here"
        );
        // An untouched compound is 13 empty slots, not a short list.
        assert_eq!(read_storage(&Compound::new()).inputs.len(), INPUT_SLOTS);
        assert_eq!(read_storage(&Compound::new()).outputs.len(), OUTPUT_SLOTS);
    }

    #[test]
    fn the_blocking_mode_round_trips_the_saved_form() {
        let mut data = Compound::new();
        let mut engine = Engine::new();
        assert!(engine.blocking(), "the default is upstream's blocking mode");
        engine.set_blocking(false);
        save_engine(&mut data, &engine);
        assert!(!read_engine(&Tag::Compound(data)).blocking());
        // A save from before the setting existed runs one job at a time, upstream's default.
        assert!(read_engine(&Tag::Compound(Compound::new())).blocking());
    }

    #[test]
    fn the_settings_button_toggles_the_saved_blocking_mode() {
        let mut data = Compound::new();
        assert!(set_saved_blocking(&mut data, None), "it was on");
        assert!(!read_engine(&Tag::Compound(data.clone())).blocking());
        assert!(!set_saved_blocking(&mut data, None), "it was off");
        assert!(read_engine(&Tag::Compound(data.clone())).blocking());
        // The command sets a mode instead of flipping it.
        assert!(set_saved_blocking(&mut data, Some(false)));
        assert!(!read_engine(&Tag::Compound(data)).blocking());
    }

    #[test]
    fn the_target_button_cycles_the_saved_target() {
        let mut data = Compound::new();
        assert_eq!(cycle_saved_target(&mut data), Some(Side::Down));
        let saved = read_engine(&Tag::Compound(data.clone()));
        assert_eq!(saved.target(), Some(Side::Down));
        set_saved_target(&mut data, Some(Side::West));
        assert_eq!(cycle_saved_target(&mut data), Some(Side::East));
        assert_eq!(cycle_saved_target(&mut data), None);
        let cleared = read_engine(&Tag::Compound(data.clone()));
        assert_eq!(
            cleared.target(),
            None,
            "the cleared target is gone from the saved compound"
        );
        assert_eq!(
            string(&Tag::Compound(data), TARGET_TAG),
            None,
            "no stale target key is left behind"
        );
    }

    #[test]
    fn the_menu_data_slots_carry_every_setting() {
        let mut engine = Engine::new();
        assert_eq!(
            menu_data(&engine),
            vec![1, 0, 0],
            "blocking on, no target, a plain request"
        );
        engine.set_blocking(false);
        engine.set_target(Some(Side::West));
        engine.set_next_priority(3);
        assert_eq!(
            menu_data(&engine),
            vec![0, 5, 3],
            "blocking off, the west side, priority 3"
        );
    }

    #[test]
    fn the_priority_button_cycles_the_saved_priority() {
        let mut data = Compound::new();
        assert_eq!(
            read_engine(&Tag::Compound(data.clone())).next_priority(),
            0,
            "an old save queues plain requests"
        );
        assert_eq!(cycle_saved_priority(&mut data), 1);
        assert_eq!(cycle_saved_priority(&mut data), 2);
        assert_eq!(
            read_engine(&Tag::Compound(data.clone())).next_priority(),
            2,
            "the pending priority survives a save"
        );
        assert_eq!(set_saved_priority(&mut data, 5), 2);
        assert_eq!(read_engine(&Tag::Compound(data)).next_priority(), 5);
    }

    #[test]
    fn a_saved_queue_reads_back_as_it_was_written() {
        let mut engine = Engine::new();
        let storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 2))],
            vec![None, None],
        );
        let recipe = Recipe::new(
            "minecraft:oak_planks",
            vec![vec!["minecraft:oak_log".to_owned()]],
            "minecraft:oak_planks",
            4,
        );
        engine
            .submit(
                &[recipe],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("two logs pay for eight planks");
        let mut data = Compound::new();
        save_engine(&mut data, &engine);
        let saved = Tag::Compound(data);
        assert_eq!(read_engine(&saved), engine);
    }

    #[test]
    fn a_prioritized_job_round_trips_the_saved_form() {
        // A queued job's priority is part of what the block entity saves: a reload must not
        // silently reorder the queue back to submission order.
        let mut engine = Engine::new();
        let storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 2))],
            vec![None, None],
        );
        let recipe = Recipe::new(
            "minecraft:oak_planks",
            vec![vec!["minecraft:oak_log".to_owned()]],
            "minecraft:oak_planks",
            4,
        );
        engine
            .submit(
                &[recipe],
                &storage,
                &Request::new("minecraft:oak_planks", 8).with_priority(5),
                64,
            )
            .expect("two logs pay for eight planks");
        let mut data = Compound::new();
        save_engine(&mut data, &engine);
        let restored = read_engine(&Tag::Compound(data));
        assert_eq!(restored, engine);
        assert_eq!(
            restored.jobs()[0].priority,
            5,
            "the priority survives a save"
        );
    }

    #[test]
    fn a_cancelled_job_leaves_the_saved_queue() {
        // Cancelling one job is a queue change like any other: a reload must keep the
        // job that stayed and never resurrect the one that was dropped.
        let mut engine = Engine::new();
        let storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 4))],
            vec![None, None],
        );
        let recipe = Recipe::new(
            "minecraft:oak_planks",
            vec![vec!["minecraft:oak_log".to_owned()]],
            "minecraft:oak_planks",
            4,
        );
        let first = engine
            .submit(
                std::slice::from_ref(&recipe),
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("four logs pay for the first job");
        let second = engine
            .submit(
                &[recipe],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("the second job queues behind the first");
        assert_eq!(engine.cancel_job(first), Some(first));
        let mut data = Compound::new();
        save_engine(&mut data, &engine);
        let restored = read_engine(&Tag::Compound(data));
        assert_eq!(
            restored.jobs().len(),
            1,
            "one job was cancelled, one stayed"
        );
        assert_eq!(restored.jobs()[0].id, second);
    }

    #[test]
    fn a_target_setting_leaves_the_saved_queue() {
        // The target is a setting beside the queue, like the blocking mode: saving it
        // keeps every job, and a reload reads the same side back.
        let mut engine = Engine::new();
        let storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 4))],
            vec![None, None],
        );
        let recipe = Recipe::new(
            "minecraft:oak_planks",
            vec![vec!["minecraft:oak_log".to_owned()]],
            "minecraft:oak_planks",
            4,
        );
        engine
            .submit(
                std::slice::from_ref(&recipe),
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("four logs pay for the job");
        let mut data = Compound::new();
        save_engine(&mut data, &engine);
        assert_eq!(set_saved_target(&mut data, Some(Side::West)), None);
        let restored = read_engine(&Tag::Compound(data));
        assert_eq!(restored.target(), Some(Side::West));
        assert_eq!(
            restored.jobs().len(),
            1,
            "the queue is untouched by the setting"
        );
    }

    #[test]
    fn a_saved_blocked_reason_reads_back_as_it_was_written() {
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 1))],
            vec![Some(Stack::new("minecraft:stick", 64))],
        );
        let recipe = Recipe::new(
            "minecraft:oak_planks",
            vec![vec!["minecraft:oak_log".to_owned()]],
            "minecraft:oak_planks",
            4,
        );
        engine
            .submit(
                &[recipe],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("the ingredients are there");
        for _ in 0..crate::runtime::TICKS_PER_CRAFT {
            engine.tick(&mut storage);
        }
        assert_eq!(engine.jobs()[0].state, JobState::Blocked);
        let mut data = Compound::new();
        save_engine(&mut data, &engine);
        let saved = Tag::Compound(data);
        let restored = read_engine(&saved);
        assert_eq!(restored, engine);
        assert_eq!(
            restored.jobs()[0].blocked,
            Some(Blocked::OutputFull),
            "the reason survives a save"
        );
    }

    #[test]
    fn an_interface_nobody_used_has_an_empty_queue() {
        let data = Tag::Compound(Compound::new());
        assert!(read_engine(&data).is_empty());
    }

    #[test]
    fn a_job_saved_by_the_previous_package_reads_as_one_step() {
        // 0.2.1 saved a job's single recipe and its progress at the top level of the job compound.
        // An interface that is mid-job when the package is upgraded must keep it.
        let mut job = Compound::new();
        job.insert("id".into(), Tag::Int(3));
        job.insert("recipe".into(), Tag::String("minecraft:oak_planks".into()));
        job.insert("out".into(), Tag::String("minecraft:oak_planks".into()));
        job.insert("out_count".into(), Tag::Int(4));
        job.insert("limit".into(), Tag::Int(64));
        job.insert("requested".into(), Tag::Int(8));
        job.insert("produced".into(), Tag::Int(0));
        job.insert("crafts".into(), Tag::Int(1));
        job.insert("crafts_needed".into(), Tag::Int(2));
        job.insert("progress".into(), Tag::Int(5));
        job.insert("state".into(), Tag::String("running".into()));
        job.insert(
            "cells".into(),
            Tag::List(vec![Tag::List(vec![Tag::String(
                "minecraft:oak_log".into(),
            )])]),
        );
        let mut data = Compound::new();
        data.insert(JOBS_TAG.into(), Tag::List(vec![Tag::Compound(job)]));
        let engine = read_engine(&Tag::Compound(data));
        assert_eq!(engine.jobs().len(), 1, "the old job was not dropped");
        let job = &engine.jobs()[0];
        assert_eq!(job.state, JobState::Running);
        assert_eq!(job.steps.len(), 1);
        assert_eq!(job.recipe.output, "minecraft:oak_planks");
        assert_eq!(job.steps[0].sink, Sink::Results);
        assert_eq!(job.steps[0].crafts, 1);
        assert_eq!(job.steps[0].progress, 5);
        assert_eq!(job.steps[0].crafts_needed, 2);
        assert_eq!(job.priority, 0, "an old job has the default priority");
    }

    #[test]
    fn a_saved_chain_reads_back_with_its_steps() {
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 1))],
            vec![None, None],
        );
        let planks = Recipe::new(
            "minecraft:oak_planks",
            vec![vec!["minecraft:oak_log".to_owned()]],
            "minecraft:oak_planks",
            4,
        );
        let sticks = Recipe::new(
            "minecraft:stick",
            vec![
                vec!["minecraft:oak_planks".to_owned()],
                vec!["minecraft:oak_planks".to_owned()],
            ],
            "minecraft:stick",
            4,
        );
        engine
            .submit(
                &[planks, sticks],
                &storage,
                &Request::new("minecraft:stick", 4),
                64,
            )
            .expect("one log pays for the chain");
        engine.tick(&mut storage);
        let mut data = Compound::new();
        save_engine(&mut data, &engine);
        let restored = read_engine(&Tag::Compound(data));
        assert_eq!(
            restored, engine,
            "the chain and its progress survive a save"
        );
        assert_eq!(restored.jobs()[0].steps.len(), 2);
        assert_eq!(restored.jobs()[0].steps[0].sink, Sink::Inputs);
        assert_eq!(restored.jobs()[0].steps[1].sink, Sink::Results);
        assert!(
            restored.readout([0, 0, 0])[1].contains("step 1/2"),
            "the restored readout still names the step"
        );
    }

    #[test]
    fn a_mirror_of_the_written_state_lets_a_hopper_take_a_result() {
        // The tick writes the slots and remembers the state it wrote. A hopper that takes one of
        // the results then differs from the mirror and wins (the item has left); an emptied slot
        // wins too. With a mirror of the *pre-write* container instead, the saved stack came back
        // every tick and a hopper under the interface duplicated the job's output (measured in
        // game: 12 planks for an eight-plank job before this fix).
        let saved = vec![Some(Stack::new("minecraft:oak_planks", 8))];
        let written = saved.clone();
        assert_eq!(
            merge_container(
                &saved,
                &written,
                &[Some(Stack::new("minecraft:oak_planks", 7))]
            ),
            vec![Some(Stack::new("minecraft:oak_planks", 7))]
        );
        assert_eq!(merge_container(&saved, &written, &[]), vec![None]);
        // The feed changes only the saved slots; the mirror stays the container's last state, so a
        // container nothing touched keeps the fed items.
        let fed = vec![Some(Stack::new("minecraft:oak_log", 2))];
        let last_written = vec![None];
        assert_eq!(merge_container(&fed, &last_written, &[]), fed);
    }

    #[test]
    fn a_malformed_job_is_dropped_rather_than_trusted() {
        let mut job = Compound::new();
        job.insert("id".into(), Tag::Int(1));
        job.insert("state".into(), Tag::String("running".into()));
        let mut data = Compound::new();
        data.insert(JOBS_TAG.into(), Tag::List(vec![Tag::Compound(job)]));
        assert!(
            read_engine(&Tag::Compound(data)).is_empty(),
            "a job without its recipe cannot be run"
        );
    }

    #[test]
    fn inserting_stacks_into_the_ingredient_slots_fills_and_overflows() {
        let slots = vec![Some(Stack::new("minecraft:oak_log", 60)), None, None];
        let (planned, inserted) = plan_insert(&slots, "minecraft:oak_log", 10, 64);
        assert_eq!(inserted, 10);
        assert_eq!(planned[0], Some(Stack::new("minecraft:oak_log", 64)));
        assert_eq!(planned[1], Some(Stack::new("minecraft:oak_log", 6)));

        let (planned, inserted) = plan_insert(&slots, "minecraft:oak_log", 100, 64);
        assert_eq!(inserted, 100, "three slots hold 4 + 64 + 64");
        assert_eq!(planned[0], Some(Stack::new("minecraft:oak_log", 64)));
        assert_eq!(planned[1], Some(Stack::new("minecraft:oak_log", 64)));
        assert_eq!(planned[2], Some(Stack::new("minecraft:oak_log", 32)));

        // Two slots only: 4 + 64 = 68 fit, so the rest cannot go in.
        let tight = vec![Some(Stack::new("minecraft:oak_log", 60)), None];
        let (planned, inserted) = plan_insert(&tight, "minecraft:oak_log", 100, 64);
        assert_eq!(inserted, 68);
        assert_eq!(planned[0], Some(Stack::new("minecraft:oak_log", 64)));
        assert_eq!(planned[1], Some(Stack::new("minecraft:oak_log", 64)));

        let (planned, inserted) = plan_insert(&slots, "minecraft:stone", 3, 64);
        assert_eq!(inserted, 3);
        assert_eq!(planned[1], Some(Stack::new("minecraft:stone", 3)));
    }

    #[test]
    fn a_saved_job_keeps_its_remainders() {
        // The remainders are part of the job's recipe: an interface that is mid-job when
        // the game saves must return the same items after a reload.
        let mut engine = Engine::new();
        let storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 1))],
            vec![None, None],
        );
        let id = engine
            .submit(
                &[Recipe::new(
                    "minecraft:oak_planks",
                    vec![vec!["minecraft:oak_log".to_owned()]],
                    "minecraft:oak_planks",
                    4,
                )],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("one log pays for four planks");
        engine.resolve_remainders(id, |item| {
            (item == "minecraft:oak_log").then(|| Stack::new("minecraft:oak_plank_offcut", 1))
        });
        let mut data = Compound::new();
        save_engine(&mut data, &engine);
        assert_eq!(
            read_engine(&Tag::Compound(data)),
            engine,
            "the remainders survive a save"
        );
    }

    #[test]
    fn the_interface_opens_its_menu() {
        let container = interface_container();
        assert_eq!(container.menu.as_deref(), Some(MENU));
        assert_eq!(container.slots, SLOTS);
    }

    #[test]
    fn the_interface_screen_is_laid_out_for_its_menu() {
        let mut event = ScreenEvent { block: INTERFACE };
        let screen = on_screen(&mut event).expect("the interface has a screen");
        assert_eq!(screen.slots.len(), SLOTS);
        assert!(
            screen.slots.iter().all(Option::is_some),
            "every menu slot is shown: {:?}",
            screen.slots
        );
        let mut other = ScreenEvent {
            block: "minecraft:stone",
        };
        assert!(
            on_screen(&mut other).is_none(),
            "another block has no screen here"
        );
    }

    #[test]
    fn a_saved_machine_step_reads_back_with_its_phase() {
        let step = Step {
            recipe: Recipe::new(
                "minecraft:iron_ingot_from_smelting_raw_iron",
                vec![vec!["minecraft:raw_iron".to_owned()]],
                "minecraft:iron_ingot",
                1,
            )
            .with_cooking_time(200),
            crafts_needed: 2,
            crafts: 0,
            progress: 0,
            sink: Sink::Results,
            limit: 64,
            machine: Some(crate::runtime::Machine {
                ticks: 200,
                progress: 12,
                phase: crate::runtime::MachinePhase::Cook,
            }),
        };
        let saved = write_step(&step);
        assert_eq!(read_step(&saved), Some(step));
    }

    #[test]
    fn the_comparator_mirror_answers_by_dimension_and_position() {
        let _guard = comparator_test_guard();
        // The `analog_output` hook only gets a `LevelHost` + the position, so the
        // level-tick bridge mirrors the engine's level here; the read is keyed by
        // the dimension's id and the position, and a closed world drops its levels.
        clear_comparator_levels();
        assert_eq!(
            comparator_at("minecraft:overworld", [1, 2, 3]),
            0,
            "nothing has been mirrored yet"
        );
        COMPARATOR
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .insert(("minecraft:overworld".to_owned(), [1, 2, 3]), 9);
        assert_eq!(comparator_at("minecraft:overworld", [1, 2, 3]), 9);
        assert_eq!(
            comparator_at("minecraft:the_end", [1, 2, 3]),
            0,
            "another dimension's interface at the same coordinates is not read"
        );
        assert_eq!(
            comparator_at("minecraft:overworld", [3, 2, 1]),
            0,
            "another position is not read"
        );
        COMPARATOR
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .insert(("minecraft:overworld".to_owned(), [1, 2, 3]), 42);
        assert_eq!(
            comparator_at("minecraft:overworld", [1, 2, 3]),
            15,
            "a comparator level is a redstone strength, clamped to 0..15"
        );
        clear_comparator_levels();
        assert_eq!(
            comparator_at("minecraft:overworld", [1, 2, 3]),
            0,
            "a closed world drops its levels"
        );
    }

    #[test]
    fn a_changed_comparator_level_is_published_once() {
        let _guard = comparator_test_guard();
        clear_comparator_levels();
        assert!(record_comparator_level("minecraft:overworld", [1, 2, 3], 8));
        assert!(
            !record_comparator_level("minecraft:overworld", [1, 2, 3], 8),
            "an equal level wakes no comparator"
        );
        assert!(record_comparator_level("minecraft:overworld", [1, 2, 3], 9));
        assert_eq!(comparator_at("minecraft:overworld", [1, 2, 3]), 9);
        clear_comparator_levels();
    }

    #[test]
    fn a_broken_interfaces_comparator_level_is_dropped() {
        let _guard = comparator_test_guard();
        clear_comparator_levels();
        record_comparator_level("minecraft:overworld", [1, 2, 3], 8);
        record_comparator_level("minecraft:overworld", [4, 5, 6], 9);
        record_comparator_level("minecraft:the_end", [1, 2, 3], 15);
        // Only the interface at 1,2,3 ticked this tick.
        prune_comparator_levels("minecraft:overworld", &[[1, 2, 3]]);
        assert_eq!(comparator_at("minecraft:overworld", [1, 2, 3]), 8);
        assert_eq!(
            comparator_at("minecraft:overworld", [4, 5, 6]),
            0,
            "an interface that did not tick leaves no level"
        );
        assert_eq!(
            comparator_at("minecraft:the_end", [1, 2, 3]),
            15,
            "another dimension is untouched"
        );
        clear_comparator_levels();
    }

    #[test]
    fn a_broken_interface_carries_its_saved_data_without_the_mirror() {
        // A break hands the item its block entity's saved data; the item carries it back
        // on placement as vanilla's minecraft:block_entity_data, tagged with the block
        // entity type it belongs to. The container mirror does not travel: the placed
        // block's container is a new, empty one.
        let mut data = Compound::new();
        let inputs = vec![
            Some(Stack::new("minecraft:oak_log", 2)),
            None,
            None,
            None,
            None,
            None,
            None,
            None,
            None,
        ];
        let outputs = vec![
            Some(Stack::new("minecraft:oak_planks", 4)),
            None,
            None,
            None,
        ];
        write_items(&mut data, &inputs, &outputs, &inputs);
        save_engine(&mut data, &Engine::new());
        let carried = carried_data(&data);
        assert_eq!(
            field_string(&carried, "id").as_deref(),
            Some(INTERFACE_TYPE_ID),
            "the payload names the block entity it belongs to"
        );
        assert_eq!(
            read_storage(&carried).inputs[0],
            Some(Stack::new("minecraft:oak_log", 2)),
            "the ingredient slots travel"
        );
        assert_eq!(
            read_storage(&carried).outputs[0],
            Some(Stack::new("minecraft:oak_planks", 4)),
            "the result slots travel"
        );
        assert!(
            field(&carried, MIRROR_KEY).is_none(),
            "the container mirror does not travel: it describes the broken container"
        );
    }
}
