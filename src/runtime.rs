// Pure logic for Integrated Crafting slice 1: the crafting-job engine behind the
// Crafting Interface.
//
// This module has no world access. The support module reads the interface's saved
// job list and its item slots, asks the game for the recipe's ingredients once, at
// submission (upstream resolves a job's recipe when the job starts and keeps it for
// the job's lifetime — see the mod's own info book, "Dynamic Recipes"), and calls
// these rules on every tick. Nothing here knows what a level, a block entity or an
// item stack is: a job is an output id and a count, a recipe is a list of
// ingredient cells, and a slot is an item id and a count.
//
// Upstream (`CraftingJob`, `CraftingJobStatus`, `MissingIngredients`,
// `CraftingHelpers`, `RecipeKey`) has one crafting job hold a recipe, the amount it
// still needs, its status and the ingredients it reserved. This slice keeps the
// observable part of that: a request for N of an item resolves to a recipe and a
// craft count, the job blocks while an ingredient or an output slot is missing, and
// the ingredients are consumed one craft at a time. The dependency graph (a job
// whose ingredient is itself craftable), priorities, multiple crafting CPUs and
// fluids/energy are out of this slice and recorded in `notes.md`.

/// Ticks one craft takes. Upstream measures a machine's recipe duration
/// (`RecipeDurationStatistics`); this slice has no bound machine to measure, so a
/// craft takes the same second a vanilla crafting-table craft is usually given.
pub const TICKS_PER_CRAFT: u32 = 20;

/// The largest stack one output slot holds when the game cannot say
/// (`Host::max_stack_size` answers `None` for an item it does not know).
pub const DEFAULT_OUTPUT_LIMIT: u32 = 64;

/// The most jobs one interface's queue holds. Upstream's queue is a UI-driven list a player adds
/// to one job at a time; with no cap, a player can grow the saved compound and the per-tick
/// rebuild of it without limit (review 1270-integratedcrafting, "a queue without a cap").
pub const MAX_QUEUE: usize = 8;

/// How many dependency steps one job may plan. Upstream's graph is unbounded but detects cycles;
/// this engine plans the whole chain at submission and stores it in the saved compound, so a
/// depth keeps a pathological recipe table from growing that compound without limit. A chain
/// deeper than this is refused with its deficit, never followed.
pub const MAX_DEPENDENCY_DEPTH: usize = 8;

/// How far from the interface a player may be and still start, cancel or feed a job: vanilla's
/// 4.5-block block-interaction range plus the server's own one-block buffer
/// (`ServerPlayer.canInteractWithBlock`'s `+ 1.0`). The console, a command block and a function
/// are the server's own hand and act at any distance.
pub const REACH_BLOCKS: f64 = 6.0;

/// The ingredient slots: a crafting table's 3×3 grid, in click order.
pub const INPUT_SLOTS: usize = 9;

/// The result slots. A craft's whole output must fit in them, or the job blocks.
pub const OUTPUT_SLOTS: usize = 4;

/// Every slot of the interface's container, and so of its menu.
pub const MENU_SLOTS: usize = INPUT_SLOTS + OUTPUT_SLOTS;

/// The menu slots players only take from: the result half, in the engine's order.
pub const MENU_RESULT_SLOTS: [usize; OUTPUT_SLOTS] = [
    INPUT_SLOTS,
    INPUT_SLOTS + 1,
    INPUT_SLOTS + 2,
    INPUT_SLOTS + 3,
];

/// The settings button's rectangle on the interface's screen: `[x, y, w, h]` in GUI pixels
/// from the panel's top left, on a row of its own under the player inventory.
pub const SETTINGS_BUTTON: [f32; 4] = [8.0, 168.0, 160.0, 16.0];

/// The target button's rectangle, one row under the blocking button.
pub const SETTINGS_TARGET: [f32; 4] = [8.0, 186.0, 160.0, 16.0];

/// The priority button's rectangle, one row under the target button.
pub const SETTINGS_PRIORITY: [f32; 4] = [8.0, 204.0, 160.0, 16.0];

/// The menu button id the settings button sends (`ContainerButtonClick`): the server's
/// `menu_button` hook flips the blocking mode for it, and the command sets it.
pub const SETTINGS_BLOCKING_BUTTON: i32 = 1;

/// The menu button id the target button sends: the server's `menu_button` hook advances
/// the saved target side for it.
pub const SETTINGS_TARGET_BUTTON: i32 = 2;

/// The menu button id the priority button sends: the server's `menu_button` hook advances
/// the priority the next request carries.
pub const SETTINGS_PRIORITY_BUTTON: i32 = 3;

/// The highest priority the button ring sets. Upstream's priority is a free integer in its
/// settings field; a drawn button has no text entry, so the port's ring is bounded and wraps.
pub const MAX_PRIORITY: i32 = 9;

/// The label the settings button draws, from the blocking mode.
pub fn blocking_label(blocking: bool) -> &'static str {
    if blocking {
        "Blocking: ON"
    } else {
        "Blocking: OFF"
    }
}

/// The label the target button draws, from the saved side: the side's own name, or
/// `auto` for the adjacency scan an unsaved target keeps.
pub fn target_label(target: Option<Side>) -> String {
    match target {
        None => "Target: auto".to_owned(),
        Some(side) => format!("Target: {}", side.name()),
    }
}

/// The target the button ring moves to: the next side in the game's own order, and back
/// to the scan after the last one.
pub fn target_cycle(current: Option<Side>) -> Option<Side> {
    match current {
        None => Side::ALL.first().copied(),
        Some(side) => {
            let index = Side::ALL.iter().position(|known| *known == side)?;
            Side::ALL.get(index + 1).copied()
        }
    }
}

/// The label the priority button draws, from the priority the next request carries.
pub fn priority_label(priority: i32) -> String {
    format!("Next priority: {priority}")
}

/// The menu data slot's code for a saved target: `0` is the scan, `n` is
/// `Side::ALL[n - 1]`.
pub fn target_code(target: Option<Side>) -> i32 {
    match target {
        None => 0,
        Some(side) => Side::ALL
            .iter()
            .position(|known| *known == side)
            .map_or(0, |index| index as i32 + 1),
    }
}

/// Read a target back from the menu data slot's code; an unknown code is the scan.
pub fn target_from_code(code: i32) -> Option<Side> {
    code.checked_sub(1)
        .and_then(|index| usize::try_from(index).ok())
        .and_then(|index| Side::ALL.get(index).copied())
}

/// The menu button a click at `at` (GUI pixels from the screen's top left) presses, when it
/// is on one of the three settings buttons.
pub fn settings_button(at: [f32; 2]) -> Option<i32> {
    [
        (SETTINGS_BUTTON, SETTINGS_BLOCKING_BUTTON),
        (SETTINGS_TARGET, SETTINGS_TARGET_BUTTON),
        (SETTINGS_PRIORITY, SETTINGS_PRIORITY_BUTTON),
    ]
    .into_iter()
    .find_map(|([x, y, w, h], id)| {
        let inside = at[0] >= x && at[0] < x + w && at[1] >= y && at[1] < y + h;
        inside.then_some(id)
    })
}

/// A menu's layout, in GUI pixels: the panel's size, where each of the container's slots
/// is drawn (none hides a slot), where the player inventory's first row and left
/// column start, and the two settings buttons. The game's shape (`mod_api::Screen`) without
/// the game's types.
#[derive(Clone, Debug, PartialEq)]
pub struct Layout {
    pub width: f32,
    pub height: f32,
    pub slots: Vec<Option<[f32; 2]>>,
    pub inventory_x: f32,
    pub inventory_y: f32,
    /// The blocking button: [`SETTINGS_BUTTON`].
    pub settings: [f32; 4],
    /// The target button: [`SETTINGS_TARGET`].
    pub settings_target: [f32; 4],
    /// The priority button: [`SETTINGS_PRIORITY`].
    pub priority: [f32; 4],
}

/// The interface's screen: the nine ingredient cells as a crafting table's 3×3 grid,
/// the four result slots as a 2×2 beside it, the player inventory below and the three
/// settings buttons under it, on the port's own 176×226 panel.
///
/// Upstream's interface screen is a row of variable-card slots (its crafting is done
/// over the network), so this layout is the port's own, for the standalone shape: the
/// grid a crafting table would show, the results where a hopper takes them.
pub fn interface_screen() -> Layout {
    let mut slots = Vec::with_capacity(MENU_SLOTS);
    for row in 0..3 {
        for column in 0..3 {
            slots.push(Some([
                30.0 + 18.0 * column as f32,
                17.0 + 18.0 * row as f32,
            ]));
        }
    }
    for (i, _) in MENU_RESULT_SLOTS.iter().enumerate() {
        let column = (i % 2) as f32;
        let row = (i / 2) as f32;
        slots.push(Some([124.0 + 18.0 * column, 17.0 + 18.0 * row]));
    }
    Layout {
        width: 176.0,
        height: 226.0,
        slots,
        inventory_x: 8.0,
        inventory_y: 84.0,
        settings: SETTINGS_BUTTON,
        settings_target: SETTINGS_TARGET,
        priority: SETTINGS_PRIORITY,
    }
}

/// The interface's panel sprite: the carried jar texture
/// `assets/integratedcrafting/textures/gui/sprites/part_interface_crafting.png`.
pub const PANEL_SPRITE: &str = "integratedcrafting:part_interface_crafting";

/// The region of the carried 176×141 jar panel drawn at the screen's top-left: its
/// whole width and the 134 rows above the jar's own bottom frame, which the port's
/// taller panel continues.
pub const PANEL_TEXTURE: [f32; 4] = [0.0, 0.0, 176.0, 134.0];

/// The jar panel's body grey (`L` in the texture, 198).
pub const PANEL_BODY: u32 = 0xFFC6_C6C6;
/// The jar panel's white top-left bevel (`W`, 255).
pub const PANEL_BEVEL: u32 = 0xFFFF_FFFF;
/// The jar panel's dark right inlay (`g`, 85).
pub const PANEL_INLAY: u32 = 0xFF55_5555;
/// The jar panel's black outline (`#`, 0).
pub const PANEL_OUTLINE: u32 = 0xFF00_0000;

/// The panel pixel the in-game frame check samples, in GUI pixels from the panel's
/// top-left: the texture's white bevel.
pub const PANEL_BORDER_PIXEL: [f32; 2] = [2.0, 2.0];
/// The colour at [`PANEL_BORDER_PIXEL`] in the carried texture.
pub const PANEL_BORDER_COLOUR: u32 = PANEL_BEVEL;
/// The colour at the same pixel on Horizon's plain panel (`draw_native_screen`).
pub const VANILLA_PANEL_COLOUR: u32 = PANEL_BODY;

/// The colour the interface draws its own title and "Inventory" label in: the carried
/// jar panel's dark right inlay ([`PANEL_INLAY`]), distinct from Horizon's plain label grey.
pub const LABEL_COLOUR: u32 = PANEL_INLAY;
/// The colour `draw_native_screen` uses when `Screen.own_labels` is false (`0x404040`).
pub const HORIZON_LABEL_COLOUR: u32 = 0xFF40_4040;
/// The title's top-left in GUI pixels from the panel's corner, as upstream's screen.
pub const TITLE_POSITION: [f32; 2] = [8.0, 6.0];

/// One label the interface's screen draws itself (`Screen.own_labels` true).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Label {
    pub text: &'static str,
    pub at: [f32; 2],
    pub argb: u32,
}

/// The title and the player-inventory label, at the positions Horizon's plain screen
/// would draw them, in the carried panel's own colour.
pub fn screen_labels() -> [Label; 2] {
    let layout = interface_screen();
    [
        Label {
            text: "Crafting Interface",
            at: TITLE_POSITION,
            argb: LABEL_COLOUR,
        },
        Label {
            text: "Inventory",
            at: [layout.inventory_x, layout.inventory_y - 11.0],
            argb: LABEL_COLOUR,
        },
    ]
}

/// One solid rectangle drawn in GUI pixels: `rect` is `[x, y, w, h]` and `argb` is
/// `0xAARRGGBB`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Fill {
    pub rect: [f32; 4],
    pub argb: u32,
}

/// One slot's frame in GUI pixels: the dark outer box, the white bevel and the grey
/// slot interior, in the pin's own slot colours (`draw_native_screen`).
pub const SLOT_FRAME: [Fill; 3] = [
    Fill {
        rect: [0.0, 0.0, 18.0, 18.0],
        argb: 0xFF37_3737,
    },
    Fill {
        rect: [1.0, 1.0, 17.0, 17.0],
        argb: 0xFFFF_FFFF,
    },
    Fill {
        rect: [1.0, 1.0, 16.0, 16.0],
        argb: 0xFF8B_8B8B,
    },
];

/// The fills that extend the 176×134 jar panel to the screen's 176×226 height: the
/// body first, then the side frame strips (outline, bevel, inlay) and the bottom frame
/// that closes the panel.
pub fn panel_fills() -> Vec<Fill> {
    let layout = interface_screen();
    let top = PANEL_TEXTURE[3];
    let height = layout.height - top;
    vec![
        Fill {
            rect: [0.0, top, layout.width, height],
            argb: PANEL_BODY,
        },
        Fill {
            rect: [0.0, top, 1.0, height],
            argb: PANEL_OUTLINE,
        },
        Fill {
            rect: [1.0, top, 2.0, height],
            argb: PANEL_BEVEL,
        },
        Fill {
            rect: [173.0, top, 2.0, height],
            argb: PANEL_INLAY,
        },
        Fill {
            rect: [175.0, top, 1.0, height],
            argb: PANEL_OUTLINE,
        },
        Fill {
            rect: [1.0, layout.height - 2.0, 174.0, 1.0],
            argb: PANEL_INLAY,
        },
        Fill {
            rect: [0.0, layout.height - 1.0, layout.width, 1.0],
            argb: PANEL_OUTLINE,
        },
    ]
}

/// The top-left corners of every slot frame the screen draws: the thirteen menu slots,
/// then the player's hotbar row and three main inventory rows (vanilla's slot order:
/// the hotbar is 58 pixels below the inventory's first row).
pub fn slot_frames() -> Vec<[f32; 2]> {
    let layout = interface_screen();
    let mut frames: Vec<[f32; 2]> = layout
        .slots
        .iter()
        .flatten()
        .map(|[x, y]| [x - 1.0, y - 1.0])
        .collect();
    for column in 0..9 {
        frames.push([
            layout.inventory_x + 18.0 * column as f32 - 1.0,
            layout.inventory_y + 58.0 - 1.0,
        ]);
    }
    for row in 0..3 {
        for column in 0..9 {
            frames.push([
                layout.inventory_x + 18.0 * column as f32 - 1.0,
                layout.inventory_y + 18.0 * row as f32 - 1.0,
            ]);
        }
    }
    frames
}

/// Whether a player at `from` is within `reach` blocks of the block at `to`, measured to the
/// block's centre as the server's interaction check does.
pub fn within_reach(from: [f64; 3], to: [i32; 3], reach: f64) -> bool {
    let centre = [
        f64::from(to[0]) + 0.5,
        f64::from(to[1]) + 0.5,
        f64::from(to[2]) + 0.5,
    ];
    let dx = from[0] - centre[0];
    let dy = from[1] - centre[1];
    let dz = from[2] - centre[2];
    dx * dx + dy * dy + dz * dz <= reach * reach
}

/// One item and how many of it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Stack {
    /// The item id, `minecraft:oak_log`.
    pub item: String,
    /// How many, at least one.
    pub count: u32,
}

impl Stack {
    /// A stack of `count` of `item`.
    pub fn new(item: impl Into<String>, count: u32) -> Self {
        Self {
            item: item.into(),
            count,
        }
    }
}

/// A resolved crafting recipe: one craft takes one item out of each ingredient
/// cell and makes `output_count` of `output`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Recipe {
    /// The recipe id, `minecraft:oak_planks`.
    pub id: String,
    /// The ingredient cells, each the item ids that fit it. A shaped recipe
    /// contributes one cell per filled pattern cell, so a recipe needing two planks
    /// has two cells that may name the same item.
    pub ingredients: Vec<Vec<String>>,
    /// The result item id.
    pub output: String,
    /// How many the recipe makes per craft.
    pub output_count: u32,
    /// What consuming one `consumed` item leaves behind: the item it returns and how
    /// many. Empty for a recipe that leaves nothing, which is most of them. The vanilla
    /// crafting table's rule: the remainder belongs to the item, not the recipe, and
    /// the glue resolves it once per job (`Engine::resolve_remainders`).
    pub remainders: Vec<(String, String, u32)>,
    /// Ticks a cooking recipe takes (the pin's `Recipe.cooking_time`); `None` for a
    /// crafting-table recipe. A cooking recipe runs on a bound machine, never in the
    /// interface's own slots.
    pub cooking_time: Option<u32>,
}

impl Recipe {
    /// A recipe with `ingredients` making `output_count` of `output`.
    pub fn new(
        id: impl Into<String>,
        ingredients: Vec<Vec<String>>,
        output: impl Into<String>,
        output_count: u32,
    ) -> Self {
        Self {
            id: id.into(),
            ingredients,
            output: output.into(),
            output_count,
            remainders: Vec::new(),
            cooking_time: None,
        }
    }

    /// This recipe with its remainder table: what consuming one of each item leaves.
    pub fn with_remainders(mut self, remainders: Vec<(String, String, u32)>) -> Self {
        self.remainders = remainders;
        self
    }

    /// This recipe with a cooking time: a recipe a bound machine runs, not the
    /// interface's crafting table.
    pub fn with_cooking_time(mut self, ticks: u32) -> Self {
        self.cooking_time = Some(ticks);
        self
    }

    /// Whether this is a cooking recipe (a machine's, not the crafting table's).
    pub fn is_cooking(&self) -> bool {
        self.cooking_time.is_some()
    }

    /// What consuming one `item` leaves behind, if anything.
    fn remainder_of(&self, item: &str) -> Option<(&str, u32)> {
        self.remainders
            .iter()
            .find(|(consumed, _, _)| consumed == item)
            .map(|(_, left, count)| (left.as_str(), *count))
    }
}

/// What a caller asks the interface to make.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Request {
    /// The output item id.
    pub output: String,
    /// How many are wanted.
    pub count: u32,
    /// The job's priority: a higher number runs first. Upstream's interfaces are
    /// ordered by their saved part priority; in the standalone shape the priority
    /// belongs to the request, and a plain request keeps 0.
    pub priority: i32,
}

impl Request {
    /// A request for `count` of `output`, at the default priority.
    pub fn new(output: impl Into<String>, count: u32) -> Self {
        Self {
            output: output.into(),
            count,
            priority: 0,
        }
    }

    /// The same request at `priority` (higher runs first).
    pub fn with_priority(mut self, priority: i32) -> Self {
        self.priority = priority;
        self
    }
}

/// One ingredient cell a job cannot fill.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Missing {
    /// The item ids that would have fitted the cell.
    pub candidates: Vec<String>,
    /// How many the job needs from this cell.
    pub needed: u32,
    /// How many the slots still held when the cell was reached.
    pub have: u32,
}

/// Why the engine would not take a request.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Refusal {
    /// No recipe in the supplied table makes the requested item.
    UnknownRecipe,
    /// A request for zero or fewer.
    EmptyRequest,
    /// The recipe exists but this engine cannot consume it: no ingredient cells, or
    /// a result count of zero.
    UnsupportedRecipe,
    /// The slots cannot pay for the whole job. Upstream reserves every ingredient a
    /// job needs when it starts, so a request it cannot pay for is refused rather
    /// than started and starved.
    MissingIngredients(Vec<Missing>),
    /// The queue already holds [`MAX_QUEUE`] jobs.
    QueueFull,
}

impl Refusal {
    /// The readout line for this refusal.
    pub fn line(&self, output: &str) -> String {
        match self {
            Self::UnknownRecipe => format!("no crafting recipe makes {output}"),
            Self::EmptyRequest => "count must be at least 1".to_owned(),
            Self::UnsupportedRecipe => {
                format!("the recipe of {output} has no ingredients this engine can consume")
            }
            Self::MissingIngredients(missing) => missing_lines(missing),
            Self::QueueFull => format!("the queue is full ({MAX_QUEUE} jobs)"),
        }
    }
}

/// The readout text for a list of missing ingredients, `a; b`.
fn missing_lines(missing: &[Missing]) -> String {
    missing
        .iter()
        .map(|one| {
            format!(
                "missing {} x {} (have {})",
                one.needed,
                one.candidates.join("|"),
                one.have
            )
        })
        .collect::<Vec<_>>()
        .join("; ")
}

