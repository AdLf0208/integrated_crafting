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
#     slots, and taking it back returns it to the inventory.
#  M  the blocking setting: two accepted jobs, the readout names one running and
#     one queued; a click on the settings button (fallback: the command) lets both
#     run, the command holds the second again and releases it, and both jobs'
#     products reach the chest. Then the same screen's target button: a saved
#     west side is advanced to east by one click, and one more click clears it
#     back to the adjacency scan.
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
#     next craft with `output full` and consume nothing; draining one result
#     slot lets both crafts of the request finish into it.
#  O2 the third bound machine: a smoker runs its own recipe type
#     (minecraft:smoking) at twice a furnace's speed, so the beef's 200-tick
#     file recipe reads a 100-tick cook, never the furnace's 200.
#
# SELFTEST=1 (the inverted leg the hosted workflow runs) expects zero cooked
# beef after phase O2's smoker and fails naming the one observed;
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
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/tmp/opencode/integratedcrafting-e2e.sock}
WORLD=IntegratedCraftingE2E
# Where the arena stands: the End's void, far from the central island.
X0=300
Y=101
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
# SELFTEST=1 is the hosted workflow's inverted leg: this slice's family (the
# smoker, phase O2). SELFTEST=outputfull keeps the 0.2.19 result-row inversion
# (phase Z); SELFTEST=refill keeps the 0.2.19 mid-run refill's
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

# The End's void at X0: a stone floor and clear air above it. The player is
# teleported first, so the chunks the fills touch are loaded.
arena() {
    ctl command "execute in minecraft:the_end run tp @s $X0.5 $Y 0.5" >/dev/null
    local loaded=false
    for _ in $(seq 1 120); do
        ctl wait 5 >/dev/null
        if [ "$(ctl block "$X0" 100 0 | jq -r '.loaded // false')" = true ]; then
            loaded=true
            break
        fi
    done
    [ "$loaded" = true ] || fail "the End arena chunk never loaded"
    # The floor reaches past the farthest scene (phase O2: the interface at X20):
    # a player teleported over the void falls out of reach of the interface
    # (measured: run 49926057597).
    ctl command "execute in minecraft:the_end run fill $((X0 - 8)) 100 -8 $((X20 + 2)) 100 8 minecraft:stone" >/dev/null
    ctl wait 6 >/dev/null
    ctl command "execute in minecraft:the_end run fill $((X0 - 8)) $Y -8 $((X20 + 2)) 108 8 minecraft:air" >/dev/null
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
# sent, as one string.
ic() {
    local before last got
    before=$(chat_seq)
    say "integratedcrafting $*"
    ctl wait 12 >/dev/null
    got=$(ctl events --since "$before")
    last=$(jq -r '.last // 0' <<<"$got")
    set_mark "$last"
    jq -r '[.events[]? | select(.event == "chat") | .text] | join(" / ")' <<<"$got"
}

expect_reply() { # expect_reply NEEDLE LABEL
    case "$REPLY" in
        *"$1"*) echo "  $2: $REPLY" >&2 ;;
        *) fail "$2: the reply did not contain '$1': $REPLY" ;;
    esac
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

# One item's total count in a chest's Items reply. The grep is guarded: an item the chest
# does not hold yet is a count of zero, not an error (set -e would abort the poll otherwise,
# measured: run 49912750746 failed at the stick count while only planks had arrived).
chest_count() { # chest_count NBT_REPLY ITEM
    { grep -o "count: [0-9]*, Slot: [0-9]*b, id: \"$2\"" <<<"$1" || true; } \
        | sed 's/count: \([0-9]*\).*/\1/' | awk '{ total += $1 } END { print total + 0 }'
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
    expect_reply "craft $EXPECT_CRAFT" "A craft count"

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
    ctl interact "$X5" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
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
    ctl interact "$X17" $Y 0 >/dev/null
    ctl wait 10 >/dev/null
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
    # planks; the log the second craft needs is taken out with a command (the hopper a
    # player would use), the readout names the blocked job with its one missing log,
    # one log in the chest is pulled in, and the job completes into that chest.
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
    # Wait for the second craft: the first one has spent one log, so the slot holds
    # exactly one and taking it out leaves a deficit of exactly one.
    for _ in $(seq 1 10); do
        REPLY=$(ic status "$X18" $Y 0)
        case "$REPLY" in
            *"craft 1/2"*) break ;;
            *idle*) fail "Y the job finished before a log could be taken out: $REPLY" ;;
        esac
    done
    case "$REPLY" in
        *"craft 1/2"*) echo "  Y the second craft runs: $REPLY" >&2 ;;
        *) fail "Y the second craft was never observed: $REPLY" ;;
    esac
    ctl command "execute in minecraft:the_end run item replace block $X18 $Y 0 container.0 with air" >/dev/null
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
    ctl command "execute in minecraft:the_end run item replace block $X19 $Y 0 container.9 with air" >/dev/null
    ctl wait 6 >/dev/null
    for _ in $(seq 1 40); do
        ctl wait 10 >/dev/null
        REPLY=$(ic status "$X19" $Y 0)
        case "$REPLY" in *idle*) break ;; esac
    done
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
    if [ "$SELFTEST" = 1 ]; then
        # The inverted leg (this slice's family): the smoker did cook the beef, so
        # expecting none must fail and name what it saw.
        fail "O2 selftest: expected zero cooked beef, observed $cooked in the chest (selftest, must fail)"
    fi
    beef_left=$(smoker_count minecraft:beef)
    beef_taken=$(smoker_count minecraft:cooked_beef)
    [ "$beef_left" -eq 0 ] \
        || fail "the smoker still holds $beef_left beef after the job"
    [ "$beef_taken" -eq 0 ] \
        || fail "the smoker still holds $beef_taken cooked beef: the interface did not take it"
    echo "  O2 charged smoker: beef consumed, output taken" >&2
}

