#!/usr/bin/env bash
# In-game check for Integrated Crafting: a Crafting Interface accepts a crafting
# job, holds its ingredients, crafts one recipe at a time, blocks with the reason
# when it cannot continue, and reports its queue (slice 1).
#
# Slice 2 adds phase G: a request whose ingredient is itself craftable runs the
# dependency first (a log becomes planks, the planks become sticks) — upstream's
# `CraftingJobDependencyGraph`.
#
# Every mod command is typed with `ctl chat "/cmd"` because `ctl command` runs the
# console path and bypasses the mod's own `perform_command` hook. Every assertion
# reads the chat events that arrived *after* the command was sent (`ctl events
# --since`), never the last N lines: an older reply must never pass for this one.
#
# The End, in the void at x=300 (away from the central island, its dragon egg and
# the ambient item entities of a generated level), a stone floor at y=100.
#
# Phases:
#  A  two logs fed to the interface and a request for eight planks: the readout
#     shows one running job, craft 0/2 (the tutorial's example);
#  B  after the crafts: the readout is idle and the eight planks left the result
#     slots into the chest below (a hopper between them does the transferring);
#  C  a request with no ingredients is refused, naming the deficit;
#  D  a queued job is cancelled and the ingredients stay in the slots;
#  E  a request for an item no crafting recipe makes is refused by name;
#  F  feeding items the player does not hold creates nothing;
#  G  one log + a request for four sticks: the acceptance names the two-step plan,
#     the interface crafts planks then sticks, the log is consumed, two planks are
#     left over and four sticks reach the chest below;
#  H  the interface's loot table rolls one interface, and an unknown table rolls
#     nothing (the differential);
#  I  the package's one carried recipe, crafted through the interface from its six
#     ingredients. It names the parent port's items, so this phase runs only in a
#     game with both packages (PARENT_ITEMS=1); a single-package leg skips it.
#  J  a vanilla cake: the three milk buckets it consumes leave three buckets in
#     the interface's ingredient slots (vanilla's crafting remainder), and the
#     cake reaches the chest below.
#  K  the bound container: a chest beside the interface (not a hopper face) holds
#     two logs; a request for eight planks takes them from the chest, crafts, and
#     puts exactly eight planks back, leaving the interface's slots empty.
#  L  the interface's menu and screen: right-clicking it opens a container menu
#     titled "Crafting Interface" with its 13 container slots; a click from the
#     player's inventory into an ingredient slot reaches the interface's saved
#     slots, and taking it back returns it to the inventory. The four result
#     slots are take-only (the menu JSON's `results`): a carried stack is
#     refused by a filled and by an empty result slot, and a click on one takes
#     the crafted planks into the inventory.
#  M  the blocking setting: two accepted jobs, the readout names one running and
#     one queued; while the second waits, the block's `status` state reads
#     `running` (the aggregate names the running job first - `queued` is only for
#     a queue with no active job, which no in-game flow leaves behind). A click
#     on the settings button (fallback: the command) lets both run, the command
#     holds the second again and releases it, and both jobs' products reach the
#     chest. Then the same screen's target button: a saved west side is advanced
#     to east by one click, and one more click clears it back to the adjacency
#     scan.
#  N  the bound machine: a furnace beside the interface is fed through the item
#     capability, waited for and its output taken. Sub-phase 1 charges the furnace
#     with coal and raw iron (the interface only waits and takes); sub-phase 2
#     charges coal only and the interface feeds the raw iron into it first.
#  O  the second bound machine: a blast furnace runs its own recipe type
#     (minecraft:blasting) at twice a furnace's speed, so the same raw-iron
#     request reads a 100-tick cook, never the furnace's 200.
#  P  the rule-shaped machine: a stonecutter beside the interface puts its
#     stonecutting recipes in the request table (one input cell + a fixed
#     result), the interface crafts the recipe in its own slots and names it
#     in the readout - upstream's CraftingProcessOverrideStonecutter, which
#     never inserts into the block.
#  Q  the smithing table: its transform recipes join the request table (three
#     cells - template, base, addition - and the result template's item), the
#     interface upgrades a diamond sword with a netherite ingot and an upgrade
#     template, names the smithing recipe and the chest takes the netherite
#     sword - upstream's CraftingProcessOverrideSmithingTable, which assembles
#     the result and adds it to the sink without inserting into the block.
#  R  priorities: a request may carry a priority, the queue runs the highest
#     first (blocking mode on) and the readout names it. The second job is
#     queued at a higher priority than the first and runs first; the first
#     waits and keeps its progress; both products reach the chest.
#  S  per-job cancel: two jobs reserve every log, a third request is refused
#     for the reservation, `/integratedcrafting cancel <pos> 1` drops only job
#     1, the readout names only job 2, and the request that was refused is
#     accepted on the released log.
#  T  the target side is configured, not guessed: `/integratedcrafting target
#     <pos> west` makes both the bound container and the bound machine be
#     reached on exactly that side (a chest west supplies a planks job; the
#     furnace east is hidden from a cooking request), while an interface with
#     no saved target still finds the furnace by adjacency.
#  U  the comparator: a comparator beside the interface reads the queue's level
#     from its analog output - non-zero while a job runs, 0 once it finished.
#  V  the block state: the interface's `status` property reads `running` while a
#     job crafts and `idle` once it finished (the readout's state, in the block);
#  W  a broken interface drops what it holds: the two logs and one result in its
#     slots travel on its own item as vanilla's `minecraft:block_entity_data`,
#     and placing that item back restores them.
#  X  the settings screen's priority button: two clicks set the priority the
#     next request carries (2), that request's job line names `priority 2`, and
#     a later plain request carries no priority.
#  Y  the bound container's mid-run refill: a running job that loses an
#     ingredient to an outside change blocks with its deficit, one log in the
#     chest beside the interface is pulled in, and the job finishes.
#  Z  the result side: the four result slots full of another item block the
#     next craft with `output full` and consume nothing; the block's `status`
#     state reads `blocked` while the craft is refused and ends `idle` once
#     the drained slot lets both crafts of the request finish into it.
#  O2 the third bound machine: a smoker runs its own recipe type
#     (minecraft:smoking) at twice a furnace's speed, so the beef's 200-tick
#     file recipe reads a 100-tick cook, never the furnace's 200.
#  Z2 the input side: one honey-bottle stack pays the honey block's four
#     cells without leaving its cell (16 -> 12), so its four glass-bottle
#     remainders need four empty slots and find three: the craft is refused
#     whole with `ingredient slots full` and consumes nothing; draining one
#     slot lets it finish with one honey block and four bottles.
#  Q2 the queue cap and the comparator's ceiling: eight jobs reserve every fed
#     log, so the comparator beside the interface reads 15 (7 + 8, capped) and
#     14 after one job is cancelled; the freed slot lets the same request in,
#     the next request is refused by name (`the queue is full (8 jobs)`) and
#     the readout names eight jobs.
#  AA the queue survives a chunk unload and reload: two accepted jobs (blocking
#     on) keep their ids and progress while the interface's chunk is unloaded
#     (the player teleported far away) and loaded again, both products reach the
#     chest, and the block state reads running after the reload.
#  AB the queue survives a world save and relaunch: the same two accepted jobs
#     keep their ids and progress across `ctl quit` and a fresh launch of the
#     same world (the queue is read back from the world's region files, not the
#     chunk's unload save), both products reach the chest, and the block state
#     reads running after the relaunch.
#  AC the machine step survives a world save and relaunch: a furnace job saved
#     mid-cook (`machine cooking N/200`, N >= 20) resumes at N (never a restart
#     at 0) after `ctl quit` and a fresh launch of the same world, and its ingot
#     reaches the chest. The interface's chunk is unloaded before the quit,
#     because the closing save keeps the server ticking for more than a cook.
#  AD the machine step's Feed and Take phases survive a world save and relaunch:
#     a furnace job held while feeding (the furnace's input full of another
#     item) and one held while waiting for the output (the four result slots
#     full) are saved and relaunched, and the readout names the same phase
#     afterwards; each leg then lets the ingot reach the chest.
#  AE the machine step's missing ingredient blocks it and its return resumes it:
#     a furnace whose input is held takes nothing from the interface; the raw
#     iron held in the interface is taken out, so the readout names the blocked
#     job and the missing raw iron; clearing the furnace's input and feeding one
#     raw iron back resumes it - the readout returns to idle and exactly one
#     iron ingot reaches the chest.
#  AF the blocked machine step's deficit is pulled from the bound container:
#     with the furnace's input held and the raw iron taken out of the interface,
#     the chest WEST of the interface supplies the raw iron the blocked step
#     lacks - the bridge pulls it in by itself (no feed) - and once the
#     furnace's held input is cleared the job finishes: exactly one ingot in
#     the chest below.
#  AG the pull's refusal half: with every ingredient slot full of another item,
#     the chest west's raw iron cannot be pulled in - the machine job stays
#     blocked naming the missing raw iron and the chest keeps its item;
#     draining one slot lets the bridge pull it in and the job resume.
#  AH the pull's cap half: the blocked job lacks nine ingots and the chest WEST
#     holds two - the plan wants nine and takes exactly the two, and the job
#     stays blocked - and seven more complete the pull and the job, whose
#     crafted block leaves for the bound chest.
#  AI the push's cap half: the chest WEST is full of another item, so a finished
#     job's sixteen planks stay in a result slot; draining one chest slot lets
#     the bridge push them into the chest.
#  AJ the push's partial half: the chest WEST's slot 0 has room for four planks
#     and every other slot another item, so a finished eight-plank job moves
#     four and keeps four in the interface; draining that slot lets the bridge
#     push the remaining four.
#  AK the priority command: `/integratedcrafting priority <pos> <n>` sets what
#     the next request carries (the command path the settings button's leg
#     never takes): its reply names the saved priority, the next job's line
#     names priority 4, and the request after it is plain again.
#  AL the interface's facing: the block declares a horizontal `facing` and the
#     container turns with it (`ModContainer.facing`); with no saved target the
#     bridge reaches the faced neighbour first. Facing west, the chest WEST
#     supplies a request and takes its result while the chest EAST stays empty;
#     facing east, the interface uses its east chest, not the west one; a saved
#     target still outranks the facing.
#  AM the facing comes from the placement: an interface placed by the player while
#     they look east reads `facing=east` (the old build kept the declared north),
#     and with a chest on each side the EAST one supplies a planks request and
#     takes the result while the WEST chest stays empty.
#  AN the interface's screen panel is drawn from its carried GUI texture: opening
#     the interface's screen with --offscreen, the frame's panel-border pixel at
#     GUI (2,2) is the carried jar texture's white bevel (255,255,255), where the
#     vanilla panel is its body grey (198,198,198).
#  AO the interface's own title and "Inventory" label are drawn by screen_draw
#     (own_labels true) in the carried panel's dark inlay (85,85,85): the title row
#     at GUI (8,6).. and the inventory label row at (8,73).. contain that colour
#     and no Horizon label grey (64,64,64).
#
# SELFTEST=1 (the inverted leg the hosted workflow runs) expects phase AO's title
# row to be Horizon's label grey (64,64,64) and fails naming the panel's own
# colour (85,85,85) it read;
# SELFTEST=guitexture keeps phase AN's inversion (it expects the vanilla panel
# colour 198,198,198 at the border and fails naming the carried texture's bevel);
# SELFTEST=facingplacement keeps phase AM's inversion (it expects the WEST chest
# to have supplied the first job and fails naming the EAST chest it read);
# SELFTEST=facing keeps phase AL's inversion (it expects the EAST chest to have
# supplied the first job and fails naming the WEST chest it read);
# SELFTEST=prioritycmd keeps phase AK's inversion (it expects priority 0 and
# names the observed 4);
# SELFTEST=partialpush keeps phase AJ's inversion (it expects the result slot
# to be empty before the drain and fails naming the planks it still holds);
# SELFTEST=resultcap keeps phase AI's inversion (it expects the result slot to
# be empty after the capped push and fails naming the sixteen it holds);
# SELFTEST=pullcap keeps phase AH's inversion (it expects the partial pull to
# have resumed the job and fails naming the still-blocked one);
# SELFTEST=pullrefused keeps phase AG's inversion (it expects the chest to be
# empty and fails naming the raw iron it still holds);
# SELFTEST=boundpull keeps phase AF's inversion (it expects the chest to have
# kept its raw iron and fails naming its emptiness);
# SELFTEST=machinefeed keeps phase AE's inversion (it expects the blocked job to
# have stayed unblocked and fails naming the blocked reason it read);
# SELFTEST=machinephases keeps phase AD2's inversion (it expects the Take
# phase to have restarted at feed and fails naming the phase it read);
# SELFTEST=menuresult keeps phase L2's inversion (it expects the click into the
# empty result slot to have placed its carried stack and fails naming the
# unchanged result slot); SELFTEST=machinelaunch keeps phase AC's inversion (it
# expects the machine's cook to have restarted after the world relaunch and
# fails naming the resumed count); SELFTEST=relaunch keeps phase AB's inversion
# (it expects `idle` after the world relaunch and fails naming the running job);
# SELFTEST=chunkunload keeps phase AA's inversion (it expects `idle` after the
# chunk reload and fails naming the running job);
# SELFTEST=queuedstate keeps phase M3's block-state measurement (it expects
# `queued` while a second job waits behind the running one and fails naming the
# `running` it read);
# SELFTEST=blockedstate keeps phase Z's block-state inversion (it expects the
# block state to read `running` while the queue is blocked and fails naming the
# `blocked` it read);
# SELFTEST=queuecomparator keeps the comparator ceiling's inversion (it expects
# the full-queue 15 after the cancel and fails naming the 14);
# SELFTEST=queuecap keeps the queue cap's inversion (it expects the ninth request
# to stay refused after the cancel and fails naming the acceptance);
# SELFTEST=inputfull keeps phase Z2's inversion (it expects the honey block
# after the blocked craft and fails naming the refusal);
# SELFTEST=smoker keeps the smoker's inversion (0.2.19);
# SELFTEST=outputfull keeps phase Z's inversion (0.2.19);
# SELFTEST=refill keeps phase Y's inversion (0.2.19);
# SELFTEST=prioritybutton keeps phase X's inversion (0.2.18);
# SELFTEST=drop keeps phase W's carried-drop inversion; SELFTEST=status keeps the block
# state's inversion (0.2.16); SELFTEST=comparator keeps the
# comparator's inversion (0.2.15),
# SELFTEST=targetbutton keeps the target button's inversion (0.2.14),
# SELFTEST=target keeps phase T's inversion, SELFTEST=cancel keeps phase S's,
# SELFTEST=priority keeps phase R's,
# SELFTEST=smithing keeps phase Q's, SELFTEST=stonecutting keeps phase P's,
# SELFTEST=blast keeps phase O's, SELFTEST=machine keeps phase N's,
# SELFTEST=blocking keeps phase M's blocking half, SELFTEST=menu keeps phase L's,
# SELFTEST=bound keeps phase K's, SELFTEST=remainders keeps phase J's,
# SELFTEST=craft keeps phase A's and SELFTEST=dependency flips phase G's
# expected plan. All must FAIL: proof that the scenario can fail.
#
# The game must be a launcher-built one (`ports/tools/gh-slice.sh prepare (hosted)`); a
# native SDK mod is compiled into the game by the launcher, so there is no game
# here to launch. See notes.md.
set -Eeuo pipefail
export LC_ALL=C
[ -z "${IC_DEBUG:-}" ] || set -x

SELFTEST=${SELFTEST:-0}
KEEP=${KEEP:-0}
PARENT_LINE=''
if [ "${PARENT_ITEMS:-0}" = 1 ]; then PARENT_LINE='crafted through the interface'; fi

CLONE=${CLONE:-$PWD}
PORT=${PORT:-$CLONE}
CTL=${CTL:-$(dirname "${GAME:-/nonexistent}")/horizon-ctl}
GAME=${GAME:-${HORIZON_TARGET_DIR:-$PORT/target/horizon-cargo}/fast/horizon-client}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.4.1}}
SOCK=${SOCK:-/tmp/opencode/integratedcrafting-e2e.sock}
WORLD=IntegratedCraftingE2E
# Where the arena stands: the End's void, far from the central island.
X0=300
Y=101
# The far platform the relaunch legs park the player on while the interface's
# chunk unloads: explicit stone floor, so the player never falls into the void
# (measured: run 50996972698, "Player fell out of the world" and every reach
# command refused afterwards).
FAR=2512
# The second arena spot, for the dependency chain (phase G).
X1=304
# The third, for the interface's own recipe (phase I): its nine cells need nine free slots.
X2=302
# The fourth, for the cake's remainders (phase J).
X3=305
# The fifth, for the bound container (phase K): the chest sits beside it.
X4=307
# The sixth, for the menu and screen (phase L).
X5=311
# The seventh, for the blocking setting and its button (phase M).
X6=313
# The eighth, for the bound machine (phase N): a furnace beside the interface.
X7=315
# The ninth, for the second bound machine (phase O): a blast furnace beside it,
# far enough from the furnace at X7 + 1 that the wrong machine is never found.
X8=319
# The tenth, for the rule-shaped machine (phase P): a stonecutter beside it.
X9=323
# The eleventh, for the smithing table (phase Q): its transform recipes.
X10=327
# The twelfth, for priorities (phase R): two jobs, the second at a higher priority.
X11=331
# The thirteenth, for the per-job cancel (phase S): two jobs reserving every log.
X12=335
# The fourteenth, for the configured target side (phase T): a chest west and a
# furnace east beside one interface.
X13=339
# The fifteenth, for the comparator (phase U): a comparator east of the
# interface reading its queue's level into a redstone wire.
X14=343
# The sixteenth, for the block state (phase V): alone, so the state read is its own.
X15=347
# The seventeenth, for the broken interface's carried drop (phase W): alone, so
# its slots are its own and the drop is the only item entity near it - six blocks
# past phase V's scene (X15+2 is the wire), outside the selector's five-block radius.
X16=355
# The eighteenth, for the settings screen's priority button (phase X): alone,
# with a hopper and a chest below it, far enough from phase W's scene.
X17=363
# The nineteenth, for the bound container's mid-run refill (phase Y): a chest
# beside it refills a blocked job, far enough from phase X's scene.
X18=371
# The twentieth, for the result side (phase Z): alone, no bound container, so
# its result slots are its own and the drain is the only outside change.
X19=379
# The twenty-first, for the third bound machine (phase O2): a smoker beside it,
# the second fast machine - its own recipe type at twice the furnace's speed.
X20=387
# The twenty-second, for the input side (phase Z2): alone, no bound container, so
# its slots are its own and a command's drain is the only outside change.
X21=395
# The twenty-third, for the queue cap (phase Q2): a hopper and a chest below drain
# the running job's results while the queue fills with seven more jobs.
X22=403
# The twenty-fourth, for the chunk unload and reload (phase AA): a hopper and a
# chest below, and nothing else near it - the player leaves far enough that this
# interface's own chunk unloads, then comes back.
X23=411
# The twenty-fifth, for the world save and relaunch (phase AB): a hopper and a
# chest below; the player stays beside it until the quit, so the relaunched
# world loads this chunk from disk with them in it.
X24=419
# The twenty-sixth, for the machine step across the world save and relaunch
# (phase AC): a furnace beside it, charged, and a hopper and chest below.
X25=427
# The twenty-seventh, for the machine step's Feed and Take phases across a world
# save and relaunch (phase AD): a furnace beside it and NO container below while
# the phase is held - a hopper would drain the result slots the Take leg fills.
X26=435
# The twenty-eighth, for the machine step's missing-ingredient block and resume
# (phase AE): a furnace beside it and a hopper and chest below, fresh, so its job
# is job 1 (the brief's id) and its chest starts empty for the exact-count read.
X27=443
# The twenty-ninth, for the blocked machine step's pull from the bound container
# (phase AF): a furnace EAST, a chest WEST (the bound container that supplies it)
# and a hopper and chest below.
X28=447
# The thirtieth, for the pull's refusal half (phase AG): the same scene shape, a
# furnace EAST and a chest WEST, but every ingredient slot of the interface is
# full of another item, so the chest's raw iron cannot be pulled in.
X29=451
# The thirty-first, for the pull capped by what the container holds (phase AH):
# the blocked job lacks nine ingots and the chest WEST holds only two at a time.
X30=455
# The thirty-second, for the push capped by what the container can take (phase
# AI): the chest WEST is full of another item, so a finished job's result has
# nowhere to go until one chest slot is drained.
X31=463
# The thirty-third, for the push moving only what the container has room for
# (phase AJ): the chest WEST's slot 0 holds 60 planks (room for four more) and
# every other slot another item, so a finished eight-plank job moves four and
# keeps four until that slot is drained.
X32=471
# The thirty-fourth, for the priority command (phase AK): alone, so its queue
# and its readout are its own and no bound container can spend its pending
# priority.
X33=479
# The thirty-fifth, for the interface's facing (phase AL): one interface facing
# west with a chest on each side, and one facing east with its own chests, so a
# bound side that still followed the old scan order would answer differently.
X34=487
# The thirty-sixth, for the facing a placement sets (phase AM): the interface is
# placed by the player looking east, with a chest on each side, so the east chest
# is the bound one only if the placement wrote the facing.
X35=495
# Phase A's expected craft count, from the readout.
EXPECT_CRAFT=${EXPECT_CRAFT:-0\/2}
# Phase G's expected plan, from the acceptance reply.
EXPECT_PLAN=${EXPECT_PLAN:-}
# Phase J's expected buckets: the three milk buckets leave three buckets.
EXPECT_BUCKETS=${EXPECT_BUCKETS:-3}
# Phase K's expected planks in the bound chest: eight, the job's whole output.
EXPECT_PLANKS=${EXPECT_PLANKS:-8}
# Phase L's expected container slots in the interface's menu: its whole container.
EXPECT_MENU_SLOTS=${EXPECT_MENU_SLOTS:-13}
# The selftests ask for values the fixed engine cannot report, so the phase must fail.
# SELFTEST=1 is the hosted workflow's inverted leg: this slice's family (phase AO's
# own title and "Inventory" label; it expects Horizon's label grey 64,64,64 and
# names the carried panel's own colour 85,85,85 it read).
# SELFTEST=facingplacement keeps phase AM's inversion (it expects the WEST chest to
# have supplied the first job and names the EAST chest it read).
# SELFTEST=facing keeps phase AL's inversion (it expects the EAST chest to have
# supplied the first job and names the WEST chest it read).
# SELFTEST=prioritycmd keeps phase AK's inversion (it expects priority 0 and names
# the observed 4).
# SELFTEST=partialpush keeps phase AJ's inversion (it expects the result slot to
# be empty before the drain and names the planks it still holds).
# SELFTEST=resultcap keeps phase AI's inversion (it expects the result slot to be
# empty after the capped push and names the sixteen it holds).
# SELFTEST=pullcap keeps phase AH's inversion (it expects the partial pull to have
# resumed the job and names the blocked reason it reads).
# SELFTEST=pullrefused keeps phase AG's inversion (it expects the chest to be empty
# and names the raw iron it still holds).
# SELFTEST=boundpull keeps phase AF's inversion (it expects the chest to have kept
# its raw iron and names the emptiness it reads).
# SELFTEST=machinefeed keeps phase AE's inversion (it expects the job to have stayed
# unblocked and names the blocked reason it reads).
# SELFTEST=machinephases keeps phase AD2's inversion (it expects the Take phase across
# the relaunch to have restarted at feed and names the phase it reads).
# SELFTEST=menuresult keeps phase L2's inversion (it expects the placement into the
# empty result slot to succeed and names the unchanged slot it reads).
# SELFTEST=machinelaunch keeps phase AC's inversion (it expects a restarted cook
# and names the resumed count it reads). SELFTEST=relaunch keeps phase AB's
# inversion (it expects `idle` after the world relaunch and names the running
# job it reads). SELFTEST=chunkunload keeps phase
# AA's inversion (it expects `idle` after the chunk reload and names the running
# job it reads). SELFTEST=queuedstate keeps phase M3's
# block-state measurement (it expects `queued` while a second job waits behind the
# running one and names the `running` it reads). SELFTEST=blockedstate keeps
# phase Z's block-state inversion (it expects `running` while the queue is
# blocked); SELFTEST=queuecomparator keeps the
# comparator ceiling's inversion and SELFTEST=queuecap the
# queue cap's own inversion of phase Q2. SELFTEST=inputfull keeps the input side's inversion
# (phase Z2, 0.2.20); SELFTEST=smoker keeps the smoker's inversion
# (phase O2, 0.2.19); SELFTEST=outputfull keeps the 0.2.19 result-row inversion
# (phase Z's drain); SELFTEST=refill keeps the 0.2.19 mid-run refill's
# inversion (phase Y); SELFTEST=prioritybutton keeps the 0.2.18 priority
# button's inversion (phase X);
# SELFTEST=drop keeps phase W's carried-drop inversion;
# SELFTEST=status keeps the 0.2.16 block-state inversion;
# SELFTEST=comparator keeps the 0.2.15 comparator inversion;
# SELFTEST=targetbutton keeps the 0.2.14 target button's inversion;
# SELFTEST=target keeps phase T's inversion;
# SELFTEST=cancel keeps the 0.2.12 per-job-cancel inversion;
# SELFTEST=priority keeps the 0.2.11 priority inversion;
# SELFTEST=smithing keeps phase Q's; SELFTEST=stonecutting keeps the 0.2.9
# stonecutter inversion; SELFTEST=blast keeps the 0.2.8 machine-recipe inversion;
# SELFTEST=machine keeps the 0.2.7 bound-machine one; SELFTEST=blocking keeps the
# 0.2.6 blocking one.
if [ "$SELFTEST" = menu ]; then EXPECT_MENU_SLOTS=12; fi
if [ "$SELFTEST" = bound ]; then EXPECT_PLANKS=4; fi
if [ "$SELFTEST" = remainders ]; then EXPECT_BUCKETS=0; fi
if [ "$SELFTEST" = craft ]; then EXPECT_CRAFT=7\/9; fi
if [ "$SELFTEST" = dependency ]; then EXPECT_PLAN="(crafts: 9x minecraft:oak_planks"; fi

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME (build it with launcher-game.sh)" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d /tmp/opencode/integratedcrafting-home.XXXXXX)
export HORIZON_HOME=$SCRATCH/game
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
say() { ctl chat "/$1" >/dev/null; }
# The game log is dumped first and the FAIL line printed last: the log gates read the
# last lines of a run, so the verdict must be the last thing before the EXIT line.
fail() { ctl logs --lines 60 >&2 || true; echo "FAIL: $*" >&2; exit 1; }
on_error() { local status=$?; ctl logs --lines 40 >&2 || true; echo "FAIL: line $1: '$2' exited $status" >&2; }
trap 'on_error "$LINENO" "$BASH_COMMAND"' ERR

cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    if [ "$KEEP" = 1 ]; then
        echo "kept scratch: $SCRATCH" >&2
    else
        rm -rf "$SCRATCH" 2>/dev/null || true
    fi
    # Last line of every run: `check-e2e-logs.py` reads it as the verdict.
    echo "EXIT:$status"
}
trap cleanup EXIT

launch() {
    rm -f "$SOCK"
    cd "$SCRATCH"
    # A native SDK mod is compiled into the game the launcher builds; capture and
    # hold assemble the interface and its container from the mod's data.
    # `--offscreen` (not `--headless`) because the menu click path needs a
    # renderer: the slots are laid out from the screen's GUI origin.
    "$CTL" --socket "$SOCK" launch --game "$GAME" --world "$WORLD" --seed 20261105 \
        --creative --offscreen --wait --resources "$RES" >/dev/null
    ctl wait-ready 120
    ctl wait 40
}

block_name() { ctl block "$1" "$2" "$3" | jq -r '.block // empty'; }