/// The interface's slots: `inputs` are the ingredient cells, `outputs` the results.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Storage {
    /// The ingredient slots, in click order. Empty slots are `None`.
    pub inputs: Vec<Option<Stack>>,
    /// The result slots, filled in order.
    pub outputs: Vec<Option<Stack>>,
}

impl Storage {
    /// Slots from their contents.
    pub fn new(inputs: Vec<Option<Stack>>, outputs: Vec<Option<Stack>>) -> Self {
        Self { inputs, outputs }
    }
}

/// Why a running job is not crafting.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Blocked {
    /// The slots can no longer pay for the next craft.
    MissingIngredients(Vec<Missing>),
    /// The result slots cannot take the next craft's output.
    OutputFull,
    /// The ingredient slots cannot take a dependency step's output.
    InputFull,
}

impl Blocked {
    /// The readout line for this reason.
    pub fn line(&self) -> String {
        match self {
            Self::MissingIngredients(missing) => missing_lines(missing),
            Self::OutputFull => "output full".to_owned(),
            Self::InputFull => "ingredient slots full".to_owned(),
        }
    }
}

/// Where a job stands.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum JobState {
    /// Waiting for the job before it (upstream's blocking mode).
    Queued,
    /// Crafting.
    Running,
    /// Waiting for ingredients or an output slot.
    Blocked,
}

impl JobState {
    /// The name the saved compound stores.
    pub fn name(self) -> &'static str {
        match self {
            Self::Queued => "queued",
            Self::Running => "running",
            Self::Blocked => "blocked",
        }
    }

    /// The state a saved name stands for; `None` for anything else.
    pub fn from_name(name: &str) -> Option<Self> {
        match name {
            "queued" => Some(Self::Queued),
            "running" => Some(Self::Running),
            "blocked" => Some(Self::Blocked),
            _ => None,
        }
    }
}

/// What the interface's `status` block state shows: its queue as one of the four
/// values the block declares.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum InterfaceStatus {
    /// No jobs at all.
    Idle,
    /// Jobs wait behind the active one.
    Queued,
    /// A job is crafting.
    Running,
    /// The active job waits for ingredients or an output slot.
    Blocked,
}

impl InterfaceStatus {
    /// The value the block's `status` property takes.
    pub fn name(self) -> &'static str {
        match self {
            Self::Idle => "idle",
            Self::Queued => "queued",
            Self::Running => "running",
            Self::Blocked => "blocked",
        }
    }
}

/// Where a step's product goes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Sink {
    /// Into the ingredient slots: a later step of the same job spends it (a dependency's output).
    Inputs,
    /// Into the result slots: the job's product, waiting for a hopper.
    Results,
}

impl Sink {
    /// The name the saved compound stores.
    pub fn name(self) -> &'static str {
        match self {
            Self::Inputs => "inputs",
            Self::Results => "results",
        }
    }

    /// The sink a saved name stands for; `None` for anything else.
    pub fn from_name(name: &str) -> Option<Self> {
        match name {
            "inputs" => Some(Self::Inputs),
            "results" => Some(Self::Results),
            _ => None,
        }
    }
}

/// One bound machine a step runs on: its recipe's duration, how far it has got, and what
/// the interface must do next. The interface never crafts a machine step in its own
/// slots: it feeds the machine, waits for it and takes its output.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Machine {
    /// Ticks the machine's recipe takes (`Recipe.cooking_time`).
    pub ticks: u32,
    /// Ticks spent on the machine so far.
    pub progress: u32,
    /// What the interface must do next.
    pub phase: MachinePhase,
}

/// What a machine step is doing.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MachinePhase {
    /// Move the recipe's ingredients into the machine.
    Feed,
    /// The machine is working; wait for it.
    Cook,
    /// The recipe's time is over; take the machine's output.
    Take,
}

impl MachinePhase {
    /// The name the saved compound stores.
    pub fn name(self) -> &'static str {
        match self {
            Self::Feed => "feed",
            Self::Cook => "cook",
            Self::Take => "take",
        }
    }

    /// The phase a saved name stands for; `None` for anything else.
    pub fn from_name(name: &str) -> Option<Self> {
        match name {
            "feed" => Some(Self::Feed),
            "cook" => Some(Self::Cook),
            "take" => Some(Self::Take),
            _ => None,
        }
    }
}

/// The machine a block id names: which recipe type it runs and how fast.
///
/// The pin's furnace looks its recipes up by the machine's own type
/// (`FurnaceKind::recipe_type` in `horizon-client-render/src/containers.rs`) and
/// divides the recipe's file time by the fuel speed the machine's `fast` flag
/// selects (`furnace.rs::total_time`; 26.3's data gives a blast furnace or smoker
/// a speed of 2.0, a furnace 1.0). A stonecutter is no cooking machine: its
/// recipes are rule-shaped (one input and a fixed result) and the interface runs
/// them itself, as upstream's stonecutter process override does.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MachineKind {
    /// `minecraft:furnace`: smelts at the ordinary rate.
    Furnace,
    /// `minecraft:blast_furnace`: blasts ores and metals, at twice the rate.
    BlastFurnace,
    /// `minecraft:smoker`: smokes food, at twice the rate.
    Smoker,
    /// `minecraft:stonecutter`: cuts one input into a fixed result, with no
    /// cooking time of its own.
    Stonecutter,
    /// `minecraft:smithing_table`: transforms a base item with a template and an
    /// addition, with no cooking time of its own.
    SmithingTable,
}

impl MachineKind {
    /// The machine a block id names, if it is a machine the interface binds to.
    pub fn from_id(id: &str) -> Option<Self> {
        match id {
            "minecraft:furnace" => Some(Self::Furnace),
            "minecraft:blast_furnace" => Some(Self::BlastFurnace),
            "minecraft:smoker" => Some(Self::Smoker),
            "minecraft:stonecutter" => Some(Self::Stonecutter),
            "minecraft:smithing_table" => Some(Self::SmithingTable),
            _ => None,
        }
    }

    /// The recipe type this machine runs: a furnace smelts, a blast furnace
    /// blasts, a smoker smokes, a stonecutter cuts and a smithing table
    /// transforms.
    pub fn recipe_type(self) -> &'static str {
        match self {
            Self::Furnace => "minecraft:smelting",
            Self::BlastFurnace => "minecraft:blasting",
            Self::Smoker => "minecraft:smoking",
            Self::Stonecutter => "minecraft:stonecutting",
            Self::SmithingTable => "minecraft:smithing",
        }
    }

    /// How many times faster than a furnace this machine cooks.
    pub fn speed(self) -> u32 {
        match self {
            Self::Furnace | Self::Stonecutter | Self::SmithingTable => 1,
            Self::BlastFurnace | Self::Smoker => 2,
        }
    }

    /// The ticks this machine takes for a recipe whose file time is `ticks`: the
    /// game divides by the machine's speed and rounds up (`total_time`). Only a
    /// cooking machine has a file time; a stonecutting recipe has none.
    pub fn cook_ticks(self, ticks: u32) -> u32 {
        ticks.div_ceil(self.speed())
    }

    /// Whether this machine cooks its recipes over time: a furnace, blast
    /// furnace or smoker. A stonecutter's recipes run as ordinary crafts.
    pub fn is_cooking(self) -> bool {
        matches!(self, Self::Furnace | Self::BlastFurnace | Self::Smoker)
    }
}

/// What the glue must do for a machine step this moment.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MachineAction {
    /// Move the step's ingredients into the machine.
    Feed { job: u32, step: usize },
    /// Take the machine's output.
    Collect { job: u32, step: usize },
}

/// One recipe a job runs, and how far it has got. A job with one step is a plain request; a chain
/// has the dependencies first and the requested recipe last.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Step {
    /// The recipe this step crafts.
    pub recipe: Recipe,
    /// Crafts this step needs.
    pub crafts_needed: u32,
    /// Crafts finished so far.
    pub crafts: u32,
    /// Ticks spent on the current craft.
    pub progress: u32,
    /// Where the step's product goes.
    pub sink: Sink,
    /// The most of the step's output one slot holds.
    pub limit: u32,
    /// The bound machine this step runs on, when it is a cooking step.
    pub machine: Option<Machine>,
}

/// One accepted request, with the recipe it was resolved against and the chain that makes it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Job {
    /// The job's id, unique per interface and increasing.
    pub id: u32,
    /// The request's priority: the queue runs the highest first, then the lowest id.
    pub priority: i32,
    /// The recipe the request was resolved to (the last step of the chain).
    pub recipe: Recipe,
    /// The most of the requested output one slot holds, read once when the job is accepted.
    pub output_limit: u32,
    /// How many were asked for.
    pub requested: u32,
    /// How many have been made (a whole number of crafts of the last step).
    pub produced: u32,
    /// The chain, in the order it runs: dependencies first, the requested recipe last.
    pub steps: Vec<Step>,
    /// Its place in the queue.
    pub state: JobState,
    /// Why it stopped crafting, when it did.
    pub blocked: Option<Blocked>,
}

impl Job {
    /// The step being crafted, or `None` when every step has finished.
    pub fn current_step(&self) -> Option<&Step> {
        self.steps
            .iter()
            .find(|step| step.crafts < step.crafts_needed)
    }

    /// The index of [`Self::current_step`] in [`Self::steps`].
    pub fn current_index(&self) -> Option<usize> {
        self.steps
            .iter()
            .position(|step| step.crafts < step.crafts_needed)
    }

    /// Whether every step has finished.
    pub fn is_finished(&self) -> bool {
        self.current_index().is_none()
    }
}

/// What one tick did. An empty list is a tick that changed nothing, which is what
/// the interface answers `Unchanged` for.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Event {
    /// A queued job began.
    Started { job: u32 },
    /// A tick of the running job's craft.
    Advanced { job: u32, progress: u32 },
    /// One craft finished and its result is in the output slots.
    Crafted {
        job: u32,
        produced: u32,
        requested: u32,
    },
    /// One craft of a dependency step finished; its product is in the ingredient slots.
    DependencyCrafted { job: u32, step: usize },
    /// The request is met; the job left the queue.
    Finished { job: u32, produced: u32 },
    /// The running job stopped on a reason.
    Blocked { job: u32 },
    /// A blocked job found its ingredients or its slot again.
    Unblocked { job: u32 },
}

/// One of the six sides of the interface: the saved target the bound container and the
/// bound machine are reached on (upstream's part target - the block the interface faces).
///
/// The order is the game's own (`Direction::ALL`): down, up, north, south, west, east. A
/// saved side outranks the block's own `facing`; before either existed the bridge guessed
/// with the first horizontal neighbour in that order.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Side {
    /// The block below (the interface's result port).
    Down,
    /// The block above (the interface's ingredient port).
    Up,
    /// The block to the north.
    North,
    /// The block to the south.
    South,
    /// The block to the west.
    West,
    /// The block to the east.
    East,
}

impl Side {
    /// Every side in the game's own order, the order an unsaved target scans.
    pub const ALL: [Side; 6] = [
        Side::Down,
        Side::Up,
        Side::North,
        Side::South,
        Side::West,
        Side::East,
    ];

    /// The side's name in a save and in the command: the game's own (`west`).
    pub fn name(self) -> &'static str {
        match self {
            Side::Down => "down",
            Side::Up => "up",
            Side::North => "north",
            Side::South => "south",
            Side::West => "west",
            Side::East => "east",
        }
    }

    /// Read a side back from its name; `None` for anything else (a stale save is no target).
    pub fn from_name(name: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|side| side.name() == name)
    }

    /// The side facing this one: the face a neighbour on this side is read through.
    pub fn opposite(self) -> Self {
        match self {
            Side::Down => Side::Up,
            Side::Up => Side::Down,
            Side::North => Side::South,
            Side::South => Side::North,
            Side::West => Side::East,
            Side::East => Side::West,
        }
    }

    /// Whether the side is horizontal - the sides the unsaved-target scan tries.
    pub fn is_horizontal(self) -> bool {
        !matches!(self, Side::Down | Side::Up)
    }
}

/// The horizontal side a block's `facing` state property names: the neighbour the
/// bridge reaches by default when no target is saved. A vertical value (`up`) or a
/// name that is not a side has none.
pub fn facing_side(facing: Option<&str>) -> Option<Side> {
    facing
        .and_then(Side::from_name)
        .filter(|side| side.is_horizontal())
}

/// The horizontal side a player's look names, from a placement yaw: the `facing` a
/// placed block takes. The game's own sectors (`Direction.fromYRot`): yaw 0 looks
/// south (+Z), 90 west, 180 north, 270 east. A non-finite yaw has no side.
pub fn facing_from_look(yaw: f32) -> Option<Side> {
    if !yaw.is_finite() {
        return None;
    }
    let sector = (f64::from(yaw) / 90.0 + 0.5).floor() as i64 & 3;
    Some(match sector {
        0 => Side::South,
        1 => Side::West,
        2 => Side::North,
        _ => Side::East,
    })
}

/// The sides a bridge scans for its neighbour: the saved target alone when there is
/// one, otherwise the block's faced side first and the remaining horizontal sides
/// after it, in the game's order (the adjacency fallback, so an empty faced side
/// changes nothing).
pub fn scan_order(target: Option<Side>, facing: Option<Side>) -> Vec<Side> {
    match target {
        Some(side) => vec![side],
        None => {
            let mut order = Vec::with_capacity(4);
            if let Some(side) = facing.filter(|side| side.is_horizontal()) {
                order.push(side);
            }
            for side in Side::ALL.into_iter().filter(|side| side.is_horizontal()) {
                if !order.contains(&side) {
                    order.push(side);
                }
            }
            order
        }
    }
}

/// The queue behind one interface.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Engine {
    jobs: Vec<Job>,
    next_id: u32,
    /// Upstream's blocking mode: one job runs and the rest wait their turn. Off, every
    /// accepted job advances each tick.
    blocking: bool,
    /// The saved target side the bound container and the machine are reached on; `None`
    /// keeps the old adjacency scan.
    target: Option<Side>,
    /// The priority the next request carries, set by the settings screen's button and spent
    /// by the request that takes it. Upstream's part priority is a saved settings field.
    next_priority: i32,
}

impl Default for Engine {
    fn default() -> Self {
        Self::new()
    }
}

impl Engine {
    /// An empty queue, one job at a time (upstream's blocking mode, its default).
    pub fn new() -> Self {
        Self {
            jobs: Vec::new(),
            next_id: 1,
            blocking: true,
            target: None,
            next_priority: 0,
        }
    }

    /// A queue restored from a saved compound; the caller sets the saved blocking mode,
    /// target and pending priority.
    pub fn from_parts(jobs: Vec<Job>, next_id: u32) -> Self {
        Self {
            jobs,
            next_id,
            blocking: true,
            target: None,
            next_priority: 0,
        }
    }

    /// The saved target side, `None` when the bridge still guesses by adjacency.
    pub fn target(&self) -> Option<Side> {
        self.target
    }

    /// Set the saved target side; returns the one it replaced.
    pub fn set_target(&mut self, target: Option<Side>) -> Option<Side> {
        std::mem::replace(&mut self.target, target)
    }

    /// Whether one job runs at a time (upstream's blocking mode).
    pub fn blocking(&self) -> bool {
        self.blocking
    }

    /// The priority the next request carries (0 for a plain one).
    pub fn next_priority(&self) -> i32 {
        self.next_priority
    }

    /// Set the pending priority, clamped to the button's ring; returns the one it replaced.
    pub fn set_next_priority(&mut self, priority: i32) -> i32 {
        std::mem::replace(&mut self.next_priority, priority.clamp(0, MAX_PRIORITY))
    }

    /// Advance the pending priority by one, wrapping after [`MAX_PRIORITY`]; returns the new one.
    pub fn cycle_next_priority(&mut self) -> i32 {
        let next = if self.next_priority >= MAX_PRIORITY {
            0
        } else {
            self.next_priority + 1
        };
        self.next_priority = next;
        next
    }

    /// The priority the next request carries, spent: the request that takes it leaves a
    /// plain one behind, so a later request is not silently prioritized.
    pub fn take_next_priority(&mut self) -> i32 {
        std::mem::take(&mut self.next_priority)
    }

    /// Set the blocking mode, normalizing the queue to it: off, every waiting job starts;
    /// on, only the highest-priority job runs and every other one waits again. Returns
    /// whether the mode changed (the command reports that, the saved form does not care).
    pub fn set_blocking(&mut self, blocking: bool) -> bool {
        let changed = self.blocking != blocking;
        self.blocking = blocking;
        self.normalize();
        changed
    }

    /// Order the queue and apply the blocking rule to it.
    ///
    /// The order is the priority, highest first, and then the id: a later, higher-priority
    /// request takes the slot from a running one, which waits with its progress kept.
    /// Blocking on, exactly one job is active (running or blocked) - the first in that
    /// order; off, every queued job runs.
    fn normalize(&mut self) {
        self.jobs
            .sort_by(|a, b| b.priority.cmp(&a.priority).then(a.id.cmp(&b.id)));
        if self.blocking {
            for (index, job) in self.jobs.iter_mut().enumerate() {
                if index == 0 {
                    if job.state == JobState::Queued {
                        job.state = JobState::Running;
                    }
                } else if matches!(job.state, JobState::Running | JobState::Blocked) {
                    job.state = JobState::Queued;
                    job.blocked = None;
                }
            }
        } else {
            for job in &mut self.jobs {
                if job.state == JobState::Queued {
                    job.state = JobState::Running;
                }
            }
        }
    }

    /// The jobs, in queue order.
    pub fn jobs(&self) -> &[Job] {
        &self.jobs
    }

    /// The id the next accepted job gets.
    pub fn next_id(&self) -> u32 {
        self.next_id
    }

    /// Whether the queue holds nothing at all.
    pub fn is_empty(&self) -> bool {
        self.jobs.is_empty()
    }

    /// The level a comparator beside the interface reads: 0 for an empty queue, 8 for
    /// one unfinished job and one more for every job behind it, capped at 15.
    ///
    /// The active job is the high bit, so the comparator is on exactly while the
    /// interface has something unfinished; a blocked job is unfinished too and keeps
    /// the signal on, as the readout keeps naming it. The queue cap
    /// ([`MAX_QUEUE`] = 8) exactly fills the rest of the range, so a full queue reads 15.
    pub fn comparator_level(&self) -> i32 {
        if self.jobs.is_empty() {
            return 0;
        }
        (7 + self.jobs.len() as i32).min(15)
    }

    /// The state the interface's `status` block state shows: `idle` for an empty queue,
    /// else the readout's own order - `running` first, then `blocked` - with `queued` for
    /// a queue whose jobs all still wait their turn.
    pub fn status(&self) -> InterfaceStatus {
        if self.jobs.is_empty() {
            return InterfaceStatus::Idle;
        }
        if self.jobs.iter().any(|job| job.state == JobState::Running) {
            return InterfaceStatus::Running;
        }
        if self.jobs.iter().any(|job| job.state == JobState::Blocked) {
            return InterfaceStatus::Blocked;
        }
        InterfaceStatus::Queued
    }

