//! Integrated Crafting for Horizon slice 1: a Crafting Interface that runs crafting
//! jobs from its own slots.
//!
//! Upstream the interface is a part on an Integrated Dynamics cable: it exposes a
//! recipe to the network, pulls the job's ingredients from the network's storage and
//! inserts them into the machine it faces. **This pin has no cross-mod API**, so a
//! part cannot join another port's network and a recipe cannot come from a variable
//! card. What is faithful is the job itself: the interface resolves a request against
//! the game's crafting recipes, keeps that recipe for the job's life, holds the
//! ingredients, crafts one recipe at a time, blocks with the reason when it cannot
//! continue, and reports the queue. The gap the network leaves is recorded in
//! `notes.md` as `blocked(no-parent-network-attachment-api)`.
//!
//! The rules live in [`runtime`], which has no game access and is unit-tested on its
//! own. This file is the one `impl Hooks` plus the interface's Part; the game calls the
//! Part only for states of `integratedcrafting:part_interface_crafting`, and each
//! method is a thin call into `support`.
pub mod runtime;
mod support;

use std::sync::Arc;

use mod_api::{
    AnalogOutputEvent, BlockDropsEvent, BlockEntityEvent, BlockEntityPart, BlockEntityTickEvent,
    BlockEntityTicksEvent, BlockPart, BlockState, ChoiceArgument, ClientHost, Compound, Flow,
    HasAnalogOutputEvent, Hooks, Host, HostSide, InteractionResult, LevelHost, LevelSide,
    LevelTickPostEvent, MenuButtonEvent, RegisterCommandsEvent, Registrar, RegistrationContext,
    RunModCommandEvent, Screen, ScreenClickEvent, ScreenDrawEvent, ScreenEvent, ServerHost,
    StateForPlacementEvent, UseItemOnEvent, UseWithoutItemEvent, WorldLifecycleEvent,
};

/// The Crafting Interface block (and its item).
pub(crate) const INTERFACE: &str = "integratedcrafting:part_interface_crafting";

/// The one Part attached to the Crafting Interface: its block entity (the saved job
/// queue and the item slots) and the tick that drives the engine.
///
/// A moment that belongs to one block is a Part, not a global hook, so the game asks
/// into this type only for states of `integratedcrafting:part_interface_crafting`.
struct Interface;

/// The interface's block-level interaction: a right-click opens its menu (a sneak lets
/// the held item act instead), the same thirteen slots the container holds.
#[mod_api::horizon_part]
impl BlockPart for Interface {
    fn use_item_on(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseItemOnEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_use_item_on(host, event)
    }

    fn use_without_item(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseWithoutItemEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_use_without_item(host, event)
    }

    /// A placed interface takes its `facing` from the placing player's look
    /// (`Block.getStateForPlacement`), so the bridge's default bound side follows
    /// the placement.
    fn state_for_placement(
        &self,
        level: &dyn LevelHost,
        event: &mut StateForPlacementEvent<'_>,
    ) -> Option<Option<BlockState>> {
        support::on_state_for_placement(level, event)
    }

    /// A comparator beside the interface reads its queue, so the block says it has an
    /// analogue output.
    fn has_analog_output(&self, level: &dyn LevelHost, event: &mut HasAnalogOutputEvent) {
        support::on_has_analog_output(level, event);
    }

    /// The queue's level, as the level tick's end mirrored it.
    fn analog_output(&self, level: &dyn LevelHost, event: &mut AnalogOutputEvent) {
        support::on_analog_output(level, event);
    }
}

#[mod_api::horizon_part]
impl BlockEntityPart for Interface {
    fn block_entity(
        &self,
        _level: LevelSide,
        event: &mut BlockEntityEvent<'_>,
    ) -> Option<Compound> {
        support::on_block_entity(event)
    }

    fn block_entity_ticks(&self, _host: &dyn Host, event: &mut BlockEntityTicksEvent<'_>) {
        // Every state of the interface holds a job queue, so every state ticks.
        event.ticks = true;
    }

    fn block_entity_tick(&self, host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
        support::on_block_entity_tick(host, event);
    }

    /// The menu's layout: where its thirteen slots and the player inventory draw.
    fn screen(&self, _host: &dyn Host, event: &mut ScreenEvent<'_>) -> Option<Screen> {
        support::on_screen(event)
    }