# The chat sequence marker. `events` carries a sequence number (`messages` does
# not), so a reply can be read from the point the command was sent. `ic` runs in
# a command substitution, whose variables do not reach this shell: the sequence
# lives in a file.
SEQ_FILE=$SCRATCH/chat.seq
: > "$SEQ_FILE"
chat_seq() { cat "$SEQ_FILE" 2>/dev/null || echo 0; }
mark() { ctl events | jq -r '.last // 0'; }
set_mark() { printf '%s' "$1" > "$SEQ_FILE"; }
new_chat() { # new_chat SEQ
    ctl events --since "$1" | jq -r '[.events[]? | select(.event == "chat") | .text] | join(" / ")'
}

# Come back from the far platform after a relaunch: the return chunk is
# force-loaded, the teleport lands on the arena floor, and creative is restored
# (the far leg holds the player in spectator, which has no gravity and no
# collision, so a spawn over an unloaded chunk cannot drop them into the void -
# measured: runs 51001825997, 51006476884 and 51010200408, "fell out of the
# world" and every reach command refused afterwards).
# Wait until the mod's reach check sees the player again. A far relaunch can
# leave it refusing while the server player is already beside the interface
# (measured: runs 51020846209, 51027350124, 51034546567 - the server position
# read [426.5d, 101.0d, 0.5d] at the return, the next feed still refused).
# The probe is the priority command set to 0 (the default, spent value): a
# refused command changes nothing, so probing is safe, and the last refusal is
# kept if it never recovers.
wait_for_reach() { # wait_for_reach X
    local x=$1 attempt
    for attempt in $(seq 1 30); do
        REPLY=$(ic priority "$x" $Y 0 0)
        case "$REPLY" in
            *"stand within"*)
                # A short step: a movement packet is what re-attaches a stale
                # player view, a teleport alone may not.
                ctl hold w 0.1 >/dev/null 2>&1 || true
                ctl wait 10 >/dev/null
                ;;
            *) echo "  reach recovered after $attempt probe(s): $REPLY" >&2; return 0 ;;
        esac
    done
    echo "  reach never recovered: $REPLY" >&2
}

return_from_far() { # return_from_far X
    local x=$1 state server_pos
    # If an earlier leg left the player dead on the respawn screen, no reach
    # command can run until they respawn (a dead player has no position): answer
    # the screen, then bring them back. A no-op while alive.
    ctl respawn >/dev/null 2>&1 || true
    ctl command "execute in minecraft:the_end run forceload add $((x - 1)) 0" >/dev/null
    ctl wait 10 >/dev/null
    # The floor under the return spot, measured and repaired if absent: a
    # missing block there would drop the player the moment creative returns.
    ctl command "execute in minecraft:the_end run setblock $((x - 1)) 100 0 minecraft:stone" >/dev/null
    ctl wait 4 >/dev/null
    ctl command "execute in minecraft:the_end run tp @s $((x - 1)).5 $Y 0.5" >/dev/null
    ctl command "gamemode creative" >/dev/null
    ctl wait 30 >/dev/null
    state=$(ctl state)
    server_pos=$(console_chat "data get entity @p Pos")
    echo "  return at $x: player=$(jq -c '.player.position' <<<"$state") server=$(sed 's/.*: //' <<<"$server_pos") screen=$(jq -r '.screen' <<<"$state") health=$(jq -r '.server.health // "?"' <<<"$state") floor=$(block_name $((x - 1)) 100 0)" >&2
    wait_for_reach "$x"
    ctl command "execute in minecraft:the_end run forceload remove $((x - 1)) 0" >/dev/null
}

# Leave the interface's chunk, quit the world and launch the same world again:
# the readout after this comes from the region files, not from a live tick.
# The player teleports to a forceloaded far platform so the interface's chunk
# unloads (its block entity saves and stops ticking), then `ctl quit` saves the
# world and a fresh launch opens it. The chat marker is re-anchored because a
# relaunched game is a new event stream.
leave_quit_relaunch() { # leave_quit_relaunch X
    local x=$1 loaded=true
    # Spectator from here to the return: the far leg and the relaunch must
    # never let a falling player reach the void (return_from_far restores
    # creative on the floor).
    ctl command "gamemode spectator" >/dev/null
    ctl command "execute in minecraft:the_end run forceload add $FAR 0" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run tp @s $FAR.5 $Y 0.5" >/dev/null
    for _ in $(seq 1 100); do
        loaded=$(ctl block "$x" $Y 0 | jq -r '.loaded // false')
        [ "$loaded" = false ] && break
        ctl wait 5 >/dev/null
    done
    [ "$loaded" = false ] \
        || fail "the interface at $x stayed loaded while the player was away"
    ctl quit >/dev/null 2>&1 || true
    sleep 3
    launch
    set_mark "$(mark)"
    return_from_far "$x"
    ctl command "execute in minecraft:the_end run forceload remove $FAR 0" >/dev/null
}

# The End's void at X0: a stone floor and clear air above it. The player is
# teleported first, so the chunks the fills touch are loaded.
arena() {
    # The floor reaches past the farthest scene (phase AK: the interface at X33):
    # a player teleported over the void falls out of reach of the interface
    # (measured: run 49926057597). The whole span is force-loaded while the fills
    # run, not just the far corner: a fill silently skips a chunk that is not
    # loaded (the pin's `Level.setBlock` returns false for an unloaded position,
    # crates/horizon-world/src/level/update.rs), so the floor had holes wherever
    # a chunk happened not to be loaded - the player fell through one at phase
    # AD (runs 50996972698, 51039961096). An unloaded corner also makes the
    # command itself answer "That position is not loaded" (run 50698579811).
    # The floor is built before the player is put in the arena: the fill needs no
    # player (the forceload covers every chunk), and waiting over the void is
    # what let the player fall in run 51231241497.
    ctl command "execute in minecraft:the_end run forceload add $((X0 - 8)) 0 $((X35 + 2)) 0" >/dev/null
    # Wait until the forced columns are really loaded, server-side: `if loaded` answers
    # for the far end too (a `ctl block` read only sees the client's chunks), and the
    # tickets reach ENTITY_TICKING on that level's next tick (the pin's own execute
    # test says so), so a fixed sleep is a guess and this poll is the fact.
    local ready=""
    for _ in $(seq 1 60); do
        ctl wait 5 >/dev/null
        ready=$(console_chat "execute if loaded $((X35 + 2)) 100 0 run say FAR_LOADED_OK")
        case "$ready" in *FAR_LOADED_OK*) break ;; esac
    done
    case "$ready" in
        *FAR_LOADED_OK*) echo "  arena span $((X0 - 8))..$((X35 + 2)) loaded" >&2 ;;
        *) fail "the arena's far corner never loaded: $ready" ;;
    esac
    # Five layers thick: a player teleported into a chunk that is still loading
    # can be a few blocks down before collision sees the floor.
    ctl command "execute in minecraft:the_end run fill $((X0 - 8)) 96 -8 $((X35 + 2)) 100 8 minecraft:stone" >/dev/null
    ctl wait 6 >/dev/null
    ctl command "execute in minecraft:the_end run fill $((X0 - 8)) $Y -8 $((X35 + 2)) 108 8 minecraft:air" >/dev/null
    ctl wait 6 >/dev/null
    # The floor proves whole server-side (a `ctl block` read only sees the
    # client's loaded chunks, so it cannot answer for the far scenes): one
    # chained `if block` at the near scene, the mid one and the farthest.
    floor_probe=$(console_chat "execute in minecraft:the_end if block $X0 100 0 minecraft:stone if block $X26 100 0 minecraft:stone if block $X33 100 0 minecraft:stone if block $X35 100 0 minecraft:stone run say ARENA_FLOOR_OK")
    case "$floor_probe" in
        *ARENA_FLOOR_OK*) echo "  arena floor spans $X0..$X35" >&2 ;;
        *) fail "the arena floor is not stone at $X0/$X26/$X33/$X35: $floor_probe" ;;
    esac
    ctl command "execute in minecraft:the_end run tp @s $X0.5 $Y 0.5" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run forceload remove $((X0 - 8)) 0 $((X35 + 2)) 0" >/dev/null
    ctl wait 6 >/dev/null
    # The far platform the relaunch legs park the player on: a floor of its own,
    # so the wait for the interface's chunk to unload never drops the player into
    # the void (a falling player can pass through a one-block floor when the
    # teleport back keeps its velocity). Its whole span is force-loaded too, for
    # the same skipped-chunk reason.
    ctl command "execute in minecraft:the_end run forceload add $((FAR - 4)) 0 $((FAR + 4)) 0" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run fill $((FAR - 4)) 96 -4 $((FAR + 4)) 100 4 minecraft:stone" >/dev/null
    ctl wait 6 >/dev/null
    ctl command "execute in minecraft:the_end run forceload remove $((FAR - 4)) 0 $((FAR + 4)) 0" >/dev/null
    ctl wait 6 >/dev/null
    ctl command "execute in minecraft:the_end run kill @e[type=!player]" >/dev/null
    ctl command "execute in minecraft:the_end run tp @s $X0.5 $Y 0.5" >/dev/null
    ctl wait 20
    [ "$(block_name "$X0" 100 0)" = "minecraft:stone" ] || fail "the arena floor is not stone"
}

set_block() {
    ctl command "execute in minecraft:the_end run setblock $1 $2 $3 $4" >/dev/null
    ctl wait 5 >/dev/null
}

# `/integratedcrafting <args>`: the chat lines that arrived after the command was
# sent, as one string. A reach refusal is retried: right after a relaunch the
# server's player position can lag (measured: runs 50987188535 and 50991357985),
# and the refusal happens before the command's body, so a retry changes nothing.
ic() {
    local before last got reply attempt
    for attempt in 1 2 3 4 5; do
        before=$(chat_seq)
        say "integratedcrafting $*"
        ctl wait 12 >/dev/null
        got=$(ctl events --since "$before")
        last=$(jq -r '.last // 0' <<<"$got")
        set_mark "$last"
        reply=$(jq -r '[.events[]? | select(.event == "chat") | .text] | join(" / ")' <<<"$got")
        case "$reply" in
            *"stand within"*)
                echo "  reach read lagged (attempt $attempt), retrying: $reply" >&2
                ctl wait 10 >/dev/null
                ;;
            *) break ;;
        esac
    done
    printf '%s' "$reply"
}

expect_reply() { # expect_reply NEEDLE LABEL
    case "$REPLY" in
        *"$1"*) echo "  $2: $REPLY" >&2 ;;
        *) fail "$2: the reply did not contain '$1': $REPLY" ;;
    esac
}

# `/feed` with a guarded retry: right after a relaunch the reach read can lag
# the teleport (measured: runs 50987188535 and 49926057597, the player already
# at the interface's own x-1). The refusal is kept in the log, a fresh
# teleport follows and the feed is tried again - after respawning a player left
# dead by a void fall and repairing the floor under them if the chunk was not
# there yet.
feed_near() { # feed_near X ITEM COUNT
    local x=$1 item=$2 count=$3 attempt
    REPLY=$(ic feed "$x" $Y 0 "$item" "$count")
    if [[ "$REPLY" == *"stand within"* ]]; then
        echo "  feed at $x refused once, retrying: $REPLY" >&2
        for attempt in 1 2 3; do
            ctl respawn >/dev/null 2>&1 || true
            ctl command "execute in minecraft:the_end run forceload add $((x - 1)) 0" >/dev/null
            ctl wait 5 >/dev/null
            [ "$(block_name $((x - 1)) 100 0)" = "minecraft:stone" ] \
                || ctl command "execute in minecraft:the_end run fill $((x - 3)) 100 -2 $((x + 1)) 100 2 minecraft:stone" >/dev/null
            ctl command "execute in minecraft:the_end run tp @s $((x - 1)).5 $Y 0.5" >/dev/null
            ctl wait 10 >/dev/null
            REPLY=$(ic feed "$x" $Y 0 "$item" "$count")
            [[ "$REPLY" == *"stand within"* ]] || break
        done
        ctl command "execute in minecraft:the_end run forceload remove $((x - 1)) 0" >/dev/null
    fi
}

# The chat the console command at `$1` printed, read from a fresh marker.
console_chat() { # console_chat COMMAND
    local before last got
    before=$(chat_seq)
    ctl command "execute in minecraft:the_end run $1" >/dev/null
    ctl wait 4 >/dev/null
    got=$(ctl events --since "$before")
    last=$(jq -r '.last // 0' <<<"$got")
    set_mark "$last"
    jq -r '[.events[]? | select(.event == "chat") | .text] | join(" / ")' <<<"$got"
}

# The chest at `$1 $2 $3` holds exactly `$5` of `$4` once the hopper below the interface has moved
# the result out: poll the fresh `data get` reply (never an old line) and fail if it ever holds
# more than the job made — a hopper under the interface must not refill a stack the interface has
# already handed over. The count is the parity rule's assertion here.
expect_in_chest() { # expect_in_chest X Y Z ITEM COUNT
    local x=$1 y=$2 z=$3 item=$4 want=$5 text="" got=""
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        text=$(console_chat "data get block $x $y $z Items")
        case "$text" in
            *"$item"*) ;;
            *) continue ;;
        esac
        got=$(sed -n 's/.*count: \([0-9][0-9]*\).*/\1/p' <<<"$text" | head -1)
        [ -n "$got" ] || continue
        [ "$got" -le "$want" ] \
            || fail "the chest at $x,$y,$z holds $got $item, more than the $want the job made: $text"
        if [ "$got" -eq "$want" ]; then
            echo "  chest $x,$y,$z: $got x $item" >&2
            return 0
        fi
    done
    fail "the chest at $x,$y,$z never held $want $item: $text"
}