launch
run
echo "PASS: a Crafting Interface accepted 'eight oak planks' from two logs the player fed it, crafted the planks in two crafts and moved them to the chest below; a feed of items the player does not hold was refused and created nothing; a request with no planks for sticks was refused with its deficit; a cancelled job left its logs; an item with no recipe was refused by name; one log was turned into planks and then four sticks by a job whose plan names both steps, leaving two planks and reaching the chest; the interface's loot table rolled its own item and an unknown table rolled nothing; a cake's three milk buckets left three buckets in the interface's slots while the cake reached the chest; a chest beside the interface supplied the logs for a request and took back exactly eight planks while the interface's slots ended empty (phase K expected $EXPECT_PLANKS); the interface's menu opened with its 13 slots and a click through it moved a stack into its saved slots and back (phase L expected $EXPECT_MENU_SLOTS); a second job waited while the blocking mode was on, both ran once the settings button and the command turned it off and on, and both jobs' products reached the chest; a furnace beside the interface smelted a charged raw iron and the interface took the ingot, then the interface fed its own raw iron into the furnace and took that ingot too; a blast furnace beside a second interface ran its own blasting recipe - the readout named its 100-tick cook, never the furnace's 200 - and its raw iron was consumed while exactly one ingot reached the chest (phase O expected the blast furnace's own recipe); a stonecutter beside a third interface ran a stonecutting recipe for stone bricks - the readout named it, one of the two stone was consumed and exactly one brick reached the chest (phase P expected the stonecutter's own recipe); a smithing table beside a fourth interface upgraded a diamond sword with a netherite ingot and an upgrade template - the readout named the smithing recipe, all three ingredients were consumed and exactly one netherite sword reached the chest (phase Q expected the smithing table's own recipe); the carried recipe and the parent's items were ${PARENT_LINE:-not present in this single-package leg} (phase A craft count ${EXPECT_CRAFT}); a request carrying priority 5 took the slot from the older job while blocking was on - the readout named the priority job running and the first queued - and both jobs' products reached the chest (phase R expected the priority job first); one of two queued jobs was cancelled by id - the readout named only the other, and the request refused while both reserved their logs was accepted on the freed one (phase S expected job 1 gone); with no target saved a furnace beside the interface was still found by adjacency, and after the target named the west side the same furnace was hidden from a cooking request while the west chest supplied a planks job and ended with exactly eight planks, the furnace untouched (phase T expected the chest to be the source); a comparator beside the interface read a non-zero level from its queue while a job ran and 0 after it finished (phase U expected the finished level while it ran); the interface's block state read status=running while a job crafted and status=idle once it finished (phase V expected idle while it ran); a loaded interface broken in survival dropped its own item carrying minecraft:block_entity_data with the two logs it held, and placing that item back restored the two logs in its slots (phase W expected the slots to restore); the settings screen's priority button set the next request's priority to 2 - its job line named priority 2 - and the request after it carried none (phase X expected the pending priority); a blocked job was refilled from the chest beside the interface - the log taken out mid-run left a deficit the readout named, one log put in the chest was pulled in, and the job finished with exactly eight planks in that chest (phase Y expected the blocked shape); with every result slot full of another item the next craft blocked with output full and kept its ingredients, and draining one result slot finished the whole request into it - the interface ended with exactly eight planks (phase Z expected the blocked shape after the drain); a smoker beside a fifth interface ran its own smoking recipe - the readout named minecraft:cooked_beef_from_smoking and its 100-tick cook, never the furnace's 200 - the beef was consumed and exactly one cooked beef reached the chest (phase O2 expected the smoker's own recipe)"