    /// The recipe in `table` for `output`, the first one when several make it.
    pub fn recipe_for<'a>(table: &'a [Recipe], output: &str) -> Option<&'a Recipe> {
        table.iter().find(|recipe| recipe.output == output)
    }

    /// Accept a request, resolving it against `table` and checking that `storage` can pay for the
    /// whole chain it needs. The new job's id is returned; nothing is consumed until it crafts.
    ///
    /// A missing ingredient that is itself craftable becomes a dependency step, planned first and
    /// stored with the job: that is upstream's job dependency graph, bounded by
    /// [`MAX_DEPENDENCY_DEPTH`] and broken at a repeated output id. What the chain has to take
    /// from the slots is reserved at submission, so a second job cannot spend it.
    ///
    /// `output_limit` is the most of the requested item one output slot holds
    /// (the game's `Item.getDefaultMaxStackSize`, read once here): the engine uses it
    /// to decide whether a craft's result fits, and keeps it with the job.
    pub fn submit(
        &mut self,
        table: &[Recipe],
        storage: &Storage,
        request: &Request,
        output_limit: u32,
    ) -> Result<u32, Refusal> {
        if request.count == 0 {
            return Err(Refusal::EmptyRequest);
        }
        if self.jobs.len() >= MAX_QUEUE {
            return Err(Refusal::QueueFull);
        }
        let Some(recipe) = table
            .iter()
            .find(|recipe| recipe.output == request.output && !recipe.is_cooking())
        else {
            return Err(Refusal::UnknownRecipe);
        };
        if recipe.ingredients.is_empty() || recipe.output_count == 0 {
            return Err(Refusal::UnsupportedRecipe);
        }
        let limit = output_limit.max(1);
        let mut free = self.free_inputs(&storage.inputs);
        let mut path = vec![request.output.clone()];
        let steps = match plan_recipe(table, &mut free, recipe, request.count, &mut path, 0, limit)
        {
            Ok(steps) => steps,
            Err(missing) => return Err(Refusal::MissingIngredients(missing)),
        };
        Ok(self.push_job(recipe, request, steps, limit))
    }

    /// Accept a request that may run on the bound machine: a cooking recipe for the
    /// requested output that `charged` (what the machine already holds) or the
    /// interface's slots can pay for becomes the job's machine step; otherwise this is
    /// [`Self::submit`].
    ///
    /// `charged` is the machine's own contents by item id: a furnace already holding a
    /// recipe's ingredients only has to be waited for, not fed.
    pub fn submit_machine(
        &mut self,
        table: &[Recipe],
        storage: &Storage,
        request: &Request,
        output_limit: u32,
        charged: &[(String, u32)],
    ) -> Result<u32, Refusal> {
        if request.count == 0 {
            return Err(Refusal::EmptyRequest);
        }
        if self.jobs.len() >= MAX_QUEUE {
            return Err(Refusal::QueueFull);
        }
        let limit = output_limit.max(1);
        let mut refused = None;
        for recipe in table
            .iter()
            .filter(|recipe| recipe.is_cooking() && recipe.output == request.output)
        {
            let Some(ticks) = recipe.cooking_time else {
                continue;
            };
            if recipe.ingredients.is_empty() || recipe.output_count == 0 {
                continue;
            }
            if ingredients_held(charged, &recipe.ingredients) {
                // The machine already holds the recipe: wait for it and take its output.
                let crafts = request.count.div_ceil(recipe.output_count);
                let step = Step {
                    recipe: recipe.clone(),
                    crafts_needed: crafts,
                    crafts: 0,
                    progress: 0,
                    sink: Sink::Results,
                    limit,
                    machine: Some(Machine {
                        ticks,
                        progress: 0,
                        phase: MachinePhase::Cook,
                    }),
                };
                return Ok(self.push_job(recipe, request, vec![step], limit));
            }
            let mut free = self.free_inputs(&storage.inputs);
            let mut path = vec![request.output.clone()];
            match plan_recipe(table, &mut free, recipe, request.count, &mut path, 0, limit) {
                Ok(mut steps) => {
                    if let Some(step) = steps.last_mut() {
                        step.machine = Some(Machine {
                            ticks,
                            progress: 0,
                            phase: MachinePhase::Feed,
                        });
                    }
                    return Ok(self.push_job(recipe, request, steps, limit));
                }
                Err(missing) => {
                    refused.get_or_insert(Refusal::MissingIngredients(missing));
                }
            }
        }
        match self.submit(table, storage, request, output_limit) {
            Err(Refusal::UnknownRecipe) => match refused {
                Some(refusal) => Err(refusal),
                None => Err(Refusal::UnknownRecipe),
            },
            other => other,
        }
    }

    /// Accept one job into the queue and return its id: the one place that assigns an id and
    /// applies the blocking rule.
    fn push_job(
        &mut self,
        recipe: &Recipe,
        request: &Request,
        steps: Vec<Step>,
        limit: u32,
    ) -> u32 {
        let id = self.next_id;
        self.next_id = self.next_id.saturating_add(1);
        self.jobs.push(Job {
            id,
            priority: request.priority,
            recipe: recipe.clone(),
            output_limit: limit,
            requested: request.count,
            produced: 0,
            steps,
            // The first job starts at once; while blocking is on a later one waits its
            // turn (upstream's blocking mode, which is the default) unless its priority
            // puts it ahead of the running one.
            state: if self.blocking && !self.jobs.is_empty() {
                JobState::Queued
            } else {
                JobState::Running
            },
            blocked: None,
        });
        self.normalize();
        id
    }

    /// The ingredient slots as a new job would find them once every queued job has run: the
    /// simulation walks each job's remaining steps in order, takes what they consume and adds what
    /// their dependency steps produce, so a chain's intermediate output is not counted twice.
    fn free_inputs(&self, inputs: &[Option<Stack>]) -> Vec<Option<Stack>> {
        let mut free = inputs.to_vec();
        for job in &self.jobs {
            for step in &job.steps {
                let left = step.crafts_needed.saturating_sub(step.crafts);
                if left == 0 {
                    continue;
                }
                if step
                    .machine
                    .as_ref()
                    .is_some_and(|machine| machine.phase != MachinePhase::Feed)
                {
                    // Its ingredients are in the machine now, not in the interface's slots.
                    continue;
                }
                for (candidates, cells) in cell_groups(&step.recipe.ingredients) {
                    let _ = reserve(&mut free, &candidates, cells.saturating_mul(left));
                }
                if step.sink == Sink::Inputs {
                    add_output(
                        &mut free,
                        &step.recipe.output,
                        left.saturating_mul(step.recipe.output_count),
                        step.limit,
                    );
                }
            }
        }
        free
    }

    /// Drop every job the interface has not finished. The number dropped is
    /// returned; the ingredients stay in the slots, where the caller finds them.
    pub fn cancel(&mut self) -> usize {
        let dropped = self.jobs.len();
        self.jobs.clear();
        dropped
    }

    /// Drop one job by id and keep the rest of the queue (upstream's
    /// `ICraftingInterface.cancelCraftingJob(channel, craftingJobId)`).
    ///
    /// The job's reservation is released because [`Self::free_inputs`] simulates only the
    /// jobs that remain, and with blocking on the next job takes the slot. Like
    /// [`Self::cancel`], the ingredients stay in the slots. Returns the dropped job's id,
    /// or `None` when the queue holds no such job (nothing changes then).
    pub fn cancel_job(&mut self, id: u32) -> Option<u32> {
        let index = self.jobs.iter().position(|job| job.id == id)?;
        let dropped = self.jobs.remove(index);
        self.normalize();
        Some(dropped.id)
    }

    /// What the blocked jobs still lack, as their cells' candidate ids and the amount
    /// each cell needs beyond what the slots held when it blocked.
    ///
    /// A bridge to an outside container pulls exactly this: a job that stopped on
    /// missing ingredients names what to fetch, and the next tick retries it.
    pub fn deficits(&self) -> Vec<Missing> {
        let mut deficits = Vec::new();
        for job in &self.jobs {
            if let Some(Blocked::MissingIngredients(missing)) = &job.blocked {
                deficits.extend(missing.iter().cloned());
            }
        }
        deficits
    }

    /// Fill in the remainders of `job`'s steps from `remainder`, which answers what
    /// consuming one `item` leaves behind. Called once, at submission: a job keeps its
    /// remainders for its life, as it keeps its recipe, even if the item's data changes.
    /// A step that consumes nothing with a remainder keeps an empty table.
    pub fn resolve_remainders(
        &mut self,
        job: u32,
        mut remainder: impl FnMut(&str) -> Option<Stack>,
    ) {
        let Some(job) = self.jobs.iter_mut().find(|entry| entry.id == job) else {
            return;
        };
        for step in &mut job.steps {
            let mut pairs: Vec<(String, String, u32)> = Vec::new();
            for cell in &step.recipe.ingredients {
                for item in cell {
                    if pairs.iter().any(|(known, _, _)| known == item) {
                        continue;
                    }
                    if let Some(left) = remainder(item) {
                        pairs.push((item.clone(), left.item, left.count));
                    }
                }
            }
            step.recipe.remainders = pairs;
        }
        // The job's own recipe is its last step's, as the saved form assumes: keep the
        // copy in step so a save and a reload compare equal.
        if let Some(last) = job.steps.last() {
            job.recipe = last.recipe.clone();
        }
    }

    /// Advance the queue by one tick, crafting into `storage`.
    ///
    /// One craft takes [`TICKS_PER_CRAFT`] ticks; the ingredients are consumed and the
    /// result inserted only on the tick a craft completes, so a job that cannot finish
    /// a craft leaves the slots untouched. A step's product goes to the result slots for
    /// the requested recipe, and to the ingredient slots for a dependency.
    ///
    /// Blocking on (the default), one job advances: the first running or blocked one,
    /// or the next in line when none is. Off, every job advances in queue order.
    pub fn tick(&mut self, storage: &mut Storage) -> Vec<Event> {
        if self.blocking {
            let Some(index) = self.active() else {
                return self.start_next();
            };
            return self.advance(index, storage);
        }
        let ids: Vec<u32> = self.jobs.iter().map(|job| job.id).collect();
        let mut events = Vec::new();
        for id in ids {
            // A job can finish (and leave the queue) before the later ids are served.
            let Some(index) = self.jobs.iter().position(|job| job.id == id) else {
                continue;
            };
            events.extend(self.advance(index, storage));
        }
        events
    }

    /// One job's tick, at `index`.
    fn advance(&mut self, index: usize, storage: &mut Storage) -> Vec<Event> {
        if self.jobs[index].state == JobState::Blocked {
            // A blocked job retries every tick: the missing ingredient may arrive in a
            // hopper, or the output slot may empty.
            let Some(step_index) = self.jobs[index].current_index() else {
                return Vec::new();
            };
            if self.jobs[index].steps[step_index].machine.is_some() {
                return self.retry_machine(index, step_index, storage);
            }
            let step = &self.jobs[index].steps[step_index];
            let (sink, limit) = (step.sink, step.limit);
            let recipe = step.recipe.clone();
            let Ok(next) = plan_craft(&recipe, storage, sink, limit) else {
                return Vec::new();
            };
            *storage = next;
            self.jobs[index].state = JobState::Running;
            self.jobs[index].blocked = None;
            let id = self.jobs[index].id;
            let mut events = vec![Event::Unblocked { job: id }];
            events.extend(self.finish_craft(index, step_index));
            return events;
        }
        let Some(step_index) = self.jobs[index].current_index() else {
            return Vec::new();
        };
        if self.jobs[index].steps[step_index].machine.is_some() {
            return self.advance_machine(index, step_index, storage);
        }
        let step = &self.jobs[index].steps[step_index];
        let (progress, sink, limit) = (step.progress, step.sink, step.limit);
        let recipe = step.recipe.clone();
        if progress + 1 < TICKS_PER_CRAFT {
            let job = &mut self.jobs[index];
            job.steps[step_index].progress = progress + 1;
            return vec![Event::Advanced {
                job: job.id,
                progress: progress + 1,
            }];
        }
        match plan_craft(&recipe, storage, sink, limit) {
            Err(blocked) => {
                let job = &mut self.jobs[index];
                job.state = JobState::Blocked;
                job.blocked = Some(blocked);
                vec![Event::Blocked { job: job.id }]
            }
            Ok(next) => {
                *storage = next;
                self.finish_craft(index, step_index)
            }
        }
    }

    /// A blocked machine step's retry: the ingredients may have come back to the slots.
    fn retry_machine(&mut self, index: usize, step_index: usize, storage: &Storage) -> Vec<Event> {
        let recipe = self.jobs[index].steps[step_index].recipe.clone();
        let Err(missing) = machine_feed(&recipe, &storage.inputs) else {
            self.jobs[index].state = JobState::Running;
            self.jobs[index].blocked = None;
            return vec![Event::Unblocked {
                job: self.jobs[index].id,
            }];
        };
        let job = &mut self.jobs[index];
        job.blocked = Some(Blocked::MissingIngredients(missing));
        Vec::new()
    }

    /// A running machine step's tick: check the feed, count the cooking time, or wait for
    /// the glue to take the output. The interface's slots are never consumed here.
    fn advance_machine(
        &mut self,
        index: usize,
        step_index: usize,
        storage: &Storage,
    ) -> Vec<Event> {
        let phase = self.jobs[index].steps[step_index]
            .machine
            .as_ref()
            .map(|machine| machine.phase)
            .unwrap_or(MachinePhase::Feed);
        match phase {
            MachinePhase::Feed => {
                let recipe = self.jobs[index].steps[step_index].recipe.clone();
                match machine_feed(&recipe, &storage.inputs) {
                    Ok(_) => Vec::new(),
                    Err(missing) => {
                        let job = &mut self.jobs[index];
                        job.state = JobState::Blocked;
                        job.blocked = Some(Blocked::MissingIngredients(missing));
                        vec![Event::Blocked { job: job.id }]
                    }
                }
            }
            MachinePhase::Cook => {
                let job_id = self.jobs[index].id;
                let machine = self.jobs[index].steps[step_index]
                    .machine
                    .as_mut()
                    .expect("a machine step has its machine");
                machine.progress = machine.progress.saturating_add(1);
                if machine.progress >= machine.ticks {
                    machine.progress = machine.ticks;
                    machine.phase = MachinePhase::Take;
                }
                let progress = machine.progress;
                vec![Event::Advanced {
                    job: job_id,
                    progress,
                }]
            }
            // The glue takes the output; the engine waits.
            MachinePhase::Take => Vec::new(),
        }
    }

    /// What the bound machine needs right now: the first running job's machine step that is
    /// ready to be fed or collected. `None` while it is cooking, or when no step runs on a
    /// machine.
    pub fn machine_action(&self) -> Option<MachineAction> {
        self.jobs
            .iter()
            .filter(|job| job.state == JobState::Running)
            .find_map(|job| {
                let step = job.current_index()?;
                match job.steps[step].machine.as_ref()?.phase {
                    MachinePhase::Feed => Some(MachineAction::Feed { job: job.id, step }),
                    MachinePhase::Cook => None,
                    MachinePhase::Take => Some(MachineAction::Collect { job: job.id, step }),
                }
            })
    }

    /// Record that the glue moved the step's ingredients into the machine: it starts
    /// cooking. Answers whether the step was waiting to be fed.
    pub fn machine_fed(&mut self, job: u32, step: usize) -> bool {
        let Some(entry) = self.jobs.iter_mut().find(|entry| entry.id == job) else {
            return false;
        };
        let Some(machine) = entry
            .steps
            .get_mut(step)
            .and_then(|step| step.machine.as_mut())
        else {
            return false;
        };
        if machine.phase != MachinePhase::Feed {
            return false;
        }
        machine.phase = MachinePhase::Cook;
        machine.progress = 0;
        true
    }

    /// Record that the glue took the machine's output: the craft finishes, and the job
    /// moves to its next step or leaves the queue. Answers whether the step was waiting
    /// for its output.
    pub fn machine_collected(&mut self, job: u32, step: usize) -> bool {
        let Some(index) = self.jobs.iter().position(|entry| entry.id == job) else {
            return false;
        };
        let ready = self.jobs[index].steps.get(step).is_some_and(|step| {
            step.machine
                .as_ref()
                .is_some_and(|machine| machine.phase == MachinePhase::Take)
        });
        if !ready {
            return false;
        }
        self.finish_craft(index, step);
        true
    }

    /// Record that the craft of `steps[step_index]` completed and its product is in `storage`:
    /// count it, emit the event, and finish the job (or move it to its next step).
    fn finish_craft(&mut self, index: usize, step_index: usize) -> Vec<Event> {
        let (id, produced, finished, event) = {
            let job = &mut self.jobs[index];
            let step = &mut job.steps[step_index];
            step.crafts += 1;
            step.progress = 0;
            if let Some(machine) = step.machine.as_mut() {
                machine.phase = MachinePhase::Feed;
                machine.progress = 0;
            }
            let event = if step.sink == Sink::Results {
                job.produced = job.produced.saturating_add(step.recipe.output_count);
                Event::Crafted {
                    job: job.id,
                    produced: job.produced,
                    requested: job.requested,
                }
            } else {
                Event::DependencyCrafted {
                    job: job.id,
                    step: step_index,
                }
            };
            (job.id, job.produced, job.is_finished(), event)
        };
        let mut events = vec![event];
        if finished {
            self.jobs.remove(index);
            events.push(Event::Finished { job: id, produced });
            events.extend(self.start_next());
        }
        events
    }

    /// The readout `/integratedcrafting status` prints: one line for the interface,
    /// then one for each job that is not waiting its turn.
    pub fn readout(&self, at: [i32; 3]) -> Vec<String> {
        let [x, y, z] = at;
        let summary = self.summary();
        let target = match self.target {
            Some(side) => format!(", target {}", side.name()),
            None => String::new(),
        };
        let queued = self
            .jobs
            .iter()
            .filter(|job| job.state == JobState::Queued)
            .count();
        let head = if queued == 0 {
            format!("Integrated Crafting: interface at {x},{y},{z}: {summary}{target}")
        } else {
            format!(
                "Integrated Crafting: interface at {x},{y},{z}: {summary}{target} ({queued} queued)"
            )
        };
        let mut lines = vec![head];
        for job in &self.jobs {
            let id = job.id;
            // A default request keeps the line it always had; a priority is named after it.
            let priority = if job.priority == 0 {
                String::new()
            } else {
                format!(", priority {}", job.priority)
            };
            if let Some(blocked) = &job.blocked {
                lines.push(format!(
                    "Integrated Crafting: job {id}: blocked: {}{priority}",
                    blocked.line()
                ));
                continue;
            }
            if job.state == JobState::Queued {
                lines.push(format!("Integrated Crafting: job {id}: queued{priority}"));
                continue;
            }
            let Some(index) = job.current_index() else {
                continue;
            };
            let step = &job.steps[index];
            // A chain names the step it is on; a plain request keeps the line it always had.
            let step_tag = if job.steps.len() > 1 {
                format!(", step {}/{}", index + 1, job.steps.len())
            } else {
                String::new()
            };
            let state = match &step.machine {
                Some(machine) => match machine.phase {
                    MachinePhase::Feed => "machine feeding".to_owned(),
                    MachinePhase::Cook => {
                        format!("machine cooking {}/{}", machine.progress, machine.ticks)
                    }
                    MachinePhase::Take => "machine waiting for the output".to_owned(),
                },
                None => format!(
                    "craft {}/{}, progress {}/{TICKS_PER_CRAFT}",
                    step.crafts, step.crafts_needed, step.progress
                ),
            };
            lines.push(format!(
                "Integrated Crafting: job {id}: {} x{} (recipe {}{step_tag}), {state}, produced {}{priority}",
                job.recipe.output, job.requested, step.recipe.id, job.produced
            ));
        }
        lines
    }

    /// The head line's summary: what the interface is doing. One job keeps the singular
    /// wording it always had; with blocking off both jobs are named as running.
    fn summary(&self) -> String {
        let running = self.ids_in(JobState::Running);
        let blocked = self.ids_in(JobState::Blocked);
        if !running.is_empty() {
            format!("running {} {}", job_word(&running), join_ids(&running))
        } else if !blocked.is_empty() {
            format!("blocked {} {}", job_word(&blocked), join_ids(&blocked))
        } else {
            "idle".to_owned()
        }
    }

    /// The ids of the jobs in `state`, in queue order.
    fn ids_in(&self, state: JobState) -> Vec<u32> {
        self.jobs
            .iter()
            .filter(|job| job.state == state)
            .map(|job| job.id)
            .collect()
    }

    /// The job the interface is working on, if any.
    fn active(&self) -> Option<usize> {
        self.jobs
            .iter()
            .position(|job| matches!(job.state, JobState::Running | JobState::Blocked))
    }

    /// Begin the jobs waiting their turn: one while blocking is on, every one when off.
    fn start_next(&mut self) -> Vec<Event> {
        let mut events = Vec::new();
        for index in 0..self.jobs.len() {
            if self.jobs[index].state != JobState::Queued {
                continue;
            }
            self.jobs[index].state = JobState::Running;
            events.push(Event::Started {
                job: self.jobs[index].id,
            });
            if self.blocking {
                break;
            }
        }
        events
    }
}

/// `job` for one id, `jobs` for several.
fn job_word(ids: &[u32]) -> &'static str {
    if ids.len() == 1 { "job" } else { "jobs" }
}

/// The ids as the readout lists them, `1, 2`.
fn join_ids(ids: &[u32]) -> String {
    ids.iter()
        .map(u32::to_string)
        .collect::<Vec<_>>()
        .join(", ")
}

/// The ingredient cells grouped by the items that fit them: a shaped recipe with two cells of the
/// same item asks for two per craft, so the group carries how many cells it stands for.
fn cell_groups(ingredients: &[Vec<String>]) -> Vec<(Vec<String>, u32)> {
    let mut groups: Vec<(Vec<String>, u32)> = Vec::new();
    for cell in ingredients {
        match groups.iter_mut().find(|(known, _)| known == cell) {
            Some((_, cells)) => *cells += 1,
            None => groups.push((cell.clone(), 1)),
        }
    }
    groups
}