# The interface at (X0, Y, 0); a hopper under it and a chest under the hopper take
# the crafted results, so phase B can count what the interface produced.
scene() {
    set_block "$X0" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X0" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X0" $((Y - 2)) 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# A second, empty interface at (X1, Y, 0), its own hopper and chest: phase G's
# chain must not see the items the earlier phases left at X0.
scene_two() {
    set_block "$X1" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X1" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X1" $((Y - 2)) 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The third interface at (X2, Y, 0) for phase I: its nine ingredient slots must all be empty.
scene_three() {
    set_block "$X2" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X2" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X2" $((Y - 2)) 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The fourth interface at (X3, Y, 0) for phase J: the cake's remainders are its own.
scene_four() {
    set_block "$X3" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X3" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X3" $((Y - 2)) 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The fifth interface at (X4, Y, 0) for phase K, with a chest BESIDE it (not on a
# hopper face): the bound container the interface reaches through the pin's
# `horizon:items` capability at `level_tick_post`.
scene_five() {
    set_block "$X4" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block $((X4 + 1)) $Y 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The sixth interface at (X5, Y, 0) for phase L: alone, so the menu is the only
# way into its slots.
scene_six() {
    set_block "$X5" $Y 0 "integratedcrafting:part_interface_crafting"
    ctl wait 10 >/dev/null
}

# The seventh interface at (X6, Y, 0) for phase M: two jobs and the settings button.
scene_seven() {
    set_block "$X6" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X6" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X6" $((Y - 2)) 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The eighth interface at (X7, Y, 0) for phase N, with a furnace BESIDE it: the bound
# machine the interface feeds through the pin's ITEMS capability and takes from.
scene_eight() {
    set_block "$X7" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X7" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X7" $((Y - 2)) 0 "minecraft:chest"
    set_block $((X7 + 1)) $Y 0 "minecraft:furnace"
    ctl wait 10 >/dev/null
}

# The ninth interface at (X8, Y, 0) for phase O, with a blast furnace BESIDE it:
# the same bound machine, but a fast one - it runs minecraft:blasting, not the
# furnace's minecraft:smelting, and cooks at twice the speed.
scene_nine() {
    set_block "$X8" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X8" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X8" $((Y - 2)) 0 "minecraft:chest"
    set_block $((X8 + 1)) $Y 0 "minecraft:blast_furnace"
    ctl wait 10 >/dev/null
}

# The tenth interface at (X9, Y, 0) for phase P, with a stonecutter BESIDE it:
# the rule-shaped machine (one input cell and a fixed result) whose recipes the
# interface resolves from the stonecutter's own list.
scene_ten() {
    set_block "$X9" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X9" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X9" $((Y - 2)) 0 "minecraft:chest"
    set_block $((X9 + 1)) $Y 0 "minecraft:stonecutter"
    ctl wait 10 >/dev/null
}

# The eleventh interface at (X10, Y, 0) for phase Q, with a smithing table
# BESIDE it: the three-slot rule (template, base, addition) whose result is a
# template over the base, resolved from the smithing table's own list.
scene_eleven() {
    set_block "$X10" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X10" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X10" $((Y - 2)) 0 "minecraft:chest"
    set_block $((X10 + 1)) $Y 0 "minecraft:smithing_table"
    ctl wait 10 >/dev/null
}

# The twelfth interface at (X11, Y, 0) for phase R (priorities): its own hopper
# and chest, so the two jobs' products are counted alone.
scene_twelve() {
    set_block "$X11" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X11" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X11" $((Y - 2)) 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The thirteenth interface at (X12, Y, 0) for phase S (per-job cancel): two jobs
# whose reservations hold every log, so the release is what the next request sees.
scene_thirteen() {
    set_block "$X12" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X12" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X12" $((Y - 2)) 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The fourteenth interface at (X13, Y, 0) for phase T (the configured target): a
# chest WEST and a furnace EAST, so the saved side decides which one is reached.
scene_fourteen() {
    set_block "$X13" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block $((X13 - 1)) $Y 0 "minecraft:chest"
    set_block $((X13 + 1)) $Y 0 "minecraft:furnace"
    ctl wait 10 >/dev/null
}

# The fifteenth interface at (X14, Y, 0) for phase U (the comparator): the
# comparator EAST of it, facing west so it reads the interface, and a redstone
# wire EAST of the comparator carrying its output as the wire's `power`.
scene_fifteen() {
    set_block "$X14" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block $((X14 + 1)) $Y 0 "minecraft:comparator[facing=west]"
    set_block $((X14 + 2)) $Y 0 "minecraft:redstone_wire"
    ctl wait 10 >/dev/null
}

# The sixteenth interface at (X15, Y, 0) for phase V (the block state): alone,
# so the `status` property read is its own.
scene_sixteen() {
    set_block "$X15" $Y 0 "integratedcrafting:part_interface_crafting"
    ctl wait 10 >/dev/null
}

# The seventeenth interface at (X16, Y, 0) for phase W (the carried drop):
# alone, so its slots are its own and its drop is the only item entity near it.
scene_seventeen() {
    set_block "$X16" $Y 0 "integratedcrafting:part_interface_crafting"
    ctl wait 10 >/dev/null
}

# The eighteenth interface at (X17, Y, 0) for phase X (the priority button):
# alone with a hopper and a chest below it, so its jobs and products are its own.
scene_eighteen() {
    set_block "$X17" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X17" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X17" $((Y - 2)) 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The nineteenth interface at (X18, Y, 0) for phase Y (the mid-run refill):
# a chest BESIDE it, and no hopper below, so everything it makes reaches that
# chest through the bound-container bridge and nothing else moves it.
scene_nineteen() {
    set_block "$X18" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block $((X18 + 1)) $Y 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The twentieth interface at (X19, Y, 0) for phase Z (the result side): alone,
# with no bound container, so its four result slots are its own and a command's
# drain is the only outside change to them.
scene_twenty() {
    set_block "$X19" $Y 0 "integratedcrafting:part_interface_crafting"
    ctl wait 10 >/dev/null
}

# The twenty-first interface at (X20, Y, 0) for phase O2, with a smoker BESIDE
# it: the second fast machine, which runs minecraft:smoking - not the furnace's
# minecraft:smelting - and cooks at twice the speed.
scene_twenty_one() {
    set_block "$X20" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X20" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X20" $((Y - 2)) 0 "minecraft:chest"
    set_block $((X20 + 1)) $Y 0 "minecraft:smoker"
    ctl wait 10 >/dev/null
}

# The twenty-second interface at (X21, Y, 0) for phase Z2 (the input side):
# alone, with no bound container, so its ingredient slots are its own and a
# command's drain is the only outside change to them.
scene_twenty_two() {
    set_block "$X21" $Y 0 "integratedcrafting:part_interface_crafting"
    ctl wait 10 >/dev/null
}

# The twenty-third interface at (X22, Y, 0) for phase Q2 (the queue cap): a
# hopper and a chest below drain the running job's results while the queue fills,
# and a comparator EAST of the interface (as phase U's) with a redstone wire EAST
# of it carries the queue's comparator ceiling as the wire's `power`.
scene_twenty_three() {
    set_block "$X22" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X22" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X22" $((Y - 2)) 0 "minecraft:chest"
    set_block $((X22 + 1)) $Y 0 "minecraft:comparator[facing=west]"
    set_block $((X22 + 2)) $Y 0 "minecraft:redstone_wire"
    ctl wait 10 >/dev/null
}

# The twenty-fourth interface at (X23, Y, 0) for phase AA (the chunk unload and
# reload): a hopper and a chest below, as phase Q2's, so the finished products
# leave the interface and the queue is the only thing the reload has to keep.
scene_twenty_four() {
    set_block "$X23" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X23" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X23" $((Y - 2)) 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The twenty-fifth interface at (X24, Y, 0) for phase AB (the world save and
# relaunch): a hopper and a chest below, and the player stays beside it until
# the quit, so the relaunched world loads this chunk from disk with them in it.
scene_twenty_five() {
    set_block "$X24" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X24" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X24" $((Y - 2)) 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The twenty-sixth interface at (X25, Y, 0) for phase AC (the machine step
# across a world save and relaunch): a furnace BESIDE it (charged by the phase)
# and a hopper and chest below, as phase N's scene.
scene_twenty_six() {
    set_block "$X25" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X25" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X25" $((Y - 2)) 0 "minecraft:chest"
    set_block $((X25 + 1)) $Y 0 "minecraft:furnace"
    ctl wait 10 >/dev/null
}

# The twenty-seventh interface at (X26, Y, 0) for phase AD (the machine step's
# Feed and Take phases across a world save and relaunch): a furnace BESIDE it and
# no container below - the Take leg fills the result slots, and a hopper under
# the interface would drain them and end the wait before the relaunch.
scene_twenty_seven() {
    set_block "$X26" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block $((X26 + 1)) $Y 0 "minecraft:furnace"
    ctl wait 10 >/dev/null
}

# The twenty-eighth interface at (X27, Y, 0) for phase AE (the machine step's
# missing-ingredient block and resume): a furnace BESIDE it and a hopper and
# chest BELOW, fresh, so its job is job 1 and its chest starts empty.
scene_twenty_eight() {
    set_block "$X27" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X27" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X27" $((Y - 2)) 0 "minecraft:chest"
    set_block $((X27 + 1)) $Y 0 "minecraft:furnace"
    ctl wait 10 >/dev/null
}

# The twenty-ninth interface at (X28, Y, 0) for phase AF (the blocked machine
# step pulled from the bound container): a furnace EAST, a chest WEST (the bound
# container that supplies it) and a hopper and chest BELOW, fresh, so its job is
# job 1 and its chest below starts empty for the exact-count read.
scene_twenty_nine() {
    set_block "$X28" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X28" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X28" $((Y - 2)) 0 "minecraft:chest"
    set_block $((X28 + 1)) $Y 0 "minecraft:furnace"
    set_block $((X28 - 1)) $Y 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The thirtieth interface at (X29, Y, 0) for phase AG (the pull's refusal while
# every ingredient slot is full): the same furnace EAST and chest WEST, and a
# hopper and chest BELOW, fresh, so its job is job 1 and its chest below starts
# empty for the exact-count read.
scene_thirty() {
    set_block "$X29" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block "$X29" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X29" $((Y - 2)) 0 "minecraft:chest"
    set_block $((X29 + 1)) $Y 0 "minecraft:furnace"
    set_block $((X29 - 1)) $Y 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The thirty-first interface at (X30, Y, 0) for phase AH (the pull capped by
# what the container holds): the interface alone at first - the result row is
# filled to hold the first craft, and a bound chest or a hopper would drain it -
# and the chest WEST is placed when the pull is due.
scene_thirty_one() {
    set_block "$X30" $Y 0 "integratedcrafting:part_interface_crafting"
    ctl wait 10 >/dev/null
}

# The thirty-second interface at (X31, Y, 0) for phase AI (the push capped by
# what the bound container can take): a chest WEST filled to every slot with
# another item, so a finished result has nowhere to go until one slot is drained.
scene_thirty_two() {
    set_block "$X31" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block $((X31 - 1)) $Y 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The thirty-third interface at (X32, Y, 0) for phase AJ (the push moving only
# what the bound container has room for): the chest WEST's slot 0 holds 60
# planks, so four of a finished stack fit there and the rest stays behind.
scene_thirty_three() {
    set_block "$X32" $Y 0 "integratedcrafting:part_interface_crafting"
    set_block $((X32 - 1)) $Y 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# The thirty-fourth interface at (X33, Y, 0) for phase AK (the priority
# command): alone, so its queue and readout are its own and no bound container
# can spend the pending priority before the request does.
scene_thirty_four() {
    set_block "$X33" $Y 0 "integratedcrafting:part_interface_crafting"
    ctl wait 10 >/dev/null
}

# The thirty-fifth, for the interface's facing (phase AL): an interface facing
# west with a chest on each side, and a second one facing east with its own two
# chests. The faced chest is the default bound side; the chest behind it is the
# one the old scan order would have reached first for the east-facing pair.
scene_thirty_five() {
    set_block "$X34" $Y 0 "integratedcrafting:part_interface_crafting[facing=west]"
    set_block $((X34 - 1)) $Y 0 "minecraft:chest"
    set_block $((X34 + 1)) $Y 0 "minecraft:chest"
    set_block $((X34 + 4)) $Y 0 "integratedcrafting:part_interface_crafting[facing=east]"
    set_block $((X34 + 3)) $Y 0 "minecraft:chest"
    set_block $((X34 + 5)) $Y 0 "minecraft:chest"
    ctl wait 10 >/dev/null
}

# One item's count in the bound furnace's Items reply.
furnace_count() { # furnace_count ITEM
    chest_count "$(console_chat "data get block $((X7 + 1)) $Y 0 Items")" "$1"
}

# One item's count in the bound blast furnace's Items reply.
blast_count() { # blast_count ITEM
    chest_count "$(console_chat "data get block $((X8 + 1)) $Y 0 Items")" "$1"
}

# One item's count in the bound smoker's Items reply.
smoker_count() { # smoker_count ITEM
    chest_count "$(console_chat "data get block $((X20 + 1)) $Y 0 Items")" "$1"
}

# Open the interface's menu and wait for it, retried: a click in the world
# instead of the menu can break the block under the player (measured: run
# 50984453474, where the interact did not open it and the two clicks left
# "no crafting interface there"). Fails cleanly when it never opens.
open_interface_screen() { # open_interface_screen X
    local x=$1 attempt
    for attempt in 1 2 3; do
        ctl interact "$x" $Y 0 >/dev/null
        ctl wait 10 >/dev/null
        screen=$(ctl screen)
        jq -e '.screen == "container"' <<<"$screen" >/dev/null && return 0
    done
    fail "the interface's screen at $x did not open: $(jq -c '{screen,container,title}' <<<"$screen")"
}

# The screen's top-left in window GUI pixels, for clicking a drawn button: the panel is
# centred, so the origin is the window's GUI size minus the panel, halved. The GUI size is
# the screenshot's pixel size over the GUI scale (the largest scale keeping 320x240, capped
# by the guiScale option), as Window.calculateScale/guiScaledSize compute it. Fails when
# no screenshot can be taken.
gui_origin() {
    local png=$SCRATCH/gui.png requested
    ctl screenshot "$png" >/dev/null 2>&1 || return 1
    requested=$(ctl options-get guiScale 2>/dev/null | jq -r '.options.guiScale.value // 0' 2>/dev/null | head -1)
    python3 - "$png" "${requested:-0}" <<'PY'
import sys
from PIL import Image
w, h = Image.open(sys.argv[1]).size
requested = int(float(sys.argv[2] or 0))
scale = 1
while scale != requested and w // (scale + 1) >= 320 and h // (scale + 1) >= 240:
    scale += 1
gw, gh = -(-w // scale), -(-h // scale)  # ceil, as Window.guiScaledSize
# The panel size is runtime::interface_screen()'s (176 wide, 226 tall with the three
# settings rows): keep this in step with the Layout or every click lands off-centre.
print((gw - 176) // 2, (gh - 226) // 2)
PY
}

# One GUI pixel of a screenshot as "R,G,B": the panel is centred at the GUI origin
# `gui_origin` computes (176x226), and the screenshot is the GUI scaled by the integer
# scale (Window.calculateScale). The pixel is the most common colour of its
# scale x scale window block, so a texel edge cannot decide it.
panel_pixel() { # panel_pixel PNG GX GY
    local png=$1 gx=$2 gy=$3 requested
    requested=$(ctl options-get guiScale 2>/dev/null | jq -r '.options.guiScale.value // 0' 2>/dev/null | head -1)
    python3 - "$png" "${requested:-0}" "$gx" "$gy" <<'PY'
import sys
from collections import Counter
from PIL import Image
png, requested, gx, gy = sys.argv[1], int(float(sys.argv[2] or 0)), float(sys.argv[3]), float(sys.argv[4])
im = Image.open(png).convert("RGB")
w, h = im.size
scale = 1
while scale != requested and w // (scale + 1) >= 320 and h // (scale + 1) >= 240:
    scale += 1
gw, gh = -(-w // scale), -(-h // scale)
ox, oy = (gw - 176) // 2, (gh - 226) // 2
px, py = int((ox + gx) * scale), int((oy + gy) * scale)
block = [im.getpixel((x, y))
         for x in range(px, min(px + scale, w))
         for y in range(py, min(py + scale, h))]
colour = Counter(block).most_common(1)[0][0]
print("%d,%d,%d" % colour)
PY
}

# Count pixels of two exact RGB colours in a GUI-pixel rectangle of a screenshot,
# printed as "OWN,HORIZON": the same panel origin and GUI scale as `panel_pixel`.
# Used for the title row (8,6).. and the Inventory label row (8,73).., where the
# carried panel is plain body grey so the two label colours cannot be confused.
panel_pixels() { # panel_pixels PNG GX GY GW GH OWN_RGB HORIZON_RGB
    local png=$1 requested
    requested=$(ctl options-get guiScale 2>/dev/null | jq -r '.options.guiScale.value // 0' 2>/dev/null | head -1)
    python3 - "$png" "${requested:-0}" "$2" "$3" "$4" "$5" "$6" "$7" <<'PY'
import sys
from collections import Counter
from PIL import Image
png, requested = sys.argv[1], int(float(sys.argv[2] or 0))
gx, gy, gw, gh = map(float, sys.argv[3:7])
own = tuple(map(int, sys.argv[7].split(",")))
horizon = tuple(map(int, sys.argv[8].split(",")))
im = Image.open(png).convert("RGB")
w, h = im.size
scale = 1
while scale != requested and w // (scale + 1) >= 320 and h // (scale + 1) >= 240:
    scale += 1
gw_px, gh_px = -(-w // scale), -(-h // scale)
ox, oy = (gw_px - 176) // 2, (gh_px - 226) // 2
counts = Counter()
for y in range(int((oy + gy) * scale), min(int((oy + gy + gh) * scale), h)):
    for x in range(int((ox + gx) * scale), min(int((ox + gx + gw) * scale), w)):
        px = im.getpixel((x, y))
        if px == own:
            counts["own"] += 1
        elif px == horizon:
            counts["horizon"] += 1
print("%d,%d" % (counts["own"], counts["horizon"]))
PY
}

# One item's total count in a chest's Items reply. The grep is guarded: an item the chest
# does not hold yet is a count of zero, not an error (set -e would abort the poll otherwise,
# measured: run 49912750746 failed at the stick count while only planks had arrived).
chest_count() { # chest_count NBT_REPLY ITEM
    { grep -o "count: [0-9]*, Slot: [0-9]*b, id: \"$2\"" <<<"$1" || true; } \
        | sed 's/count: \([0-9]*\).*/\1/' | awk '{ total += $1 } END { print total + 0 }'
}

# The interface's saved slots as `data get` prints them, without the chat lines
# around the reply: a give's or an advancement's line arrives in the same event
# window and would defeat a plain string comparison (measured: run 50726533645).
interface_slots() { # interface_slots X Y Z
    console_chat "data get block $1 $2 $3 ic_slots" \
        | sed -n 's/.*has the following block data: //p' \
        | sed 's/ \/ .*$//' | tail -1
}

# One item's total count in an `ic_slots` reply (its entries are
# `{item: "...", count: N}`, the opposite order of a container's `Items`).
slots_count() { # slots_count REPLY ITEM
    { grep -o "item: \"$2\", count: [0-9]*" <<<"$1" || true; } \
        | sed 's/.*count: //' | awk '{ total += $1 } END { print total + 0 }'
}

# One item's total count in any block's Items reply (the furnace of phase T too).
block_count() { # block_count X Y Z ITEM
    chest_count "$(console_chat "data get block $1 $2 $3 Items")" "$4"
}

# The parsed power (0..15) of the redstone wire at a position: the comparator's
# analogue output, read from the wire's own block state (a comparator at this pin
# carries only `powered` and has no block entity for `data get block`).
wire_power() { # wire_power X Y Z
    ctl block "$1" "$2" "$3" | jq -r '.state // .name // .block // empty' \
        | sed -nE 's/.*power=([0-9]+).*/\1/p'
}

# The `status` property of the interface's block state, as `ctl block` names it.
interface_status() { # interface_status X Y Z
    ctl block "$1" "$2" "$3" | jq -r '.state // empty' \
        | sed -nE 's/.*status=([a-z]+).*/\1/p'
}

# The machine phase a status readout names: `machine feeding`, `machine cooking
# N/M` or `machine waiting for the output`; empty when the job runs no machine.
machine_phase_of() { # machine_phase_of REPLY
    sed -n 's/.*\(machine feeding\|machine cooking [0-9]*\/[0-9]*\|machine waiting for the output\).*/\1/p' <<<"$1" | head -1
}

# The interface item a break drops, moved from wherever `ctl collect` put it into
# the hotbar while keeping its stack (its `minecraft:block_entity_data`): never a
# fresh item, which would prove nothing about the carried one. `ctl place --item`
# places from the hotbar only.
hold_carried() { # hold_carried ITEM
    local item=$1 slot
    if ctl inventory | jq -e "[.hotbar[] | select(.item == \"$item\")] | length >= 1" >/dev/null 2>&1; then
        return 0
    fi
    slot=$(ctl inventory | jq -r --arg i "$item" '[.main[] | select(.item == $i)][0].slot // empty')
    [ -n "$slot" ] || fail "the carried $item is in no inventory slot: $(ctl inventory | jq -c '{hotbar,main}')"
    ctl command "item replace entity @s hotbar.8 with minecraft:air" >/dev/null
    ctl wait 4 >/dev/null
    ctl command "item replace entity @s hotbar.8 from entity @s container.$slot" >/dev/null
    ctl wait 6 >/dev/null
    ctl inventory | jq -e "[.hotbar[] | select(.item == \"$item\")] | length >= 1" >/dev/null \
        || fail "the carried $item did not reach the hotbar: $(ctl inventory | jq -c '{hotbar,main}')"
}

run() {
    arena
    scene
    scene_two
    [ "$(block_name "$X0" $Y 0)" = "integratedcrafting:part_interface_crafting" ] \
        || fail "the crafting interface was not placed"
    [ "$(block_name "$X1" $Y 0)" = "integratedcrafting:part_interface_crafting" ] \
        || fail "the second crafting interface was not placed"
    # Everything from here on is read from a fresh chat marker: the setup lines
    # (teleports, fills, gives) must never pass for a command's answer.
    set_mark "$(mark)"

    echo "== A: two logs and a request for eight planks =="
    # `/feed` moves the player's own items into the input slots: it creates nothing, so the logs
    # have to be in the inventory first (and are gone from it afterwards).
    ctl give minecraft:oak_log 2 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X0" $Y 0 minecraft:oak_log 2)
    expect_reply "inserted 2" "A feed"
    [ "$(ctl inventory | jq -r '.counts["minecraft:oak_log"] // 0')" = 0 ] \
        || fail "the feed left the player's logs behind: the slots took copies, not the items"
    REPLY=$(ic request "$X0" $Y 0 minecraft:oak_planks 8)
    expect_reply "job 1 accepted" "A request"
    REPLY=$(ic status "$X0" $Y 0)
    expect_reply "running job 1" "A status"
    if [ "$SELFTEST" = craft ]; then
        expect_reply "craft $EXPECT_CRAFT" "A craft count"
    else
        # The readout is read a dozen ticks after the request, and a fast runner
        # can already have completed the first craft (measured: run 50940555106
        # read `craft 1/2, progress 10/20, produced 4`). Both 0 and 1 are
        # mid-job, and the `/2` is the plan the 8-plank request proves: a job
        # that skipped or restarted a craft cannot print it.
        case "$REPLY" in
            *"craft 0/2"*|*"craft 1/2"*)
                echo "  A craft count: $(grep -o 'craft [0-9]*/2' <<<"$REPLY" | head -1)" >&2 ;;
            *) fail "A craft count: the reply names neither craft 0/2 nor 1/2: $REPLY" ;;
        esac
    fi

    echo "== B: the crafts finish, and the planks reach the chest below =="
    ctl wait 60 >/dev/null
    REPLY=$(ic status "$X0" $Y 0)
    expect_reply "idle" "B status"
    expect_in_chest "$X0" $((Y - 2)) 0 "minecraft:oak_planks" 8

    echo "== C: a request the slots cannot pay for is refused with the deficit =="
    REPLY=$(ic request "$X0" $Y 0 minecraft:stick 4)
    # 26.3's stick recipe takes the whole planks tag, so the deficit names every plank it would
    # accept: the count, the plank this pack uses and the zero it has must all be there.
    expect_reply "missing 2 x" "C refusal"
    expect_reply "minecraft:oak_planks" "C deficit names the plank it would take"
    expect_reply "(have 0)" "C deficit"

    echo "== D: a cancelled job consumes nothing =="
    ctl give minecraft:oak_log 2 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X0" $Y 0 minecraft:oak_log 2)
    expect_reply "inserted 2" "D feed"
    # A's job was 1 and finished; the next accepted job is 2 (read from fresh chat, so this can
    # not match A's line — the previous version of this script did, and its assertion was vacuous).
    REPLY=$(ic request "$X0" $Y 0 minecraft:oak_planks 8)
    expect_reply "job 2 accepted" "D request"
    REPLY=$(ic cancel "$X0" $Y 0)
    expect_reply "1 job(s) cancelled" "D cancel"
    REPLY=$(ic status "$X0" $Y 0)
    expect_reply "idle" "D status"

    echo "== E: a request for an item no recipe makes is refused by name =="
    # `minecraft:bedrock` has no crafting recipe at 26.3 (a diamond does: a shapeless one from a
    # diamond block), so this is the item the refusal is proven on.
    REPLY=$(ic request "$X0" $Y 0 minecraft:bedrock 1)
    expect_reply "no crafting recipe makes minecraft:bedrock" "E refusal"

    echo "== F: feeding items the player does not hold creates nothing =="
    [ "$(ctl inventory | jq -r '.counts["minecraft:oak_log"] // 0')" = 0 ] \
        || fail "the player still holds logs before the refusal phase"
    REPLY=$(ic feed "$X0" $Y 0 minecraft:oak_log 2)
    expect_reply "the player holds no minecraft:oak_log to feed" "F refusal"
    REPLY=$(ic status "$X0" $Y 0)
    expect_reply "idle" "F status"

    echo "== G: one log and a request for four sticks runs the planks first =="
    # Upstream's job dependency graph: the stick recipe needs planks, the interface has none,
    # but the planks are craftable from the log it was fed. The acceptance reply names the whole
    # plan, so the assertion does not depend on the tick the status happens to be read at.
    ctl give minecraft:oak_log 1 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X1" $Y 0 minecraft:oak_log 1)
    expect_reply "inserted 1" "G feed"
    [ "$(ctl inventory | jq -r '.counts["minecraft:oak_log"] // 0')" = 0 ] \
        || fail "the feed copied the log instead of moving it"
    REPLY=$(ic request "$X1" $Y 0 minecraft:stick 4)
    expect_reply "job 1 accepted for 4 x minecraft:stick" "G request"
    expect_reply "minecraft:oak_planks" "G plan names the plank step"
    if [ -n "$EXPECT_PLAN" ]; then
        # Only the selftest sets this: it asks for a plan the engine cannot produce.
        expect_reply "$EXPECT_PLAN" "G plan (selftest)"
    fi
    REPLY=$(ic status "$X1" $Y 0)
    expect_reply "step 1/2" "G chain is running its first step"
    # Planks (20 ticks) then sticks (20 ticks), read as idle rather than on a tick boundary.
    for _ in $(seq 1 20); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X1" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  G status: $REPLY" >&2 ;;
        *) fail "the dependency job never finished: $REPLY" ;;
    esac
    expect_in_chest "$X1" $((Y - 2)) 0 "minecraft:stick" 4
    # The log is consumed and the four planks the step made are spent two at a time by the stick
    # recipe: two planks are left in the ingredient slots, and no log is there any more.
    slots=$(console_chat "data get block $X1 $Y 0 ic_slots")
    case "$slots" in
        *minecraft:oak_planks*) echo "  G leftover planks: $slots" >&2 ;;
        *) fail "the planks step left no planks in the slots: $slots" ;;
    esac
    case "$slots" in
        *minecraft:oak_log*) fail "the log was not consumed by the planks step: $slots" ;;
        *) echo "  G log consumed" >&2 ;;
    esac

    echo "== H: the interface's loot table rolls its own item =="
    # The carried table is the block's self-drop. `/loot give` rolls it directly (creative-breaking
    # the block would test the game's drop path, not the table) and an unknown table is the
    # differential: nothing appears, so the positive cannot be a coincidence of the give path.
    local before after
    before=$(ctl inventory | jq -r '.counts["integratedcrafting:part_interface_crafting"] // 0')
    REPLY=$(console_chat "loot give @s loot integratedcrafting:blocks/part_interface_crafting")
    ctl wait 6 >/dev/null
    after=$(ctl inventory | jq -r '.counts["integratedcrafting:part_interface_crafting"] // 0')
    [ "$after" -eq $((before + 1)) ] \
        || fail "the interface's loot table did not give one interface ($before -> $after): $REPLY"
    echo "  H loot: $before -> $after" >&2
    REPLY=$(console_chat "loot give @s loot integratedcrafting:blocks/no_such_table")
    ctl wait 6 >/dev/null
    after=$(ctl inventory | jq -r '.counts["integratedcrafting:part_interface_crafting"] // 0')
    [ "$after" -eq $((before + 1)) ] \
        || fail "an unknown loot table gave an item ($after): $REPLY"
    echo "  H differential (unknown table): no item" >&2

    echo "== J: the milk buckets' buckets come back =="
    # Vanilla's crafting table returns an item's remainder: a milk bucket leaves a
    # bucket. The interface crafts the vanilla cake from its nine cells; the three
    # buckets must be in its ingredient slots afterwards and the cake in the chest.
    scene_four
    ctl give minecraft:milk_bucket 3 >/dev/null
    ctl give minecraft:sugar 2 >/dev/null
    ctl give minecraft:egg 1 >/dev/null
    ctl give minecraft:wheat 3 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X3" $Y 0 minecraft:milk_bucket 3)
    expect_reply "inserted 3" "J feed milk"
    REPLY=$(ic feed "$X3" $Y 0 minecraft:sugar 2)
    expect_reply "inserted 2" "J feed sugar"
    REPLY=$(ic feed "$X3" $Y 0 minecraft:egg 1)
    expect_reply "inserted 1" "J feed egg"
    REPLY=$(ic feed "$X3" $Y 0 minecraft:wheat 3)
    expect_reply "inserted 3" "J feed wheat"
    REPLY=$(ic request "$X3" $Y 0 minecraft:cake 1)
    expect_reply "job 1 accepted for 1 x minecraft:cake" "J request"
    for _ in $(seq 1 20); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X3" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  J status: $REPLY" >&2 ;;
        *) fail "the cake job never finished: $REPLY" ;;
    esac
    expect_in_chest "$X3" $((Y - 2)) 0 "minecraft:cake" 1
    slots=$(console_chat "data get block $X3 $Y 0 ic_slots")
    buckets=$({ grep -o 'item: "minecraft:bucket"' <<<"$slots" || true; } | wc -l)
    [ "$buckets" -eq "$EXPECT_BUCKETS" ] \
        || fail "the interface holds $buckets buckets after the cake, expected $EXPECT_BUCKETS: $slots"
    echo "  J remainders: $buckets buckets: $slots" >&2

    echo "== K: the bound container feeds the interface and takes its result =="
    # The first half of the bound machine: the interface reaches a container beside it
    # through the pin's ITEMS capability at the level tick's end. Two logs in the chest
    # pay for eight planks; the request takes them from the chest, and the finished planks
    # go back into it, leaving the interface's own slots empty.
    scene_five
    ctl command "execute in minecraft:the_end run item replace block $((X4 + 1)) $Y 0 container.0 with minecraft:oak_log 2" >/dev/null
    ctl wait 10 >/dev/null
    bound_before=$(console_chat "data get block $((X4 + 1)) $Y 0 Items")
    case "$bound_before" in
        *minecraft:oak_log*) echo "  K bound chest holds the logs: $bound_before" >&2 ;;
        *) fail "the chest beside the interface does not hold the logs: $bound_before" ;;
    esac
    # The request acts at the interface's coordinates, so the player stands by it.
    ctl command "execute in minecraft:the_end run tp @s $((X4 - 1)).5 $Y 0.5" >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic request "$X4" $Y 0 minecraft:oak_planks 8)
    expect_reply "job 1 accepted for 8 x minecraft:oak_planks" "K request from the bound chest"
    for _ in $(seq 1 20); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X4" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  K status: $REPLY" >&2 ;;
        *) fail "the bound-container job never finished: $REPLY" ;;
    esac
    bound_after=$(console_chat "data get block $((X4 + 1)) $Y 0 Items")
    case "$bound_after" in
        *minecraft:oak_log*) fail "the bound chest still holds logs after the job: $bound_after" ;;
    esac
    planks=$({ grep -o 'count: [0-9]*, Slot: [0-9]*b, id: "minecraft:oak_planks"' <<<"$bound_after" || true; } \
        | sed 's/count: \([0-9]*\).*/\1/' | awk '{ total += $1 } END { print total + 0 }')
    [ "$planks" -eq "$EXPECT_PLANKS" ] \
        || fail "the bound chest holds $planks planks, expected $EXPECT_PLANKS: $bound_after"
    echo "  K bound chest: $planks planks and no logs: $bound_after" >&2
    slots=$(console_chat "data get block $X4 $Y 0 ic_slots")
    case "$slots" in
        *minecraft:*) fail "the interface still holds items after the bound-container job: $slots" ;;
        *) echo "  K interface slots empty: $slots" >&2 ;;
    esac

    echo "== L: the interface's menu and screen =="
    # The client half of the same block: right-clicking it opens its container menu,
    # and a click through that menu reaches the very slots the engine reads.
    scene_six
    ctl command "execute in minecraft:the_end run tp @s $((X5 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    # Retried, as the later screens are: one interact can miss (the click lands in
    # the world, or the server's player view lags the teleport) and phase L would
    # be the only single-attempt open left in the harness.
    open_interface_screen "$X5"
    screen=$(ctl screen)
    jq -e '.screen == "container"' <<<"$screen" >/dev/null \
        || fail "the interface did not open a container menu: $(jq -c '{screen,container,title}' <<<"$screen")"
    title=$(jq -r '[(.title // [])[].text] | join("")' <<<"$screen")
    [ "$title" = "Crafting Interface" ] \
        || fail "the menu's title is '$title', expected 'Crafting Interface'"
    menu_slots=$(jq -r '[.slots[] | select(.slot >= 300)] | length' <<<"$screen")
    [ "$menu_slots" -eq "$EXPECT_MENU_SLOTS" ] \
        || fail "the interface's menu shows $menu_slots container slots, expected $EXPECT_MENU_SLOTS"
    echo "  L screen: '$title', $menu_slots container slots" >&2
    ctl give minecraft:oak_log 2 >/dev/null
    ctl wait 8 >/dev/null
    log_slot=$(ctl screen | jq -r '[.slots[] | select(.slot < 300 and .item == "minecraft:oak_log")][0].slot // empty')
    [ -n "$log_slot" ] \
        || fail "no oak log stack in the menu's player inventory: $(ctl screen | jq -c '[.slots[] | select(.item != null)]')"
    ctl click-slot "$log_slot" >/dev/null
    ctl wait 2 >/dev/null
    ctl click-slot 300 >/dev/null
    ctl wait 8 >/dev/null
    slots=$(console_chat "data get block $X5 $Y 0 ic_slots")
    case "$slots" in
        *minecraft:oak_log*) echo "  L menu click reaches the interface's slots: $slots" >&2 ;;
        *) fail "a click into menu slot 300 did not reach the interface's slots: $slots" ;;
    esac
    ctl click-slot 300 >/dev/null
    ctl wait 2 >/dev/null
    ctl click-slot "$log_slot" >/dev/null
    ctl wait 8 >/dev/null
    held=$(ctl inventory | jq -r '.counts["minecraft:oak_log"] // 0')
    [ "$held" = 2 ] \
        || fail "taking the stack back left $held logs in the inventory, expected 2: $(ctl inventory | jq -c '.counts')"
    echo "  L take-back: $held logs in the inventory" >&2
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        if ctl screenshot "$SHOT_DIR/interface-menu.png" >/dev/null 2>&1; then
            echo "  L screenshot: $SHOT_DIR/interface-menu.png" >&2
        else
            echo "  L screenshot unavailable in this run (text assertions only)" >&2
        fi
    fi
    # L2: the result half of the same menu. The four result slots are the menu
    # JSON's `results`, which the pin's menu engine makes take-only: a click that
    # would put a stack in is refused, a click on one takes what is there.
    # Craft one recipe into a result slot first: one log fed, a request for two
    # planks (the job makes the recipe's whole output, four).
    REPLY=$(ic feed "$X5" $Y 0 minecraft:oak_log 1)
    expect_reply "inserted 1" "L2 feed a log"
    REPLY=$(ic request "$X5" $Y 0 minecraft:oak_planks 2)
    expect_reply "job 1 accepted" "L2 request two planks"
    for _ in $(seq 1 20); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X5" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  L2 the planks are crafted: $REPLY" >&2 ;;
        *) fail "L2 the planks job never finished: $REPLY" ;;
    esac
    result_before=$(interface_slots "$X5" $Y 0)
    [ -n "$result_before" ] || fail "L2 the ic_slots read is empty"
    planks_before=$(slots_count "$result_before" minecraft:oak_planks)
    [ "$planks_before" -ge 2 ] \
        || fail "L2 the interface's result slots hold $planks_before planks: $result_before"
    echo "  L2 the result slots hold $planks_before planks: $result_before" >&2
    result_slot=$(ctl screen | jq -r '[.slots[] | select(.slot >= 300 and .item == "minecraft:oak_planks")][0].slot // empty')
    [ -n "$result_slot" ] \
        || fail "L2 no planks slot in the menu: $(ctl screen | jq -c '[.slots[] | select(.item != null)]')"
    ctl give minecraft:cobblestone 5 >/dev/null
    ctl wait 8 >/dev/null
    stone_slot=$(ctl screen | jq -r '[.slots[] | select(.slot < 300 and .item == "minecraft:cobblestone")][0].slot // empty')
    [ -n "$stone_slot" ] \
        || fail "no cobblestone stack in the menu's player inventory: $(ctl screen | jq -c '[.slots[] | select(.item != null)]')"
    # A carried stack onto the filled result slot: refused.
    ctl click-slot "$stone_slot" >/dev/null
    ctl wait 2 >/dev/null
    ctl click-slot "$result_slot" >/dev/null
    ctl wait 4 >/dev/null
    result_filled=$(interface_slots "$X5" $Y 0)
    carried=$(ctl screen | jq -r '.carried.item // "none"')
    [ "$result_filled" = "$result_before" ] \
        || fail "L2 the click into the filled result slot $result_slot changed the interface's slots: before $result_before after $result_filled"
    [ "$(slots_count "$result_filled" minecraft:oak_planks)" = "$planks_before" ] \
        || fail "L2 the planks count changed on the filled result slot $result_slot: was $planks_before, now $(slots_count "$result_filled" minecraft:oak_planks)"
    [ "$carried" = minecraft:cobblestone ] \
        || fail "L2 the carried cobblestone left the cursor on the filled result slot: carried $carried"
    echo "  L2 the filled result slot $result_slot was refused (unchanged)" >&2
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-menu-result.png" >/dev/null 2>&1 || true
    fi
    ctl click-slot "$stone_slot" >/dev/null
    ctl wait 2 >/dev/null
    # A click on the result slot takes the planks: onto the cursor, then into an
    # empty inventory slot.
    ctl click-slot "$result_slot" >/dev/null
    ctl wait 2 >/dev/null
    taken=$(ctl screen | jq -r '.carried.count // 0')
    [ "$taken" -ge 2 ] \
        || fail "L2 the result slot $result_slot gave nothing: carried $taken"
    carried=$(ctl screen | jq -r '.carried.item // "none"')
    [ "$carried" = minecraft:oak_planks ] \
        || fail "L2 the take carried $carried, expected the planks"
    empty_slot=$(ctl screen | jq -r '[.slots[] | select(.slot < 300 and .item == null)][0].slot // empty')
    [ -n "$empty_slot" ] || fail "L2 no empty inventory slot for the taken planks"
    ctl click-slot "$empty_slot" >/dev/null
    ctl wait 8 >/dev/null
    result_taken=$(interface_slots "$X5" $Y 0)
    [ -n "$result_taken" ] || fail "L2 the ic_slots read after the take is empty"
    [ "$(slots_count "$result_taken" minecraft:oak_planks)" = 0 ] \
        || fail "L2 the result slots still hold planks after the take: $result_taken"
    echo "  L2 the take emptied the result slots: $result_taken" >&2
    picked=$(ctl inventory | jq -r '.counts["minecraft:oak_planks"] // 0')
    [ "$picked" -ge "$taken" ] \
        || fail "L2 the taken planks reached no inventory slot: picked $picked of $taken: $(ctl inventory | jq -c '.counts')"
    echo "  L2 took $taken planks into the inventory" >&2
    # The decisive half: with the result slot EMPTY a carried stack is still
    # refused (a filled slot refuses a different item even without the rule).
    ctl click-slot "$stone_slot" >/dev/null
    ctl wait 2 >/dev/null
    ctl click-slot "$result_slot" >/dev/null
    ctl wait 4 >/dev/null
    result_empty=$(interface_slots "$X5" $Y 0)
    carried=$(ctl screen | jq -r '.carried.item // "none"')
    if [ "$SELFTEST" = menuresult ]; then
        # Phase L2's inversion, kept under its name now that SELFTEST=1 is phase
        # AD's: it expects the placement into the empty result slot to have
        # succeeded, so a correct take-only slot makes it fail and name the
        # unchanged slot.
        if [ "$carried" = none ]; then
            echo "  L selftest: the empty result slot took the carried stack" >&2
        else
            fail "L selftest: expected the click into the empty result slot $result_slot to place the stack, the result slot is unchanged (selftest: must fail)"
        fi
    else
        [ "$carried" = minecraft:cobblestone ] \
            || fail "L2 the empty result slot $result_slot took the carried stack (carried is now $carried)"
        [ "$result_empty" = "$result_taken" ] \
            || fail "L2 the click into the empty result slot $result_slot changed the interface's slots: before $result_taken after $result_empty"
        echo "  L2 the empty result slot $result_slot refused the carried stack (take-only)" >&2
    fi
    ctl click-slot "$stone_slot" >/dev/null
    ctl wait 2 >/dev/null
    ctl close >/dev/null
    ctl wait 6 >/dev/null

    echo "== M: the blocking setting and its screen button =="
    # Upstream's blocking mode: with it on, one job runs and the next waits its turn;
    # turned off, both advance. The settings button on the interface's screen toggles
    # it, the command sets it, and both jobs finish either way.
    scene_seven
    ctl command "execute in minecraft:the_end run tp @s $((X6 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    # Job 1 is twelve crafts long on purpose: a six-craft job could finish between two
    # ctl round trips (measured: run 49891638890) and the "both run" assertion would then
    # read one job. The later assertions need it still in the queue.
    ctl give minecraft:oak_log 12 >/dev/null
    ctl give minecraft:oak_planks 24 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X6" $Y 0 minecraft:oak_log 12)
    expect_reply "inserted 12" "M feed logs"
    REPLY=$(ic feed "$X6" $Y 0 minecraft:oak_planks 24)
    expect_reply "inserted 24" "M feed planks"
    REPLY=$(ic request "$X6" $Y 0 minecraft:oak_planks 48)
    expect_reply "job 1 accepted" "M request planks"
    REPLY=$(ic request "$X6" $Y 0 minecraft:stick 48)
    expect_reply "job 2 accepted" "M request sticks"
    REPLY=$(ic status "$X6" $Y 0)
    expect_reply "running job 1" "M one job runs"
    expect_reply "(1 queued)" "M the second waits"
    expect_reply "job 2: queued" "M the second is queued"
    # M3: the block's `status` while a second job waits behind the running one.
    # The aggregate names a running job before a waiting one (`Engine::status`),
    # so the state reads `running`; the `queued` value needs a non-empty queue
    # with no running or blocked job, which no in-game flow leaves behind:
    # `read_engine` normalizes a restored queue (`set_blocking` -> `normalize`)
    # and the tick starts the next job in the same tick the active one ends
    # (`finish_craft` -> `start_next`). This read is the measurement.
    local m_state
    m_state=$(interface_status "$X6" $Y 0)
    echo "  M block state while job 2 waits: status=${m_state:-unparsed}" >&2
    if [ "$SELFTEST" = queuedstate ]; then
        # The block-state measurement's inversion, kept under its name (SELFTEST=1
        # belongs to phase AA now): the queue is running, so expecting `queued`
        # must fail and name the state the block actually carries.
        [ "$m_state" = queued ] \
            || fail "M selftest: expected queued, the block state reads '${m_state:-nothing}' while job 2 waits behind job 1 (selftest: must fail)"
    else
        [ "$m_state" = running ] \
            || fail "M the block state reads '${m_state:-nothing}' while job 2 waits, expected running (the aggregate names the running job before a queued one)"
    fi
    # Open the interface's screen and press the settings button: (8,168) 160x16 of the
    # panel, clicked at its centre through the window's GUI coordinates.
    ctl interact "$X6" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-blocking-on.png" >/dev/null 2>&1 || true
    fi
    origin=$(gui_origin || true)
    if [ -n "$origin" ]; then
        read -r ox oy <<<"$origin"
        ctl click-at $((ox + 8 + 80)) $((oy + 168 + 8)) >/dev/null
        ctl wait 10 >/dev/null
        echo "  M clicked the settings button at $((ox + 8 + 80)),$((oy + 168 + 8)) (screen origin $ox,$oy)" >&2
    else
        echo "  M no screenshot: the settings button is not clicked; the command below proves the setting" >&2
        REPLY=$(ic blocking "$X6" $Y 0 off)
        expect_reply "blocking off" "M fallback toggle"
    fi
    REPLY=$(ic status "$X6" $Y 0)
    if [ "$SELFTEST" = blocking ]; then
        # The inverted leg: the toggle turned blocking off, so the blocked shape it
        # expects is gone - and the failure names both running jobs.
        case "$REPLY" in
            *"job 2: queued"*) echo "  M selftest: the readout still shows the blocked shape" >&2 ;;
            *) fail "M selftest: expected the blocked shape, the readout names both running jobs: $REPLY" ;;
        esac
    else
        expect_reply "running jobs 1, 2" "M both run after the toggle"
    fi
    # The command is the same setting: on holds the second job again, off releases it.
    REPLY=$(ic blocking "$X6" $Y 0 on)
    expect_reply "blocking on" "M command on"
    REPLY=$(ic status "$X6" $Y 0)
    expect_reply "running job 1" "M one runs again"
    expect_reply "job 2: queued" "M the second waits again"
    REPLY=$(ic blocking "$X6" $Y 0 off)
    expect_reply "blocking off" "M command off"
    REPLY=$(ic status "$X6" $Y 0)
    expect_reply "running jobs 1, 2" "M both run again"
    if [ -n "${SHOT_DIR:-}" ]; then
        ctl screenshot "$SHOT_DIR/interface-blocking-off.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X6" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  M status: $REPLY" >&2 ;;
        *) fail "the two jobs never finished: $REPLY" ;;
    esac
    # A hopper moves one item every eight ticks: the 96 items (48 planks + 48 sticks) need
    # ~800 ticks to reach the chest, so poll and fail on any count above what the jobs made.
    planks=0
    sticks=0
    chest=""
    for _ in $(seq 1 200); do
        ctl wait 10 >/dev/null
        chest=$(console_chat "data get block $X6 $((Y - 2)) 0 Items")
        planks=$(chest_count "$chest" minecraft:oak_planks)
        sticks=$(chest_count "$chest" minecraft:stick)
        [ "$planks" -le 48 ] || fail "the M chest holds $planks planks, more than the 48 made: $chest"
        [ "$sticks" -le 48 ] || fail "the M chest holds $sticks sticks, more than the 48 made: $chest"
        if [ "$planks" -eq 48 ] && [ "$sticks" -eq 48 ]; then
            break
        fi
    done
    [ "$planks" -eq 48 ] || fail "the M chest holds $planks planks, expected 48: $chest"
    [ "$sticks" -eq 48 ] || fail "the M chest holds $sticks sticks, expected 48: $chest"
    echo "  M chest: $planks planks, $sticks sticks" >&2

    echo "== M2: the settings screen's target button =="
    # The target setting the command sets is on the same screen: a second button
    # cycles the saved side through the game's own order and back to the scan.
    ctl interact "$X6" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    REPLY=$(ic target "$X6" $Y 0 west)
    expect_reply "target west" "M target saved by command"
    origin=$(gui_origin || true)
    if [ -n "$origin" ]; then
        read -r ox oy <<<"$origin"
        ctl click-at $((ox + 8 + 80)) $((oy + 186 + 8)) >/dev/null
        ctl wait 10 >/dev/null
        echo "  M clicked the target button at $((ox + 8 + 80)),$((oy + 186 + 8)) (screen origin $ox,$oy)" >&2
        REPLY=$(ic status "$X6" $Y 0)
        if [ "$SELFTEST" = targetbutton ]; then
            # The inverted leg (0.2.14's; SELFTEST=1 belongs to phase U now): the
            # button advanced west to east, so expecting the old side must fail
            # and name the new one.
            case "$REPLY" in
                *"target west"*) echo "  M selftest: the readout still names the old target" >&2 ;;
                *) fail "M selftest: expected the old target, the button advanced it: $REPLY (selftest, must fail)" ;;
            esac
        else
            expect_reply "target east" "M the target button advances the saved side"
            if [ -n "${SHOT_DIR:-}" ]; then
                ctl screenshot "$SHOT_DIR/interface-target-east.png" >/dev/null 2>&1 || true
            fi
        fi
        # One more click wraps past the last side back to the scan.
        ctl click-at $((ox + 8 + 80)) $((oy + 186 + 8)) >/dev/null
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X6" $Y 0)
        case "$REPLY" in
            *"target "*) fail "the target button did not clear the target: $REPLY" ;;
            *) echo "  M the target button cleared back to the scan: $REPLY" >&2 ;;
        esac
    else
        echo "  M no target button click: the command below proves the setting" >&2
        REPLY=$(ic target "$X6" $Y 0 east)
        expect_reply "target east" "M target fallback"
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null

    echo "== I: the carried recipe, crafted by the interface =="
    # The package's one recipe names the parent port's items. A single-package game does not have
    # them, so the leg is skipped there; with both packages installed (PARENT_ITEMS=1) the recipe
    # must load, be requested, consume its six ingredients and put the interface in the chest.
    # An unknown item id makes `give` fail: that is the single-package case, not an error.
    ctl give integrateddynamics:cable 4 >/dev/null 2>&1 || true
    ctl wait 6 >/dev/null
    local cables
    cables=$(ctl inventory | jq -r '.counts["integrateddynamics:cable"] // 0')
    if [ "$cables" -lt 2 ]; then
        [ "${PARENT_ITEMS:-0}" = 1 ] \
            && fail "PARENT_ITEMS=1 but integrateddynamics:cable is not in this game"
        echo "  I skipped: integrateddynamics:cable is absent from this single-package game" >&2
    fi
    # Not `return 0`: phase N runs after phase I, and returning here skipped it
    # entirely in a single-package game (measured: run 49923237352 passed N vacuously).
    if [ "$cables" -ge 2 ]; then
    # The recipe's nine cells: I C I / V M W / I C I — four iron ingots, two crafting tables, two
    # cables and one menril chunk. A fresh interface has the nine empty slots the grid needs.
    scene_three
    ctl give minecraft:crafting_table 2 >/dev/null
    ctl give minecraft:iron_ingot 4 >/dev/null
    ctl give integrateddynamics:crystalized_menril_chunk 1 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X2" $Y 0 integrateddynamics:cable 2)
    expect_reply "inserted 2" "I feed cable"
    REPLY=$(ic feed "$X2" $Y 0 minecraft:crafting_table 2)
    expect_reply "inserted 2" "I feed crafting table"
    REPLY=$(ic feed "$X2" $Y 0 minecraft:iron_ingot 4)
    expect_reply "inserted 4" "I feed iron"
    REPLY=$(ic feed "$X2" $Y 0 integrateddynamics:crystalized_menril_chunk 1)
    expect_reply "inserted 1" "I feed menril chunk"
    REPLY=$(ic request "$X2" $Y 0 integratedcrafting:part_interface_crafting 1)
    expect_reply "job 1 accepted for 1 x integratedcrafting:part_interface_crafting" "I request"
    for _ in $(seq 1 20); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X2" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  I status: $REPLY" >&2 ;;
        *) fail "the interface's own recipe never finished: $REPLY" ;;
    esac
    expect_in_chest "$X2" $((Y - 2)) 0 "integratedcrafting:part_interface_crafting" 1
    slots=$(console_chat "data get block $X2 $Y 0 ic_slots")
    for consumed in minecraft:crafting_table integrateddynamics:cable \
        integrateddynamics:crystalized_menril_chunk minecraft:iron_ingot; do
        case "$slots" in
            *"$consumed"*) fail "the recipe did not consume $consumed: $slots" ;;
        esac
    done
    echo "  I ingredients consumed: $slots" >&2
    fi

    echo "== N: the bound machine (furnace) is fed, waited for and taken =="
    # The second half of the bound machine: the interface reaches the furnace beside
    # it through the pin's ITEMS capability. A furnace's faces are Up=input,
    # horizontal=fuel and Down=output, so the interface feeds the up face and takes
    # from the down face. Sub-phase 1 pre-charges the furnace (only wait and take);
    # sub-phase 2 makes the interface feed it.
    scene_eight
    ctl command "execute in minecraft:the_end run tp @s $((X7 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X7 + 1)) $Y 0 container.1 with minecraft:coal 8" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X7 + 1)) $Y 0 container.0 with minecraft:raw_iron 1" >/dev/null
    ctl wait 10 >/dev/null
    REPLY=$(ic request "$X7" $Y 0 minecraft:iron_ingot 1)
    expect_reply "job 1 accepted for 1 x minecraft:iron_ingot" "N request on a charged furnace"
    REPLY=$(ic status "$X7" $Y 0)
    case "$REPLY" in
        *machine*) echo "  N machine step: $REPLY" >&2 ;;
        *) fail "the charged furnace did not plan a machine step: $REPLY" ;;
    esac
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X7" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  N status after the charged furnace: $REPLY" >&2 ;;
        *) fail "the charged-furnace job never finished: $REPLY" ;;
    esac
    # Where the ingot is, when it is not in the chest: the interface's saved slots, the
    # furnace's Items and the hopper's Items are the three places it can be.
    echo "  N after idle: interface $(console_chat "data get block $X7 $Y 0 ic_slots")" >&2
    echo "  N after idle: mirror $(console_chat "data get block $X7 $Y 0 ic_mirror")" >&2
    echo "  N after idle: furnace $(console_chat "data get block $((X7 + 1)) $Y 0 Items")" >&2
    echo "  N after idle: hopper $(console_chat "data get block $X7 $((Y - 1)) 0 Items")" >&2
    expect_in_chest "$X7" $((Y - 2)) 0 "minecraft:iron_ingot" 1
    ingots=$(chest_count "$(console_chat "data get block $X7 $((Y - 2)) 0 Items")" minecraft:iron_ingot)
    if [ "$SELFTEST" = machine ]; then
        # The inverted leg (0.2.7's; SELFTEST=1 now inverts phase P): the job did
        # make an ingot, so expecting none must fail and name what it saw.
        fail "N selftest: expected zero ingots, observed $ingots in the chest"
    fi
    raw=$(furnace_count minecraft:raw_iron)
    taken=$(furnace_count minecraft:iron_ingot)
    [ "$raw" -eq 0 ] \
        || fail "the furnace still holds $raw raw iron after the job"
    [ "$taken" -eq 0 ] \
        || fail "the furnace still holds $taken iron ingots: the interface did not take them"
    echo "  N charged furnace: raw iron consumed, output taken" >&2
    # Sub-phase 2: coal only, the raw iron fed to the interface: it must move into
    # the furnace through the item capability before the furnace can smelt it.
    ctl give minecraft:raw_iron 1 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X7" $Y 0 minecraft:raw_iron 1)
    expect_reply "inserted 1" "N feed the raw iron"
    REPLY=$(ic request "$X7" $Y 0 minecraft:iron_ingot 1)
    expect_reply "job 2 accepted for 1 x minecraft:iron_ingot" "N request with an empty furnace"
    fed=0
    for _ in $(seq 1 40); do
        ctl wait 5 >/dev/null
        fed=$(furnace_count minecraft:raw_iron)
        [ "$fed" -gt 0 ] && break
    done
    [ "$fed" -gt 0 ] \
        || fail "the interface never fed the raw iron into the furnace through its item capability"
    echo "  N the furnace holds the fed raw iron ($fed)" >&2
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X7" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  N status after the fed furnace: $REPLY" >&2 ;;
        *) fail "the fed-furnace job never finished: $REPLY" ;;
    esac
    expect_in_chest "$X7" $((Y - 2)) 0 "minecraft:iron_ingot" 2
    slots=$(console_chat "data get block $X7 $Y 0 ic_slots")
    case "$slots" in
        *minecraft:*) fail "the interface still holds items after the machine jobs: $slots" ;;
        *) echo "  N interface slots empty: $slots" >&2 ;;
    esac

    echo "== O: the bound machine (blast furnace) runs its own recipe type =="
    # The machine's id decides which cooking recipes it runs and how fast: a blast
    # furnace runs minecraft:blasting at twice a furnace's speed, so the raw-iron
    # recipe's file time (200) is a 100-tick job. A readout naming 200 - or the
    # smelting recipe - would mean the furnace's table was used for the blast
    # furnace.
    scene_nine
    ctl command "execute in minecraft:the_end run tp @s $((X8 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X8 + 1)) $Y 0 container.1 with minecraft:coal 8" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X8 + 1)) $Y 0 container.0 with minecraft:raw_iron 1" >/dev/null
    ctl wait 10 >/dev/null
    REPLY=$(ic request "$X8" $Y 0 minecraft:iron_ingot 1)
    expect_reply "job 1 accepted for 1 x minecraft:iron_ingot" "O request on a charged blast furnace"
    REPLY=$(ic status "$X8" $Y 0)
    expect_reply "machine cooking" "O machine step"
    expect_reply "minecraft:iron_ingot_from_blasting_raw_iron" "O the blasting recipe is the one chosen"
    expect_reply "/100" "O the blast furnace's own cooking time"
    case "$REPLY" in
        *"/200"*) fail "O the readout names 200 ticks: the furnace's smelting recipe was chosen over the blast furnace's blasting one: $REPLY" ;;
        *) echo "  O machine step: $REPLY" >&2 ;;
    esac
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X8" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  O status after the blast furnace: $REPLY" >&2 ;;
        *) fail "the blast-furnace job never finished: $REPLY" ;;
    esac
    expect_in_chest "$X8" $((Y - 2)) 0 "minecraft:iron_ingot" 1
    ingots=$(chest_count "$(console_chat "data get block $X8 $((Y - 2)) 0 Items")" minecraft:iron_ingot)
    if [ "$SELFTEST" = blast ]; then
        # The inverted leg (SELFTEST=1 belongs to phase P now): the blast furnace
        # did make an ingot, so expecting none must fail and name what it saw.
        fail "O selftest: expected zero ingots, observed $ingots in the chest"
    fi
    raw=$(blast_count minecraft:raw_iron)
    taken=$(blast_count minecraft:iron_ingot)
    [ "$raw" -eq 0 ] \
        || fail "the blast furnace still holds $raw raw iron after the job"
    [ "$taken" -eq 0 ] \
        || fail "the blast furnace still holds $taken iron ingots: the interface did not take them"
    echo "  O charged blast furnace: raw iron consumed, output taken" >&2

    echo "== P: the stonecutter beside the interface runs a stonecutting recipe =="
    # Gap 7's stonecutting entry: a stonecutting recipe is rule-shaped (`rule:
    # Stonecutting { input, result }`, no ingredients/results lists), so the
    # interface resolves it from the stonecutter's own list and runs the craft in
    # its own slots - upstream's CraftingProcessOverrideStonecutter, which finds
    # the recipe matching both input and output and never inserts into the block.
    # Two stone are fed: the recipe spends one, so the acceptance itself proves
    # the stonecutting recipe was chosen (the table's needs four).
    scene_ten
    ctl command "execute in minecraft:the_end run tp @s $((X9 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl give minecraft:stone 2 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X9" $Y 0 minecraft:stone 2)
    expect_reply "inserted 2" "P feed the stone"
    REPLY=$(ic request "$X9" $Y 0 minecraft:stone_bricks 1)
    expect_reply "job 1 accepted for 1 x minecraft:stone_bricks" "P request"
    named=0
    for _ in $(seq 1 4); do
        REPLY=$(ic status "$X9" $Y 0)
        case "$REPLY" in
            *stonecutting*) echo "  P stonecutting step: $REPLY" >&2; named=1; break ;;
            *idle*) break ;;
        esac
    done
    [ "$named" = 1 ] || fail "the readout never named the stonecutting recipe: $REPLY"
    for _ in $(seq 1 30); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X9" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  P status after the stonecutter: $REPLY" >&2 ;;
        *) fail "the stonecutting job never finished: $REPLY" ;;
    esac
    expect_in_chest "$X9" $((Y - 2)) 0 "minecraft:stone_bricks" 1
    bricks=$(chest_count "$(console_chat "data get block $X9 $((Y - 2)) 0 Items")" minecraft:stone_bricks)
    if [ "$SELFTEST" = stonecutting ]; then
        # The inverted leg: the stonecutter did make a brick, so expecting
        # none must fail and name what it saw. The trailing marker is what the
        # hosted workflow greps to tell this inversion from an unrelated crash.
        fail "P selftest: expected zero stone bricks, observed $bricks in the chest (selftest, must fail)"
    fi
    # One stone was consumed by the craft; the second is still in the slots.
    slots=$(console_chat "data get block $X9 $Y 0 ic_slots")
    case "$slots" in
        *'{item: "minecraft:stone", count: 1}'*) echo "  P interface slots: $slots" >&2 ;;
        *) fail "the interface does not hold the one leftover stone: $slots" ;;
    esac
    case "$slots" in
        *minecraft:stone_bricks*) fail "the interface still holds the crafted brick: $slots" ;;
    esac
    echo "  P stonecutter: one stone consumed, one brick to the chest" >&2

    echo "== Q: the smithing table beside the interface upgrades a diamond sword =="
    # Gap 7's smithing entry: the transform rule is three cells (template, base,
    # addition) and a result template over the base, so the interface resolves it
    # from the smithing table's own list and runs the craft in its own slots -
    # upstream's CraftingProcessOverrideSmithingTable, which assembles the result
    # and adds it to the sink without inserting into the block.
    scene_eleven
    ctl command "execute in minecraft:the_end run tp @s $((X10 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl give minecraft:diamond_sword 1 >/dev/null
    ctl give minecraft:netherite_ingot 1 >/dev/null
    ctl give minecraft:netherite_upgrade_smithing_template 1 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X10" $Y 0 minecraft:diamond_sword 1)
    expect_reply "inserted 1" "Q feed the sword"
    REPLY=$(ic feed "$X10" $Y 0 minecraft:netherite_ingot 1)
    expect_reply "inserted 1" "Q feed the ingot"
    REPLY=$(ic feed "$X10" $Y 0 minecraft:netherite_upgrade_smithing_template 1)
    expect_reply "inserted 1" "Q feed the template"
    REPLY=$(ic request "$X10" $Y 0 minecraft:netherite_sword 1)
    expect_reply "job 1 accepted for 1 x minecraft:netherite_sword" "Q request"
    named=0
    for _ in $(seq 1 6); do
        REPLY=$(ic status "$X10" $Y 0)
        case "$REPLY" in
            *netherite_sword_smithing*) echo "  Q smithing step: $REPLY" >&2; named=1; break ;;
            *idle*) break ;;
        esac
    done
    [ "$named" = 1 ] || fail "the readout never named the smithing recipe: $REPLY"
    for _ in $(seq 1 30); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X10" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  Q status after the smithing table: $REPLY" >&2 ;;
        *) fail "the smithing job never finished: $REPLY" ;;
    esac
    expect_in_chest "$X10" $((Y - 2)) 0 "minecraft:netherite_sword" 1
    swords=$(chest_count "$(console_chat "data get block $X10 $((Y - 2)) 0 Items")" minecraft:netherite_sword)
    if [ "$SELFTEST" = smithing ]; then
        # The inverted leg: the smithing table did make a sword, so expecting
        # none must fail and name what it saw. The trailing marker is what the
        # hosted workflow greps to tell this inversion from an unrelated crash.
        fail "Q selftest: expected zero netherite swords, observed $swords in the chest (selftest, must fail)"
    fi
    # All three ingredients were consumed by the craft; none stays in the slots.
    slots=$(console_chat "data get block $X10 $Y 0 ic_slots")
    for spent in minecraft:diamond_sword minecraft:netherite_ingot minecraft:netherite_upgrade_smithing_template; do
        case "$slots" in
            *"$spent"*) fail "the interface still holds $spent: $slots" ;;
        esac
    done
    echo "  Q smithing table: three ingredients consumed, one netherite sword to the chest" >&2

    echo "== R: a higher-priority job runs first =="
    # Gap 5's priority entry: a request carries a priority; with blocking mode on
    # the queue runs the highest first. Job 1 asks for twelve planks (three crafts
    # of a log each), job 2 for eight sticks at priority 5 (one planks dependency
    # plus two stick crafts): the second is queued later but takes the slot, the
    # first waits with the progress it had, and both products reach the chest.
    scene_twelve
    ctl command "execute in minecraft:the_end run tp @s $((X11 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:oak_log 6 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X11" $Y 0 minecraft:oak_log 6)
    expect_reply "inserted 6" "R feed logs"
    REPLY=$(ic request "$X11" $Y 0 minecraft:oak_planks 12)
    expect_reply "job 1 accepted" "R request planks"
    REPLY=$(ic request "$X11" $Y 0 minecraft:stick 8 priority 5)
    expect_reply "job 2 accepted" "R request sticks at priority 5"
    REPLY=$(ic status "$X11" $Y 0)
    if [ "$SELFTEST" = priority ]; then
        # The inverted leg: the priority job runs first, so expecting the first job
        # must fail and name the one that actually runs. The trailing marker is what
        # the hosted workflow greps to tell this inversion from an unrelated crash.
        case "$REPLY" in
            *"running job 1"*) echo "  R selftest: job 1 runs" >&2 ;;
            *) fail "R selftest: expected job 1 running, the readout names the priority job first: $REPLY (selftest, must fail)" ;;
        esac
    else
        expect_reply "running job 2" "R the priority job runs first"
        expect_reply "job 1: queued" "R the first job waits"
        expect_reply "priority 5" "R the readout names the priority"
    fi
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-priority.png" >/dev/null 2>&1 || true
    fi
    for _ in $(seq 1 100); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X11" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  R status: $REPLY" >&2 ;;
        *) fail "the priority jobs never finished: $REPLY" ;;
    esac
    planks=0
    sticks=0
    chest=""
    for _ in $(seq 1 200); do
        ctl wait 10 >/dev/null
        chest=$(console_chat "data get block $X11 $((Y - 2)) 0 Items")
        planks=$(chest_count "$chest" minecraft:oak_planks)
        sticks=$(chest_count "$chest" minecraft:stick)
        [ "$planks" -le 12 ] || fail "the R chest holds $planks planks, more than the 12 made: $chest"
        [ "$sticks" -le 8 ] || fail "the R chest holds $sticks sticks, more than the 8 made: $chest"
        if [ "$planks" -eq 12 ] && [ "$sticks" -eq 8 ]; then
            break
        fi
    done
    [ "$planks" -eq 12 ] || fail "the R chest holds $planks planks, expected 12: $chest"
    [ "$sticks" -eq 8 ] || fail "the R chest holds $sticks sticks, expected 8: $chest"
    echo "  R chest: $planks planks, $sticks sticks" >&2

    echo "== S: one job is cancelled and the other keeps its place =="
    # Gap 5's job-list half: upstream's ICraftingInterface.cancelCraftingJob(channel,
    # id) drops ONE job (the network cancels its dependencies first and removes every
    # reference); here the queue is the interface's own list, so cancelling job 1
    # removes its chain and releases the logs it reserved for the jobs behind it.
    # Job 1 is long (eight crafts) so it cannot finish before the cancel; job 2 waits.
    scene_thirteen
    ctl command "execute in minecraft:the_end run tp @s $((X12 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:oak_log 10 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X12" $Y 0 minecraft:oak_log 10)
    expect_reply "inserted 10" "S feed logs"
    REPLY=$(ic request "$X12" $Y 0 minecraft:oak_planks 32)
    expect_reply "job 1 accepted" "S request a long job"
    REPLY=$(ic request "$X12" $Y 0 minecraft:oak_planks 8)
    expect_reply "job 2 accepted" "S request a second job"
    # Both jobs reserve what they still need: eight logs for job 1, two for job 2.
    REPLY=$(ic request "$X12" $Y 0 minecraft:oak_planks 4)
    expect_reply "missing 1 x" "S the reservations hold the logs"
    expect_reply "(have 0)" "S nothing is left to reserve"
    REPLY=$(ic cancel "$X12" $Y 0 1)
    expect_reply "job 1 cancelled" "S cancel job 1"
    REPLY=$(ic status "$X12" $Y 0)
    case "$REPLY" in
        *"job 1:"*) fail "the readout still names the cancelled job: $REPLY" ;;
    esac
    if [ "$SELFTEST" = cancel ]; then
        # The inverted leg (SELFTEST=1 belongs to phase T now): the cancel did drop
        # job 1, so expecting it to stay must fail and name its absence.
        case "$REPLY" in
            *"job 1:"*) echo "  S selftest: job 1 is still in the readout" >&2 ;;
            *) fail "S selftest: expected job 1 still queued, the readout names only job 2: $REPLY (selftest, must fail)" ;;
        esac
    else
        expect_reply "running job 2" "S the next job takes the slot"
    fi
    # The cancelled job's reservation is released: the request that was refused is accepted.
    REPLY=$(ic request "$X12" $Y 0 minecraft:oak_planks 4)
    expect_reply "job 3 accepted" "S the freed log is usable"
    for _ in $(seq 1 80); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X12" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  S status: $REPLY" >&2 ;;
        *) fail "the remaining jobs never finished: $REPLY" ;;
    esac

    echo "== T: the target side is configured, not guessed =="
    # Gap 6: upstream's interface inserts into the block it faces (its PartTarget:
    # PartTypeInterfaceCraftingBase:228/439-448, CraftingJobHandler:694). The port
    # scanned for the first horizontal neighbour. The side is saved now
    # (`/integratedcrafting target <pos> <side>`) and both the bound container and
    # the bound machine are reached on exactly that side - or, with nothing saved,
    # the old scan.
    scene_fourteen
    ctl command "execute in minecraft:the_end run tp @s $((X13 - 2)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    REPLY=$(ic status "$X13" $Y 0)
    case "$REPLY" in
        *target*) fail "the readout names a target before one was saved: $REPLY" ;;
        *) echo "  T no target yet: $REPLY" >&2 ;;
    esac
    # With nothing saved the furnace beside is found by adjacency, as before: a
    # cooking request is planned and the ingot reaches the west chest.
    ctl command "execute in minecraft:the_end run item replace block $((X13 + 1)) $Y 0 container.1 with minecraft:coal 8" >/dev/null
    ctl wait 5 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X13 + 1)) $Y 0 container.0 with minecraft:raw_iron 1" >/dev/null
    ctl wait 10 >/dev/null
    REPLY=$(ic request "$X13" $Y 0 minecraft:iron_ingot 1)
    expect_reply "job 1 accepted" "T unset: the furnace beside is the machine"
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X13" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  T status after the unset cook: $REPLY" >&2 ;;
        *) fail "the unset-target cook never finished: $REPLY" ;;
    esac
    expect_in_chest "$((X13 - 1))" $Y 0 "minecraft:iron_ingot" 1
    # The target names the chest side: the furnace east is no longer reached, so a
    # second cooking request has no smelting recipe to plan and the furnace keeps
    # its raw iron.
    REPLY=$(ic target "$X13" $Y 0 west)
    expect_reply "target west" "T the target is saved"
    REPLY=$(ic status "$X13" $Y 0)
    expect_reply "target west" "T the readout names it"
    ctl command "execute in minecraft:the_end run item replace block $((X13 + 1)) $Y 0 container.0 with minecraft:raw_iron 1" >/dev/null
    ctl wait 10 >/dev/null
    REPLY=$(ic request "$X13" $Y 0 minecraft:iron_ingot 1)
    # Without the furnace in reach the smelting plan is gone: what is left is the
    # crafting table's own iron recipe, which the slots cannot pay for.
    case "$REPLY" in
        *accepted*) fail "the target west still planned a machine job: $REPLY" ;;
        *missing*) echo "  T the target hides the furnace: $REPLY" >&2 ;;
        *) fail "unexpected reply with the target west: $REPLY" ;;
    esac
    fed=$(block_count $((X13 + 1)) $Y 0 minecraft:raw_iron)
    [ "$fed" -eq 1 ] || fail "the furnace consumed its raw iron although the target hides it"
    # The configured side is the bound container: the logs are in the WEST chest,
    # and the furnace east stays untouched.
    ctl command "execute in minecraft:the_end run data merge block $((X13 + 1)) $Y 0 {Items:[]}" >/dev/null
    ctl command "execute in minecraft:the_end run data merge block $((X13 - 1)) $Y 0 {Items:[]}" >/dev/null
    ctl wait 5 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X13 - 1)) $Y 0 container.0 with minecraft:oak_log 2" >/dev/null
    ctl wait 10 >/dev/null
    REPLY=$(ic request "$X13" $Y 0 minecraft:oak_planks 8)
    expect_reply "job 2 accepted" "T the configured chest supplies the logs"
    chest_items=""
    planks=0
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        chest_items=$(console_chat "data get block $((X13 - 1)) $Y 0 Items")
        planks=$(chest_count "$chest_items" minecraft:oak_planks)
        [ "$planks" -le 8 ] || fail "the west chest holds $planks planks, more than the 8 the job made: $chest_items"
        [ "$planks" -eq 8 ] && break
    done
    if [ "$SELFTEST" = target ]; then
        # The inverted leg: the configured west side did supply the planks, so
        # expecting the furnace to be the source must fail and name the chest.
        case "$chest_items" in
            *minecraft:oak_planks*) fail "T selftest: expected the furnace to be the source, the west chest holds the planks: $chest_items (selftest, must fail)" ;;
            *) echo "  T selftest: the chest holds no planks" >&2 ;;
        esac
    else
        [ "$planks" -eq 8 ] || fail "the west chest holds $planks planks, expected 8: $chest_items"
        left=$(block_count $((X13 + 1)) $Y 0 minecraft:oak_log)
        made=$(block_count $((X13 + 1)) $Y 0 minecraft:oak_planks)
        [ "$left" -eq 0 ] && [ "$made" -eq 0 ] \
            || fail "the furnace was touched: $left logs, $made planks in it"
        echo "  T configured target: the west chest holds 8 planks, the furnace nothing" >&2
    fi

    echo "== U: a comparator beside the interface reads its queue =="
    # Known gaps: "no comparator output" - the interface answers the pin's
    # analog_output hook from its queue, mirrored at the level tick's end and
    # announced to the comparator with an OutputSignal update when it changes.
    scene_fifteen
    ctl command "execute in minecraft:the_end run tp @s $((X14 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:oak_log 8 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X14" $Y 0 minecraft:oak_log 8)
    expect_reply "inserted 8" "U feed logs"
    # Eight crafts of twenty ticks: long enough that the read below is taken
    # while the job still runs (the phase-M lesson: a short job can finish
    # between two ctl round trips).
    REPLY=$(ic request "$X14" $Y 0 minecraft:oak_planks 32)
    expect_reply "job 1 accepted" "U request a long job"
    running=$(wire_power $((X14 + 2)) $Y 0)
    echo "  U comparator while the job runs: power=${running:-unparsed}" >&2
    if [ "$SELFTEST" = comparator ]; then
        # The inverted leg (0.2.15's; SELFTEST=1 belongs to phase V now): the
        # interface drives the comparator while it works, so expecting the
        # finished level (0) must fail and name what it read.
        marker="(selftest: must fail)"
        [ "$running" = 0 ] \
            || fail "U selftest: expected the finished level 0, the comparator reads ${running:-nothing} while a job runs $marker"
    else
        [ -n "$running" ] \
            || fail "the comparator's wire carries no parsed power while a job runs"
        [ "$running" -gt 0 ] \
            || fail "the comparator reads 0 while a job runs"
    fi
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X14" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  U status after the job: $REPLY" >&2 ;;
        *) fail "the comparator job never finished: $REPLY" ;;
    esac
    ctl wait 10 >/dev/null
    finished=$(wire_power $((X14 + 2)) $Y 0)
    [ "$finished" = 0 ] \
        || fail "the comparator still reads ${finished:-nothing} after the job finished"
    echo "  U comparator after the job: power=$finished" >&2

    echo "== V: the interface's block state names its job =="
    # Known gaps: "no block state for running/blocked" - the block declares a
    # `status` property and the level tick's end writes it from the engine, so a
    # `data get block` (or an observer) reads what the readout names.
    scene_sixteen
    ctl command "execute in minecraft:the_end run tp @s $((X15 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:oak_log 8 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X15" $Y 0 minecraft:oak_log 8)
    expect_reply "inserted 8" "V feed logs"
    # Eight crafts of twenty ticks: long enough that the read below is taken while
    # the job still runs (the phase-M lesson).
    REPLY=$(ic request "$X15" $Y 0 minecraft:oak_planks 32)
    expect_reply "job 1 accepted" "V request a long job"
    running=$(interface_status "$X15" $Y 0)
    echo "  V block state while the job runs: status=${running:-unparsed}" >&2
    if [ "$SELFTEST" = status ]; then
        # The inverted leg (0.2.16's; SELFTEST=1 belongs to phase Y now): the
        # queue is running, so expecting idle must fail and name the state the
        # block actually carries.
        marker="(selftest: must fail)"
        [ "$running" = idle ] \
            || fail "V selftest: expected idle, the block state reads '${running:-nothing}' while a job runs $marker"
    else
        [ "$running" = running ] \
            || fail "the block state reads '${running:-nothing}' while a job runs, expected running"
    fi
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X15" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  V status after the job: $REPLY" >&2 ;;
        *) fail "the status job never finished: $REPLY" ;;
    esac
    ctl wait 10 >/dev/null
    finished=$(interface_status "$X15" $Y 0)
    [ "$finished" = idle ] \
        || fail "the block state reads '${finished:-nothing}' after the job finished, expected idle"
    echo "  V block state after the job: status=$finished" >&2

    echo "== W: a broken interface drops what it holds =="
    # The campaign row "Loot cannot carry a mod block entity" is closed by
    # BlockPart::block_drops writing the interface's saved compound onto its item
    # as vanilla's `minecraft:block_entity_data`; placement applies it back. The
    # break is a survival one: a creative break drops nothing.
    scene_seventeen
    ctl command "execute in minecraft:the_end run tp @s $((X16 - 2)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:oak_log 2 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X16" $Y 0 minecraft:oak_log 2)
    expect_reply "inserted 2" "W feed logs"
    # One result in the result half, where a hopper or the menu would put it.
    ctl command "execute in minecraft:the_end run item replace block $X16 $Y 0 container.9 with minecraft:oak_planks 4" >/dev/null
    ctl wait 10 >/dev/null
    before=$(console_chat "data get block $X16 $Y 0 ic_slots")
    case "$before" in
        *minecraft:oak_log*) echo "  W slots before the break: $before" >&2 ;;
        *) fail "W the interface does not hold the two fed logs: $before" ;;
    esac
    ctl command "gamemode survival" >/dev/null
    ctl wait 10 >/dev/null
    # Aim at the block first: `break` needs a face visible from the eye, and after a
    # teleport the pitch is whatever the previous phase left (measured: a run where
    # the horizontal gaze passed above the block and the break answered "no face of
    # block ... is visible from here").
    ctl look-at-block "$X16" $Y 0 west >/dev/null 2>&1 || true
    ctl wait 2 >/dev/null
    echo "  W before the break: block=$(block_name "$X16" $Y 0) player=$(ctl state | jq -c '{pos: .player.position, screen: .screen, mode: .server.game_mode}')" >&2
    BREAK_REPLY=$(ctl break "$X16" $Y 0 2>&1) \
        || fail "W ctl break at $X16,$Y,0 failed: $BREAK_REPLY"
    echo "  W break reply: $BREAK_REPLY" >&2
    ctl wait 4 >/dev/null
    [ "$(block_name "$X16" $Y 0)" = "minecraft:air" ] || fail "W the interface was not broken"
    # The break's drops as the game lists them: exactly the interface item, with no
    # stack scattered beside it (the container's contents are kept for the drop). The
    # listing also sees ambient item entities (the End's ender pearls, measured run
    # 50449790486), so it is filtered to what a break of this block can produce: the
    # interface item and the two items its container held.
    ITEMS=$(ctl entities | jq -c '[.entities[] | select(.type == "minecraft:item") | {item: .item.item, count: .item.count, pos}]')
    echo "  W item entities after the break: $ITEMS" >&2
    NEAR=$(jq -c --argjson x "$X16" '[.[] | select(((.pos[0] - $x) | fabs) < 6 and (.item == "integratedcrafting:part_interface_crafting" or .item == "minecraft:oak_log" or .item == "minecraft:oak_planks"))]' <<<"$ITEMS")
    echo "  W item entities near the interface: $NEAR" >&2
    if [ "$(jq '[.[] | select(.item == "integratedcrafting:part_interface_crafting")] | length' <<<"$NEAR")" != 1 ]; then
        # The break's drop can be auto-picked into the player's inventory before the
        # listing reads it (the break reply then carries `picked_up`): put it back on
        # the ground from there, so the payload assertions still read the same item.
        hold_carried integratedcrafting:part_interface_crafting
        ctl select integratedcrafting:part_interface_crafting >/dev/null
        ctl wait 2 >/dev/null
        ctl drop >/dev/null
        ctl wait 6 >/dev/null
        ITEMS=$(ctl entities | jq -c '[.entities[] | select(.type == "minecraft:item") | {item: .item.item, count: .item.count, pos}]')
        NEAR=$(jq -c --argjson x "$X16" '[.[] | select(((.pos[0] - $x) | fabs) < 6 and (.item == "integratedcrafting:part_interface_crafting" or .item == "minecraft:oak_log" or .item == "minecraft:oak_planks"))]' <<<"$ITEMS")
        echo "  W item entities after the drop-back: $NEAR" >&2
    fi
    [ "$(jq '[.[] | select(.item == "integratedcrafting:part_interface_crafting")] | length' <<<"$NEAR")" = 1 ] \
        || fail "W the break left more or fewer than the interface item on the ground: $NEAR"
    [ "$(jq '[.[] | select(.item == "minecraft:oak_log" or .item == "minecraft:oak_planks")] | length' <<<"$NEAR")" = 0 ] \
        || fail "W the container's contents were scattered beside the carrying item: $NEAR"
    # The item entity before anything picks it up: its Item stack carries the payload.
    # Selected by the dropped interface's own position, so an ambient item entity can
    # never answer instead of it.
    read -r px py pz <<<"$(jq -r '[.[] | select(.item == "integratedcrafting:part_interface_crafting")][0].pos | @tsv' <<<"$NEAR")"
    DROP=$(console_chat "data get entity @e[type=item,x=$px,y=$py,z=$pz,distance=..1,limit=1] Item")
    ctl command "gamemode creative" >/dev/null
    ctl wait 6 >/dev/null
    case "$DROP" in
        *'id: "integratedcrafting:part_interface_crafting"'*) echo "  W dropped item: $DROP" >&2 ;;
        *) fail "W the only drop is not the interface: $DROP" ;;
    esac
    case "$DROP" in
        *"minecraft:block_entity_data"*) ;;
        *) fail "W the dropped interface carries no block entity data: $DROP" ;;
    esac
    case "$DROP" in
        *minecraft:oak_log*) ;;
        *) fail "W the dropped interface carries no oak log: $DROP" ;;
    esac
    # Pick the carried item up and place it back: the payload restores the slots.
    # The drop lands a few blocks from the player, and `collect` reaches only a
    # radius - stand on the item first (measured: one run left it in no slot).
    ctl command "execute in minecraft:the_end run tp @s $px $py $pz" >/dev/null
    ctl wait 4 >/dev/null
    ctl collect 8 >/dev/null 2>&1 || true
    ctl wait 20 >/dev/null
    hold_carried integratedcrafting:part_interface_crafting
    ctl command "execute in minecraft:the_end run tp @s $((X16 - 2)).5 $Y 0.5" >/dev/null
    ctl wait 6 >/dev/null
    ctl look-at-block "$X16" $((Y - 1)) 0 up >/dev/null 2>&1 || true
    ctl place "$X16" $Y 0 --item integratedcrafting:part_interface_crafting >/dev/null \
        || fail "W the carried interface did not place"
    ctl wait 10 >/dev/null
    [ "$(block_name "$X16" $Y 0)" = "integratedcrafting:part_interface_crafting" ] \
        || fail "W the carried interface did not place"
    after=$(console_chat "data get block $X16 $Y 0 ic_slots")
    if [ "$SELFTEST" = drop ]; then
        # The inverted leg (0.2.17's; SELFTEST=drop keeps it, SELFTEST=1 is phase Y's
        # now): the payload
        # restores the slots, so expecting them empty must fail and name what it read.
        marker="(selftest: must fail)"
        case "$after" in
            *minecraft:oak_log*|*minecraft:oak_planks*)
                fail "W selftest: expected empty slots, the placed interface holds what it carried: $after $marker" ;;
            *) echo "  W selftest: the placed interface reads empty: $after" >&2 ;;
        esac
    else
        case "$after" in
            *minecraft:oak_log*) ;;
            *) fail "W the placed interface lost the two logs it carried: $after" ;;
        esac
        case "$after" in
            *minecraft:oak_planks*) echo "  W restored slots: $after" >&2 ;;
            *) fail "W the placed interface lost the result it carried: $after" ;;
        esac
    fi

    echo "== X: the settings screen's priority button =="
    # Gap 3's settings row, the priority field (upstream's part priority; gap 5's
    # engine half landed in 0.2.11): the screen's third button sets the priority
    # the NEXT request carries. Two clicks set 2, the request's job line names it,
    # and a request after that carries none.
    scene_eighteen
    ctl command "execute in minecraft:the_end run tp @s $((X17 - 2)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:oak_log 16 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X17" $Y 0 minecraft:oak_log 16)
    expect_reply "inserted 16" "X feed logs"
    # The screen must be open before any click: a click in the world instead of
    # the menu can break the interface under the player (measured: run
    # 50984453474, where the interact did not open it and the two clicks left
    # "no crafting interface there"). Retried, then the phase fails cleanly.
    opened=false
    for _ in 1 2 3; do
        ctl interact "$X17" $Y 0 >/dev/null
        ctl wait 10 >/dev/null
        screen=$(ctl screen)
        if jq -e '.screen == "container"' <<<"$screen" >/dev/null; then opened=true; break; fi
    done
    [ "$opened" = true ] \
        || fail "X the interface's screen did not open: $(jq -c '{screen,container,title}' <<<"$screen")"
    origin=$(gui_origin || true)
    if [ -n "$origin" ]; then
        read -r ox oy <<<"$origin"
        for _ in 1 2; do
            ctl click-at $((ox + 8 + 80)) $((oy + 204 + 8)) >/dev/null
            ctl wait 10 >/dev/null
        done
        echo "  X clicked the priority button twice at $((ox + 8 + 80)),$((oy + 204 + 8)) (screen origin $ox,$oy)" >&2
        if [ -n "${SHOT_DIR:-}" ]; then
            mkdir -p "$SHOT_DIR"
            ctl screenshot "$SHOT_DIR/interface-priority-button.png" >/dev/null 2>&1 || true
        fi
    else
        echo "  X no screenshot: the priority button is not clicked; the command below proves the setting" >&2
        REPLY=$(ic priority "$X17" $Y 0 2)
        expect_reply "priority 2" "X fallback set"
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    [ "$(block_name "$X17" $Y 0)" = "integratedcrafting:part_interface_crafting" ] \
        || fail "X the interface at $X17 is gone before the request: $(block_name "$X17" $Y 0)"
    REPLY=$(ic request "$X17" $Y 0 minecraft:oak_planks 32)
    expect_reply "job 1 accepted" "X request at the pending priority"
    REPLY=$(ic status "$X17" $Y 0)
    if [ "$SELFTEST" = prioritybutton ]; then
        # The inverted leg (0.2.18's; SELFTEST=1 is phase Y's now): the button set 2,
        # so expecting a plain request must fail and name the observed priority.
        case "$REPLY" in
            *", priority 2"*) fail "X selftest: expected priority 0, the readout names priority 2: $REPLY (selftest: must fail)" ;;
            *) echo "  X selftest: no priority named: $REPLY" >&2 ;;
        esac
    else
        expect_reply ", priority 2" "X the pending priority reached the job"
    fi
    for _ in $(seq 1 100); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X17" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  X status after the priority job: $REPLY" >&2 ;;
        *) fail "the priority job never finished: $REPLY" ;;
    esac
    if [ "$SELFTEST" != prioritybutton ]; then
        # The pending priority was spent: the next request is plain and names none.
        REPLY=$(ic request "$X17" $Y 0 minecraft:oak_planks 32)
        expect_reply "job 2 accepted" "X plain request"
        REPLY=$(ic status "$X17" $Y 0)
        case "$REPLY" in
            *"job 2:"*priority*) fail "X the plain request named a priority: $REPLY" ;;
            *"job 2:"*) echo "  X the plain request carries no priority: $REPLY" >&2 ;;
            *) fail "X the plain request is not running: $REPLY" ;;
        esac
        REPLY=$(ic cancel "$X17" $Y 0)
        expect_reply "1 job(s) cancelled" "X cancel the plain job"
    fi

    echo "== Y: a blocked job is refilled from the bound container =="
    # The bound container's second duty (the first is phase K): a running job that
    # loses an ingredient to an outside change blocks with its deficit, and the chest
    # beside the interface refills it so the job finishes. Two logs pay for eight
    # planks; one of them is replaced with one by a command (the hopper a player
    # would use) before the first craft completes, so the second craft blocks; the
    # readout names the blocked job with its one missing log, one log in the chest
    # is pulled in, and the job completes into that chest.
    scene_nineteen
    ctl command "execute in minecraft:the_end run tp @s $((X18 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:oak_log 2 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X18" $Y 0 minecraft:oak_log 2)
    expect_reply "inserted 2" "Y feed logs"
    REPLY=$(ic request "$X18" $Y 0 minecraft:oak_planks 8)
    expect_reply "job 1 accepted for 8 x minecraft:oak_planks" "Y request"
    # Take one log out at once, before the first craft can complete: the slot
    # holds the two the job reserved, so replacing it with one leaves exactly
    # the deficit the first craft will create. (Polling for `craft 1/2` first
    # was a race: the status round trip can span the second craft's completion
    # and idle the job - measured, the inverted leg lost it three times.)
    ctl command "execute in minecraft:the_end run item replace block $X18 $Y 0 container.0 with minecraft:oak_log 1" >/dev/null
    ctl wait 6 >/dev/null
    for _ in $(seq 1 10); do
        REPLY=$(ic status "$X18" $Y 0)
        case "$REPLY" in *blocked*) break ;; esac
    done
    expect_reply "blocked job 1" "Y the job blocks"
    expect_reply "missing 1 x" "Y the deficit names one log"
    expect_reply "(have 0)" "Y the deficit's have"
    # The refill: one log in the chest beside it. The chest's first slot holds the
    # planks the first craft pushed there, so the log goes in the second.
    ctl command "execute in minecraft:the_end run item replace block $((X18 + 1)) $Y 0 container.1 with minecraft:oak_log 1" >/dev/null
    ctl wait 6 >/dev/null
    for _ in $(seq 1 40); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X18" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  Y status after the refill: $REPLY" >&2 ;;
        *) fail "the refilled job never finished: $REPLY" ;;
    esac
    if [ "$SELFTEST" = refill ]; then
        # The inverted leg (0.2.19's; SELFTEST=refill keeps it, SELFTEST=1 is
        # phase Z's now): the refill finished the job, so expecting the blocked
        # shape must fail and name the state actually observed.
        case "$REPLY" in
            *blocked*) echo "  Y selftest: still blocked: $REPLY" >&2 ;;
            *) fail "Y selftest: expected the blocked shape after the refill, observed running/idle: $REPLY (selftest: must fail)" ;;
        esac
    fi
    bound_after=$(console_chat "data get block $((X18 + 1)) $Y 0 Items")
    planks=$(chest_count "$bound_after" "minecraft:oak_planks")
    [ "$planks" -eq 8 ] \
        || fail "the bound chest holds $planks planks after the refill, expected 8: $bound_after"
    logs=$(chest_count "$bound_after" "minecraft:oak_log")
    [ "$logs" -eq 0 ] \
        || fail "the bound chest still holds $logs logs after the refill: $bound_after"
    echo "  Y bound chest: $planks planks and no logs: $bound_after" >&2

    echo "== Z: a full result row blocks the job and one drained slot finishes it =="
    # The result side: every result slot holds another item, so the first craft
    # cannot place its output - `output full`, and nothing is consumed. Draining
    # one slot lets the first craft land there and the second merge into it.
    scene_twenty
    ctl command "execute in minecraft:the_end run tp @s $((X19 - 2)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:oak_log 2 >/dev/null
    ctl wait 6 >/dev/null
    for slot in 9 10 11 12; do
        ctl command "execute in minecraft:the_end run item replace block $X19 $Y 0 container.$slot with minecraft:cobblestone 64" >/dev/null
    done
    ctl wait 10 >/dev/null
    REPLY=$(ic feed "$X19" $Y 0 minecraft:oak_log 2)
    expect_reply "inserted 2" "Z feed logs"
    REPLY=$(ic request "$X19" $Y 0 minecraft:oak_planks 8)
    expect_reply "job 1 accepted for 8 x minecraft:oak_planks" "Z request"
    # The first craft runs its twenty ticks and cannot place its four planks.
    for _ in $(seq 1 10); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X19" $Y 0)
        case "$REPLY" in *blocked*) break ;; esac
    done
    expect_reply "blocked job 1" "Z the job blocks"
    expect_reply "blocked: output full" "Z the blocked reason"
    held=$(console_chat "data get block $X19 $Y 0 ic_slots")
    case "$held" in
        *minecraft:oak_log*) echo "  Z the ingredients are kept while blocked: $held" >&2 ;;
        *) fail "Z the blocked craft consumed the logs: $held" ;;
    esac
    # The block's own `status` state names the blocked queue (phase V proved
    # running/idle): one aggregate value, written from the engine at the tick's
    # end, so a refused craft reads `blocked` - the readout's own word.
    local block_state states_seen left_blocked
    ctl wait 2 >/dev/null
    block_state=$(interface_status "$X19" $Y 0)
    echo "  Z block state while blocked: status=${block_state:-unparsed}" >&2
    if [ "$SELFTEST" = blockedstate ]; then
        # The block-state inversion, kept under its name (SELFTEST=1 is phase
        # M's now): the queue is blocked, so expecting running
        # must fail and name the state the block actually carries.
        [ "$block_state" = running ] \
            || fail "Z selftest: expected running, the block state reads '${block_state:-nothing}' while the job is blocked (selftest, must fail)"
    else
        [ "$block_state" = blocked ] \
            || fail "Z the block state reads '${block_state:-nothing}' while the job is blocked, expected blocked"
    fi
    # A frame of the interface's own screen while blocked, in the same leg.
    ctl interact "$X19" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-blocked.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $X19 $Y 0 container.9 with air" >/dev/null
    # Poll the state through the drain: it must leave `blocked` and end `idle`.
    # The `running` value in between is sampled and echoed, not required: a poll
    # can miss the twenty-tick craft window on a loaded runner.
    states_seen=''
    left_blocked=0
    for _ in $(seq 1 40); do
        ctl wait 5 >/dev/null
        block_state=$(interface_status "$X19" $Y 0)
        states_seen="$states_seen ${block_state:-unparsed}"
        case "$block_state" in
            blocked|'') ;;
            *) left_blocked=1 ;;
        esac
        REPLY=$(ic status "$X19" $Y 0)
        if [ "$left_blocked" = 1 ] && [ "$block_state" = idle ]; then
            case "$REPLY" in *idle*) break ;; esac
        fi
    done
    echo "  Z block state after the drain: seen[$states_seen] -> status=${block_state:-unparsed}" >&2
    [ "$left_blocked" = 1 ] \
        || fail "Z the block state never left 'blocked' after the drain: seen[$states_seen]"
    [ "$block_state" = idle ] \
        || fail "Z the block state reads '${block_state:-nothing}' after the job finished, expected idle: seen[$states_seen]"
    if [ "$SELFTEST" = outputfull ]; then
        # The inverted leg (0.2.19's; SELFTEST=1 belongs to phase O2 now): the drained
        # slot finished the job, so expecting the blocked shape must fail and name the
        # state seen.
        case "$REPLY" in
            *blocked*) echo "  Z selftest: still blocked: $REPLY" >&2 ;;
            *) fail "Z selftest: expected the blocked shape after the drain, observed idle: $REPLY (selftest, must fail)" ;;
        esac
    fi
    case "$REPLY" in
        *idle*) echo "  Z status after the drain: $REPLY" >&2 ;;
        *) fail "the drained job never finished: $REPLY" ;;
    esac
    slots=$(console_chat "data get block $X19 $Y 0 ic_slots")
    planks=$( { grep -o 'item: "minecraft:oak_planks", count: [0-9]*' <<<"$slots" || true; } \
        | sed 's/.*count: //' | awk '{ total += $1 } END { print total + 0 }')
    [ "$planks" -eq 8 ] \
        || fail "Z the interface holds $planks planks after the drain, expected 8: $slots"
    logs=$( { grep -o 'item: "minecraft:oak_log"' <<<"$slots" || true; } | wc -l)
    [ "$logs" -eq 0 ] \
        || fail "Z the interface still holds $logs logs after the crafts: $slots"
    echo "  Z result slots: $planks planks and no logs: $slots" >&2

    echo "== O2: the bound machine (smoker) runs its own recipe type =="
    # The smoker is the second fast machine: it runs minecraft:smoking, so the
    # beef's 200-tick file recipe is a 100-tick cook. A readout naming 200 - or a
    # smelting recipe - would mean the furnace's table was used for the smoker.
    # The beef is fed to the interface, not the smoker: the interface moves it
    # into the smoker's input face itself, so this proves the feed half too.
    local cooked beef_left beef_taken
    scene_twenty_one
    ctl command "execute in minecraft:the_end run tp @s $((X20 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X20 + 1)) $Y 0 container.1 with minecraft:coal 8" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:beef 1 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X20" $Y 0 minecraft:beef 1)
    expect_reply "inserted 1" "O2 feed beef"
    REPLY=$(ic request "$X20" $Y 0 minecraft:cooked_beef 1)
    expect_reply "job 1 accepted for 1 x minecraft:cooked_beef" "O2 request"
    # The interface feeds the beef into the smoker first; poll until the step cooks.
    for _ in $(seq 1 30); do
        REPLY=$(ic status "$X20" $Y 0)
        case "$REPLY" in *"machine cooking"*) break ;; esac
        ctl wait 5 >/dev/null
    done
    expect_reply "machine cooking" "O2 machine step"
    expect_reply "minecraft:cooked_beef_from_smoking" "O2 the smoking recipe is the one chosen"
    expect_reply "/100" "O2 the smoker's own cooking time"
    case "$REPLY" in
        *"/200"*) fail "O2 the readout names 200 ticks: the furnace's smelting recipe was chosen over the smoker's smoking one: $REPLY" ;;
        *) echo "  O2 machine step: $REPLY" >&2 ;;
    esac
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X20" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  O2 status after the smoker: $REPLY" >&2 ;;
        *) fail "the smoker job never finished: $REPLY" ;;
    esac
    expect_in_chest "$X20" $((Y - 2)) 0 "minecraft:cooked_beef" 1
    cooked=$(chest_count "$(console_chat "data get block $X20 $((Y - 2)) 0 Items")" minecraft:cooked_beef)
    if [ "$SELFTEST" = smoker ]; then
        # The inverted leg (0.2.19's; SELFTEST=1 belongs to phase Z2 now): the
        # smoker did cook the beef, so expecting none must fail and name what it saw.
        fail "O2 selftest: expected zero cooked beef, observed $cooked in the chest (selftest: must fail)"
    fi
    beef_left=$(smoker_count minecraft:beef)
    beef_taken=$(smoker_count minecraft:cooked_beef)
    [ "$beef_left" -eq 0 ] \
        || fail "the smoker still holds $beef_left beef after the job"
    [ "$beef_taken" -eq 0 ] \
        || fail "the smoker still holds $beef_taken cooked beef: the interface did not take it"
    echo "  O2 charged smoker: beef consumed, output taken" >&2

    echo "== Z2: a stacked ingredient that cannot leave its cell blocks with ingredient slots full =="
    # The input side: the honey block needs four honey-bottle cells. One stack
    # pays all four without emptying (16 -> 12), so the four glass-bottle
    # remainders need four empty slots and find three. The craft is refused
    # whole (`ingredient slots full`) and consumes nothing; draining one more
    # slot lets it finish with one honey block and four bottles.
    local bottles block honey held slots
    scene_twenty_two
    ctl command "execute in minecraft:the_end run tp @s $((X21 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $X21 $Y 0 container.0 with minecraft:honey_bottle 16" >/dev/null
    for slot in 1 2 3 4 5; do
        ctl command "execute in minecraft:the_end run item replace block $X21 $Y 0 container.$slot with minecraft:cobblestone 64" >/dev/null
    done
    ctl wait 10 >/dev/null
    REPLY=$(ic request "$X21" $Y 0 minecraft:honey_block 1)
    expect_reply "job 1 accepted for 1 x minecraft:honey_block" "Z2 request"
    # The craft runs its twenty ticks and cannot store its four bottles.
    for _ in $(seq 1 10); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X21" $Y 0)
        case "$REPLY" in *blocked*) break ;; esac
    done
    if [ "$SELFTEST" = inputfull ]; then
        # The inverted leg (0.2.20's named form; SELFTEST=1 belongs to phase Q2 now):
        # it expects the honey block while the craft is refused with the full
        # ingredient slots, so it must fail and name the refusal.
        fail "Z2 selftest: expected the honey block, observed the refusal: $REPLY (selftest: must fail)"
    fi
    expect_reply "blocked job 1" "Z2 the job blocks"
    expect_reply "blocked: ingredient slots full" "Z2 the blocked reason"
    held=$(console_chat "data get block $X21 $Y 0 ic_slots")
    got=$({ grep -o 'item: "minecraft:honey_bottle", count: [0-9]*' <<<"$held" || true; } \
        | sed 's/.*count: //' | awk '{ total += $1 } END { print total + 0 }')
    [ "$got" -eq 16 ] \
        || fail "Z2 the blocked craft changed the honey bottles: holds $got, expected 16: $held"
    echo "  Z2 the ingredients are kept while blocked: $held" >&2
    # The frame: the interface's own screen, its slots as the block holds them.
    ctl interact "$X21" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-input-full.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $X21 $Y 0 container.1 with air" >/dev/null
    ctl wait 6 >/dev/null
    for _ in $(seq 1 40); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X21" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  Z2 status after the drain: $REPLY" >&2 ;;
        *) fail "the input-full job never finished after the drain: $REPLY" ;;
    esac
    slots=$(console_chat "data get block $X21 $Y 0 ic_slots")
    block=$({ grep -o 'item: "minecraft:honey_block", count: [0-9]*' <<<"$slots" || true; } \
        | sed 's/.*count: //' | awk '{ total += $1 } END { print total + 0 }')
    [ "$block" -eq 1 ] \
        || fail "Z2 the interface holds $block honey blocks after the drain, expected 1: $slots"
    bottles=$({ grep -o 'item: "minecraft:glass_bottle", count: [0-9]*' <<<"$slots" || true; } \
        | sed 's/.*count: //' | awk '{ total += $1 } END { print total + 0 }')
    [ "$bottles" -eq 4 ] \
        || fail "Z2 the interface holds $bottles glass bottles after the craft, expected 4: $slots"
    honey=$({ grep -o 'item: "minecraft:honey_bottle", count: [0-9]*' <<<"$slots" || true; } \
        | sed 's/.*count: //' | awk '{ total += $1 } END { print total + 0 }')
    [ "$honey" -eq 12 ] \
        || fail "Z2 the interface holds $honey honey bottles after the craft, expected 12: $slots"
    echo "  Z2 after the drain: 1 honey block, 4 glass bottles, honey 12: $slots" >&2

    echo "== Q2: the queue cap: the ninth request is refused, one cancel lets it in =="
    # The queue cap (MAX_QUEUE = 8, a review fix): eight jobs of 64 planks each
    # reserve sixteen logs apiece, so the 128 fed logs are exactly spent and the
    # ninth request is refused by name before any reservation check. Cancelling
    # one job releases its logs, and the same request is accepted.
    #
    # The comparator beside the interface reads the queue's ceiling in the same
    # scene: (7 + jobs).min(15), so a full queue is 15 and one job less is 14 -
    # the cap is exactly where the ceiling saturates.
    local queued level
    scene_twenty_three
    ctl command "execute in minecraft:the_end run tp @s $((X22 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl give minecraft:oak_log 128 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X22" $Y 0 minecraft:oak_log 128)
    expect_reply "inserted 128" "Q2 feed 128 logs"
    for n in $(seq 1 8); do
        REPLY=$(ic request "$X22" $Y 0 minecraft:oak_planks 64)
        expect_reply "job $n accepted for 64 x minecraft:oak_planks" "Q2 request $n"
    done
    # Eight jobs queued: 7 + 8 = 15, the comparator's ceiling (MAX_QUEUE exactly
    # fills its range). Read from the wire: a comparator carries only `powered`,
    # its analogue level is the wire's `power` (as phase U reads it).
    [ "$(block_name $((X22 + 1)) $Y 0)" = "minecraft:comparator" ] \
        || fail "Q2 the comparator is not beside the interface at $((X22 + 1)),$Y,0"
    level=$(wire_power $((X22 + 2)) $Y 0)
    echo "  Q2 comparator with eight jobs: power=${level:-unparsed}" >&2
    [ "$level" = 15 ] \
        || fail "Q2 the comparator reads ${level:-nothing} with eight jobs, expected 15 ((7 + 8) capped at 15)"
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl look-at-block $((X22 + 1)) $Y 0 west >/dev/null 2>&1 || true
        ctl wait 2 >/dev/null
        ctl screenshot "$SHOT_DIR/interface-queue-comparator-15.png" >/dev/null 2>&1 || true
    fi
    REPLY=$(ic cancel "$X22" $Y 0 2)
    expect_reply "job 2 cancelled" "Q2 cancel one job"
    ctl wait 10 >/dev/null
    level=$(wire_power $((X22 + 2)) $Y 0)
    echo "  Q2 comparator after one cancel: power=${level:-unparsed}" >&2
    if [ "$SELFTEST" = queuecomparator ]; then
        # The comparator ceiling's inversion, kept under its name (SELFTEST=1
        # belongs to phase Z now): the cancelled job left the queue, so the
        # comparator dropped to 14; expecting the full-queue 15 must fail and
        # name what it read.
        [ "$level" = 15 ] \
            || fail "Q2 selftest: expected the full-queue level 15 after the cancel, the comparator reads ${level:-nothing} (selftest: must fail)"
    else
        [ "$level" = 14 ] \
            || fail "Q2 the comparator reads ${level:-nothing} after one cancel, expected 14 (7 + 7)"
    fi
    if [ -n "${SHOT_DIR:-}" ]; then
        ctl screenshot "$SHOT_DIR/interface-queue-comparator-14.png" >/dev/null 2>&1 || true
    fi
    REPLY=$(ic request "$X22" $Y 0 minecraft:oak_planks 64)
    if [ "$SELFTEST" = queuecap ]; then
        # The cap's own inversion, kept under its name: the cancelled job released
        # its slot and its logs, so the same request is accepted; expecting the
        # refusal must fail and name the acceptance.
        case "$REPLY" in
            *"the queue is full"*) echo "  Q2 selftest: still refused: $REPLY" >&2 ;;
            *) fail "Q2 selftest: expected the refusal after the cancel, observed the acceptance: $REPLY (selftest: must fail)" ;;
        esac
    else
        expect_reply "job 9 accepted for 64 x minecraft:oak_planks" "Q2 the freed slot is usable"
    fi
    REPLY=$(ic request "$X22" $Y 0 minecraft:oak_planks 64)
    expect_reply "the queue is full (8 jobs)" "Q2 the ninth request is refused by name"
    REPLY=$(ic status "$X22" $Y 0)
    queued=$(grep -o 'job [0-9]*:' <<<"$REPLY" | wc -l)
    [ "$queued" -eq 8 ] \
        || fail "Q2 the readout names $queued jobs, expected 8: $REPLY"
    echo "  Q2 the readout names eight jobs: $REPLY" >&2
    # The frame: the interface's own screen over the full queue, its slots holding
    # the fed logs, taken in the same default leg as every other shot.
    ctl interact "$X22" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-queue-full.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null

    echo "== AA: the queue survives a chunk unload and reload =="
    # The queue lives in the block entity's saved compound, so leaving the
    # interface's chunk far enough behind unloads it (the game saves the block
    # entity) and coming back loads it again (the block entity reads its
    # compound). Two accepted jobs must keep their ids and progress across the
    # round trip, and both products must reach the chest.
    #
    # Each job is sixteen planks, not the brief's eight: both stay in flight for
    # eighty ticks, so neither can finish while the unload is polled (an
    # eight-plank job is forty ticks and could complete before the chunk drops,
    # which would make the "same two jobs" read a race).
    scene_twenty_four
    ctl command "execute in minecraft:the_end run tp @s $((X23 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:oak_log 8 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X23" $Y 0 minecraft:oak_log 8)
    expect_reply "inserted 8" "AA feed logs"
    REPLY=$(ic request "$X23" $Y 0 minecraft:oak_planks 16)
    expect_reply "job 1 accepted for 16 x minecraft:oak_planks" "AA request job 1"
    REPLY=$(ic request "$X23" $Y 0 minecraft:oak_planks 16)
    expect_reply "job 2 accepted for 16 x minecraft:oak_planks" "AA request job 2"
    REPLY=$(ic status "$X23" $Y 0)
    expect_reply "running job 1" "AA one job runs"
    expect_reply "(1 queued)" "AA the second waits"
    expect_reply "job 2: queued" "AA the second is queued"
    craft_before=$(sed -n 's/.*job 1:.*craft \([0-9]*\)\/.*/\1/p' <<<"$REPLY")
    [ -n "$craft_before" ] || fail "AA the readout names no craft count for job 1: $REPLY"
    # The far platform: forceloaded so the fill lands without the player, then
    # the player stands on it - the interface's chunk keeps no ticket.
    FAR_X=2512
    ctl command "execute in minecraft:the_end run forceload add $FAR_X 0" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run fill $((FAR_X - 4)) 100 -4 $((FAR_X + 4)) 100 4 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run fill $((FAR_X - 4)) $Y -4 $((FAR_X + 4)) 104 4 minecraft:air" >/dev/null
    ctl wait 6 >/dev/null
    ctl command "execute in minecraft:the_end run tp @s $FAR_X.5 $Y 0.5" >/dev/null
    local loaded aa_state craft_after
    loaded=true
    for _ in $(seq 1 100); do
        loaded=$(ctl block "$X23" $Y 0 | jq -r '.loaded // false')
        [ "$loaded" = false ] && break
        ctl wait 5 >/dev/null
    done
    [ "$loaded" = false ] \
        || fail "AA the interface's chunk stayed loaded while the player was away"
    echo "  AA the interface's chunk unloaded while away" >&2
    ctl command "execute in minecraft:the_end run tp @s $((X23 - 1)).5 $Y 0.5" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run forceload remove $FAR_X 0" >/dev/null
    REPLY=$(ic status "$X23" $Y 0)
    case "$REPLY" in
        *"job 1:"*) ;;
        *) fail "AA job 1 is gone after the reload: $REPLY" ;;
    esac
    case "$REPLY" in
        *"job 2:"*) ;;
        *) fail "AA job 2 is gone after the reload: $REPLY" ;;
    esac
    craft_after=$(sed -n 's/.*job 1:.*craft \([0-9]*\)\/.*/\1/p' <<<"$REPLY")
    if [ -n "$craft_after" ] && [ "$craft_after" -ge 1 ] && [ "$craft_after" -ge "$craft_before" ]; then
        echo "  AA job 1 kept its progress: craft $craft_before -> $craft_after" >&2
    else
        fail "AA job 1 lost its progress: craft $craft_before before, '${craft_after:-none}' after: $REPLY"
    fi
    aa_state=$(interface_status "$X23" $Y 0)
    echo "  AA block state after the reload: status=${aa_state:-unparsed}" >&2
    if [ "$SELFTEST" = chunkunload ]; then
        # Phase AA's inversion (kept under its own name since phase AB took
        # SELFTEST=1): the queue is running after the reload, so expecting idle
        # must fail and name the state and the running job.
        [ "$aa_state" = idle ] \
            || fail "AA selftest: expected idle after the reload, the block state reads '${aa_state:-nothing}': $REPLY (selftest: must fail)"
    else
        [ "$aa_state" = running ] \
            || fail "AA the block state reads '${aa_state:-nothing}' after the reload, expected running: $REPLY"
    fi
    # The frame, in the same default leg.
    ctl interact "$X23" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-after-reload.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    for _ in $(seq 1 80); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X23" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  AA status after the queue: $REPLY" >&2 ;;
        *) fail "AA the queue never finished after the reload: $REPLY" ;;
    esac
    expect_in_chest "$X23" $((Y - 2)) 0 minecraft:oak_planks 32

    echo "== AB: the queue survives a world save and relaunch =="
    # The chunk unload (phase AA) proved the block entity's saved compound is
    # read back when its chunk loads again. This is the disk form: `ctl quit`
    # saves the world, and a fresh launch of the same world reads the interface
    # back from the region files - the queue, the slots and the settings all
    # come from disk.
    #
    # Each job is sixty-four planks (sixteen crafts), not the brief's sixteen:
    # the closing save keeps the server ticking for a measured ~10 crafts, so a
    # shorter job can finish inside the shutdown and make a "job 1 is still
    # there" assertion a race, not a proof. The final chest total is the part
    # that is exact whatever the window does: 128 planks exist only if every
    # craft of both jobs ran across the boundary.
    scene_twenty_five
    ctl command "execute in minecraft:the_end run tp @s $((X24 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:oak_log 40 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X24" $Y 0 minecraft:oak_log 40)
    expect_reply "inserted 40" "AB feed logs"
    REPLY=$(ic request "$X24" $Y 0 minecraft:oak_planks 64)
    expect_reply "job 1 accepted for 64 x minecraft:oak_planks" "AB request job 1"
    REPLY=$(ic request "$X24" $Y 0 minecraft:oak_planks 64)
    expect_reply "job 2 accepted for 64 x minecraft:oak_planks" "AB request job 2"
    REPLY=$(ic status "$X24" $Y 0)
    expect_reply "interface at $X24,$Y,0" "AB the readout is this interface"
    expect_reply "running job 1" "AB one job runs"
    expect_reply "(1 queued)" "AB the second waits"
    expect_reply "job 2: queued" "AB the second is queued"
    run_before=$(sed -n 's/.*running job \([0-9]*\).*/\1/p' <<<"$REPLY" | head -1)
    craft_before=$(sed -n "s/.*job $run_before:.*craft \([0-9]*\)\/.*/\1/p" <<<"$REPLY")
    [ -n "$run_before" ] && [ -n "$craft_before" ] \
        || fail "AB the readout names no running job or craft count: $REPLY"
    # Quit: the game saves the world on the way out; a fresh launch of the same
    # world name opens that save (the world folder, not the chunk's unload save).
    # The pause screen does not stop the server's closing save from ticking
    # (measured), so the assertions below are written for a window that advances
    # the queue instead of assuming the pre-quit read is the saved state.
    ctl quit >/dev/null 2>&1 || true
    sleep 3
    launch
    # The relaunched game is a new event stream: re-anchor the chat marker before
    # reading a reply, or an old line could pass for this one.
    set_mark "$(mark)"
    REPLY=$(ic status "$X24" $Y 0)
    expect_reply "interface at $X24,$Y,0" "AB the readout is this interface after the relaunch"
    case "$REPLY" in
        *"job 2:"*) ;;
        *) fail "AB job 2 is gone after the relaunch: $REPLY" ;;
    esac
    run_after=$(sed -n 's/.*running job \([0-9]*\).*/\1/p' <<<"$REPLY" | head -1)
    craft_after=$(sed -n "s/.*job $run_after:.*craft \([0-9]*\)\/.*/\1/p" <<<"$REPLY")
    [ -n "$run_after" ] && [ -n "$craft_after" ] \
        || fail "AB the readout names no running job or craft count after the relaunch: $REPLY"
    if [ "$run_after" = "$run_before" ]; then
        [ "$craft_after" -ge "$craft_before" ] \
            || fail "AB job $run_after lost its progress: craft $craft_before before, $craft_after after: $REPLY"
        echo "  AB job $run_after kept its progress: craft $craft_before -> $craft_after" >&2
    else
        # Legitimate: the shutdown window finished the first job. The next one
        # can only be past craft 0 if its saved progress was restored.
        [ "$run_after" -gt "$run_before" ] \
            || fail "AB the running job went backwards: $run_before -> $run_after: $REPLY"
        [ "$craft_after" -ge 1 ] \
            || fail "AB job $run_after shows no progress after the relaunch, so the saved queue was not restored: $REPLY"
        echo "  AB job $run_before finished during the shutdown; job $run_after resumed at craft $craft_after" >&2
    fi
    ab_state=$(interface_status "$X24" $Y 0)
    echo "  AB block state after the relaunch: status=${ab_state:-unparsed}" >&2
    if [ "$SELFTEST" = relaunch ]; then
        # Phase AB's inversion (kept under its own name since phase AC took
        # SELFTEST=1): the queue is running after the relaunch, so expecting
        # idle must fail and name the state and the running job.
        [ "$ab_state" = idle ] \
            || fail "AB selftest: expected idle after the relaunch, the block state reads '${ab_state:-nothing}': $REPLY (selftest: must fail)"
    else
        [ "$ab_state" = running ] \
            || fail "AB the block state reads '${ab_state:-nothing}' after the relaunch, expected running: $REPLY"
    fi
    # The frame, in the same default leg.
    ctl interact "$X24" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-after-relaunch.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    for _ in $(seq 1 120); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X24" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  AB status after the queue: $REPLY" >&2 ;;
        *) fail "AB the queue never finished after the relaunch: $REPLY" ;;
    esac
    ab_chest=""
    for _ in $(seq 1 120); do
        ctl wait 10 >/dev/null
        ab_chest=$(block_count "$X24" $((Y - 2)) 0 minecraft:oak_planks)
        [ "$ab_chest" -le 128 ] \
            || fail "AB the chest holds $ab_chest planks, more than the 128 the two jobs made"
        [ "$ab_chest" -eq 128 ] && break
    done
    [ "$ab_chest" -eq 128 ] \
        || fail "AB the chest never held the two jobs' 128 planks: $ab_chest"
    echo "  AB chest: $ab_chest x minecraft:oak_planks (the whole queue, across the relaunch)" >&2

    echo "== AC: the machine step survives a world save and relaunch =="
    # A furnace job saved mid-cook: the furnace is charged (coal + raw iron) so
    # the request plans a Cook step, the cook count is read, the interface's
    # chunk is left (its block entity unloads and its saved compound freezes),
    # the world is quit and the same world launched again. The cook must resume
    # at N, never restart at 0. The unload before the quit is what makes this
    # deterministic: the closing save keeps the server ticking for more than a
    # 200-tick cook (measured in phase AB: ~10 crafts of 20 ticks).
    scene_twenty_six
    ctl command "execute in minecraft:the_end run tp @s $((X25 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X25 + 1)) $Y 0 container.1 with minecraft:coal 8" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X25 + 1)) $Y 0 container.0 with minecraft:raw_iron 1" >/dev/null
    ctl wait 10 >/dev/null
    REPLY=$(ic request "$X25" $Y 0 minecraft:iron_ingot 1)
    expect_reply "job 1 accepted for 1 x minecraft:iron_ingot" "AC request on a charged furnace"
    local cook_before cook_after ac_state loaded
    cook_before=""
    for _ in $(seq 1 30); do
        REPLY=$(ic status "$X25" $Y 0)
        cook_before=$(sed -n 's/.*machine cooking \([0-9]*\)\/200.*/\1/p' <<<"$REPLY")
        if [ -n "$cook_before" ] && [ "$cook_before" -ge 20 ]; then break; fi
    done
    if [ -z "$cook_before" ] || [ "$cook_before" -lt 20 ]; then
        fail "AC the cook never reached 20 ticks: $REPLY"
    fi
    echo "  AC mid-cook before the quit: machine cooking $cook_before/200" >&2
    # Leave the chunk: an unloaded block entity does not tick during the closing
    # save, so the cook count read above is what reaches the region files (plus
    # the few ticks until the unload).
    FAR_X=$FAR
    # Spectator across the far leg: no gravity, so a spawn over an unloaded
    # chunk cannot drop the player into the void (return_from_far restores
    # creative).
    ctl command "gamemode spectator" >/dev/null
    ctl command "execute in minecraft:the_end run forceload add $FAR_X 0" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run tp @s $FAR_X.5 $Y 0.5" >/dev/null
    loaded=true
    for _ in $(seq 1 100); do
        loaded=$(ctl block "$X25" $Y 0 | jq -r '.loaded // false')
        [ "$loaded" = false ] && break
        ctl wait 5 >/dev/null
    done
    [ "$loaded" = false ] \
        || fail "AC the interface's chunk stayed loaded while the player was away"
    echo "  AC the interface's chunk unloaded before the quit" >&2
    ctl quit >/dev/null 2>&1 || true
    sleep 3
    launch
    # A relaunched game is a new event stream: re-anchor the chat marker.
    set_mark "$(mark)"
    return_from_far "$X25"
    ctl command "execute in minecraft:the_end run forceload remove $FAR_X 0" >/dev/null
    REPLY=$(ic status "$X25" $Y 0)
    case "$REPLY" in
        *"job 1:"*) ;;
        *) fail "AC job 1 is gone after the relaunch: $REPLY" ;;
    esac
    cook_after=$(sed -n 's/.*machine cooking \([0-9]*\)\/200.*/\1/p' <<<"$REPLY")
    if [ "$SELFTEST" = machinelaunch ]; then
        # The cook-resume inversion, kept under its name (SELFTEST=1 is phase
        # L2's): the cook resumed, so a leg expecting a restart must fail and
        # name the count it read.
        if [ -z "$cook_after" ] || [ "$cook_after" -ge "$cook_before" ]; then
            fail "AC selftest: expected a restarted cook, it resumed at ${cook_after:-no cook count} (was $cook_before): $REPLY (selftest, must fail)"
        fi
        echo "  AC selftest: the cook restarted ($cook_before -> $cook_after)" >&2
    else
        if [ -z "$cook_after" ]; then
            fail "AC the readout names no cook after the relaunch: $REPLY"
        fi
        [ "$cook_after" -ge "$cook_before" ] \
            || fail "AC the cook restarted: $cook_before before, $cook_after after: $REPLY"
        echo "  AC the cook resumed: $cook_before -> $cook_after (never a restart at 0)" >&2
    fi
    ac_state=$(interface_status "$X25" $Y 0)
    echo "  AC block state after the relaunch: status=${ac_state:-unparsed}" >&2
    [ "$ac_state" = running ] \
        || fail "AC the block state reads '${ac_state:-nothing}' after the relaunch, expected running: $REPLY"
    # The frame, in the same default leg.
    ctl interact "$X25" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-machine-relaunch.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    for _ in $(seq 1 80); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X25" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  AC status after the queue: $REPLY" >&2 ;;
        *) fail "AC the machine job never finished after the relaunch: $REPLY" ;;
    esac
    expect_in_chest "$X25" $((Y - 2)) 0 "minecraft:iron_ingot" 1
    raw=$(block_count $((X25 + 1)) $Y 0 minecraft:raw_iron)
    [ "$raw" -eq 0 ] \
        || fail "AC the furnace still holds $raw raw iron after the job"

    echo "== AD: the machine step's Feed and Take phases survive a world save and relaunch =="
    # The saved phase is read back from disk. Two legs, each holding the step in
    # the phase it is saved in, so the readout after the relaunch names it:
    #  AD1 Feed: the furnace's input holds a diamond, so the interface's raw iron
    #      cannot be fed in; the readout must still name `machine feeding` after
    #      the relaunch, and clearing the slot lets the ingot reach the chest.
    #      A restart at feed is indistinguishable from a resume here by
    #      definition, which is why the inversion rides AD2.
    #  AD2 Take: the four result slots are full, so the finished cook cannot be
    #      taken; the readout must still name `machine waiting for the output`
    #      after the relaunch. This leg is the slice's inversion (SELFTEST=1): a
    #      phase that restarted at feed would pass the inverted leg.
    scene_twenty_seven
    ctl command "execute in minecraft:the_end run tp @s $((X26 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X26 + 1)) $Y 0 container.1 with minecraft:coal 8" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X26 + 1)) $Y 0 container.0 with minecraft:diamond 1" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:raw_iron 1 >/dev/null
    ctl wait 6 >/dev/null
    feed_near "$X26" minecraft:raw_iron 1
    expect_reply "inserted 1" "AD feed the raw iron"

    REPLY=$(ic request "$X26" $Y 0 minecraft:iron_ingot 1)
    expect_reply "job 1 accepted for 1 x minecraft:iron_ingot" "AD request on a held furnace"
    local phase_before phase_after fed ingots
    phase_before=""
    for _ in $(seq 1 30); do
        ctl wait 5 >/dev/null
        REPLY=$(ic status "$X26" $Y 0)
        phase_before=$(machine_phase_of "$REPLY")
        [ "$phase_before" = "machine feeding" ] && break
    done
    [ "$phase_before" = "machine feeding" ] \
        || fail "AD the step never waited to feed (phase '${phase_before:-none}'): $REPLY"
    fed=$(block_count $((X26 + 1)) $Y 0 minecraft:raw_iron)
    [ "$fed" -eq 0 ] \
        || fail "AD the furnace took $fed raw iron while its input was held"
    echo "  AD the step waits to feed; the held furnace took nothing" >&2
    leave_quit_relaunch "$X26"
    REPLY=$(ic status "$X26" $Y 0)
    case "$REPLY" in
        *"job 1:"*) ;;
        *) fail "AD job 1 is gone after the relaunch: $REPLY" ;;
    esac
    phase_after=$(machine_phase_of "$REPLY")
    [ "$phase_after" = "machine feeding" ] \
        || fail "AD the Feed phase did not survive the relaunch (read '${phase_after:-none}'): $REPLY"
    echo "  AD the Feed phase survived the relaunch: $REPLY" >&2
    # The frame, in the same default leg.
    ctl interact "$X26" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-machine-feed-relaunch.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    # Clear the held input: the feed now succeeds and the ingot must reach the chest.
    ctl command "execute in minecraft:the_end run item replace block $((X26 + 1)) $Y 0 container.0 with air" >/dev/null
    REPLY=""
    for _ in $(seq 1 80); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X26" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  AD status after the feed: $REPLY" >&2 ;;
        *) fail "AD the machine job never finished once the feed was unblocked: $REPLY" ;;
    esac
    set_block "$X26" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X26" $((Y - 2)) 0 "minecraft:chest"
    expect_in_chest "$X26" $((Y - 2)) 0 "minecraft:iron_ingot" 1
    # The next leg holds the Take phase, so the container below goes away again.
    set_block "$X26" $((Y - 2)) 0 "minecraft:air"
    set_block "$X26" $((Y - 1)) 0 "minecraft:air"

    echo "== AD2: the machine step's Take phase survives a world save and relaunch =="
    ctl command "clear @s" >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X26 + 1)) $Y 0 container.1 with minecraft:coal 8" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X26 + 1)) $Y 0 container.0 with minecraft:raw_iron 1" >/dev/null
    ctl wait 10 >/dev/null
    for slot in 9 10 11 12; do
        ctl command "execute in minecraft:the_end run item replace block $X26 $Y 0 container.$slot with minecraft:cobblestone 64" >/dev/null
    done
    ctl wait 10 >/dev/null
    REPLY=$(ic request "$X26" $Y 0 minecraft:iron_ingot 1)
    expect_reply "job 2 accepted for 1 x minecraft:iron_ingot" "AD2 request on a charged furnace"
    phase_before=""
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X26" $Y 0)
        phase_before=$(machine_phase_of "$REPLY")
        [ "$phase_before" = "machine waiting for the output" ] && break
    done
    [ "$phase_before" = "machine waiting for the output" ] \
        || fail "AD2 the step never waited for the output (phase '${phase_before:-none}'): $REPLY"
    ingots=$(block_count $((X26 + 1)) $Y 0 minecraft:iron_ingot)
    [ "$ingots" -eq 1 ] \
        || fail "AD2 the furnace holds $ingots iron ingots before the take, expected 1"
    echo "  AD2 the step waits for the output; the furnace holds its ingot" >&2
    leave_quit_relaunch "$X26"
    REPLY=$(ic status "$X26" $Y 0)
    case "$REPLY" in
        *"job 2:"*) ;;
        *) fail "AD2 job 2 is gone after the relaunch: $REPLY" ;;
    esac
    phase_after=$(machine_phase_of "$REPLY")
    if [ "$SELFTEST" = machinephases ]; then
        # This leg's inversion (SELFTEST=machinephases; SELFTEST=1 belongs to
        # phase AE now): it expects the phase to have restarted at feed, so a
        # resumed Take makes it fail and name the phase it read.
        if [ "$phase_after" = "machine feeding" ]; then
            echo "  AD2 selftest: the phase restarted at feed: $REPLY" >&2
        else
            fail "AD2 selftest: expected the phase to have restarted at feed, it resumed at '${phase_after:-none}': $REPLY (selftest, must fail)"
        fi
    else
        [ "$phase_after" = "machine waiting for the output" ] \
            || fail "AD2 the Take phase did not survive the relaunch (read '${phase_after:-none}'): $REPLY"
        echo "  AD2 the Take phase survived the relaunch: $REPLY" >&2
    fi
    # The frame, in the same default leg.
    ctl interact "$X26" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-machine-take-relaunch.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    # Drain one result slot: the take now succeeds and the ingot reaches the chest.
    ctl command "execute in minecraft:the_end run item replace block $X26 $Y 0 container.9 with air" >/dev/null
    REPLY=""
    for _ in $(seq 1 80); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X26" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  AD2 status after the drain: $REPLY" >&2 ;;
        *) fail "AD2 the machine job never finished after the drain: $REPLY" ;;
    esac
    # Remove the filler so only the ingot is left to move, then lay the hopper.
    for slot in 10 11 12; do
        ctl command "execute in minecraft:the_end run item replace block $X26 $Y 0 container.$slot with air" >/dev/null
    done
    set_block "$X26" $((Y - 1)) 0 "minecraft:hopper[facing=down]"
    set_block "$X26" $((Y - 2)) 0 "minecraft:chest"
    expect_in_chest "$X26" $((Y - 2)) 0 "minecraft:iron_ingot" 1

    echo "== AE: the machine step's missing ingredient blocks it and its return resumes it =="
    # The brief named phase AD's scene (X26); a fresh scene is used instead: after
    # AD's two jobs X26's saved next_job is 3, and the brief's `blocked job 1` id
    # is only deterministic on a fresh interface - its chest also starts empty,
    # so the final exact-count read cannot pass on AD's residue. No relaunch.
    scene_twenty_eight
    ctl command "execute in minecraft:the_end run tp @s $((X27 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X27 + 1)) $Y 0 container.1 with minecraft:coal 8" >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X27 + 1)) $Y 0 container.0 with minecraft:diamond 1" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:raw_iron 2 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X27" $Y 0 minecraft:raw_iron 1)
    expect_reply "inserted 1" "AE feed the raw iron"
    REPLY=$(ic request "$X27" $Y 0 minecraft:iron_ingot 1)
    expect_reply "job 1 accepted for 1 x minecraft:iron_ingot" "AE request on a held furnace"
    local phase held
    phase=""
    for _ in $(seq 1 30); do
        ctl wait 5 >/dev/null
        REPLY=$(ic status "$X27" $Y 0)
        phase=$(machine_phase_of "$REPLY")
        [ "$phase" = "machine feeding" ] && break
    done
    [ "$phase" = "machine feeding" ] \
        || fail "AE the step never waited to feed (phase '${phase:-none}'): $REPLY"
    held=$(slots_count "$(interface_slots "$X27" $Y 0)" minecraft:raw_iron)
    [ "$held" -eq 1 ] \
        || fail "AE the interface holds $held raw iron, expected the one it is about to lose: $(interface_slots "$X27" $Y 0)"
    echo "  AE the step waits to feed; its raw iron is held in the interface" >&2
    # Take the held raw iron out of the interface: the feed can no longer pay.
    ctl command "execute in minecraft:the_end run item replace block $X27 $Y 0 container.0 with air" >/dev/null
    REPLY=""
    for _ in $(seq 1 30); do
        ctl wait 5 >/dev/null
        REPLY=$(ic status "$X27" $Y 0)
        case "$REPLY" in *"blocked job 1"*) break ;; esac
    done
    case "$REPLY" in
        *"blocked job 1"*) ;;
        *) fail "AE the job did not block after the raw iron left: $REPLY" ;;
    esac
    case "$REPLY" in
        *"missing 1 x minecraft:raw_iron"*) ;;
        *) fail "AE the blocked job does not name the missing raw iron: $REPLY" ;;
    esac
    echo "  AE the job blocks: $REPLY" >&2
    if [ "$SELFTEST" = machinefeed ]; then
        # AE's inversion (SELFTEST=1 belongs to phase AF now): it expects the
        # job to have stayed unblocked, so the blocked readout makes it fail
        # and name the reason it read.
        fail "AE selftest: expected the job to stay unblocked, it is blocked: $REPLY (selftest: must fail)"
    fi
    # A frame of the blocked interface, in the same default leg.
    ctl interact "$X27" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-machine-missing.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    # Clear the furnace's input and give the raw iron back: the retry unblocks it,
    # the bridge feeds it, and the ingot must reach the chest.
    ctl command "execute in minecraft:the_end run item replace block $((X27 + 1)) $Y 0 container.0 with air" >/dev/null
    REPLY=$(ic feed "$X27" $Y 0 minecraft:raw_iron 1)
    expect_reply "inserted 1" "AE feed the raw iron back"
    REPLY=""
    for _ in $(seq 1 80); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X27" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  AE status after the resume: $REPLY" >&2 ;;
        *) fail "AE the machine job never finished after the raw iron returned: $REPLY" ;;
    esac
    expect_in_chest "$X27" $((Y - 2)) 0 "minecraft:iron_ingot" 1

    echo "== AF: a blocked machine step is refilled from the bound container =="
    # The two earlier proofs joined: phase Y refilled a blocked crafting-table
    # job from the chest beside the interface, phase AE proved a machine step
    # blocking and resuming from a manual feed. Here the furnace's input is held
    # and the raw iron the step holds is taken out of the interface; the chest
    # WEST of it supplies the deficit and the bridge pulls it back in by itself
    # (no /feed). The chest is filled only after the block is read, as phase Y
    # does, because a pull in the same tick would make the blocked readout a race.
    scene_twenty_nine
    ctl command "execute in minecraft:the_end run tp @s $((X28 - 2)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X28 + 1)) $Y 0 container.1 with minecraft:coal 8" >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X28 + 1)) $Y 0 container.0 with minecraft:diamond 1" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:raw_iron 2 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X28" $Y 0 minecraft:raw_iron 1)
    expect_reply "inserted 1" "AF feed the raw iron"
    REPLY=$(ic request "$X28" $Y 0 minecraft:iron_ingot 1)
    expect_reply "job 1 accepted for 1 x minecraft:iron_ingot" "AF request on a held furnace"
    local phase held chest
    phase=""
    for _ in $(seq 1 30); do
        ctl wait 5 >/dev/null
        REPLY=$(ic status "$X28" $Y 0)
        phase=$(machine_phase_of "$REPLY")
        [ "$phase" = "machine feeding" ] && break
    done
    [ "$phase" = "machine feeding" ] \
        || fail "AF the step never waited to feed (phase '${phase:-none}'): $REPLY"
    held=$(slots_count "$(interface_slots "$X28" $Y 0)" minecraft:raw_iron)
    [ "$held" -eq 1 ] \
        || fail "AF the interface holds $held raw iron, expected the one it is about to lose: $(interface_slots "$X28" $Y 0)"
    echo "  AF the step waits to feed; its raw iron is held in the interface" >&2
    # Take the held raw iron out of the interface: the feed can no longer pay,
    # and the chest west is still empty, so the blocked readout is a stable state.
    ctl command "execute in minecraft:the_end run item replace block $X28 $Y 0 container.0 with air" >/dev/null
    REPLY=""
    for _ in $(seq 1 30); do
        ctl wait 5 >/dev/null
        REPLY=$(ic status "$X28" $Y 0)
        case "$REPLY" in *"blocked job 1"*) break ;; esac
    done
    case "$REPLY" in
        *"blocked job 1"*) ;;
        *) fail "AF the job did not block after the raw iron left: $REPLY" ;;
    esac
    case "$REPLY" in
        *"missing 1 x minecraft:raw_iron"*) ;;
        *) fail "AF the blocked job does not name the missing raw iron: $REPLY" ;;
    esac
    echo "  AF the job blocks: $REPLY" >&2
    # The refill from the bound container: one raw iron in the chest WEST.
    ctl command "execute in minecraft:the_end run item replace block $((X28 - 1)) $Y 0 container.0 with minecraft:raw_iron 1" >/dev/null
    chest="" held=0
    for _ in $(seq 1 30); do
        ctl wait 5 >/dev/null
        chest=$(console_chat "data get block $((X28 - 1)) $Y 0 Items")
        [ "$(chest_count "$chest" minecraft:raw_iron)" -eq 0 ] || continue
        held=$(slots_count "$(interface_slots "$X28" $Y 0)" minecraft:raw_iron)
        [ "$held" -eq 1 ] && break
    done
    [ "$(chest_count "$chest" minecraft:raw_iron)" -eq 0 ] \
        || fail "AF the chest west still holds its raw iron: $chest"
    [ "$held" -eq 1 ] \
        || fail "AF the interface does not hold the pulled raw iron: $(interface_slots "$X28" $Y 0)"
    echo "  AF the chest's raw iron was pulled into the interface: $chest" >&2
    if [ "$SELFTEST" = boundpull ]; then
        # Phase AF's inversion, kept under its name now that SELFTEST=1 is
        # phase AG's: it expects the chest to have kept its raw iron, so the
        # pulled-empty chest makes it fail and name the emptiness.
        fail "AF selftest: expected the chest to keep its raw iron, it is empty: $chest (selftest, must fail)"
    fi
    # A frame of the refilled interface, in the same default leg.
    ctl interact "$X28" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-machine-pulled.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    # The bound chest is empty and would take the ingot before the hopper below
    # could: remove it, so the result leaves the only way left - down.
    set_block $((X28 - 1)) $Y 0 "minecraft:air"
    # Clear the furnace's held input: the step feeds, cooks and takes.
    ctl command "execute in minecraft:the_end run item replace block $((X28 + 1)) $Y 0 container.0 with air" >/dev/null
    REPLY=""
    for _ in $(seq 1 80); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X28" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  AF status after the resume: $REPLY" >&2 ;;
        *) fail "AF the machine job never finished after the refill: $REPLY" ;;
    esac
    expect_in_chest "$X28" $((Y - 2)) 0 "minecraft:iron_ingot" 1

    echo "== AG: the pull is refused while every ingredient slot is full =="
    # The refusal half of phase AF's pull: the chest WEST holds the raw iron the
    # blocked machine step lacks, but every ingredient slot is full of another
    # item, so the bridge's plan_insert wants 0 and takes nothing - the chest
    # keeps its item and the job stays blocked. Draining one slot gives the
    # pull room and the job resumes.
    scene_thirty
    ctl command "execute in minecraft:the_end run tp @s $((X29 - 2)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X29 + 1)) $Y 0 container.1 with minecraft:coal 8" >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X29 + 1)) $Y 0 container.0 with minecraft:diamond 1" >/dev/null
    ctl wait 10 >/dev/null
    # Eight ingredient slots full of another item; the ninth (slot 0) takes the
    # fed raw iron, and is filled too after that raw iron is taken out.
    for slot in 1 2 3 4 5 6 7 8; do
        ctl command "execute in minecraft:the_end run item replace block $X29 $Y 0 container.$slot with minecraft:cobblestone 64" >/dev/null
    done
    ctl wait 10 >/dev/null
    ctl give minecraft:raw_iron 1 >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic feed "$X29" $Y 0 minecraft:raw_iron 1)
    expect_reply "inserted 1" "AG feed the raw iron"
    REPLY=$(ic request "$X29" $Y 0 minecraft:iron_ingot 1)
    expect_reply "job 1 accepted for 1 x minecraft:iron_ingot" "AG request on a held furnace"
    local phase held chest
    phase=""
    for _ in $(seq 1 30); do
        ctl wait 5 >/dev/null
        REPLY=$(ic status "$X29" $Y 0)
        phase=$(machine_phase_of "$REPLY")
        [ "$phase" = "machine feeding" ] && break
    done
    [ "$phase" = "machine feeding" ] \
        || fail "AG the step never waited to feed (phase '${phase:-none}'): $REPLY"
    held=$(slots_count "$(interface_slots "$X29" $Y 0)" minecraft:raw_iron)
    [ "$held" -eq 1 ] \
        || fail "AG the interface holds $held raw iron, expected the one it is about to lose: $(interface_slots "$X29" $Y 0)"
    echo "  AG the step waits to feed; its raw iron is held in the interface" >&2
    # Take the held raw iron out, then fill the freed slot: no ingredient slot
    # can take an item any more, which is the refusal this phase proves.
    ctl command "execute in minecraft:the_end run item replace block $X29 $Y 0 container.0 with air" >/dev/null
    ctl wait 5 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $X29 $Y 0 container.0 with minecraft:cobblestone 64" >/dev/null
    REPLY=""
    for _ in $(seq 1 30); do
        ctl wait 5 >/dev/null
        REPLY=$(ic status "$X29" $Y 0)
        case "$REPLY" in *"blocked job 1"*) break ;; esac
    done
    case "$REPLY" in
        *"blocked job 1"*) ;;
        *) fail "AG the job did not block after the raw iron left: $REPLY" ;;
    esac
    case "$REPLY" in
        *"missing 1 x minecraft:raw_iron"*) ;;
        *) fail "AG the blocked job does not name the missing raw iron: $REPLY" ;;
    esac
    echo "  AG the job blocks: $REPLY" >&2
    # The chest holds what the step lacks; with no slot able to take it, the
    # bridge must leave it there. Filled after the block is read (phase Y's
    # order), because a same-tick pull would make the blocked read a race.
    ctl command "execute in minecraft:the_end run item replace block $((X29 - 1)) $Y 0 container.0 with minecraft:raw_iron 1" >/dev/null
    for _ in $(seq 1 6); do
        ctl wait 5 >/dev/null
    done
    chest=$(console_chat "data get block $((X29 - 1)) $Y 0 Items")
    REPLY=$(ic status "$X29" $Y 0)
    case "$REPLY" in
        *"blocked job 1"*) ;;
        *) fail "AG the job left the blocked state while no slot could take the pull: $REPLY" ;;
    esac
    [ "$(chest_count "$chest" minecraft:raw_iron)" -eq 1 ] \
        || fail "AG the chest west lost its raw iron to a pull that had no room: $chest"
    echo "  AG the pull is refused while the slots are full: $chest" >&2
    if [ "$SELFTEST" = pullrefused ]; then
        # The inverted leg (kept under its name now that SELFTEST=1 is phase AH's):
        # it expects the chest to be empty, so the refused pull (the chest still
        # holding its raw iron) makes it fail and name that raw iron.
        fail "AG selftest: expected the chest to be empty, it still holds its raw iron: $chest (selftest, must fail)"
    fi
    # A frame of the refused interface, in the same default leg.
    ctl interact "$X29" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-machine-pull-refused.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    # Drain one ingredient slot: the pull now has room and takes the chest's item.
    ctl command "execute in minecraft:the_end run item replace block $X29 $Y 0 container.0 with air" >/dev/null
    chest="" held=0
    for _ in $(seq 1 30); do
        ctl wait 5 >/dev/null
        chest=$(console_chat "data get block $((X29 - 1)) $Y 0 Items")
        [ "$(chest_count "$chest" minecraft:raw_iron)" -eq 0 ] || continue
        held=$(slots_count "$(interface_slots "$X29" $Y 0)" minecraft:raw_iron)
        [ "$held" -eq 1 ] && break
    done
    [ "$(chest_count "$chest" minecraft:raw_iron)" -eq 0 ] \
        || fail "AG the chest west still holds its raw iron after a slot was drained: $chest"
    [ "$held" -eq 1 ] \
        || fail "AG the interface does not hold the pulled raw iron: $(interface_slots "$X29" $Y 0)"
    echo "  AG the drained slot let the pull land: $chest" >&2
    # The bound chest is empty and would take the ingot before the hopper below
    # could: remove it, as phase AF does.
    set_block $((X29 - 1)) $Y 0 "minecraft:air"
    # Clear the furnace's held input: the step feeds, cooks and takes.
    ctl command "execute in minecraft:the_end run item replace block $((X29 + 1)) $Y 0 container.0 with air" >/dev/null
    REPLY=""
    for _ in $(seq 1 80); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X29" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  AG status after the resume: $REPLY" >&2 ;;
        *) fail "AG the machine job never finished after the pull: $REPLY" ;;
    esac
    expect_in_chest "$X29" $((Y - 2)) 0 "minecraft:iron_ingot" 1

    echo "== AH: the pull is capped by what the container holds =="
    # The cap half of the pull: the blocked job lacks nine ingots and the chest
    # WEST holds two, so the bridge takes exactly the two and the job stays
    # blocked - the blocked reason is the first one computed, since a failed
    # retry returns before rewriting it (runtime advance) - and seven more,
    # placed later, complete the pull and the job. A furnace step cannot show a
    # partial pull: its deficit is one per craft (machine_feed), which a
    # container holding one always pays in full; the bridge's plan is
    # recipe-agnostic, so a nine-cell recipe is the deficit that can exceed it.
    scene_thirty_one
    ctl command "execute in minecraft:the_end run tp @s $((X30 - 2)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:iron_ingot 9 >/dev/null
    ctl wait 6 >/dev/null
    # The result row is filled first: the first craft then blocks with `output
    # full` instead of completing, so the nine can be taken out mid-job without
    # a race (a late take-out can only leave that stale reason, never a craft).
    for slot in 9 10 11 12; do
        ctl command "execute in minecraft:the_end run item replace block $X30 $Y 0 container.$slot with minecraft:cobblestone 64" >/dev/null
    done
    ctl wait 10 >/dev/null
    REPLY=$(ic feed "$X30" $Y 0 minecraft:iron_ingot 9)
    expect_reply "inserted 9" "AH feed nine iron ingots"
    # The request is sent without waiting for its reply, then the nine are taken
    # out while the job is still running: a blocked job keeps its old reason, so
    # the deficit must be named by a fresh block, not by a retry.
    local before chest held
    before=$(chat_seq)
    say "integratedcrafting request $X30 $Y 0 minecraft:iron_block 1"
    ctl wait 3 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $X30 $Y 0 container.0 with air" >/dev/null
    ctl wait 10 >/dev/null
    REPLY=$(new_chat "$before")
    set_mark "$(mark)"
    expect_reply "job 1 accepted for 1 x minecraft:iron_block" "AH request an iron block"
    REPLY=""
    for _ in $(seq 1 30); do
        ctl wait 5 >/dev/null
        REPLY=$(ic status "$X30" $Y 0)
        case "$REPLY" in *"missing 9 x minecraft:iron_ingot"*) break ;; esac
    done
    case "$REPLY" in
        *"blocked job 1"*) ;;
        *) fail "AH the job did not block after the ingots left: $REPLY" ;;
    esac
    case "$REPLY" in
        *"missing 9 x minecraft:iron_ingot"*) ;;
        *) fail "AH the blocked job does not name the nine missing ingots: $REPLY" ;;
    esac
    echo "  AH the job blocks: $REPLY" >&2
    # Drain the result row: the job is blocked on its ingredients, so the freed
    # room cannot start a craft.
    for slot in 9 10 11 12; do
        ctl command "execute in minecraft:the_end run item replace block $X30 $Y 0 container.$slot with air" >/dev/null
    done
    ctl wait 5 >/dev/null
    set_block $((X30 - 1)) $Y 0 "minecraft:chest"
    # The chest holds two of the nine: the pull takes exactly the two.
    ctl command "execute in minecraft:the_end run item replace block $((X30 - 1)) $Y 0 container.0 with minecraft:iron_ingot 2" >/dev/null
    chest=""
    held=0
    for _ in $(seq 1 30); do
        ctl wait 5 >/dev/null
        chest=$(console_chat "data get block $((X30 - 1)) $Y 0 Items")
        [ "$(chest_count "$chest" minecraft:iron_ingot)" -eq 0 ] || continue
        held=$(slots_count "$(interface_slots "$X30" $Y 0)" minecraft:iron_ingot)
        [ "$held" -eq 2 ] && break
    done
    [ "$(chest_count "$chest" minecraft:iron_ingot)" -eq 0 ] \
        || fail "AH the chest west still holds its ingots after the pull: $chest"
    [ "$held" -eq 2 ] \
        || fail "AH the interface holds $held iron ingots after the pull, expected 2: $(interface_slots "$X30" $Y 0)"
    REPLY=$(ic status "$X30" $Y 0)
    case "$REPLY" in
        *"blocked job 1"*) ;;
        *) fail "AH the job resumed on a partial pull: $REPLY" ;;
    esac
    echo "  AH the partial pull left the job blocked: $REPLY" >&2
    if [ "$SELFTEST" = pullcap ]; then
        # Phase AH's inversion, kept under its name now that SELFTEST=1 is
        # phase AI's: it expects the partial pull to have resumed the job, so
        # the still-blocked job makes it fail and name the reason.
        fail "AH selftest: expected the job to have resumed after the first pull, it is blocked: $REPLY (selftest, must fail)"
    fi
    # A frame of the partially refilled interface, in the same default leg.
    ctl interact "$X30" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-partial-pull.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    # The remaining seven complete the pull; the craft's block leaves for the
    # bound chest at the tick's end.
    ctl command "execute in minecraft:the_end run item replace block $((X30 - 1)) $Y 0 container.0 with minecraft:iron_ingot 7" >/dev/null
    REPLY=""
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X30" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  AH status after the completing pull: $REPLY" >&2 ;;
        *) fail "AH the job never finished after the completing pull: $REPLY" ;;
    esac
    chest=""
    for _ in $(seq 1 20); do
        ctl wait 5 >/dev/null
        chest=$(console_chat "data get block $((X30 - 1)) $Y 0 Items")
        [ "$(chest_count "$chest" minecraft:iron_block)" -eq 1 ] && break
    done
    [ "$(chest_count "$chest" minecraft:iron_block)" -eq 1 ] \
        || fail "AH the bound chest does not hold the crafted block: $chest"
    [ "$(chest_count "$chest" minecraft:iron_ingot)" -eq 0 ] \
        || fail "AH the bound chest still holds ingots: $chest"
    echo "  AH the completing pull crafted: $chest" >&2

    echo "== AI: the push is capped by what the bound container can take =="
    # The other half of the bound container's reach: a result is pushed only as
    # far as the chest has room. Every chest slot holds another item, so a
    # finished job's sixteen planks stay in a result slot; draining one chest
    # slot gives the bridge room and it pushes the whole stack in.
    scene_thirty_two
    ctl command "execute in minecraft:the_end run tp @s $((X31 - 2)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:oak_log 4 >/dev/null
    ctl wait 6 >/dev/null
    # Every chest slot full of another item: no slot can take a plank.
    for slot in $(seq 0 26); do
        ctl command "execute in minecraft:the_end run item replace block $((X31 - 1)) $Y 0 container.$slot with minecraft:cobblestone 64" >/dev/null
    done
    ctl wait 10 >/dev/null
    set_mark "$(mark)"
    REPLY=$(ic feed "$X31" $Y 0 minecraft:oak_log 4)
    expect_reply "inserted 4" "AI feed four logs"
    REPLY=$(ic request "$X31" $Y 0 minecraft:oak_planks 16)
    expect_reply "job 1 accepted for 16 x minecraft:oak_planks" "AI request"
    REPLY=""
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X31" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  AI status after the crafts: $REPLY" >&2 ;;
        *) fail "AI the job never finished: $REPLY" ;;
    esac
    # The chest cannot take the results: a dozen ticks later the result slot
    # still holds the whole sixteen and the chest holds no planks.
    ctl wait 12 >/dev/null
    local held chest_text
    chest_text=$(console_chat "data get block $((X31 - 1)) $Y 0 Items")
    held=$(slots_count "$(interface_slots "$X31" $Y 0)" minecraft:oak_planks)
    [ "$held" -eq 16 ] \
        || fail "AI the interface holds $held planks while the chest is full, expected 16: $(interface_slots "$X31" $Y 0)"
    [ "$(chest_count "$chest_text" minecraft:oak_planks)" -eq 0 ] \
        || fail "AI the full chest took planks anyway: $chest_text"
    echo "  AI the full chest keeps the sixteen planks in a result slot: $chest_text" >&2
    if [ "$SELFTEST" = resultcap ]; then
        # AI's inversion, kept under its name now that SELFTEST=1 is phase AJ's:
        # it expects the result slot to be empty before the drain, so the held
        # planks make it fail and name them.
        fail "AI selftest: expected the result slot to be empty before the drain, it still holds $held x minecraft:oak_planks (selftest, must fail)"
    fi
    # A frame of the held result, in the same default leg.
    ctl interact "$X31" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-result-held.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    # Drain one chest slot: the bridge now has room for the whole stack.
    ctl command "execute in minecraft:the_end run item replace block $((X31 - 1)) $Y 0 container.0 with air" >/dev/null
    set_mark "$(mark)"
    held=16
    for _ in $(seq 1 40); do
        ctl wait 5 >/dev/null
        held=$(slots_count "$(interface_slots "$X31" $Y 0)" minecraft:oak_planks)
        [ "$held" -eq 0 ] && break
    done
    [ "$held" -eq 0 ] \
        || fail "AI the interface still holds $held planks after one chest slot was drained"
    chest_text=$(console_chat "data get block $((X31 - 1)) $Y 0 Items")
    [ "$(chest_count "$chest_text" minecraft:oak_planks)" -eq 16 ] \
        || fail "AI the drained chest does not hold the sixteen planks: $chest_text"
    echo "  AI the drained slot took the sixteen planks: $chest_text" >&2

    echo "== AJ: the push moves what the chest has room for and the rest waits =="
    # The partial half of the push's cap: the chest's slot 0 holds 60 planks
    # (room for exactly four more) and every other slot another item, so a
    # finished eight-plank job moves four and keeps four in the interface;
    # draining that slot lets the bridge push the remaining four.
    scene_thirty_three
    ctl command "execute in minecraft:the_end run tp @s $((X32 - 2)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:oak_log 2 >/dev/null
    ctl wait 6 >/dev/null
    ctl command "execute in minecraft:the_end run item replace block $((X32 - 1)) $Y 0 container.0 with minecraft:oak_planks 60" >/dev/null
    for slot in $(seq 1 26); do
        ctl command "execute in minecraft:the_end run item replace block $((X32 - 1)) $Y 0 container.$slot with minecraft:cobblestone 64" >/dev/null
    done
    ctl wait 10 >/dev/null
    set_mark "$(mark)"
    REPLY=$(ic feed "$X32" $Y 0 minecraft:oak_log 2)
    expect_reply "inserted 2" "AJ feed two logs"
    REPLY=$(ic request "$X32" $Y 0 minecraft:oak_planks 8)
    expect_reply "job 1 accepted for 8 x minecraft:oak_planks" "AJ request"
    REPLY=""
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X32" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  AJ status after the crafts: $REPLY" >&2 ;;
        *) fail "AJ the job never finished: $REPLY" ;;
    esac
    # The chest's slot has room for four: a dozen ticks later it holds a full
    # stack and the interface still holds the other four.
    ctl wait 12 >/dev/null
    held=$(slots_count "$(interface_slots "$X32" $Y 0)" minecraft:oak_planks)
    chest_text=$(console_chat "data get block $((X32 - 1)) $Y 0 Items")
    [ "$held" -eq 4 ] \
        || fail "AJ the interface holds $held planks after the partial push, expected 4: $(interface_slots "$X32" $Y 0)"
    [ "$(chest_count "$chest_text" minecraft:oak_planks)" -eq 64 ] \
        || fail "AJ the chest does not hold 64 planks (60 + the 4 pushed), expected 64: $chest_text"
    echo "  AJ the chest with room for four took four and the interface kept four: $chest_text" >&2
    if [ "$SELFTEST" = partialpush ]; then
        # This phase's inversion (SELFTEST=1 moved to phase AK): it expects the
        # result slot to be empty before the drain, so the held planks make it
        # fail and name them.
        fail "AJ selftest: expected the result slot to be empty before the drain, it still holds $held x minecraft:oak_planks (selftest, must fail)"
    fi
    # A frame of the partially pushed result, in the same default leg.
    ctl interact "$X32" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-result-partial.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    # Drain the chest's slot: the bridge now has room for the remaining four.
    ctl command "execute in minecraft:the_end run item replace block $((X32 - 1)) $Y 0 container.0 with air" >/dev/null
    set_mark "$(mark)"
    held=4
    for _ in $(seq 1 40); do
        ctl wait 5 >/dev/null
        held=$(slots_count "$(interface_slots "$X32" $Y 0)" minecraft:oak_planks)
        [ "$held" -eq 0 ] && break
    done
    [ "$held" -eq 0 ] \
        || fail "AJ the interface still holds $held planks after the chest slot was drained"
    chest_text=$(console_chat "data get block $((X32 - 1)) $Y 0 Items")
    [ "$(chest_count "$chest_text" minecraft:oak_planks)" -eq 4 ] \
        || fail "AJ the drained chest does not hold the remaining four planks: $chest_text"
    echo "  AJ the drained slot took the remaining four planks: $chest_text" >&2

    echo "== AK: the priority command sets what the next request carries =="
    # The command path phase X never takes (its leg clicks the settings
    # button): `/integratedcrafting priority <pos> <n>` saves the pending
    # priority, the next request carries and spends it, and the request after
    # that is plain.
    scene_thirty_four
    ctl command "execute in minecraft:the_end run tp @s $((X33 - 2)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give minecraft:oak_log 4 >/dev/null
    ctl wait 6 >/dev/null
    feed_near "$X33" minecraft:oak_log 4
    expect_reply "inserted 4" "AK feed four logs"
    REPLY=$(ic priority "$X33" $Y 0 4)
    expect_reply "priority 4" "AK the priority command's reply"
    REPLY=$(ic request "$X33" $Y 0 minecraft:oak_planks 8)
    expect_reply "job 1 accepted for 8 x minecraft:oak_planks" "AK request at the command's priority"
    REPLY=$(ic status "$X33" $Y 0)
    if [ "$SELFTEST" = prioritycmd ]; then
        # The priority command's inversion, kept under its name now that
        # SELFTEST=1 is phase AL's: the command set 4, so expecting a plain job
        # must fail and name the priority it read.
        case "$REPLY" in
            *", priority 4"*) fail "AK selftest: expected priority 0, the readout names priority 4: $REPLY (selftest, must fail)" ;;
            *) echo "  AK selftest: no priority named: $REPLY" >&2 ;;
        esac
    else
        expect_reply ", priority 4" "AK the command's pending priority reached the job"
        # The request spent it: the next one is plain and names no priority.
        REPLY=$(ic request "$X33" $Y 0 minecraft:oak_planks 8)
        expect_reply "job 2 accepted" "AK the plain request after it"
        REPLY=$(ic status "$X33" $Y 0)
        case "$REPLY" in
            *"job 2:"*priority*) fail "AK the plain request named a priority: $REPLY" ;;
            *"job 2:"*) echo "  AK the second request carries no priority: $REPLY" >&2 ;;
            *) fail "AK the second request is not in the queue: $REPLY" ;;
        esac
    fi
    # A frame of the settings panel: the command's saved priority reaches the
    # button's data slot (the same value the job line named above).
    REPLY=$(ic priority "$X33" $Y 0 4)
    expect_reply "priority 4" "AK the priority command again for the frame"
    open_interface_screen "$X33"
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl screenshot "$SHOT_DIR/interface-priority-command.png" >/dev/null 2>&1 || true
    fi
    ctl close >/dev/null
    ctl wait 6 >/dev/null
    REPLY=$(ic priority "$X33" $Y 0 0)
    expect_reply "priority 0" "AK the priority reset"

    echo "== AL: the interface's facing is the bridge's default side =="
    # The 0.2.4 deviation, closed: "the bound container is adjacency, not a
    # configured machine facing". The block declares a horizontal `facing`, the
    # container declares it too (`ModContainer.facing`, new at c666da0), and an
    # unsaved target reaches the faced neighbour first instead of the first
    # horizontal one.
    scene_thirty_five
    ctl command "execute in minecraft:the_end run tp @s $((X34 - 2)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    # The west chest holds the logs and the interface faces west: that chest is
    # the default bound container, and the east chest must stay empty.
    ctl command "execute in minecraft:the_end run item replace block $((X34 - 1)) $Y 0 container.0 with minecraft:oak_log 2" >/dev/null
    ctl wait 5 >/dev/null
    REPLY=$(ic request "$X34" $Y 0 minecraft:oak_planks 8)
    expect_reply "job 1 accepted" "AL the faced chest supplies the logs"
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X34" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  AL status after the faced job: $REPLY" >&2 ;;
        *) fail "the faced job never finished: $REPLY" ;;
    esac
    west_items=$(console_chat "data get block $((X34 - 1)) $Y 0 Items")
    east_items=$(console_chat "data get block $((X34 + 1)) $Y 0 Items")
    west_planks=$(chest_count "$west_items" minecraft:oak_planks)
    [ "$west_planks" -eq 8 ] \
        || fail "AL the faced west chest holds $west_planks planks, expected 8: $west_items"
    case "$east_items" in
        *"id:"*) fail "AL the east chest was used although the interface faces west: $east_items" ;;
    esac
    echo "  AL the faced chest supplied the logs and took the 8 planks; the east chest is empty" >&2
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl look-at-block "$X34" $Y 0 west >/dev/null 2>&1 || true
        ctl screenshot "$SHOT_DIR/interface-facing-west.png" >/dev/null 2>&1 || true
    fi
    if [ "$SELFTEST" = facing ]; then
        # Phase AL's inversion, kept under its name now that SELFTEST=1 is phase
        # AM's: the east chest supplied nothing (the west one did), so expecting
        # it to have supplied the job must fail and name what the west chest
        # actually holds.
        case "$east_items" in
            *minecraft:oak_planks*) ;;
            *) fail "AL selftest: expected the EAST chest to have supplied the first job, the WEST chest holds the planks: $west_items (selftest, must fail)" ;;
        esac
    else
        # The discriminating default: an east-facing interface reaches the east
        # chest first, where the old scan order (north, south, west, east) found
        # the empty west chest and refused the request.
        ctl command "execute in minecraft:the_end run tp @s $((X34 + 2)).5 $Y 0.5" >/dev/null
        ctl wait 5 >/dev/null
        ctl command "execute in minecraft:the_end run item replace block $((X34 + 5)) $Y 0 container.0 with minecraft:oak_log 2" >/dev/null
        ctl wait 5 >/dev/null
        REPLY=$(ic request "$((X34 + 4))" $Y 0 minecraft:oak_planks 8)
        expect_reply "job 1 accepted" "AL an east-facing interface reaches the east chest"
        for _ in $(seq 1 60); do
            ctl wait 10 >/dev/null
            REPLY=$(ic status "$((X34 + 4))" $Y 0)
            case "$REPLY" in *idle*) break ;; esac
        done
        case "$REPLY" in
            *idle*) echo "  AL status after the east-facing job: $REPLY" >&2 ;;
            *) fail "the east-facing job never finished: $REPLY" ;;
        esac
        far_items=$(console_chat "data get block $((X34 + 5)) $Y 0 Items")
        near_items=$(console_chat "data get block $((X34 + 3)) $Y 0 Items")
        far_planks=$(chest_count "$far_items" minecraft:oak_planks)
        [ "$far_planks" -eq 8 ] \
            || fail "AL the faced east chest holds $far_planks planks, expected 8: $far_items"
        case "$near_items" in
            *"id:"*) fail "AL the chest behind the east-facing interface was used: $near_items" ;;
        esac
        echo "  AL an east-facing interface used its east chest, not the west one" >&2
        # The differential: a saved target outranks the block's facing.
        REPLY=$(ic target "$X34" $Y 0 east)
        expect_reply "target east" "AL the target command"
        ctl command "execute in minecraft:the_end run item replace block $((X34 + 1)) $Y 0 container.0 with minecraft:oak_log 2" >/dev/null
        ctl wait 5 >/dev/null
        REPLY=$(ic request "$X34" $Y 0 minecraft:oak_planks 8)
        expect_reply "job 2 accepted" "AL the saved target outranks the facing"
        for _ in $(seq 1 60); do
            ctl wait 10 >/dev/null
            REPLY=$(ic status "$X34" $Y 0)
            case "$REPLY" in *idle*) break ;; esac
        done
        case "$REPLY" in
            *idle*) echo "  AL status after the target job: $REPLY" >&2 ;;
            *) fail "the target job never finished: $REPLY" ;;
        esac
        targeted_items=$(console_chat "data get block $((X34 + 1)) $Y 0 Items")
        [ "$(chest_count "$targeted_items" minecraft:oak_planks)" -eq 8 ] \
            || fail "AL the saved east target did not take the job: $targeted_items"
        kept_items=$(console_chat "data get block $((X34 - 1)) $Y 0 Items")
        [ "$(chest_count "$kept_items" minecraft:oak_planks)" -eq 8 ] \
            || fail "AL the west chest lost its earlier planks: $kept_items"
        echo "  AL target east: the east chest supplied and took the job; the west chest kept its 8" >&2
    fi

    echo "== AM: the interface's facing comes from the placement =="
    # The 0.2.21 coverage row's deviation, closed: "the interface's facing on
    # placement from the player's look - not ported: the stone template has no
    # placement rule for a declared facing, so a placed block keeps
    # facing=north". The player looks EAST and places the interface with
    # `ctl place`; the pin's `state_for_placement` Part hook sees the placer's
    # yaw, so the block reads facing=east and its default bound side is the EAST
    # chest (the old build kept north, so the empty WEST chest bound first).
    ctl command "execute in minecraft:the_end run tp @s $((X35 - 2)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    ctl give integratedcrafting:part_interface_crafting >/dev/null
    ctl wait 4 >/dev/null
    hold_carried integratedcrafting:part_interface_crafting
    ctl look 270 0 >/dev/null
    ctl wait 4 >/dev/null
    echo "  AM player before the place: $(ctl state | jq -c '.player')" >&2
    REPLY=$(ctl place "$X35" $Y 0 --item integratedcrafting:part_interface_crafting 2>&1) \
        || fail "AM the interface did not place: $REPLY"
    ctl wait 10 >/dev/null
    placed_state=$(ctl block "$X35" $Y 0 | jq -r '.state // .name // .block // empty')
    case "$placed_state" in
        *facing=east*) echo "  AM the placed block reads facing=east: $placed_state" >&2 ;;
        *) fail "AM the placed interface reads '$placed_state', expected facing=east" ;;
    esac
    set_block $((X35 - 1)) $Y 0 "minecraft:chest"
    set_block $((X35 + 1)) $Y 0 "minecraft:chest"
    ctl command "execute in minecraft:the_end run item replace block $((X35 + 1)) $Y 0 container.0 with minecraft:oak_log 2" >/dev/null
    ctl wait 5 >/dev/null
    REPLY=$(ic request "$X35" $Y 0 minecraft:oak_planks 8)
    expect_reply "job 1 accepted" "AM the east chest supplies the placed interface's logs"
    for _ in $(seq 1 60); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X35" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
    case "$REPLY" in
        *idle*) echo "  AM status after the placed job: $REPLY" >&2 ;;
        *) fail "the placed job never finished: $REPLY" ;;
    esac
    east_items=$(console_chat "data get block $((X35 + 1)) $Y 0 Items")
    west_items=$(console_chat "data get block $((X35 - 1)) $Y 0 Items")
    east_planks=$(chest_count "$east_items" minecraft:oak_planks)
    [ "$east_planks" -eq 8 ] \
        || fail "AM the east chest holds $east_planks planks, expected 8: $east_items"
    case "$west_items" in
        *"id:"*) fail "AM the west chest was used although the placed interface faces east: $west_items" ;;
    esac
    echo "  AM the placed interface used its east chest and took the 8 planks; the west chest is empty" >&2
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        ctl look-at-block "$X35" $Y 0 west >/dev/null 2>&1 || true
        ctl screenshot "$SHOT_DIR/interface-placed-facing-east.png" >/dev/null 2>&1 || true
    fi
    if [ "$SELFTEST" = facingplacement ]; then
        # Phase AM's inversion, kept under its name now that SELFTEST=1 is phase AN's:
        # the west chest supplied nothing (the east one did), so expecting it to have
        # supplied the job must fail and name the east chest.
        case "$west_items" in
            *minecraft:oak_planks*) ;;
            *) fail "AM selftest: expected the WEST chest to have supplied the first job, the EAST chest holds the planks: $east_items (selftest: must fail)" ;;
        esac
    fi

    echo "== AN: the interface's panel is drawn from its carried GUI texture =="
    # The 0.2.5 coverage row's deviation, closed: "upstream's GUI texture on the
    # screen - not ported: vanilla panel (own_background false)". The interface's
    # screen declares own_background and draws the carried jar panel (176x141,
    # continued to the port's 176x226) with screen_draw; the panel's white bevel at
    # GUI (2,2) is the carried texture's border colour, where Horizon's plain panel
    # is its body grey.
    ctl command "execute in minecraft:the_end run tp @s $((X5 - 1)).5 $Y 0.5" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl wait 10 >/dev/null
    open_interface_screen "$X5"
    shot="$SCRATCH/interface-gui-texture.png"
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        shot="$SHOT_DIR/interface-gui-texture.png"
    fi
    ctl screenshot "$shot" >/dev/null || fail "AN ctl screenshot failed"
    border=$(python3 - "$PORT/assets/integratedcrafting/textures/gui/sprites/part_interface_crafting.png" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
print("%d,%d,%d" % im.getpixel((2, 2)))
PY
)
    observed=$(panel_pixel "$shot" 2 2)
    echo "  AN panel border pixel at (2,2): observed $observed, carried texture $border, vanilla 198,198,198" >&2
    if [ "$SELFTEST" = guitexture ]; then
        # Phase AN's inversion, kept under its name now that SELFTEST=1 is phase AO's:
        # expects the vanilla panel's body grey, so a correctly drawn carried texture
        # fails and names the colour observed.
        if [ "$observed" = "198,198,198" ]; then
            echo "  AN selftest: the panel border is the vanilla colour" >&2
        else
            fail "AN selftest: expected the vanilla panel colour 198,198,198 at the panel border, observed $observed (selftest, must fail)"
        fi
    else
        [ "$observed" = "$border" ] \
            || fail "AN the panel border pixel at (2,2) is $observed, expected the carried texture's border colour $border (vanilla is 198,198,198)"
    fi
    echo "  AN the panel border at (2,2) is the carried texture's colour $observed (not vanilla 198,198,198)" >&2
    ctl close >/dev/null
    ctl wait 6 >/dev/null

    echo "== AO: the interface's own title and Inventory label are drawn in screen_draw =="
    # The carried panel's dark inlay (85,85,85), not Horizon's plain label grey
    # (64,64,64): own_labels true makes the mod draw both lines where the panel
    # expects them, the title at (8,6).. and Inventory at (8,73)...
    open_interface_screen "$X5"
    shot="$SCRATCH/interface-own-labels.png"
    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        shot="$SHOT_DIR/interface-own-labels.png"
    fi
    ctl screenshot "$shot" >/dev/null || fail "AO ctl screenshot failed"
    title_counts=$(panel_pixels "$shot" 8 6 90 10 "85,85,85" "64,64,64")
    inventory_counts=$(panel_pixels "$shot" 8 73 80 10 "85,85,85" "64,64,64")
    title_own=${title_counts%,*}
    title_horizon=${title_counts#*,}
    inventory_own=${inventory_counts%,*}
    inventory_horizon=${inventory_counts#*,}
    echo "  AO title row (8,6)..: own=$title_own horizon=$title_horizon; Inventory row (8,73)..: own=$inventory_own horizon=$inventory_horizon" >&2
    if [ "$SELFTEST" = 1 ]; then
        # This slice's inversion: expects Horizon's label grey in the title row and
        # none of the carried panel's own colour, so our drawn title fails and names
        # the colours observed.
        if [ "$title_horizon" -gt 0 ] && [ "$title_own" -eq 0 ]; then
            echo "  AO selftest: the title row is Horizon's label colour" >&2
        else
            fail "AO selftest: expected Horizon's label colour 64,64,64 and no 85,85,85 in the title row, observed own=$title_own horizon=$title_horizon (selftest, must fail)"
        fi
    else
        [ "$title_own" -gt 0 ] \
            || fail "AO the title row has no own-label colour 85,85,85: own=$title_own horizon=$title_horizon"
        [ "$title_horizon" -eq 0 ] \
            || fail "AO the title row still has Horizon's label colour 64,64,64: own=$title_own horizon=$title_horizon"
        [ "$inventory_own" -gt 0 ] \
            || fail "AO the Inventory row has no own-label colour 85,85,85: own=$inventory_own horizon=$inventory_horizon"
        [ "$inventory_horizon" -eq 0 ] \
            || fail "AO the Inventory row still has Horizon's label colour 64,64,64: own=$inventory_own horizon=$inventory_horizon"
    fi
    echo "  AO the title and Inventory label are drawn by screen_draw in the panel's colour 85,85,85" >&2
    ctl close >/dev/null
    ctl wait 6 >/dev/null
}

launch
run
echo "PASS: a Crafting Interface accepted 'eight oak planks' from two logs the player fed it, crafted the planks in two crafts and moved them to the chest below; a feed of items the player does not hold was refused and created nothing; a request with no planks for sticks was refused with its deficit; a cancelled job left its logs; an item with no recipe was refused by name; one log was turned into planks and then four sticks by a job whose plan names both steps, leaving two planks and reaching the chest; the interface's loot table rolled its own item and an unknown table rolled nothing; a cake's three milk buckets left three buckets in the interface's slots while the cake reached the chest; a chest beside the interface supplied the logs for a request and took back exactly eight planks while the interface's slots ended empty (phase K expected $EXPECT_PLANKS); the interface's menu opened with its 13 slots and a click through it moved a stack into its saved slots and back (phase L expected $EXPECT_MENU_SLOTS); the menu's four result slots refused a carried stack, filled and empty, and a click on one moved the crafted planks into the inventory (phase L2, the take-only half); a second job waited while the blocking mode was on, both ran once the settings button and the command turned it off and on, and both jobs' products reached the chest; a furnace beside the interface smelted a charged raw iron and the interface took the ingot, then the interface fed its own raw iron into the furnace and took that ingot too; a blast furnace beside a second interface ran its own blasting recipe - the readout named its 100-tick cook, never the furnace's 200 - and its raw iron was consumed while exactly one ingot reached the chest (phase O expected the blast furnace's own recipe); a stonecutter beside a third interface ran a stonecutting recipe for stone bricks - the readout named it, one of the two stone was consumed and exactly one brick reached the chest (phase P expected the stonecutter's own recipe); a smithing table beside a fourth interface upgraded a diamond sword with a netherite ingot and an upgrade template - the readout named the smithing recipe, all three ingredients were consumed and exactly one netherite sword reached the chest (phase Q expected the smithing table's own recipe); the carried recipe and the parent's items were ${PARENT_LINE:-not present in this single-package leg} (phase A craft count ${EXPECT_CRAFT}); a request carrying priority 5 took the slot from the older job while blocking was on - the readout named the priority job running and the first queued - and both jobs' products reached the chest (phase R expected the priority job first); one of two queued jobs was cancelled by id - the readout named only the other, and the request refused while both reserved their logs was accepted on the freed one (phase S expected job 1 gone); with no target saved a furnace beside the interface was still found by adjacency, and after the target named the west side the same furnace was hidden from a cooking request while the west chest supplied a planks job and ended with exactly eight planks, the furnace untouched (phase T expected the chest to be the source); a comparator beside the interface read a non-zero level from its queue while a job ran and 0 after it finished (phase U expected the finished level while it ran); the interface's block state read status=running while a job crafted and status=idle once it finished (phase V expected idle while it ran); a loaded interface broken in survival dropped its own item carrying minecraft:block_entity_data with the two logs it held, and placing that item back restored the two logs in its slots (phase W expected the slots to restore); the settings screen's priority button set the next request's priority to 2 - its job line named priority 2 - and the request after it carried none (phase X expected the pending priority); a blocked job was refilled from the chest beside the interface - the log taken out mid-run left a deficit the readout named, one log put in the chest was pulled in, and the job finished with exactly eight planks in that chest (phase Y expected the blocked shape); with every result slot full of another item the next craft blocked with output full and kept its ingredients, the block state read blocked while it was refused and idle once it finished, and draining one result slot finished the whole request into it - the interface ended with exactly eight planks (phase Z expected the blocked shape after the drain); a smoker beside a fifth interface ran its own smoking recipe - the readout named minecraft:cooked_beef_from_smoking and its 100-tick cook, never the furnace's 200 - the beef was consumed and exactly one cooked beef reached the chest (phase O2 expected the smoker's own recipe); a honey-block job whose one honey-bottle stack paid four cells without leaving its own cell was refused whole with ingredient slots full - the slots kept the honey bottles - and draining one slot finished it with one honey block, four glass bottles and twelve honey bottles left (phase Z2 expected the refusal); eight 64-plank jobs filled the queue and the comparator beside the interface read the ceiling 15, dropping to 14 when one job was cancelled; the freed slot let the same request in, the next request was refused by name as the queue is full, and the readout named eight jobs (phase Q2 expected the cap); two accepted jobs kept their ids and progress through a chunk unload and reload - the readout named both afterwards and the block state read running - and both products reached the chest (phase AA expected the running queue); the same two jobs also kept their ids and progress through a world save and relaunch - after quitting and launching the same world again the readout named both, the block state read running and both products reached the chest (phase AB expected the running queue after the relaunch); a furnace job saved mid-cook resumed at its saved cook count after a world save and relaunch - the readout named the same job and the cook count never dropped to a restart, the block state read running and the ingot reached the chest (phase AC expected the resumed cook); a furnace job held in its Feed phase (the furnace's input full of another item) and one held in its Take phase (the result row full) were saved and relaunched, the readout named the same phase afterwards and each leg's ingot then reached the chest - the Take leg's inversion expects a restart at feed and fails naming the phase it read (phase AD expected the saved phases); a furnace job whose held raw iron was taken out of the interface blocked and named the missing raw iron, and one raw iron fed back after the furnace input was cleared resumed it - the readout went idle and exactly one ingot reached the chest (phase AE expected the blocked shape); the blocked machine step was refilled from the chest west of the interface - its raw iron was pulled in by the bridge with no feed - and the job finished with exactly one ingot in the chest below (phase AF expected the pull); the blocked machine step's pull was refused while every ingredient slot was full - the chest west kept its raw iron and the job stayed blocked - and draining one slot let the bridge pull it in and the job finish with exactly one ingot in the chest below (phase AG expected the refusal); the blocked job's pull was capped by what the chest held - two of its nine missing ingots were pulled in and the job stayed blocked - and seven more completed it, the crafted block reaching the bound chest (phase AH expected the partial pull); a finished job's sixteen planks stayed in the interface's result slot while the bound chest was full of another item, and moved into the chest when one chest slot was drained (phase AI expected the capped push); a finished eight-plank job moved exactly four planks into a nearly full chest slot and kept four in the interface, which moved in when that slot was drained (phase AJ expected the partial push); the priority command set the next request's priority to 4 - its job line named it - and the request after it carried none (phase AK expected the command's pending priority); an interface facing west used the chest on its faced side - the west chest supplied the logs and took the eight planks while the east chest stayed empty - and an east-facing interface used its east chest instead of the west one, a saved target still outranking the facing (phase AL expected the faced side); an interface placed by the player looking east read facing=east and used the east chest for its job while the west chest stayed empty (phase AM expected the placed facing); the interface's screen panel was drawn from its carried GUI texture - the panel-border pixel at (2,2) read the carried texture's white bevel, not the vanilla panel's body grey (phase AN expected the carried texture's border colour); the interface's own title and Inventory label were drawn by screen_draw in the panel's dark inlay 85,85,85, with no Horizon label grey 64,64,64 in either row (phase AO expected the own-label colour)"