    /// The three settings buttons drawn over that layout, labelled with the blocking mode,
    /// the target side and the priority the next request carries.
    fn screen_draw(&self, _host: &dyn ClientHost, event: &mut ScreenDrawEvent<'_>) {
        support::on_screen_draw(event);
    }

    /// A press on a settings button: its menu button id goes to the server.
    fn screen_click(
        &self,
        _host: &dyn ClientHost,
        event: &mut ScreenClickEvent<'_>,
    ) -> Option<i32> {
        support::on_screen_click(event)
    }

    /// The server applies a menu button: the blocking button flips the blocking mode,
    /// the target button advances the target side, the priority button advances the
    /// priority the next request carries.
    fn menu_button(&self, _host: &mut dyn ServerHost, event: &mut MenuButtonEvent<'_>) {
        support::on_menu_button(event);
    }
}

/// The mod itself holds nothing: the queue lives in the block entity's saved compound,
/// so a Part — a separate object — needs no state of its own.
#[derive(Default)]
struct Mod;

#[mod_api::horizon_mod]
impl Hooks for Mod {
    /// Attach the interface's Part to its block, declare its item slots and the block
    /// entity type the Part owns.
    ///
    /// One attachment, not two: `expand_block_entity_parts` copies a block entity's Part into the
    /// block table with the same name, so an extra `attach_block_part` of the same object is
    /// refused as `interface is attached to … twice` and **crashes the game at startup**
    /// (measured 2026-11-19; the SDK's `parts/block_entities.rs:5-33`).
    fn register(&self, r: &mut dyn Registrar, _cx: &RegistrationContext) {
        let block = r.block_key(INTERFACE);
        // `block_drops` has no game host, so the interface's item is resolved here.
        support::remember_interface_item(r.item_key(INTERFACE));
        r.block_container(&block, support::interface_container());
        // The faces above are written for the block facing north; the block's
        // declared `facing` turns them with it, as its model turns (ee172b7 moved
        // this from `ModContainer.facing` to its own registration call).
        r.block_container_facing(&block, support::FACING_PROPERTY);
        // The interface's drop carries its contents (`block_drops`), so the game must
        // not also scatter them when the block entity is removed (measured in game:
        // without this the broken interface dropped its logs beside the carrying item).
        r.block_container_keeps_contents(&block);
        r.register_command_argument("mode", ChoiceArgument::new(["on", "off"]));
        // The target side of the bound container/machine, named as the game names it.
        r.register_command_argument(
            "side",
            ChoiceArgument::new(["down", "up", "north", "south", "west", "east"]),
        );
        let kind = r.declare_block_entity_type("interface", vec![INTERFACE.to_owned()]);
        if let Err(error) = r.attach_block_entity_part(&kind, "interface", Arc::new(Interface)) {
            support::warn_refused(error);
        }
    }

    /// After a level tick: the bridge between every interface that ticked and the container
    /// beside it (the pin has no level in the block entity's own tick).
    fn level_tick_post(&self, host: HostSide, event: &mut LevelTickPostEvent) {
        if let HostSide::Server(host) = host {
            support::on_level_tick_post(host, event.level);
        }
    }

    /// A world opened or closed: the mirrored comparator levels belong to it.
    fn world_lifecycle(&self, _host: &mut dyn ServerHost, _event: &mut WorldLifecycleEvent<'_>) {
        support::clear_comparator_levels();
    }

    /// A broken interface's item carries its slots and queue (`minecraft:block_entity_data`),
    /// so placing it restores them.
    fn block_drops(&self, level: &dyn LevelHost, event: &mut BlockDropsEvent<'_>) -> Flow {
        support::on_block_drops(level, event);
        Flow::Continue
    }

    /// `/integratedcrafting status|request|cancel|feed` (the readout, and the paths a
    /// screen and a network would otherwise provide).
    fn register_commands(&self, host: &mut dyn ServerHost, event: &mut RegisterCommandsEvent<'_>) {
        support::on_register_commands(host, event);
    }

    fn run_mod_command(
        &self,
        host: &mut dyn ServerHost,
        event: &mut RunModCommandEvent<'_>,
    ) -> Flow {
        support::on_run_mod_command(host, event)
    }
}