/// Take up to `need` items that fit `candidates` out of `free`, in slot order, and return how
/// many were taken. Slots that cannot pay keep what they have (a job already blocked does not
/// reserve what is not there).
fn reserve(free: &mut [Option<Stack>], candidates: &[String], need: u32) -> u32 {
    let mut taken = 0;
    for slot in free.iter_mut() {
        let Some(stack) = slot else {
            continue;
        };
        if !candidates.contains(&stack.item) {
            continue;
        }
        let take = stack.count.min(need - taken);
        stack.count -= take;
        taken += take;
        if taken == need {
            break;
        }
    }
    taken
}

/// Add `count` of `item` to the free slots, merging into stacks of the same item first and then
/// filling empty slots. What does not fit is dropped: the engine's own craft would block, so no
/// later job can spend it either way.
fn add_output(free: &mut [Option<Stack>], item: &str, count: u32, limit: u32) {
    let mut remaining = count;
    for slot in free.iter_mut() {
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
            return;
        }
    }
    while remaining > 0 {
        let Some(empty) = free.iter().position(Option::is_none) else {
            return;
        };
        let add = limit.min(remaining);
        free[empty] = Some(Stack::new(item.to_owned(), add));
        remaining -= add;
    }
}

/// Plan the steps that make `count` of `recipe`'s output, dependencies first.
///
/// `free` is what the slots can still give; every leaf item the plan takes is removed from it, so
/// two sibling dependencies cannot spend the same item. A missing cell whose item is craftable
/// becomes a dependency, tried candidate by candidate (the cell's item ids are sorted by the
/// caller) until one plans within `free`; the first failure's cell is what a refused request
/// reports. `path` holds the outputs on the current chain, so a recipe that needs itself is not
/// followed. `depth` is 0 for the requested recipe and the number of dependencies below it.
fn plan_recipe(
    table: &[Recipe],
    free: &mut Vec<Option<Stack>>,
    recipe: &Recipe,
    count: u32,
    path: &mut Vec<String>,
    depth: usize,
    top_limit: u32,
) -> Result<Vec<Step>, Vec<Missing>> {
    let crafts = count.div_ceil(recipe.output_count);
    if crafts == 0 {
        return Ok(Vec::new());
    }
    let mut steps = Vec::new();
    let mut missing = Vec::new();
    for (candidates, cells) in cell_groups(&recipe.ingredients) {
        let need = cells.saturating_mul(crafts);
        let taken = reserve(free, &candidates, need);
        let shortfall = need - taken;
        if shortfall == 0 {
            continue;
        }
        let mut planned = false;
        for candidate in &candidates {
            if path.contains(candidate) || depth + 1 > MAX_DEPENDENCY_DEPTH {
                continue;
            }
            let Some(child) = Engine::recipe_for(table, candidate) else {
                continue;
            };
            if child.is_cooking() {
                // A cooking recipe runs on a machine; it can never stand in for the
                // crafting table inside a chain.
                continue;
            }
            if child.ingredients.is_empty() || child.output_count == 0 {
                continue;
            }
            let mut trial = free.clone();
            path.push(candidate.clone());
            let attempt = plan_recipe(
                table,
                &mut trial,
                child,
                shortfall,
                path,
                depth + 1,
                top_limit,
            );
            path.pop();
            if let Ok(child_steps) = attempt {
                *free = trial;
                steps.extend(child_steps);
                planned = true;
                break;
            }
        }
        if !planned {
            missing.push(Missing {
                candidates,
                needed: need,
                have: taken,
            });
        }
    }
    if !missing.is_empty() {
        return Err(missing);
    }
    steps.push(Step {
        recipe: recipe.clone(),
        crafts_needed: crafts,
        crafts: 0,
        progress: 0,
        // The requested recipe's product waits in the result slots; a dependency's goes back to
        // the ingredient slots for the step above it.
        sink: if depth == 0 {
            Sink::Results
        } else {
            Sink::Inputs
        },
        limit: if depth == 0 {
            top_limit
        } else {
            DEFAULT_OUTPUT_LIMIT
        },
        machine: None,
    });
    Ok(steps)
}

/// The block entity key holding the mirror: what the interface last wrote into its container.
///
/// It is the one saved key that must not travel on the interface's dropped item: the placed
/// block's container is a new one, so a carried mirror would read as an outside change on the
/// first tick and wipe the restored slots (see [`merge_container`]).
pub const MIRROR_KEY: &str = "ic_mirror";

/// Whether a saved block entity key travels on the interface's dropped item: every key it
/// persists except the container mirror ([`MIRROR_KEY`]).
pub fn carried_key(key: &str) -> bool {
    key != MIRROR_KEY
}

/// Fold an external change to the interface's container into its saved slots.
///
/// The interface keeps its 13 slots in its saved compound (the one place both a command and the
/// tick can read and write) and mirrors them into the block entity's item container, which is what
/// hoppers reach. `mirror` is what it last wrote there: a slot whose container value differs from
/// the mirror was changed from outside — a hopper put something in, or took something out — and
/// that value wins; every other slot keeps the saved value, so a container the game has not
/// refreshed never overwrites a job's ingredients. A saved slot past the container's length keeps
/// its value, and a container slot past the saved length is taken.
pub fn merge_container(
    saved: &[Option<Stack>],
    mirror: &[Option<Stack>],
    container: &[Option<Stack>],
) -> Vec<Option<Stack>> {
    let len = saved.len().max(container.len());
    (0..len)
        .map(|slot| {
            let held = container.get(slot).cloned().flatten();
            let shown = mirror.get(slot).cloned().flatten();
            if held != shown {
                held
            } else {
                saved.get(slot).cloned().flatten()
            }
        })
        .collect()
}

/// What to take from an outside container to pay a blocked job's deficits: for each cell,
/// in order, the first candidate the container still holds, up to what the cell lacks.
///
/// `available` is the container's contents by item id and is spent as the plan grows, so
/// two cells that accept the same item cannot both count the same stack. A cell the
/// container cannot pay is left for the caller to report as a refusal.
pub fn pull_plan(missing: &[Missing], available: &[(String, u32)]) -> Vec<(String, u32)> {
    let mut left: Vec<(String, u32)> = available.to_vec();
    let mut plan: Vec<(String, u32)> = Vec::new();
    for one in missing {
        let mut want = one.needed.saturating_sub(one.have);
        if want == 0 {
            continue;
        }
        for candidate in &one.candidates {
            let Some((_, held)) = left
                .iter_mut()
                .find(|(item, count)| item == candidate && *count > 0)
            else {
                continue;
            };
            let take = want.min(*held);
            *held -= take;
            want -= take;
            match plan.iter_mut().find(|(item, _)| item == candidate) {
                Some((_, count)) => *count += take,
                None => plan.push((candidate.clone(), take)),
            }
            if want == 0 {
                break;
            }
        }
    }
    plan
}

/// One craft's result on copies of the slots, or why it cannot happen.
///
/// Both the ingredients and the output are planned before anything is applied, so a
/// craft that cannot finish consumes nothing. A dependency's product goes to the
/// ingredient slots (where the step above it spends it); the requested recipe's goes to
/// the result slots.
fn plan_craft(
    recipe: &Recipe,
    storage: &Storage,
    sink: Sink,
    output_limit: u32,
) -> Result<Storage, Blocked> {
    let mut left = storage.inputs.to_vec();
    let mut taken: Vec<(Vec<String>, u32)> = Vec::new();
    let mut remainders: Vec<(String, u32)> = Vec::new();
    for cell in &recipe.ingredients {
        let Some(index) = left.iter().position(|slot| {
            slot.as_ref()
                .is_some_and(|stack| stack.count > 0 && cell.contains(&stack.item))
        }) else {
            match taken.iter_mut().find(|(candidates, _)| candidates == cell) {
                Some((_, count)) => *count += 1,
                None => taken.push((cell.clone(), 1)),
            }
            continue;
        };
        let slot = left[index]
            .as_mut()
            .expect("the slot was matched as a stack above");
        if let Some((left_item, left_count)) = recipe.remainder_of(&slot.item) {
            remainders.push((left_item.to_owned(), left_count));
        }
        slot.count -= 1;
        if slot.count == 0 {
            left[index] = None;
        }
    }
    if !taken.is_empty() {
        let missing = taken
            .into_iter()
            .map(|(candidates, needed)| Missing {
                candidates,
                needed,
                have: 0,
            })
            .collect();
        return Err(Blocked::MissingIngredients(missing));
    }

    // What the consumed items leave behind goes back into the ingredient slots, one
    // empty slot per remainder: the engine has no stack limit for an arbitrary item,
    // so a remainder never merges into a stack already there (recorded in notes.md).
    // A craft whose remainders do not fit is refused whole, like every other craft.
    for (item, count) in remainders {
        let Some(empty) = left.iter().position(Option::is_none) else {
            return Err(Blocked::InputFull);
        };
        left[empty] = Some(Stack::new(item, count));
    }

    let mut filled = match sink {
        Sink::Inputs => left.clone(),
        Sink::Results => storage.outputs.to_vec(),
    };
    let mut remaining = recipe.output_count;
    for slot in &mut filled {
        let Some(stack) = slot else {
            continue;
        };
        if stack.item != recipe.output || stack.count >= output_limit {
            continue;
        }
        let room = output_limit - stack.count;
        let add = room.min(remaining);
        stack.count += add;
        remaining -= add;
        if remaining == 0 {
            break;
        }
    }
    while remaining > 0 {
        let Some(empty) = filled.iter().position(Option::is_none) else {
            return Err(match sink {
                Sink::Inputs => Blocked::InputFull,
                Sink::Results => Blocked::OutputFull,
            });
        };
        let add = output_limit.min(remaining);
        filled[empty] = Some(Stack::new(recipe.output.clone(), add));
        remaining -= add;
    }
    Ok(match sink {
        Sink::Inputs => Storage::new(filled, storage.outputs.clone()),
        Sink::Results => Storage::new(left, filled),
    })
}

/// The output a smithing transform's result template describes: the template's own item
/// when it names one, else the first of the base's items (the base supplies the inherited
/// item), and the template's count. `None` when nothing names the result or the count is
/// zero (no recipe).
pub fn smithing_output(
    template_item: Option<&str>,
    base_items: &[&str],
    count: u32,
) -> Option<(String, u32)> {
    if count == 0 {
        return None;
    }
    let item = template_item.or_else(|| base_items.first().copied())?;
    Some((item.to_owned(), count))
}

/// What the interface must move into the machine to run one craft of `recipe`, from its
/// ingredient slots: per slot, the stack to take (cells that share a slot are one entry).
/// The cells the slots cannot pay are returned as missing, as a craft's are.
pub fn machine_feed(
    recipe: &Recipe,
    inputs: &[Option<Stack>],
) -> Result<Vec<(usize, Stack)>, Vec<Missing>> {
    let mut left = inputs.to_vec();
    let mut moves: Vec<(usize, Stack)> = Vec::new();
    let mut missing: Vec<Missing> = Vec::new();
    for (candidates, cells) in cell_groups(&recipe.ingredients) {
        let mut unpaid = 0;
        for _ in 0..cells {
            let Some(index) = left.iter().position(|slot| {
                slot.as_ref()
                    .is_some_and(|stack| stack.count > 0 && candidates.contains(&stack.item))
            }) else {
                unpaid += 1;
                continue;
            };
            let slot = left[index]
                .as_mut()
                .expect("the slot was matched as a stack above");
            let item = slot.item.clone();
            slot.count -= 1;
            if slot.count == 0 {
                left[index] = None;
            }
            match moves.iter_mut().find(|(at, _)| *at == index) {
                Some((_, stack)) => stack.count += 1,
                None => moves.push((index, Stack::new(item, 1))),
            }
        }
        if unpaid > 0 {
            missing.push(Missing {
                candidates,
                needed: unpaid,
                have: 0,
            });
        }
    }
    if missing.is_empty() {
        Ok(moves)
    } else {
        Err(missing)
    }
}

/// Whether `held` (item id and amount) pays for every cell of `ingredients`: the machine
/// already holds the recipe.
pub fn ingredients_held(held: &[(String, u32)], ingredients: &[Vec<String>]) -> bool {
    let mut left = held.to_vec();
    for (candidates, cells) in cell_groups(ingredients) {
        let mut need = cells;
        for (item, count) in left.iter_mut() {
            if need == 0 {
                break;
            }
            if *count == 0 || !candidates.contains(item) {
                continue;
            }
            let take = (*count).min(need);
            *count -= take;
            need -= take;
        }
        if need > 0 {
            return false;
        }
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A one-log-to-four-planks recipe, the tutorial's example.
    fn planks() -> Recipe {
        Recipe::new(
            "minecraft:oak_planks",
            vec![vec!["minecraft:oak_log".to_owned()]],
            "minecraft:oak_planks",
            4,
        )
    }

    /// Two sticks per two planks, the vanilla recipe.
    fn sticks() -> Recipe {
        Recipe::new(
            "minecraft:stick",
            vec![
                vec!["minecraft:oak_planks".to_owned()],
                vec!["minecraft:oak_planks".to_owned()],
            ],
            "minecraft:stick",
            4,
        )
    }

    fn slots(inputs: &[(&str, u32)], outputs: &[(&str, u32)]) -> Storage {
        Storage::new(
            inputs
                .iter()
                .map(|(item, count)| Some(Stack::new(*item, *count)))
                .collect(),
            outputs
                .iter()
                .map(|(item, count)| Some(Stack::new(*item, *count)))
                .collect(),
        )
    }

    fn good_outputs() -> Vec<Option<Stack>> {
        vec![None, None]
    }

    /// The interface's nine ingredient slots, as the block entity declares them: a chain needs
    /// room for a dependency's product beside the items the next step spends.
    fn grid(entries: &[Option<(&str, u32)>]) -> Vec<Option<Stack>> {
        let mut slots: Vec<Option<Stack>> = entries
            .iter()
            .map(|entry| entry.map(|(item, count)| Stack::new(item, count)))
            .collect();
        slots.resize(9, None);
        slots
    }

    #[test]
    fn the_queue_has_a_cap() {
        // Eight logs, eight jobs of one log each: the ninth is refused, so a player cannot grow
        // the saved compound (and the per-tick rebuild of it) without limit.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 64)], &[]);
        for _ in 0..MAX_QUEUE {
            engine
                .submit(
                    &[planks()],
                    &storage,
                    &Request::new("minecraft:oak_planks", 4),
                    64,
                )
                .expect("the queue has room");
        }
        assert_eq!(engine.jobs().len(), MAX_QUEUE);
        assert_eq!(
            engine
                .submit(
                    &[planks()],
                    &storage,
                    &Request::new("minecraft:oak_planks", 4),
                    64
                )
                .expect_err("the queue is full"),
            Refusal::QueueFull
        );
        assert_eq!(
            engine.jobs().len(),
            MAX_QUEUE,
            "a refused request queues nothing"
        );
        assert_eq!(MAX_QUEUE, 8, "the cap the readout and the refusal name");
    }

    #[test]
    fn a_queued_job_reserves_the_ingredients_it_still_needs() {
        // Two logs in the slots. The first job needs both for eight planks, so the second job
        // cannot claim the same logs again: it is refused with the deficit that is actually left.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 2)], &[]);
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("two logs pay for eight planks");
        let refusal = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect_err("the first job reserved both logs");
        assert_eq!(
            refusal,
            Refusal::MissingIngredients(vec![Missing {
                candidates: vec!["minecraft:oak_log".to_owned()],
                needed: 1,
                have: 0,
            }]),
            "the refusal counts what the queue has already reserved"
        );
        assert_eq!(engine.jobs().len(), 1);
    }

    #[test]
    fn a_reservation_is_released_as_the_job_crafts() {
        // One job for eight planks over four logs: after its first craft, the log it consumed is
        // free for a second job, so the reservation tracks the remaining crafts, not the whole job.
        let mut engine = Engine::new();
        let mut storage = slots(&[("minecraft:oak_log", 4)], &[]);
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("four logs are more than the two the job needs");
        for _ in 0..TICKS_PER_CRAFT {
            engine.tick(&mut storage);
        }
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("the first job has one craft left and the slots still hold three logs");
    }

    #[test]
    fn an_external_change_to_the_container_wins_over_the_saved_slots() {
        // The interface keeps its slots in its saved data and mirrors them into the container the
        // hoppers reach. A slot that no longer holds what the mirror says was changed from
        // outside (a hopper put something in, or took something out): it wins. Every other slot
        // keeps the saved value, so a stale container never overwrites the job's ingredients.
        let saved = vec![
            Some(Stack::new("minecraft:oak_log", 2)),
            None,
            Some(Stack::new("minecraft:oak_planks", 4)),
        ];
        let mirror = vec![
            Some(Stack::new("minecraft:oak_log", 2)),
            None,
            Some(Stack::new("minecraft:oak_planks", 4)),
        ];
        let container = vec![
            Some(Stack::new("minecraft:oak_log", 1)), // a hopper took one
            Some(Stack::new("minecraft:stick", 3)),   // a hopper put some in
            Some(Stack::new("minecraft:oak_planks", 4)),
        ];
        assert_eq!(
            merge_container(&saved, &mirror, &container),
            vec![
                Some(Stack::new("minecraft:oak_log", 1)),
                Some(Stack::new("minecraft:stick", 3)),
                Some(Stack::new("minecraft:oak_planks", 4)),
            ]
        );
    }

    #[test]
    fn a_first_tick_takes_the_container_as_it_stands() {
        // Nothing mirrored yet (a block entity saved before this build): the container is the
        // truth, so an interface that already holds items keeps them.
        let container = vec![Some(Stack::new("minecraft:oak_log", 3))];
        assert_eq!(
            merge_container(&[], &[], &container),
            vec![Some(Stack::new("minecraft:oak_log", 3))]
        );
        // A container shorter than the storage keeps the saved slots past its length.
        let saved = vec![None, Some(Stack::new("minecraft:stone", 1))];
        assert_eq!(merge_container(&saved, &[], &[]), saved);
        // But a slot the mirror showed and the container no longer holds was emptied outside.
        assert_eq!(merge_container(&saved, &saved, &[]), vec![None, None]);
    }

    #[test]
    fn the_carried_form_leaves_the_container_mirror_behind() {
        // A broken interface's item carries the interface's saved compound: everything it
        // persists, never the mirror of what it last wrote into a container that no longer
        // exists beside it.
        assert!(
            !carried_key(MIRROR_KEY),
            "the mirror describes the broken container"
        );
        for key in ["ic_slots", "jobs", "next_job", "blocking", "target"] {
            assert!(carried_key(key), "{key} is the interface's own state");
        }
    }

    #[test]
    fn a_restored_interface_keeps_its_slots_on_the_first_tick() {
        // The placed item's saved slots meet a fresh, empty container. With no mirror
        // carried, nothing there looks like an outside change, so the slots stay.
        let saved = vec![
            Some(Stack::new("minecraft:oak_log", 2)),
            None,
            None,
            Some(Stack::new("minecraft:oak_planks", 4)),
        ];
        assert_eq!(
            merge_container(&saved, &[], &[]),
            saved,
            "an empty container with no mirror keeps the restored slots"
        );
        // The counterfactual: a mirror carried with the item would make that empty
        // container look like an outside change and wipe every restored slot.
        assert_eq!(merge_container(&saved, &saved, &[]), vec![None; 4]);
    }

    #[test]
    fn a_player_must_be_within_reach_of_the_interface() {
        let at = [300, 101, 0];
        assert!(
            within_reach([300.5, 101.0, 0.5], at, REACH_BLOCKS),
            "standing in it"
        );
        assert!(
            within_reach([300.5, 101.0, 5.0], at, REACH_BLOCKS),
            "five blocks away"
        );
        assert!(
            !within_reach([300.5, 101.0, 40.0], at, REACH_BLOCKS),
            "across the arena"
        );
        assert!(
            !within_reach([300.5, 140.0, 0.5], at, REACH_BLOCKS),
            "far above it"
        );
        assert_eq!(
            REACH_BLOCKS, 6.0,
            "vanilla's 4.5-block reach plus its own 1-block buffer"
        );
    }

    #[test]
    fn a_submitted_job_completes_and_consumes_its_ingredients() {
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 2))],
            good_outputs(),
        );
        let id = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("two logs pay for eight planks");

        let mut events: Vec<Event> = Vec::new();
        for _ in 0..(TICKS_PER_CRAFT * 2) {
            events.extend(engine.tick(&mut storage));
        }
        assert_eq!(
            events.last(),
            Some(&Event::Finished {
                job: id,
                produced: 8
            })
        );
        assert_eq!(storage.inputs, vec![None]);
        assert_eq!(
            storage.outputs,
            vec![Some(Stack::new("minecraft:oak_planks", 8)), None]
        );
        assert!(engine.is_empty(), "a finished job leaves the queue");
    }

    #[test]
    fn a_job_with_a_missing_ingredient_is_refused_at_submission() {
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_planks", 1)], &[]);
        let refusal = engine
            .submit(
                &[sticks()],
                &storage,
                &Request::new("minecraft:stick", 4),
                64,
            )
            .expect_err("one plank cannot pay for two cells");
        assert_eq!(
            refusal,
            Refusal::MissingIngredients(vec![Missing {
                candidates: vec!["minecraft:oak_planks".to_owned()],
                needed: 2,
                have: 1,
            }])
        );
        assert!(engine.is_empty(), "a refused request queues nothing");
    }

    #[test]
    fn a_job_larger_than_the_supplied_ingredients_is_refused_with_the_deficit() {
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 3)], &[]);
        let refusal = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 100),
                64,
            )
            .expect_err("25 logs are needed for 100 planks");
        assert_eq!(
            refusal,
            Refusal::MissingIngredients(vec![Missing {
                candidates: vec!["minecraft:oak_log".to_owned()],
                needed: 25,
                have: 3,
            }])
        );
    }

    #[test]
    fn a_craft_shows_partial_progress_before_it_completes() {
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 1))],
            good_outputs(),
        );
        let id = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("one log pays for four planks");
        assert_eq!(
            engine.tick(&mut storage),
            vec![Event::Advanced {
                job: id,
                progress: 1
            }],
            "a submitted job starts at once, so its first tick is a tick of its craft"
        );
        for tick in 2..TICKS_PER_CRAFT {
            assert_eq!(
                engine.tick(&mut storage),
                vec![Event::Advanced {
                    job: id,
                    progress: tick
                }]
            );
            assert_eq!(
                storage.inputs,
                vec![Some(Stack::new("minecraft:oak_log", 1))],
                "nothing is consumed before the craft completes"
            );
        }
        assert_eq!(
            engine.tick(&mut storage),
            vec![
                Event::Crafted {
                    job: id,
                    produced: 4,
                    requested: 4
                },
                Event::Finished {
                    job: id,
                    produced: 4
                }
            ]
        );
        assert_eq!(storage.inputs, vec![None]);
        assert_eq!(
            storage.outputs,
            vec![Some(Stack::new("minecraft:oak_planks", 4)), None]
        );
    }

    #[test]
    fn a_cancelled_job_never_consumes_anything() {
        let mut engine = Engine::new();
        // Four logs: two for the first job's two crafts and one for the second's, with one spare.
        // Two would no longer do: a queued job reserves what it still needs, so the second job
        // cannot claim the logs the first one has reserved (that is its own test).
        let mut storage = slots(&[("minecraft:oak_log", 4)], &[]);
        let id = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("four logs pay for eight planks");
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("a second job queues behind the first");
        for _ in 0..(TICKS_PER_CRAFT - 1) {
            engine.tick(&mut storage);
        }
        assert_eq!(engine.jobs().first().map(|job| job.id), Some(id));
        assert_eq!(engine.cancel(), 2);
        assert!(engine.is_empty());
        assert_eq!(
            storage.inputs,
            vec![Some(Stack::new("minecraft:oak_log", 4))],
            "a cancelled job leaves its ingredients in the slots"
        );
        assert!(engine.tick(&mut storage).is_empty());
    }

    #[test]
    fn cancelling_one_job_keeps_the_others() {
        // Upstream's ICraftingInterface.cancelCraftingJob drops ONE job by id; the rest of the
        // queue, and the chain of the dropped job (its steps), go with it.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 4)], &[]);
        let first = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("four logs pay for the first job");
        let second = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("the second job queues behind the first");
        assert_eq!(engine.cancel_job(first), Some(first));
        assert_eq!(engine.jobs().len(), 1);
        assert_eq!(engine.jobs()[0].id, second);
        let readout = engine.readout([0, 0, 0]).join(" / ");
        assert!(
            !readout.contains("job 1:"),
            "the cancelled job is gone from the readout: {readout}"
        );
        assert!(
            readout.contains("job 2"),
            "the other job stays in the readout: {readout}"
        );
    }

    #[test]
    fn cancelling_the_running_job_starts_the_next() {
        // Blocking on: the second job waits for the first. Cancelling the first must not leave
        // the queue idle - the next job takes the slot.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 4)], &[]);
        let first = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("four logs pay for the first job");
        let second = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("the second job queues behind the first");
        assert_eq!(engine.jobs()[0].state, JobState::Running);
        assert_eq!(engine.jobs()[1].state, JobState::Queued);
        assert_eq!(engine.cancel_job(first), Some(first));
        let job = engine
            .jobs()
            .iter()
            .find(|job| job.id == second)
            .expect("the second job stays");
        assert_eq!(job.state, JobState::Running, "the next job takes the slot");
    }

    #[test]
    fn cancelling_a_job_releases_the_ingredients_it_reserved() {
        // The reservation is the free-inputs simulation over the queue: a removed job no longer
        // reserves anything, so the request that was refused for lack of logs is accepted.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 4)], &[]);
        let first = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("four logs pay for the first job");
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("the second job reserves the other two logs");
        assert!(
            engine
                .submit(
                    &[planks()],
                    &storage,
                    &Request::new("minecraft:oak_planks", 8),
                    64
                )
                .is_err(),
            "nothing is left while both jobs hold their logs"
        );
        assert_eq!(engine.cancel_job(first), Some(first));
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("the cancelled job's logs are free again");
    }

    #[test]
    fn cancelling_an_unknown_job_changes_nothing() {
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 2)], &[]);
        let id = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("two logs pay for eight planks");
        let before = engine.clone();
        assert_eq!(engine.cancel_job(id + 7), None);
        assert_eq!(engine, before, "an unknown id cancels nothing");
    }

    #[test]
    fn a_job_whose_output_does_not_fit_is_blocked_and_consumes_nothing() {
        let mut engine = Engine::new();
        // The output slots hold another item in every slot.
        let mut storage = slots(
            &[("minecraft:oak_log", 1)],
            &[("minecraft:stick", 64), ("minecraft:stick", 64)],
        );
        let id = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("the ingredients are there; the output is the problem");
        for _ in 0..TICKS_PER_CRAFT {
            engine.tick(&mut storage);
        }
        assert_eq!(engine.jobs()[0].blocked, Some(Blocked::OutputFull));
        assert_eq!(engine.jobs()[0].state, JobState::Blocked);
        assert_eq!(
            storage.inputs,
            vec![Some(Stack::new("minecraft:oak_log", 1))],
            "a craft that does not fit consumes nothing"
        );
        assert_eq!(id, 1);
        assert_eq!(
            engine.tick(&mut storage),
            Vec::new(),
            "a blocked job retries quietly while nothing has changed"
        );
    }

    #[test]
    fn a_blocked_job_resumes_when_the_output_slot_is_freed() {
        let mut engine = Engine::new();
        let mut storage = slots(
            &[("minecraft:oak_log", 1)],
            &[("minecraft:stick", 64), ("minecraft:stick", 64)],
        );
        let id = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("the ingredients are there");
        for _ in 0..(TICKS_PER_CRAFT + 1) {
            engine.tick(&mut storage);
        }
        assert_eq!(engine.jobs()[0].blocked, Some(Blocked::OutputFull));

        storage.outputs[0] = None;
        assert_eq!(
            engine.tick(&mut storage),
            vec![
                Event::Unblocked { job: id },
                Event::Crafted {
                    job: id,
                    produced: 4,
                    requested: 4
                },
                Event::Finished {
                    job: id,
                    produced: 4
                }
            ]
        );
        assert_eq!(
            storage.outputs,
            vec![
                Some(Stack::new("minecraft:oak_planks", 4)),
                Some(Stack::new("minecraft:stick", 64))
            ],
            "the freed slot takes the result; the other keeps its own item"
        );
    }

    #[test]
    fn a_blocked_job_whose_ingredient_is_taken_blocks_with_the_deficit() {
        let mut engine = Engine::new();
        let mut storage = slots(&[("minecraft:oak_log", 1)], &[]);
        let id = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("one log pays for one craft");
        storage.inputs[0] = None;
        for _ in 0..(TICKS_PER_CRAFT - 1) {
            engine.tick(&mut storage);
        }
        assert_eq!(engine.tick(&mut storage), vec![Event::Blocked { job: id }]);
        assert_eq!(
            engine.jobs()[0].blocked,
            Some(Blocked::MissingIngredients(vec![Missing {
                candidates: vec!["minecraft:oak_log".to_owned()],
                needed: 1,
                have: 0,
            }]))
        );
    }

    #[test]
    fn a_recipe_that_makes_more_than_requested_stops_at_the_first_surplus_craft() {
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 2))],
            good_outputs(),
        );
        let id = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 5),
                64,
            )
            .expect("two logs pay for two crafts");
        assert_eq!(
            engine.jobs()[0]
                .current_step()
                .expect("the craft is still running")
                .crafts_needed,
            2
        );
        for _ in 0..(TICKS_PER_CRAFT * 2) {
            engine.tick(&mut storage);
        }
        assert_eq!(
            storage.outputs[0],
            Some(Stack::new("minecraft:oak_planks", 8)),
            "a craft makes the recipe's whole output"
        );
        assert!(engine.is_empty());
        assert_eq!(id, 1);
    }

    #[test]
    fn two_cells_that_accept_the_same_item_are_accounted_separately() {
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_planks", 1)], &[]);
        let refusal = engine
            .submit(
                &[sticks()],
                &storage,
                &Request::new("minecraft:stick", 4),
                64,
            )
            .expect_err("one plank cannot fill two cells");
        assert_eq!(
            refusal,
            Refusal::MissingIngredients(vec![Missing {
                candidates: vec!["minecraft:oak_planks".to_owned()],
                needed: 2,
                have: 1,
            }])
        );
    }

    /// A recipe making one handle from two sticks: the third link of a log -> planks -> sticks
    /// -> handle chain.
    fn handles() -> Recipe {
        Recipe::new(
            "mymod:handle",
            vec![
                vec!["minecraft:stick".to_owned()],
                vec!["minecraft:stick".to_owned()],
            ],
            "mymod:handle",
            1,
        )
    }

    #[test]
    fn a_request_crafts_a_craftable_intermediate_before_the_requested_recipe() {
        // Upstream's job dependency graph: the stick recipe needs planks, the slots hold none, but
        // the planks are craftable from the log the job was given. The dependency runs first, its
        // output lands in the ingredient slots, and the requested recipe then spends it.
        let mut engine = Engine::new();
        let mut storage = Storage::new(grid(&[Some(("minecraft:oak_log", 1))]), good_outputs());
        engine
            .submit(
                &[planks(), sticks()],
                &storage,
                &Request::new("minecraft:stick", 4),
                64,
            )
            .expect("one log makes four planks, and two of those make four sticks");
        for _ in 0..(TICKS_PER_CRAFT - 1) {
            engine.tick(&mut storage);
        }
        assert_eq!(
            storage.inputs.first(),
            Some(&Some(Stack::new("minecraft:oak_log", 1))),
            "the log is not consumed before the planks craft completes"
        );
        engine.tick(&mut storage);
        assert_eq!(
            storage.inputs.first(),
            Some(&Some(Stack::new("minecraft:oak_planks", 4))),
            "the dependency's output lands in the ingredient slots"
        );
        for _ in 0..TICKS_PER_CRAFT {
            engine.tick(&mut storage);
        }
        assert_eq!(
            storage.outputs.first(),
            Some(&Some(Stack::new("minecraft:stick", 4))),
            "the requested recipe's output is the job's product"
        );
        assert_eq!(
            storage.inputs.first(),
            Some(&Some(Stack::new("minecraft:oak_planks", 2))),
            "two planks fill the stick recipe's two cells; the other two are left over"
        );
        assert!(engine.is_empty(), "the whole chain finished");
    }

    #[test]
    fn a_chain_three_deep_runs_from_the_leaf_up_and_reports_its_steps() {
        let mut engine = Engine::new();
        let mut storage = Storage::new(grid(&[Some(("minecraft:oak_log", 1))]), good_outputs());
        engine
            .submit(
                &[planks(), sticks(), handles()],
                &storage,
                &Request::new("mymod:handle", 1),
                64,
            )
            .expect("one log pays for the planks, the sticks and the handle");
        let readout = engine.readout([0, 1, 2]);
        assert!(
            readout.get(1).is_some_and(|line| line.contains("step 1/3")),
            "the readout names the step a chain is on: {readout:?}"
        );
        assert!(
            readout
                .get(1)
                .is_some_and(|line| line.contains("recipe minecraft:oak_planks")),
            "the first step is the leaf-most dependency: {readout:?}"
        );
        for _ in 0..(TICKS_PER_CRAFT * 3) {
            engine.tick(&mut storage);
        }
        assert_eq!(
            storage.outputs.first(),
            Some(&Some(Stack::new("mymod:handle", 1)))
        );
        // 4 planks - 2 for the sticks = 2 planks, and 4 sticks - 2 for the handle = 2 sticks.
        assert_eq!(
            &storage.inputs[..2],
            &[
                Some(Stack::new("minecraft:oak_planks", 2)),
                Some(Stack::new("minecraft:stick", 2))
            ]
        );
        assert!(
            storage.inputs[2..].iter().all(Option::is_none),
            "the other ingredient slots stay empty"
        );
        assert!(engine.is_empty());
    }

    #[test]
    fn a_recipe_cycle_is_refused_instead_of_followed() {
        let a = Recipe::new("mymod:a", vec![vec!["mymod:b".to_owned()]], "mymod:a", 1);
        let b = Recipe::new("mymod:b", vec![vec!["mymod:a".to_owned()]], "mymod:b", 1);
        let mut engine = Engine::new();
        let storage = slots(&[], &[]);
        let refusal = engine
            .submit(&[a, b], &storage, &Request::new("mymod:a", 1), 64)
            .expect_err("neither recipe can start without the other");
        assert_eq!(
            refusal,
            Refusal::MissingIngredients(vec![Missing {
                candidates: vec!["mymod:b".to_owned()],
                needed: 1,
                have: 0,
            }]),
            "the refusal names the missing cell, not a cycle"
        );
        assert!(engine.is_empty());
    }

    #[test]
    fn a_dependency_chain_deeper_than_the_cap_is_refused_even_with_its_leaf_supplied() {
        // A chain of ten links, with the deepest item in the slots: a graph without a depth cap
        // would craft it; the cap keeps the saved plan bounded.
        let depth = 10usize;
        let mut table = Vec::new();
        for link in 0..depth {
            table.push(Recipe::new(
                format!("mymod:link{}", link + 1),
                vec![vec![format!("mymod:link{link}")]],
                format!("mymod:link{}", link + 1),
                1,
            ));
        }
        let mut engine = Engine::new();
        let storage = slots(&[("mymod:link0", 1)], &[]);
        let refusal = engine
            .submit(
                &table,
                &storage,
                &Request::new(format!("mymod:link{depth}"), 1),
                64,
            )
            .expect_err("the chain is deeper than the cap");
        assert!(
            matches!(refusal, Refusal::MissingIngredients(_)),
            "a too-deep chain is a deficit, not a panic: {refusal:?}"
        );
        assert_eq!(MAX_DEPENDENCY_DEPTH, 8, "the cap the record names");
    }

    #[test]
    fn ingredients_in_the_slots_are_spent_before_a_dependency_is_planned() {
        // Two planks and one log, eight sticks wanted: the planks in the slots cover one stick
        // craft, the log makes the second, so the planks step crafts one recipe, not two.
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            grid(&[
                Some(("minecraft:oak_planks", 2)),
                Some(("minecraft:oak_log", 1)),
            ]),
            good_outputs(),
        );
        engine
            .submit(
                &[planks(), sticks()],
                &storage,
                &Request::new("minecraft:stick", 8),
                64,
            )
            .expect("the slots and the log together pay for eight sticks");
        for _ in 0..(TICKS_PER_CRAFT * 3) {
            engine.tick(&mut storage);
        }
        assert_eq!(
            storage.outputs.first(),
            Some(&Some(Stack::new("minecraft:stick", 8)))
        );
        assert_eq!(
            storage.inputs.first(),
            Some(&Some(Stack::new("minecraft:oak_planks", 2))),
            "the log's four planks are spent two at a time; the slots' two planks went first"
        );
        assert!(engine.is_empty());
    }

    #[test]
    fn a_dependency_whose_output_cannot_fit_blocks_and_consumes_nothing() {
        // The intermediate recipe makes 70 of its output: one free slot holds 64, and the other
        // ingredient slot is filled with another item, so the step cannot store its product. The
        // log must not be consumed.
        let bulk = Recipe::new(
            "mymod:bulk",
            vec![vec!["minecraft:oak_log".to_owned()]],
            "mymod:bulk",
            70,
        );
        let thing = Recipe::new(
            "mymod:thing",
            vec![vec!["mymod:bulk".to_owned()]],
            "mymod:thing",
            1,
        );
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            grid(&[
                Some(("minecraft:oak_log", 1)),
                Some(("minecraft:stone", 64)),
                Some(("minecraft:stone", 64)),
                Some(("minecraft:stone", 64)),
                Some(("minecraft:stone", 64)),
                Some(("minecraft:stone", 64)),
                Some(("minecraft:stone", 64)),
                Some(("minecraft:stone", 64)),
                Some(("minecraft:stone", 64)),
            ]),
            good_outputs(),
        );
        engine
            .submit(
                &[bulk, thing],
                &storage,
                &Request::new("mymod:thing", 1),
                64,
            )
            .expect("the log pays for the intermediate");
        for _ in 0..(TICKS_PER_CRAFT + 1) {
            engine.tick(&mut storage);
        }
        assert_eq!(
            engine.jobs()[0].blocked,
            Some(Blocked::InputFull),
            "the dependency's output cannot be stored"
        );
        assert!(
            engine.readout([0, 0, 0])[1].contains("blocked: ingredient slots full"),
            "the readout names the full ingredient slots"
        );
        assert_eq!(
            storage.inputs.first(),
            Some(&Some(Stack::new("minecraft:oak_log", 1))),
            "a craft that cannot store its output consumes nothing"
        );
        assert_eq!(storage.outputs, good_outputs(), "nothing was produced");
    }

    #[test]
    fn a_queued_chain_reserves_the_leaf_ingredients_it_still_needs() {
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 1)], &[]);
        engine
            .submit(
                &[planks(), sticks()],
                &storage,
                &Request::new("minecraft:stick", 4),
                64,
            )
            .expect("the log is reserved for the chain");
        let refusal = engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect_err("the chain has already reserved the only log");
        assert_eq!(
            refusal,
            Refusal::MissingIngredients(vec![Missing {
                candidates: vec!["minecraft:oak_log".to_owned()],
                needed: 1,
                have: 0,
            }])
        );
    }

    #[test]
    fn a_craftable_intermediate_that_cannot_be_paid_for_is_refused_with_the_cell_deficit() {
        // One plank and no log: the missing plank is craftable, but its own ingredient is absent,
        // so the deficit is the cell the job wanted (the planks tag), not the leaf.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_planks", 1)], &[]);
        let refusal = engine
            .submit(
                &[planks(), sticks()],
                &storage,
                &Request::new("minecraft:stick", 4),
                64,
            )
            .expect_err("one plank cannot fill two cells and no log can be turned into more");
        assert_eq!(
            refusal,
            Refusal::MissingIngredients(vec![Missing {
                candidates: vec!["minecraft:oak_planks".to_owned()],
                needed: 2,
                have: 1,
            }])
        );
    }

    #[test]
    fn an_unknown_output_is_refused() {
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 1)], &[]);
        assert_eq!(
            engine.submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:diamond", 1),
                64
            ),
            Err(Refusal::UnknownRecipe)
        );
        assert_eq!(
            engine.submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 0),
                64
            ),
            Err(Refusal::EmptyRequest)
        );
    }

    #[test]
    fn a_recipe_without_ingredient_cells_is_refused() {
        let mut engine = Engine::new();
        let storage = slots(&[], &[]);
        let special = Recipe::new("mymod:free", vec![], "mymod:free", 1);
        assert_eq!(
            engine.submit(&[special], &storage, &Request::new("mymod:free", 1), 64),
            Err(Refusal::UnsupportedRecipe)
        );
    }

    #[test]
    fn the_readout_names_the_queue_the_running_job_and_its_progress() {
        let mut engine = Engine::new();
        let mut storage = slots(&[("minecraft:oak_log", 4)], &[]);
        assert_eq!(
            engine.readout([10, 64, -3]),
            vec!["Integrated Crafting: interface at 10,64,-3: idle".to_owned()]
        );
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("four logs pay for eight planks");
        assert_eq!(
            engine.readout([10, 64, -3]),
            vec![
                "Integrated Crafting: interface at 10,64,-3: running job 1".to_owned(),
                "Integrated Crafting: job 1: minecraft:oak_planks x8 (recipe minecraft:oak_planks), craft 0/2, progress 0/20, produced 0".to_owned(),
            ]
        );
        engine.tick(&mut storage);
        for _ in 0..7 {
            engine.tick(&mut storage);
        }
        assert_eq!(
            engine.readout([10, 64, -3]),
            vec![
                "Integrated Crafting: interface at 10,64,-3: running job 1".to_owned(),
                "Integrated Crafting: job 1: minecraft:oak_planks x8 (recipe minecraft:oak_planks), craft 0/2, progress 8/20, produced 0".to_owned(),
            ]
        );
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("the second job queues");
        assert_eq!(
            engine.readout([10, 64, -3])[0],
            "Integrated Crafting: interface at 10,64,-3: running job 1 (1 queued)"
        );
        assert_eq!(
            engine.readout([10, 64, -3])[2],
            "Integrated Crafting: job 2: queued"
        );
    }

    #[test]
    fn a_second_job_waits_its_turn_when_blocking_is_on() {
        // Upstream's blocking mode (the default): one job runs, the next waits its turn.
        let mut engine = Engine::new();
        let mut storage = slots(&[("minecraft:oak_log", 4)], &[]);
        assert!(engine.blocking(), "a new interface runs one job at a time");
        for _ in 0..2 {
            engine
                .submit(
                    &[planks()],
                    &storage,
                    &Request::new("minecraft:oak_planks", 8),
                    64,
                )
                .expect("four logs pay for two jobs");
        }
        assert_eq!(
            engine.jobs()[1].state,
            JobState::Queued,
            "the second job waits"
        );
        for _ in 0..8 {
            engine.tick(&mut storage);
        }
        assert_eq!(engine.jobs()[0].steps[0].progress, 8);
        assert_eq!(
            engine.jobs()[1].steps[0].progress,
            0,
            "a queued job does not advance while another runs"
        );
    }

    #[test]
    fn two_jobs_advance_together_when_blocking_is_off() {
        let mut engine = Engine::new();
        let mut storage = slots(&[("minecraft:oak_log", 4)], &[]);
        assert!(engine.set_blocking(false), "the mode changes");
        assert!(!engine.blocking());
        for _ in 0..2 {
            engine
                .submit(
                    &[planks()],
                    &storage,
                    &Request::new("minecraft:oak_planks", 8),
                    64,
                )
                .expect("four logs pay for two jobs");
        }
        assert_eq!(
            engine.jobs()[1].state,
            JobState::Running,
            "no job waits while blocking is off"
        );
        for _ in 0..8 {
            engine.tick(&mut storage);
        }
        assert_eq!(engine.jobs()[0].steps[0].progress, 8);
        assert_eq!(
            engine.jobs()[1].steps[0].progress,
            8,
            "both jobs advanced in the same ticks"
        );
    }

    #[test]
    fn turning_blocking_off_starts_the_waiting_jobs_and_on_holds_them_again() {
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 4)], &[]);
        for _ in 0..2 {
            engine
                .submit(
                    &[planks()],
                    &storage,
                    &Request::new("minecraft:oak_planks", 8),
                    64,
                )
                .expect("four logs pay for two jobs");
        }
        assert_eq!(engine.jobs()[1].state, JobState::Queued);
        assert!(engine.set_blocking(false));
        assert_eq!(engine.jobs()[1].state, JobState::Running);
        assert!(
            !engine.set_blocking(false),
            "setting the same mode changes nothing"
        );
        assert!(engine.set_blocking(true));
        assert_eq!(
            engine.jobs()[1].state,
            JobState::Queued,
            "blocking on holds the later job again"
        );
    }

    #[test]
    fn a_request_carries_a_priority_that_defaults_to_zero() {
        // Upstream's interfaces are ordered by their saved part priority; in the standalone
        // shape the priority belongs to the request, and a plain request keeps 0.
        assert_eq!(Request::new("minecraft:oak_planks", 8).priority, 0);
        assert_eq!(
            Request::new("minecraft:oak_planks", 8)
                .with_priority(5)
                .priority,
            5
        );
    }

    #[test]
    fn the_queue_is_ordered_by_priority_then_id() {
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 4)], &[]);
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("a log pays for the first job");
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4).with_priority(5),
                64,
            )
            .expect("a log pays for the second job");
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4).with_priority(5),
                64,
            )
            .expect("a log pays for the third job");
        let ids: Vec<u32> = engine.jobs().iter().map(|job| job.id).collect();
        assert_eq!(
            ids,
            vec![2, 3, 1],
            "the highest priority first, and equal priorities by the lowest id"
        );
    }

    #[test]
    fn a_higher_priority_job_preempts_and_the_first_keeps_its_progress() {
        // A job accepted later at a higher priority takes the slot: the first one waits
        // in the queue with the progress it had, and continues when the priority job ends.
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 4))],
            vec![None, None],
        );
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("four logs pay for two jobs");
        for _ in 0..8 {
            engine.tick(&mut storage);
        }
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4).with_priority(5),
                64,
            )
            .expect("the first job reserved one log, two are left");
        assert_eq!(engine.jobs()[0].id, 2, "the priority job leads the queue");
        assert_eq!(engine.jobs()[0].state, JobState::Running);
        assert_eq!(engine.jobs()[1].state, JobState::Queued);
        assert_eq!(
            engine.jobs()[1].steps[0].progress,
            8,
            "the preempted job keeps its progress"
        );
        for _ in 0..TICKS_PER_CRAFT {
            engine.tick(&mut storage);
        }
        assert_eq!(engine.jobs().len(), 1, "the priority job finished");
        assert_eq!(engine.jobs()[0].id, 1);
        assert_eq!(
            engine.jobs()[0].state,
            JobState::Running,
            "the waiting job resumes"
        );
    }

    #[test]
    fn the_readout_names_a_jobs_priority() {
        // The default job keeps the line it always had; a prioritized one names its priority.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 4)], &[]);
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("four logs pay for two jobs");
        let readout = engine.readout([0, 0, 0]).join(" / ");
        assert!(
            !readout.contains("priority"),
            "a default request names no priority: {readout}"
        );
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4).with_priority(5),
                64,
            )
            .expect("a log pays for the second job");
        let readout = engine.readout([0, 0, 0]).join(" / ");
        assert!(
            readout.contains("job 2: minecraft:oak_planks x4") && readout.contains(", priority 5"),
            "the prioritized job's line names it: {readout}"
        );
        let queued = engine.readout([0, 0, 0])[2].clone();
        assert_eq!(
            queued, "Integrated Crafting: job 1: queued",
            "the waiting job's line is unchanged"
        );
    }

    #[test]
    fn blocking_off_advances_the_priority_job_first() {
        // With blocking off every job advances, in queue order: the priority job's event
        // comes before the earlier job's in the same tick.
        let mut engine = Engine::new();
        let mut storage = slots(&[("minecraft:oak_log", 4)], &[]);
        engine.set_blocking(false);
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("a log pays for the first job");
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4).with_priority(5),
                64,
            )
            .expect("a log pays for the second job");
        let events = engine.tick(&mut storage);
        assert_eq!(
            events,
            vec![
                Event::Advanced {
                    job: 2,
                    progress: 1
                },
                Event::Advanced {
                    job: 1,
                    progress: 1
                },
            ],
            "the highest priority is served first"
        );
    }

    #[test]
    fn turning_blocking_on_keeps_the_highest_priority_job_running() {
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 4)], &[]);
        engine.set_blocking(false);
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("a log pays for the first job");
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4).with_priority(5),
                64,
            )
            .expect("a log pays for the second job");
        assert!(engine.set_blocking(true));
        assert_eq!(engine.jobs()[0].id, 2);
        assert_eq!(engine.jobs()[0].state, JobState::Running);
        assert_eq!(
            engine.jobs()[1].state,
            JobState::Queued,
            "blocking on holds the lower priority job"
        );
    }

    #[test]
    fn the_readout_names_both_running_jobs_without_blocking() {
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 4)], &[]);
        engine.set_blocking(false);
        for _ in 0..2 {
            engine
                .submit(
                    &[planks()],
                    &storage,
                    &Request::new("minecraft:oak_planks", 8),
                    64,
                )
                .expect("four logs pay for two jobs");
        }
        let readout = engine.readout([0, 0, 0]);
        assert_eq!(
            readout[0],
            "Integrated Crafting: interface at 0,0,0: running jobs 1, 2"
        );
        assert!(
            readout[1].contains("job 1: minecraft:oak_planks"),
            "{readout:?}"
        );
        assert!(
            readout[2].contains("job 2: minecraft:oak_planks"),
            "the second job is detailed, not queued: {readout:?}"
        );
        assert!(
            !readout[2].contains("queued"),
            "no job reads queued while blocking is off: {readout:?}"
        );
    }

    #[test]
    fn the_settings_button_is_inside_the_panel_and_over_no_slot() {
        let layout = interface_screen();
        let [x, y, w, h] = layout.settings;
        assert!(
            x >= 0.0 && y >= 0.0 && x + w <= layout.width && y + h <= layout.height,
            "the settings button {x},{y} {w}x{h} is inside {}x{}",
            layout.width,
            layout.height
        );
        for slot in layout.slots.iter().flatten() {
            let [sx, sy] = *slot;
            assert!(
                x + w <= sx || sx + 16.0 <= x || y + h <= sy || sy + 16.0 <= y,
                "the settings button overlaps the slot at {sx},{sy}"
            );
        }
    }

    #[test]
    fn a_click_on_each_settings_button_names_its_id() {
        let [x, y, w, h] = SETTINGS_BUTTON;
        assert_eq!(
            settings_button([x + 1.0, y + 1.0]),
            Some(SETTINGS_BLOCKING_BUTTON)
        );
        assert_eq!(
            settings_button([x + w - 1.0, y + h - 1.0]),
            Some(SETTINGS_BLOCKING_BUTTON)
        );
        let [tx, ty, tw, th] = SETTINGS_TARGET;
        assert_eq!(
            settings_button([tx + 1.0, ty + 1.0]),
            Some(SETTINGS_TARGET_BUTTON)
        );
        let corner = [tx + tw - 1.0, ty + th - 1.0];
        assert_eq!(settings_button(corner), Some(SETTINGS_TARGET_BUTTON));
        assert_eq!(settings_button([x - 1.0, y + 1.0]), None, "left of both");
        let between = [x + 1.0, (y + h + ty) / 2.0];
        assert_eq!(settings_button(between), None, "between the two buttons");
        let below = [x + 1.0, ty + th];
        assert_eq!(settings_button(below), None, "below the target button");
        assert_eq!(blocking_label(true), "Blocking: ON");
        assert_eq!(blocking_label(false), "Blocking: OFF");
    }

    #[test]
    fn the_target_button_sits_below_the_blocking_one_and_over_no_slot() {
        let layout = interface_screen();
        let [x, y, w, h] = layout.settings_target;
        let [_, by, _, bh] = layout.settings;
        assert!(
            y >= by + bh,
            "the target button at {y} is below the blocking button ending at {}",
            by + bh
        );
        assert!(
            x >= 0.0 && y >= 0.0 && x + w <= layout.width && y + h <= layout.height,
            "the target button {x},{y} {w}x{h} is inside {}x{}",
            layout.width,
            layout.height
        );
        for slot in layout.slots.iter().flatten() {
            let [sx, sy] = *slot;
            assert!(
                x + w <= sx || sx + 16.0 <= x || y + h <= sy || sy + 16.0 <= y,
                "the target button overlaps the slot at {sx},{sy}"
            );
        }
    }

    #[test]
    fn the_target_label_names_the_saved_side_or_the_scan() {
        assert_eq!(target_label(None), "Target: auto");
        for side in Side::ALL {
            assert_eq!(target_label(Some(side)), format!("Target: {}", side.name()));
        }
    }

    #[test]
    fn the_target_button_cycles_every_side_and_back_to_the_scan() {
        let mut target = None;
        let mut seen = Vec::new();
        for _ in 0..=Side::ALL.len() {
            target = target_cycle(target);
            seen.push(target);
        }
        for (index, side) in Side::ALL.iter().enumerate() {
            let expected = Some(*side);
            assert_eq!(seen[index], expected, "the ring follows the game order");
        }
        let cleared = seen[Side::ALL.len()];
        assert_eq!(cleared, None, "the ring clears back to the scan");
        assert_eq!(target_cycle(Some(Side::West)), Some(Side::East));
    }

    #[test]
    fn the_target_data_slot_round_trips_every_side() {
        assert_eq!(target_code(None), 0);
        assert_eq!(target_from_code(0), None);
        for (index, side) in Side::ALL.iter().enumerate() {
            let code = index as i32 + 1;
            assert_eq!(target_code(Some(*side)), code);
            assert_eq!(target_from_code(code), Some(*side));
        }
        assert_eq!(
            target_from_code(99),
            None,
            "an out-of-range code is no target"
        );
    }

    #[test]
    fn the_readout_names_a_blocked_reason() {
        let mut engine = Engine::new();
        let mut storage = slots(
            &[("minecraft:oak_log", 1)],
            &[("minecraft:stick", 64), ("minecraft:stick", 64)],
        );
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("the ingredients are there");
        for _ in 0..(TICKS_PER_CRAFT + 1) {
            engine.tick(&mut storage);
        }
        assert_eq!(
            engine.readout([0, 1, 2]),
            vec![
                "Integrated Crafting: interface at 0,1,2: blocked job 1".to_owned(),
                "Integrated Crafting: job 1: blocked: output full".to_owned(),
            ]
        );
        let refusal = Refusal::MissingIngredients(vec![Missing {
            candidates: vec!["minecraft:oak_log".to_owned()],
            needed: 2,
            have: 1,
        }]);
        assert_eq!(
            refusal.line("minecraft:oak_planks"),
            "missing 2 x minecraft:oak_log (have 1)"
        );
    }

    /// The vanilla cake: nine cells, and the three milk buckets leave three buckets.
    fn cake() -> Recipe {
        Recipe::new(
            "minecraft:cake",
            vec![
                vec!["minecraft:milk_bucket".to_owned()],
                vec!["minecraft:milk_bucket".to_owned()],
                vec!["minecraft:milk_bucket".to_owned()],
                vec!["minecraft:sugar".to_owned()],
                vec!["minecraft:sugar".to_owned()],
                vec!["minecraft:egg".to_owned()],
                vec!["minecraft:wheat".to_owned()],
                vec!["minecraft:wheat".to_owned()],
                vec!["minecraft:wheat".to_owned()],
            ],
            "minecraft:cake",
            1,
        )
        .with_remainders(vec![(
            "minecraft:milk_bucket".to_owned(),
            "minecraft:bucket".to_owned(),
            1,
        )])
    }

    #[test]
    fn a_craft_returns_the_remainder_to_an_empty_slot() {
        // Vanilla's crafting table hands a milk bucket's bucket back; the job must not
        // swallow it. The slots the nine ingredients leave are empty after the craft, so
        // the three buckets land there and the cake reaches the result slots.
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            grid(&[
                Some(("minecraft:milk_bucket", 3)),
                Some(("minecraft:sugar", 2)),
                Some(("minecraft:egg", 1)),
                Some(("minecraft:wheat", 3)),
            ]),
            good_outputs(),
        );
        engine
            .submit(&[cake()], &storage, &Request::new("minecraft:cake", 1), 64)
            .expect("the nine cells are in the slots");
        for _ in 0..TICKS_PER_CRAFT {
            engine.tick(&mut storage);
        }
        assert_eq!(
            storage.outputs[0],
            Some(Stack::new("minecraft:cake", 1)),
            "the cake is made"
        );
        let buckets: u32 = storage
            .inputs
            .iter()
            .flatten()
            .filter(|stack| stack.item == "minecraft:bucket")
            .map(|stack| stack.count)
            .sum();
        assert_eq!(buckets, 3, "three milk buckets leave three buckets");
        assert!(
            storage
                .inputs
                .iter()
                .flatten()
                .all(|stack| stack.item == "minecraft:bucket"),
            "nothing else is left: {:?}",
            storage.inputs
        );
    }

    #[test]
    fn a_remainder_that_cannot_fit_blocks_and_consumes_nothing() {
        // Two milk in one stack: one craft takes both and leaves two buckets, but the
        // stack's consumption frees only one slot. The second remainder has nowhere to
        // go, so the craft is refused before anything is consumed (the engine's rule: a
        // craft that cannot finish costs nothing).
        let two_cups = Recipe::new(
            "test:two_cups",
            vec![
                vec!["minecraft:milk_bucket".to_owned()],
                vec!["minecraft:milk_bucket".to_owned()],
            ],
            "test:cake",
            1,
        )
        .with_remainders(vec![(
            "minecraft:milk_bucket".to_owned(),
            "minecraft:bucket".to_owned(),
            1,
        )]);
        let mut engine = Engine::new();
        // Every other slot is full, so the stack's second milk frees the only empty slot
        // and the second remainder has nowhere to go.
        let mut storage = Storage::new(
            grid(&[
                Some(("minecraft:milk_bucket", 2)),
                Some(("minecraft:stone", 1)),
                Some(("minecraft:stone", 1)),
                Some(("minecraft:stone", 1)),
                Some(("minecraft:stone", 1)),
                Some(("minecraft:stone", 1)),
                Some(("minecraft:stone", 1)),
                Some(("minecraft:stone", 1)),
                Some(("minecraft:stone", 1)),
            ]),
            good_outputs(),
        );
        engine
            .submit(&[two_cups], &storage, &Request::new("test:cake", 1), 64)
            .expect("two milk are in the slots");
        for _ in 0..TICKS_PER_CRAFT {
            engine.tick(&mut storage);
        }
        assert_eq!(
            storage.inputs[0],
            Some(Stack::new("minecraft:milk_bucket", 2)),
            "a refused craft consumed nothing"
        );
        assert_eq!(engine.jobs()[0].blocked, Some(Blocked::InputFull));
    }

    #[test]
    fn two_remainders_of_the_same_item_take_two_slots() {
        // The engine has no stack limit for an arbitrary item, so a remainder never
        // merges into a stack already in a slot: each takes its own empty slot (a
        // recorded deviation from vanilla, which would stack the two buckets).
        let one_cup = Recipe::new(
            "test:one_cup",
            vec![vec!["minecraft:milk_bucket".to_owned()]],
            "test:cake",
            1,
        )
        .with_remainders(vec![(
            "minecraft:milk_bucket".to_owned(),
            "minecraft:bucket".to_owned(),
            1,
        )]);
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            vec![Some(Stack::new("minecraft:milk_bucket", 2)), None],
            good_outputs(),
        );
        engine
            .submit(&[one_cup], &storage, &Request::new("test:cake", 2), 64)
            .expect("two milk are in the slots");
        for _ in 0..(2 * TICKS_PER_CRAFT) {
            engine.tick(&mut storage);
        }
        assert_eq!(
            storage.inputs,
            vec![
                Some(Stack::new("minecraft:bucket", 1)),
                Some(Stack::new("minecraft:bucket", 1)),
            ],
            "two remainders, two stacks"
        );
    }

    #[test]
    fn a_blocked_job_reports_the_ingredients_it_lacks() {
        // Two logs pay for eight planks. After the first craft one log is taken out of the
        // slots (a hopper, say), so the second craft blocks and its deficit names the log.
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 2))],
            good_outputs(),
        );
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("two logs pay for eight planks");
        for _ in 0..20 {
            engine.tick(&mut storage);
        }
        storage.inputs[0] = None;
        for _ in 0..25 {
            engine.tick(&mut storage);
        }
        assert_eq!(
            engine.deficits(),
            vec![Missing {
                candidates: vec!["minecraft:oak_log".to_owned()],
                needed: 1,
                have: 0,
            }]
        );
    }

    #[test]
    fn a_blocked_job_resumes_when_the_missing_ingredient_returns() {
        // The bound container's mid-run refill, at the engine: two logs pay for eight
        // planks; after the first craft the second log is taken out of the slots (a
        // hopper, a player, the interface's own menu), so the second craft blocks
        // naming one log; one log arriving in the slot lets the job finish its whole
        // eight planks and leave the queue.
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 2))],
            good_outputs(),
        );
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("two logs pay for eight planks");
        for _ in 0..20 {
            engine.tick(&mut storage);
        }
        storage.inputs[0] = None;
        for _ in 0..25 {
            engine.tick(&mut storage);
        }
        assert_eq!(
            engine.deficits(),
            vec![Missing {
                candidates: vec!["minecraft:oak_log".to_owned()],
                needed: 1,
                have: 0,
            }],
            "the blocked job names the one log it lacks"
        );
        // The refill: the container beside the interface returns one log to the slot.
        storage.inputs[0] = Some(Stack::new("minecraft:oak_log", 1));
        for _ in 0..40 {
            engine.tick(&mut storage);
        }
        assert!(
            engine.deficits().is_empty(),
            "the refilled job is not blocked any more"
        );
        assert!(
            engine.jobs().is_empty(),
            "the job finished after the refill"
        );
        let made: u32 = storage
            .outputs
            .iter()
            .flatten()
            .filter(|stack| stack.item == "minecraft:oak_planks")
            .map(|stack| stack.count)
            .sum();
        assert_eq!(
            made, 8,
            "the refill let the job make its whole eight planks"
        );
    }

    #[test]
    fn a_running_job_reports_no_deficits() {
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 1))],
            good_outputs(),
        );
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("one log pays for four planks");
        engine.tick(&mut storage);
        assert!(engine.deficits().is_empty(), "nothing is missing yet");
    }

    #[test]
    fn a_pull_takes_the_candidate_the_container_holds() {
        let missing = vec![Missing {
            candidates: vec![
                "minecraft:birch_log".to_owned(),
                "minecraft:oak_log".to_owned(),
            ],
            needed: 2,
            have: 0,
        }];
        let available = vec![("minecraft:oak_log".to_owned(), 3)];
        assert_eq!(
            pull_plan(&missing, &available),
            vec![("minecraft:oak_log".to_owned(), 2)]
        );
    }

    #[test]
    fn a_pull_is_capped_by_what_the_container_holds() {
        let missing = vec![Missing {
            candidates: vec!["minecraft:oak_log".to_owned()],
            needed: 4,
            have: 1,
        }];
        let available = vec![("minecraft:oak_log".to_owned(), 2)];
        assert_eq!(
            pull_plan(&missing, &available),
            vec![("minecraft:oak_log".to_owned(), 2)],
            "the cell lacks three but the container has two"
        );
    }

    #[test]
    fn two_cells_that_accept_the_same_item_share_what_the_container_holds() {
        let missing = vec![
            Missing {
                candidates: vec!["minecraft:oak_planks".to_owned()],
                needed: 2,
                have: 0,
            },
            Missing {
                candidates: vec!["minecraft:oak_planks".to_owned()],
                needed: 1,
                have: 0,
            },
        ];
        let available = vec![("minecraft:oak_planks".to_owned(), 2)];
        assert_eq!(
            pull_plan(&missing, &available),
            vec![("minecraft:oak_planks".to_owned(), 2)],
            "the same two planks cannot pay for both cells twice"
        );
    }

    #[test]
    fn a_pull_ignores_a_cell_the_container_cannot_pay() {
        let missing = vec![Missing {
            candidates: vec!["minecraft:oak_log".to_owned()],
            needed: 1,
            have: 0,
        }];
        let available = vec![("minecraft:birch_log".to_owned(), 3)];
        assert!(
            pull_plan(&missing, &available).is_empty(),
            "a birch log is not a candidate for an oak log cell"
        );
    }

    #[test]
    fn resolving_remainders_fills_every_step_that_consumes_the_item() {
        // The remainders are resolved once, for the steps of one job: the planks step
        // consumes the log, the stick step consumes planks and leaves nothing.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 1)], &[]);
        let id = engine
            .submit(
                &[planks(), sticks()],
                &storage,
                &Request::new("minecraft:stick", 4),
                64,
            )
            .expect("one log pays for the chain");
        engine.resolve_remainders(id, |item| {
            (item == "minecraft:oak_log").then(|| Stack::new("minecraft:oak_plank_offcut", 1))
        });
        let job = engine
            .jobs()
            .iter()
            .find(|job| job.id == id)
            .expect("the job");
        assert_eq!(
            job.steps[0].recipe.remainders,
            vec![(
                "minecraft:oak_log".to_owned(),
                "minecraft:oak_plank_offcut".to_owned(),
                1
            )]
        );
        assert!(
            job.steps[1].recipe.remainders.is_empty(),
            "the stick step consumes planks, which leave nothing"
        );
    }

    #[test]
    fn the_interface_screen_shows_every_one_of_its_thirteen_slots() {
        let layout = interface_screen();
        assert_eq!(layout.slots.len(), MENU_SLOTS);
        assert!(
            layout.slots.iter().all(Option::is_some),
            "every slot has a place: {:?}",
            layout.slots
        );
    }

    #[test]
    fn the_interface_screens_slots_stay_inside_the_panel_and_do_not_overlap() {
        let layout = interface_screen();
        let size = 16.0;
        for (i, slot) in layout.slots.iter().enumerate() {
            let [x, y] = slot.expect("a place");
            assert!(
                x >= 0.0 && y >= 0.0 && x + size <= layout.width && y + size <= layout.height,
                "slot {i} at {x},{y} is outside the {}x{} panel",
                layout.width,
                layout.height
            );
            for (j, other) in layout.slots.iter().enumerate().take(i) {
                let [ox, oy] = other.expect("a place");
                let overlap = x < ox + size && ox < x + size && y < oy + size && oy < y + size;
                assert!(!overlap, "slots {i} and {j} overlap: {x},{y} vs {ox},{oy}");
            }
        }
    }

    #[test]
    fn the_menu_takes_only_from_the_result_half() {
        assert_eq!(
            MENU_RESULT_SLOTS.to_vec(),
            (INPUT_SLOTS..MENU_SLOTS).collect::<Vec<_>>()
        );
    }

    #[test]
    fn the_inventory_starts_below_the_container() {
        let layout = interface_screen();
        let lowest = layout
            .slots
            .iter()
            .flatten()
            .map(|[_, y]| *y)
            .fold(0.0_f32, f32::max);
        assert!(
            layout.inventory_y >= lowest + 16.0,
            "the inventory at {} overlaps the container's lowest slot at {lowest}",
            layout.inventory_y
        );
    }

    #[test]
    fn the_panel_is_drawn_from_the_carried_gui_texture() {
        // The sprite names the file the carry put in the package:
        // assets/integratedcrafting/textures/gui/sprites/part_interface_crafting.png.
        assert_eq!(PANEL_SPRITE, "integratedcrafting:part_interface_crafting");
        let [x, y, w, h] = PANEL_TEXTURE;
        assert_eq!(
            [x, y],
            [0.0, 0.0],
            "the texture starts at the panel's corner"
        );
        assert_eq!(w, interface_screen().width, "the jar panel is 176 wide");
        assert!(
            (133.0..141.0).contains(&h),
            "the drawn region ends inside the jar panel (141 tall), above its bottom frame: {h}"
        );
    }

    #[test]
    fn the_panel_extension_continues_the_frame_to_the_ports_bottom() {
        let layout = interface_screen();
        let fills = panel_fills();
        let body = fills[0];
        assert_eq!(
            body.rect,
            [
                0.0,
                PANEL_TEXTURE[3],
                layout.width,
                layout.height - PANEL_TEXTURE[3]
            ]
        );
        assert_eq!(body.argb, PANEL_BODY);
        // The strips keep the texture's palette: the white bevel, the dark inlay, the
        // black outline.
        assert!(fills.iter().any(|fill| fill.argb == PANEL_BEVEL));
        assert!(fills.iter().any(|fill| fill.argb == PANEL_INLAY));
        assert!(fills.iter().any(|fill| fill.argb == PANEL_OUTLINE));
        for fill in &fills {
            let [x, y, w, h] = fill.rect;
            assert!(
                x >= 0.0
                    && y >= PANEL_TEXTURE[3]
                    && x + w <= layout.width
                    && y + h <= layout.height,
                "the fill {fill:?} is inside the panel's extension"
            );
        }
        // The frame closes on the panel's last pixel.
        assert!(
            fills
                .iter()
                .any(|fill| fill.rect[1] + fill.rect[3] == layout.height)
        );
    }

    #[test]
    fn every_slot_the_screen_shows_gets_a_frame() {
        let layout = interface_screen();
        let frames = slot_frames();
        assert_eq!(
            frames.len(),
            MENU_SLOTS + 36,
            "the menu's slots and the player's inventory"
        );
        let [sx, sy] = layout.slots[0].expect("a place");
        assert_eq!(
            frames[0],
            [sx - 1.0, sy - 1.0],
            "the frame is one pixel up-left of its slot"
        );
        assert_eq!(
            frames[MENU_SLOTS],
            [layout.inventory_x - 1.0, layout.inventory_y + 58.0 - 1.0],
            "the hotbar is the inventory's first row (vanilla's slot order)"
        );
        assert_eq!(
            frames[MENU_SLOTS + 9],
            [layout.inventory_x - 1.0, layout.inventory_y - 1.0],
            "the first main row follows the hotbar"
        );
        // An 18 x 18 frame around a 16-pixel slot, in the pin's own slot colours.
        assert_eq!(SLOT_FRAME[0].rect, [0.0, 0.0, 18.0, 18.0]);
        assert_eq!(SLOT_FRAME[2].rect, [1.0, 1.0, 16.0, 16.0]);
    }

    #[test]
    fn the_panel_border_pixel_differs_between_the_texture_and_the_vanilla_panel() {
        // What the in-game check reads from a frame: the texture's white bevel, where
        // the plain panel the port drew before is its body colour.
        assert_eq!(PANEL_BORDER_PIXEL, [2.0, 2.0]);
        assert_eq!(PANEL_BORDER_COLOUR, PANEL_BEVEL);
        assert_eq!(VANILLA_PANEL_COLOUR, PANEL_BODY);
        assert_ne!(PANEL_BORDER_COLOUR, VANILLA_PANEL_COLOUR);
    }
    #[test]
    fn the_own_labels_are_drawn_in_the_carried_panels_own_colour() {
        // The carried panel's dark inlay, not Horizon's plain-panel label grey.
        assert_eq!(LABEL_COLOUR, PANEL_INLAY);
        assert_eq!(HORIZON_LABEL_COLOUR, 0xFF40_4040);
        assert_ne!(LABEL_COLOUR, HORIZON_LABEL_COLOUR);
        let labels = screen_labels();
        assert_eq!(labels.len(), 2);
        for label in labels {
            assert_eq!(label.argb, LABEL_COLOUR);
            assert_ne!(label.argb, HORIZON_LABEL_COLOUR);
        }
    }

    #[test]
    fn the_own_labels_name_the_title_and_the_inventory_at_the_panels_positions() {
        let labels = screen_labels();
        let layout = interface_screen();
        assert_eq!(labels[0].text, "Crafting Interface");
        assert_eq!(labels[0].at, TITLE_POSITION);
        assert_eq!(TITLE_POSITION, [8.0, 6.0]);
        assert_eq!(labels[1].text, "Inventory");
        assert_eq!(
            labels[1].at,
            [layout.inventory_x, layout.inventory_y - 11.0]
        );
        assert_eq!(labels[1].at, [8.0, 73.0]);
        for label in labels {
            assert!(
                label.at[0] > 2.0
                    && label.at[1] > 2.0
                    && label.at[0] + 10.0 < layout.width
                    && label.at[1] + 9.0 < layout.height,
                "the label {:?} is inside the panel's frame",
                label.text
            );
        }
    }

    /// A furnace recipe: one raw iron becomes one iron ingot after ten ticks (the pin's
    /// `Recipe.cooking_time`, shortened so the tests do not wait a real smelt).
    fn smelting() -> Recipe {
        Recipe::new(
            "minecraft:iron_ingot_from_smelting_raw_iron",
            vec![vec!["minecraft:raw_iron".to_owned()]],
            "minecraft:iron_ingot",
            1,
        )
        .with_cooking_time(10)
    }

    #[test]
    fn a_machine_step_waits_for_the_furnace_and_takes_its_output() {
        let mut engine = Engine::new();
        let mut storage = slots(&[("minecraft:raw_iron", 1)], &[]);
        let id = engine
            .submit_machine(
                &[smelting()],
                &storage,
                &Request::new("minecraft:iron_ingot", 1),
                64,
                &[],
            )
            .expect("one raw iron pays for one ingot");
        // The tick never consumes the slots: the machine does the work.
        assert!(engine.tick(&mut storage).is_empty());
        assert_eq!(
            storage.inputs[0],
            Some(Stack::new("minecraft:raw_iron", 1)),
            "the interface waits for the machine instead of crafting in its slots"
        );
        assert_eq!(
            engine.machine_action(),
            Some(MachineAction::Feed { job: id, step: 0 })
        );
        assert!(engine.machine_fed(id, 0));
        for _ in 0..10 {
            engine.tick(&mut storage);
        }
        assert_eq!(
            engine.machine_action(),
            Some(MachineAction::Collect { job: id, step: 0 }),
            "after the cooking time the interface takes the machine's output"
        );
        assert!(engine.machine_collected(id, 0));
        assert!(engine.is_empty(), "the job finished: {:?}", engine.jobs());
    }

    #[test]
    fn a_machine_step_blocks_when_its_ingredients_are_gone() {
        let mut engine = Engine::new();
        let mut storage = slots(&[("minecraft:raw_iron", 1)], &[]);
        let id = engine
            .submit_machine(
                &[smelting()],
                &storage,
                &Request::new("minecraft:iron_ingot", 1),
                64,
                &[],
            )
            .expect("one raw iron pays for one ingot");
        storage.inputs[0] = None;
        engine.tick(&mut storage);
        let job = engine
            .jobs()
            .iter()
            .find(|job| job.id == id)
            .expect("the job");
        assert_eq!(job.state, JobState::Blocked);
        assert_eq!(
            job.blocked,
            Some(Blocked::MissingIngredients(vec![Missing {
                candidates: vec!["minecraft:raw_iron".to_owned()],
                needed: 1,
                have: 0,
            }]))
        );
        // The ingredient arrives again: the next tick unblocks it.
        storage.inputs[0] = Some(Stack::new("minecraft:raw_iron", 1));
        let events = engine.tick(&mut storage);
        assert!(events.contains(&Event::Unblocked { job: id }), "{events:?}");
    }

    #[test]
    fn a_cooking_recipe_is_never_planned_as_a_dependency() {
        // The table has a smelting recipe that makes planks from a log and the stick
        // recipe needs planks. A chain must not "smelt" its intermediate in the
        // interface's slots, so the dependency planner refuses instead of taking it.
        let smelted_planks = Recipe::new(
            "test:planks_from_smelting",
            vec![vec!["minecraft:oak_log".to_owned()]],
            "minecraft:oak_planks",
            1,
        )
        .with_cooking_time(10);
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 1)], &[]);
        let refused = engine.submit(
            &[smelted_planks, sticks()],
            &storage,
            &Request::new("minecraft:stick", 4),
            64,
        );
        assert!(
            matches!(refused, Err(Refusal::MissingIngredients(_))),
            "a cooking recipe must not stand in for a crafting table: {refused:?}"
        );
    }

    #[test]
    fn a_machine_request_prefers_the_furnace_recipe_and_falls_back_to_crafting() {
        let ingot_from_block = Recipe::new(
            "minecraft:iron_ingot_from_iron_block",
            vec![vec!["minecraft:iron_block".to_owned()]],
            "minecraft:iron_ingot",
            9,
        );
        // Raw iron: the cooking recipe is the one the furnace runs.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:raw_iron", 1)], &[]);
        let id = engine
            .submit_machine(
                &[ingot_from_block.clone(), smelting()],
                &storage,
                &Request::new("minecraft:iron_ingot", 1),
                64,
                &[],
            )
            .expect("the furnace recipe is payable");
        let job = engine
            .jobs()
            .iter()
            .find(|job| job.id == id)
            .expect("the job");
        assert!(
            job.steps.last().expect("a step").machine.is_some(),
            "raw iron runs on the furnace"
        );
        // An iron block: no furnace recipe can pay it, so the interface crafts it itself.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:iron_block", 1)], &[]);
        let id = engine
            .submit_machine(
                &[ingot_from_block, smelting()],
                &storage,
                &Request::new("minecraft:iron_ingot", 1),
                64,
                &[],
            )
            .expect("the crafting recipe is payable");
        let job = engine
            .jobs()
            .iter()
            .find(|job| job.id == id)
            .expect("the job");
        assert!(
            job.steps.last().expect("a step").machine.is_none(),
            "no furnace recipe pays, so the interface crafts it in its slots"
        );
    }

    #[test]
    fn a_charged_furnace_only_pays_for_the_recipe_it_holds() {
        // Two smelting recipes make an iron ingot: from deepslate iron ore and from raw iron.
        let from_ore = Recipe::new(
            "minecraft:iron_ingot_from_smelting_deepslate_iron_ore",
            vec![vec!["minecraft:deepslate_iron_ore".to_owned()]],
            "minecraft:iron_ingot",
            1,
        )
        .with_cooking_time(10);
        let mut engine = Engine::new();
        let storage = Storage::new(Vec::new(), good_outputs());
        // The furnace holds raw iron: the ore recipe must not be accepted just because
        // some machine recipe is charged, and the raw iron one is.
        let id = engine
            .submit_machine(
                &[from_ore, smelting()],
                &storage,
                &Request::new("minecraft:iron_ingot", 1),
                64,
                &[("minecraft:raw_iron".to_owned(), 1)],
            )
            .expect("the furnace holds the raw iron recipe");
        let job = engine
            .jobs()
            .iter()
            .find(|job| job.id == id)
            .expect("the job");
        let step = job.steps.last().expect("a step");
        assert_eq!(
            step.recipe.id, "minecraft:iron_ingot_from_smelting_raw_iron",
            "the recipe the furnace actually holds is the one accepted"
        );
        assert_eq!(
            step.machine.as_ref().map(|machine| machine.phase),
            Some(MachinePhase::Cook),
            "the furnace already holds the ingredients, so the interface only waits"
        );
    }

    #[test]
    fn the_machine_feed_names_one_item_per_cell_from_the_slots() {
        let recipe = Recipe::new(
            "test:two_cells",
            vec![
                vec!["minecraft:oak_planks".to_owned()],
                vec!["minecraft:oak_planks".to_owned()],
            ],
            "minecraft:stick",
            4,
        );
        let inputs = vec![Some(Stack::new("minecraft:oak_planks", 2))];
        assert_eq!(
            machine_feed(&recipe, &inputs),
            Ok(vec![(0, Stack::new("minecraft:oak_planks", 2))]),
            "both cells are paid from the one slot"
        );
        let short = vec![Some(Stack::new("minecraft:oak_planks", 1))];
        assert_eq!(
            machine_feed(&recipe, &short),
            Err(vec![Missing {
                candidates: vec!["minecraft:oak_planks".to_owned()],
                needed: 1,
                have: 0,
            }])
        );
    }

    #[test]
    fn the_readout_names_the_machine_phase() {
        let mut engine = Engine::new();
        let mut storage = slots(&[("minecraft:raw_iron", 1)], &[]);
        let id = engine
            .submit_machine(
                &[smelting()],
                &storage,
                &Request::new("minecraft:iron_ingot", 1),
                64,
                &[],
            )
            .expect("one raw iron pays for one ingot");
        engine.tick(&mut storage);
        let feeding = engine.readout([1, 2, 3]).join(" / ");
        assert!(feeding.contains("machine feeding"), "{feeding}");
        engine.machine_fed(id, 0);
        engine.tick(&mut storage);
        let cooking = engine.readout([1, 2, 3]).join(" / ");
        assert!(cooking.contains("machine cooking 1/10"), "{cooking}");
        for _ in 0..9 {
            engine.tick(&mut storage);
        }
        let waiting = engine.readout([1, 2, 3]).join(" / ");
        assert!(
            waiting.contains("machine waiting for the output"),
            "{waiting}"
        );
    }

    #[test]
    fn a_machine_names_the_recipe_type_it_runs() {
        assert_eq!(
            MachineKind::from_id("minecraft:furnace").map(MachineKind::recipe_type),
            Some("minecraft:smelting"),
            "a furnace smelts"
        );
        assert_eq!(
            MachineKind::from_id("minecraft:blast_furnace").map(MachineKind::recipe_type),
            Some("minecraft:blasting"),
            "a blast furnace blasts"
        );
        assert_eq!(
            MachineKind::from_id("minecraft:smoker").map(MachineKind::recipe_type),
            Some("minecraft:smoking"),
            "a smoker smokes"
        );
        assert_eq!(
            MachineKind::from_id("minecraft:chest"),
            None,
            "a chest is no cooking machine"
        );
    }

    #[test]
    fn a_blast_furnace_cooks_in_half_the_recipes_file_time() {
        // 26.3's cooking files all say `cookingtime: 200` (measured: every
        // smelting/blasting/smoking file in the prepared 26.3 data); the machine's
        // speed is the difference - the fast machines cook at twice the furnace's
        // rate - so the interface waits for the machine's own time, not the file's.
        assert_eq!(MachineKind::Furnace.cook_ticks(200), 200);
        assert_eq!(MachineKind::BlastFurnace.cook_ticks(200), 100);
        assert_eq!(MachineKind::Smoker.cook_ticks(200), 100);
        assert_eq!(
            MachineKind::BlastFurnace.cook_ticks(201),
            101,
            "an odd time rounds up, as the game's own total_time does"
        );
    }

    /// The stonecutter's own recipe for stone bricks: one stone in, one brick out.
    fn stonecutting() -> Recipe {
        Recipe::new(
            "minecraft:stone_bricks_from_stone_stonecutting",
            vec![vec!["minecraft:stone".to_owned()]],
            "minecraft:stone_bricks",
            1,
        )
    }

    /// The crafting table's stone bricks: four stone make four.
    fn stone_bricks_at_the_table() -> Recipe {
        Recipe::new(
            "minecraft:stone_bricks",
            vec![vec!["minecraft:stone".to_owned()]; 4],
            "minecraft:stone_bricks",
            4,
        )
    }

    #[test]
    fn a_stonecutter_is_a_machine_that_runs_stonecutting() {
        assert_eq!(
            MachineKind::from_id("minecraft:stonecutter"),
            Some(MachineKind::Stonecutter),
            "a stonecutter is a machine the interface can bind to"
        );
        assert_eq!(
            MachineKind::Stonecutter.recipe_type(),
            "minecraft:stonecutting"
        );
        assert!(
            !MachineKind::Stonecutter.is_cooking(),
            "a stonecutter has no cooking time: its recipes run as ordinary crafts"
        );
        assert!(MachineKind::Furnace.is_cooking(), "a furnace cooks");
    }

    #[test]
    fn a_stonecutting_recipe_crafts_its_one_input_into_the_fixed_result() {
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            vec![Some(Stack::new("minecraft:stone", 2))],
            vec![None, None],
        );
        let id = engine
            .submit(
                &[stonecutting()],
                &storage,
                &Request::new("minecraft:stone_bricks", 1),
                64,
            )
            .expect("two stone pay for one stone brick");
        assert_eq!(id, 1);
        let readout = engine.readout([0, 0, 0]).join(" / ");
        assert!(
            readout.contains("minecraft:stone_bricks_from_stone_stonecutting"),
            "the readout names the stonecutting recipe: {readout}"
        );
        for _ in 0..TICKS_PER_CRAFT {
            engine.tick(&mut storage);
        }
        assert_eq!(
            storage.inputs[0],
            Some(Stack::new("minecraft:stone", 1)),
            "one stone was consumed, the other stayed"
        );
        assert_eq!(
            storage.outputs[0],
            Some(Stack::new("minecraft:stone_bricks", 1)),
            "the fixed result is in the result slots"
        );
    }

    #[test]
    fn the_stonecutters_recipe_wins_over_the_crafting_table() {
        // The glue lists the stonecutter's recipes before the crafting table's:
        // upstream checks a target's process override first and returns its result,
        // so with a stonecutter beside it the override is the recipe that resolves.
        let storage = slots(&[("minecraft:stone", 2)], &[]);
        let table = [stonecutting(), stone_bricks_at_the_table()];
        let mut engine = Engine::new();
        let id = engine
            .submit(
                &table,
                &storage,
                &Request::new("minecraft:stone_bricks", 1),
                64,
            )
            .expect("the stonecutter's recipe is the one resolved");
        let job = engine
            .jobs()
            .iter()
            .find(|job| job.id == id)
            .expect("the job");
        assert_eq!(
            job.recipe.id,
            "minecraft:stone_bricks_from_stone_stonecutting"
        );
        // Without it, the same slots are refused: the table's recipe needs four stone.
        let mut engine = Engine::new();
        assert!(matches!(
            engine.submit(
                &[stone_bricks_at_the_table()],
                &storage,
                &Request::new("minecraft:stone_bricks", 1),
                64,
            ),
            Err(Refusal::MissingIngredients(_))
        ));
    }

    /// The smithing table's netherite sword: upgrade template + diamond sword + netherite ingot.
    fn netherite_sword_smithing() -> Recipe {
        Recipe::new(
            "minecraft:netherite_sword_smithing",
            vec![
                vec!["minecraft:netherite_upgrade_smithing_template".to_owned()],
                vec!["minecraft:diamond_sword".to_owned()],
                vec!["minecraft:netherite_ingot".to_owned()],
            ],
            "minecraft:netherite_sword",
            1,
        )
    }

    #[test]
    fn a_smithing_table_is_a_machine_that_runs_smithing() {
        assert_eq!(
            MachineKind::from_id("minecraft:smithing_table"),
            Some(MachineKind::SmithingTable),
            "a smithing table is a machine the interface can bind to"
        );
        assert_eq!(
            MachineKind::SmithingTable.recipe_type(),
            "minecraft:smithing",
            "the recipe kind is the smithing type, not its transform serializer"
        );
        assert!(
            !MachineKind::SmithingTable.is_cooking(),
            "a smithing table has no cooking time: its recipes run as ordinary crafts"
        );
    }

    #[test]
    fn a_smithing_recipe_crafts_its_three_inputs_into_the_template_result() {
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            vec![
                Some(Stack::new(
                    "minecraft:netherite_upgrade_smithing_template",
                    1,
                )),
                Some(Stack::new("minecraft:diamond_sword", 1)),
                Some(Stack::new("minecraft:netherite_ingot", 1)),
            ],
            vec![None, None],
        );
        engine
            .submit(
                &[netherite_sword_smithing()],
                &storage,
                &Request::new("minecraft:netherite_sword", 1),
                64,
            )
            .expect("the three smithing inputs are there");
        let readout = engine.readout([0, 0, 0]).join(" / ");
        assert!(
            readout.contains("minecraft:netherite_sword_smithing"),
            "the readout names the smithing recipe: {readout}"
        );
        for _ in 0..TICKS_PER_CRAFT {
            engine.tick(&mut storage);
        }
        assert_eq!(
            storage.inputs,
            vec![None, None, None],
            "all three smithing inputs were consumed"
        );
        assert_eq!(
            storage.outputs[0],
            Some(Stack::new("minecraft:netherite_sword", 1)),
            "one netherite sword is in the result slots"
        );
    }

    #[test]
    fn a_smithing_template_names_its_result_or_keeps_the_base() {
        assert_eq!(
            smithing_output(
                Some("minecraft:netherite_sword"),
                &["minecraft:diamond_sword"],
                1
            ),
            Some(("minecraft:netherite_sword".to_owned(), 1)),
            "the template's own item is the result"
        );
        assert_eq!(
            smithing_output(None, &["minecraft:diamond_sword"], 1),
            Some(("minecraft:diamond_sword".to_owned(), 1)),
            "a template without an item keeps the base's"
        );
        assert_eq!(
            smithing_output(None, &[], 1),
            None,
            "nothing names the result"
        );
        assert_eq!(
            smithing_output(
                Some("minecraft:netherite_sword"),
                &["minecraft:diamond_sword"],
                0
            ),
            None,
            "a zero-count result is no recipe"
        );
    }

    #[test]
    fn a_target_side_round_trips_its_names() {
        // The saved form and the command form are the game's own names for each side;
        // anything else (a stale save from another build) reads as no target at all.
        for side in Side::ALL {
            assert_eq!(Side::from_name(side.name()), Some(side), "{}", side.name());
        }
        assert_eq!(Side::from_name("sideways"), None);
    }

    #[test]
    fn a_side_and_its_opposite_pair_up() {
        // The neighbour on a side is read from its opposite face: a chest west of the
        // interface is read through its east face.
        for side in Side::ALL {
            assert_eq!(side.opposite().opposite(), side);
        }
        assert_eq!(Side::West.opposite(), Side::East);
        assert!(Side::North.is_horizontal() && !Side::Up.is_horizontal());
    }

    #[test]
    fn the_horizontal_sides_keep_the_game_order() {
        // The order the old adjacency stand-in scanned in: the first horizontal side is
        // north, so a saved side has to be asked for by name, never by position.
        let horizontal: Vec<Side> = Side::ALL
            .into_iter()
            .filter(|side| side.is_horizontal())
            .collect();
        assert_eq!(
            horizontal,
            vec![Side::North, Side::South, Side::West, Side::East]
        );
    }

    #[test]
    fn the_faced_side_is_the_default_scan_side() {
        // The block faces west: the west neighbour is asked first, then the old order.
        assert_eq!(
            scan_order(None, Some(Side::West)),
            vec![Side::West, Side::North, Side::South, Side::East]
        );
        // The default facing (north) leaves the old adjacency order as it was.
        assert_eq!(
            scan_order(None, Some(Side::North)),
            vec![Side::North, Side::South, Side::West, Side::East]
        );
    }

    #[test]
    fn a_saved_target_replaces_the_scan() {
        // The player's saved side outranks the block's facing.
        assert_eq!(
            scan_order(Some(Side::East), Some(Side::West)),
            vec![Side::East]
        );
    }

    #[test]
    fn a_vertical_or_unknown_facing_keeps_the_plain_scan() {
        let plain = vec![Side::North, Side::South, Side::West, Side::East];
        assert_eq!(scan_order(None, None), plain);
        assert_eq!(scan_order(None, Some(Side::Up)), plain);
    }

    #[test]
    fn the_facing_property_parses_to_its_horizontal_side() {
        assert_eq!(facing_side(Some("west")), Some(Side::West));
        assert_eq!(facing_side(Some("east")), Some(Side::East));
        assert_eq!(
            facing_side(Some("up")),
            None,
            "a vertical facing binds no neighbour"
        );
        assert_eq!(facing_side(Some("sideways")), None);
        assert_eq!(facing_side(None), None);
    }

    #[test]
    fn the_player_look_names_the_placed_facing() {
        // The game's own sectors (`Direction.fromYRot`): yaw 0 looks south, 90
        // west, 180 north, 270 east. A placed interface faces the side the
        // player looks at.
        assert_eq!(facing_from_look(270.0), Some(Side::East));
        assert_eq!(facing_from_look(-90.0), Some(Side::East), "the yaw wraps");
        assert_eq!(facing_from_look(0.0), Some(Side::South));
        assert_eq!(facing_from_look(90.0), Some(Side::West));
        assert_eq!(facing_from_look(180.0), Some(Side::North));
    }

    #[test]
    fn the_look_sectors_are_the_games() {
        // `fromYRot` floors yaw / 90 + 0.5: the sector turns at 45, 135, 225
        // and 315, and 315 wraps back to south.
        assert_eq!(facing_from_look(44.9), Some(Side::South));
        assert_eq!(facing_from_look(45.0), Some(Side::West));
        assert_eq!(facing_from_look(134.9), Some(Side::West));
        assert_eq!(facing_from_look(135.0), Some(Side::North));
        assert_eq!(facing_from_look(225.0), Some(Side::East));
        assert_eq!(facing_from_look(315.0), Some(Side::South), "the wrap");
    }

    #[test]
    fn a_non_finite_look_has_no_side() {
        assert_eq!(facing_from_look(f32::NAN), None);
        assert_eq!(facing_from_look(f32::INFINITY), None);
    }

    #[test]
    fn a_target_setting_returns_the_previous_one() {
        let mut engine = Engine::new();
        assert_eq!(
            engine.target(),
            None,
            "nothing is saved until a player sets it"
        );
        assert_eq!(engine.set_target(Some(Side::West)), None);
        assert_eq!(engine.target(), Some(Side::West));
        assert_eq!(engine.set_target(Some(Side::East)), Some(Side::West));
    }

    #[test]
    fn the_readout_names_the_configured_target() {
        let mut engine = Engine::new();
        assert!(
            !engine.readout([0, 0, 0])[0].contains("target"),
            "no target is named before one is set"
        );
        engine.set_target(Some(Side::West));
        let head = &engine.readout([0, 0, 0])[0];
        assert!(head.contains("target west"), "{head}");
    }

    #[test]
    fn an_idle_interface_has_no_comparator_output() {
        // A comparator beside an empty interface reads 0, like the readout's "idle".
        assert_eq!(Engine::new().comparator_level(), 0);
    }

    #[test]
    fn one_job_reads_the_active_level() {
        // The active job is the high bit (8): the comparator is on exactly while
        // the interface has something unfinished.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 4)], &[]);
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("four logs pay for eight planks");
        assert_eq!(engine.comparator_level(), 8);
    }

    #[test]
    fn every_job_behind_the_active_one_adds_a_level() {
        // The queue cap (8) exactly fills the comparator's range: 8 for the
        // active job and one per job behind it, so a full queue reads 15.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 8)], &[]);
        for n in 1..=MAX_QUEUE {
            engine
                .submit(
                    &[planks()],
                    &storage,
                    &Request::new("minecraft:oak_planks", 4),
                    64,
                )
                .expect("the queue has room");
            assert_eq!(engine.comparator_level(), 7 + n as i32, "queue of {n}");
        }
        assert_eq!(engine.comparator_level(), 15);
    }

    #[test]
    fn a_blocked_job_still_reads_as_active() {
        // A blocked job is unfinished: the signal stays on, as the readout keeps
        // naming it, until it finishes or is cancelled.
        let mut engine = Engine::new();
        let mut storage = slots(
            &[("minecraft:oak_log", 1)],
            &[("minecraft:stick", 64), ("minecraft:stick", 64)],
        );
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("the ingredients are there; the output is the problem");
        for _ in 0..TICKS_PER_CRAFT {
            engine.tick(&mut storage);
        }
        assert_eq!(engine.jobs()[0].state, JobState::Blocked);
        assert_eq!(engine.comparator_level(), 8);
    }

    #[test]
    fn cancelling_a_job_lowers_the_comparator_level() {
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 4)], &[]);
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("two logs pay for eight planks");
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("one more log pays for four");
        assert_eq!(engine.comparator_level(), 9, "one active, one behind");
        engine.cancel_job(1);
        assert_eq!(engine.comparator_level(), 8);
        engine.cancel_job(2);
        assert_eq!(engine.comparator_level(), 0, "an empty queue is idle again");
    }

    #[test]
    fn an_idle_interface_shows_the_idle_state() {
        // An empty queue is the block's default state, the readout's "idle".
        let engine = Engine::new();
        assert_eq!(engine.status(), InterfaceStatus::Idle);
        assert_eq!(engine.status().name(), "idle");
    }

    #[test]
    fn a_running_job_shows_the_running_state() {
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 2)], &[]);
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 8),
                64,
            )
            .expect("two logs pay for eight planks");
        assert_eq!(engine.status(), InterfaceStatus::Running);
        assert_eq!(engine.status().name(), "running");
    }

    #[test]
    fn a_blocked_job_shows_the_blocked_state() {
        // The output slots are full: the job waits, and the state says so.
        let mut engine = Engine::new();
        let mut storage = slots(
            &[("minecraft:oak_log", 1)],
            &[("minecraft:stick", 64), ("minecraft:stick", 64)],
        );
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("the ingredients are there; the output is the problem");
        for _ in 0..TICKS_PER_CRAFT {
            engine.tick(&mut storage);
        }
        assert_eq!(engine.jobs()[0].state, JobState::Blocked);
        assert_eq!(engine.status(), InterfaceStatus::Blocked);
        assert_eq!(engine.status().name(), "blocked");
    }

    #[test]
    fn a_waiting_job_keeps_the_running_one_named() {
        // Blocking on: the second job is queued, and the state is the running one's.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 2)], &[]);
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("one log pays for four planks");
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("one more log pays for four");
        assert_eq!(engine.jobs()[1].state, JobState::Queued);
        assert_eq!(engine.status(), InterfaceStatus::Running);
    }

    #[test]
    fn a_queue_of_waiting_jobs_shows_queued() {
        // A saved queue read back before its first tick: its jobs are waiting, and
        // the state names the queue rather than a running job.
        let mut engine = Engine::new();
        let storage = slots(&[("minecraft:oak_log", 1)], &[]);
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("one log pays for four planks");
        let mut job = engine.jobs()[0].clone();
        job.state = JobState::Queued;
        let engine = Engine::from_parts(vec![job], 2);
        assert_eq!(engine.status(), InterfaceStatus::Queued);
        assert_eq!(engine.status().name(), "queued");
    }

    #[test]
    fn the_priority_button_sets_the_next_request_priority() {
        // The settings screen's third control: the priority the NEXT request carries.
        // Upstream configures the part's priority in its settings screen; the standalone
        // port has one interface, so the pending priority belongs to it.
        let mut engine = Engine::new();
        assert_eq!(
            engine.next_priority(),
            0,
            "a fresh interface queues plain requests"
        );
        assert_eq!(engine.cycle_next_priority(), 1);
        assert_eq!(engine.cycle_next_priority(), 2);
        assert_eq!(
            engine.next_priority(),
            2,
            "the button sets the pending priority"
        );
        // A request spends it: the job carries 2 and the pending priority is plain again.
        assert_eq!(engine.take_next_priority(), 2);
        assert_eq!(
            engine.next_priority(),
            0,
            "the request spent the pending priority"
        );
        assert_eq!(
            engine.take_next_priority(),
            0,
            "nothing pending is a plain request"
        );
    }

    #[test]
    fn the_priority_ring_wraps_and_clamps() {
        let mut engine = Engine::new();
        engine.set_next_priority(MAX_PRIORITY);
        assert_eq!(
            engine.cycle_next_priority(),
            0,
            "the ring wraps back to a plain request"
        );
        engine.set_next_priority(-3);
        assert_eq!(
            engine.next_priority(),
            0,
            "a priority below zero is a plain request"
        );
        engine.set_next_priority(99);
        assert_eq!(
            engine.next_priority(),
            MAX_PRIORITY,
            "an out-of-range priority is clamped to the ring"
        );
        assert_eq!(priority_label(0), "Next priority: 0");
        assert_eq!(priority_label(2), "Next priority: 2");
    }

    #[test]
    fn the_priority_button_is_the_third_settings_row() {
        let layout = interface_screen();
        let [x, y, w, h] = layout.priority;
        let [_, ty, _, th] = layout.settings_target;
        assert!(
            y >= ty + th,
            "the priority button at {y} is below the target button ending at {}",
            ty + th
        );
        assert!(
            x >= 0.0 && y >= 0.0 && x + w <= layout.width && y + h <= layout.height,
            "the priority button {x},{y} {w}x{h} is inside {}x{}",
            layout.width,
            layout.height
        );
        for slot in layout.slots.iter().flatten() {
            let [sx, sy] = *slot;
            assert!(
                x + w <= sx || sx + 16.0 <= x || y + h <= sy || sy + 16.0 <= y,
                "the priority button overlaps the slot at {sx},{sy}"
            );
        }
        assert_eq!(
            settings_button([x + 1.0, y + 1.0]),
            Some(SETTINGS_PRIORITY_BUTTON)
        );
        assert_eq!(
            settings_button([x + w - 1.0, y + h - 1.0]),
            Some(SETTINGS_PRIORITY_BUTTON)
        );
        assert_ne!(
            SETTINGS_PRIORITY_BUTTON, SETTINGS_TARGET_BUTTON,
            "each settings row sends its own menu button id"
        );
        assert_eq!(
            settings_button([x + 1.0, y + h]),
            None,
            "below the last button"
        );
    }

    #[test]
    fn the_status_returns_to_idle_when_the_job_finishes() {
        let mut engine = Engine::new();
        let mut storage = Storage::new(
            vec![Some(Stack::new("minecraft:oak_log", 1))],
            good_outputs(),
        );
        engine
            .submit(
                &[planks()],
                &storage,
                &Request::new("minecraft:oak_planks", 4),
                64,
            )
            .expect("one log pays for four planks");
        for _ in 0..TICKS_PER_CRAFT {
            engine.tick(&mut storage);
        }
        assert!(engine.is_empty(), "the job finished and left the queue");
        assert_eq!(engine.status(), InterfaceStatus::Idle);
    }
}
