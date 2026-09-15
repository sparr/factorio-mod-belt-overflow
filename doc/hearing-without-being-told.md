# Hearing about a belt without being told

Written 2026-09-12. Everything stated as measured here came out of `test/probe/run.sh`
against Factorio 2.1.17; the transcript it produced is `test/probe/transcript-2.1.17.txt`.
Run it again against a new version and see whether this still holds.

Two of the gaps in `correctness-gaps.md` were the same gap wearing different hats: a script
that builds or destroys a belt without raising anything. The mod could not hear either, so it
read the whole map in the background instead, a slice a tick, forever. On a real save that
costs a fixed 64 units of work every tick of the game's life and takes about 28 seconds to
come round.

**Both halves are now built.** The mod puts a `created_effect` on every belt and loader
prototype, which raises a custom event of its own whatever built the belt and whether or not
that thing raised anything itself; and it writes down where every belt it has seen stands and
asks the engine to say when one of them goes. What follows is the evidence for both, what was
built, and -- at the end -- an honest account of what the background reading is still there
for, because it is still there.

The short of it: **creation and removal are both heard exactly, and neither needs the mod
that did it to cooperate.** What is left over -- a circuit
condition set by script, a belt turned by script, a linked pair joined by script -- has no
signal of any kind behind it, and for those a background reading is the only cure there is.

## Creation: a trigger on the prototype

`EntityPrototype::created_effect` is a `Trigger` the engine fires when the entity comes into
being. Put a `script` effect in it and the game tells us. In `data-final-fixes`:

```lua
local trigger = {
    type = "direct",
    action_delivery = {
        type = "instant",
        source_effects = {{
            type = "script",
            effect_id = "belt-overflow-built",
            custom_event = "belt-overflow-built",  -- the custom-event prototype's name
        }},
    },
}
```

attached to every `transport-belt`, `underground-belt`, `splitter`, `linked-belt`, `loader`
and `loader-1x1` prototype -- nineteen of them in a vanilla game, and whatever else other
mods have added, which is why it belongs in `data-final-fixes` rather than `data`. A
prototype may already have a `created_effect`, and it is either one trigger or a list of
them, so it has to be appended to and not assigned over.

### Which of the two channels it arrives on

A `script` effect has a choice of where to send the news, and the choice is worth making
deliberately.

**Left alone, it raises `on_script_trigger_effect`**, naming the `effect_id` we chose. That
event is shared by the whole game and **takes no event filter**, so every mod listening on it
is called for every other mod's effects and sorts them out by string. Today that costs
nothing: there is no `effect_id` anywhere in `base`, `space-age`, `quality` or `core`, so in
a vanilla game the channel carries only what we put on it. It is not a promise about what
else the player has installed.

**Naming a `custom_event` sends it somewhere private instead.** `custom_event` takes the name
of a `CustomEventPrototype`, which is a data-stage prototype that is nothing but a name:

```lua
data:extend({{type = "custom-event", name = "belt-overflow-built"}})
```

and the control script subscribes to it by that name, the way it would a custom input, since
custom events share that namespace:

```lua
script.on_event("belt-overflow-built", onBeltBuilt)
```

Measured, and this is the whole of the difference: of 239 belts built by the probe, 239
arrived on the custom event and **none of them also arrived on `on_script_trigger_effect`**.
The documentation's "instead of" is exact. The payload is the same either way -- the same
`source_entity`, `target_entity`, `surface_index` and `tick` -- and `effect_id` is still
carried, so one custom event can still tell a loader from a belt by the id inside it without
a second prototype.

Two reasons to prefer the custom event. It is a channel nobody else is on, so no foreign
traffic reaches our handler and ours reaches nobody: at any scale of mod set, the handler is
called once per belt built and never otherwise. And it is publishable. A second mod in the
probe, `bo-listener`, which shares no code with the probe and holds nothing but the string,
subscribed and heard every belt -- **no remote call to fetch an id, and no handshake of any
kind**. A custom event generated at runtime with `script.generate_event_name()` cannot do
that, because its number exists only once the game is running and has to be fetched from us
first.

What is *not* stable is the number. `script.get_event_id` returned 238 for it against 176 for
`on_script_trigger_effect`, and that number is handed out after the built-in ones according
to what else is installed. Subscribe by name; never store the number.

### What sets it off

Measured, all of them firing exactly once per belt built:

| how the belt was built | heard |
| --- | --- |
| `create_entity`, nothing raised | yes |
| `create_entity` with `raise_built = true` | yes, and the event as well |
| `create_entity` with `create_build_effect_smoke = false` | yes |
| a ghost revived, with or without `raise_revive` | yes |
| fast replaced by a faster belt | yes, and the old one is gone |
| `clone_entities`, `clone_area` and `clone_brush` | yes, one per belt |
| a player building out of the cursor | yes, and `on_built_entity` as well |
| on a surface created the same tick | yes, with the right `surface_index` |
| an underground, a splitter, a loader, a linked belt | yes |

`create_build_effect_smoke = false` is the one that mattered most, because mods pass it
constantly and the name suggests it might switch the build effects off wholesale. It does
not; it is about smoke.

A blueprint stamped onto bare ground is heard by nothing, because it makes ghosts and a
ghost is an `entity-ghost` rather than a belt. That is correct: there is no belt there yet,
and the revive is heard when it comes.

### What it is handed

`source_entity`, `target_entity` and `cause_entity` are all three the belt that was just
created, so one effect in `source_effects` is enough and filling both slots only doubles the
traffic. `surface_index` is right even for a surface made in the same tick.

At the moment the handler runs the belt is already real: valid, with its `unit_number`, its
`position`, its `direction`, its `status`, and transport lines that can be read.
`find_entities_filtered` works and finds it.

**But it is not yet joined to the belts around it.** `belt_neighbours` is `in=0 out=0` inside
the handler in every case measured -- a belt built beside one that had stood there for ticks,
a pair built in one tick, a run of eight laid down in one go. The joins appear the moment
`create_entity` returns, and are right from then on.

That one fact decides the shape of everything else. The trigger fires *inside*
`create_entity`, before the engine has finished, so the handler cannot work out what feeds
what and must not touch the world. It can only write the belt down.

Waiting is right for a second reason as well: a mod that builds a belt often configures it
straight afterwards. Measured, a belt created facing east and then turned by the script that
built it was shown to the trigger as facing east and settled facing south. Anything decided
inside the trigger would have been decided on a belt that no longer exists in that form.

So: **write the unit number and position down in the handler, and look the belt over at the
top of the next tick.** One tick of delay, against the 28 seconds the background reading
takes to come round.

## Removal: register the belt and be told when it goes

`created_effect` has no counterpart for destruction -- `dying_trigger_effect` only fires for
something that dies of damage, and a mod calling `destroy()` does not kill anything. The
mechanism for that is `LuaBootstrap::register_on_object_destroyed`, which is registered per
object, survives save and load, is shared across every mod, and cannot be refused.

Measured, `on_object_destroyed` arrived for every one of these, with `useful_id` equal to the
belt's `unit_number`:

| how the belt went away | heard |
| --- | --- |
| `destroy()`, nothing raised | yes, same tick |
| fast replaced | yes, same tick |
| mined by a player | yes, same tick |
| the surface deleted out from under it | yes, the next tick |

Two hundred belts were built and registered in one tick without complaint, and registering
the same belts a second time returns numbers again rather than erroring.

**The catch is that the entity is gone by the time we hear.** The event carries a number and
nothing else: no position, no surface, and no way to ask, because the `LuaEntity` is invalid.
Re-reading the belts around where it stood -- which is the entire point -- means having
written down where it stood at the time we registered it.

That is the real price of this half, and it is a table of every belt on the map: 66,981
entries on the save measured below. It is no longer an estimate. `test/probe/size.sh` makes
three saves carrying the same ten thousand belts and differing only in what is remembered
about them, so each cost comes out on its own:

```
belts         754623 bytes
register      801102 bytes
remember      838716 bytes
walk          864574 bytes
```

About 4.6 bytes a belt for the registration, 3.8 for the position and 2.6 for the list the
reading steps through, all zipped. Across a real Space Age save that is some 550KiB for the
first two, and the list is held one surface at a time so it is bounded by the largest surface
rather than the map -- about 66KiB for that save's 26,317 belts on nauvis. Against a file
already 47MB. That is what unblocked this half, and it is built.

**The first run of this measured nearly three times as much, and was wrong.** `--create` rolls
a fresh map every time, so four saves of four different worlds were being subtracted from one
another and the answer was as much about which forest each one happened to generate as about
what was stored in it. The seed is fixed now, and the figures repeat byte for byte.

It pays for itself twice, though: a table of every belt the mod knows about is also something
it can walk directly, which is a cheaper thing to walk than every chunk of every surface.

## What the background reading costs on a real save

On `_autosave-platform-9s-first-trip-to-solar-system-edge.zip`, eleven surfaces:

```
all surfaces: 38903 chunks, 66981 belt-likes
```

Walking the map, which is what the reading used to do, costs a chunk plus every belt found in
it: 105,884 units a cycle, which at 64 a tick is 1,654 ticks, about 27.6 seconds.

**Walking what is written down instead costs 66,981**, one for each belt the mod has met, and
at the same 64 a tick that is 1,047 ticks -- under eighteen seconds, a cycle 37 per cent
shorter for the same work per tick. Each unit is cheaper too: a unit number handed to
`game.get_entity_by_unit_number` against a `find_entities_filtered` over a thirty-two tile
square. The list of unit numbers is what the destruction notice already needed written down,
so nothing is stored for this that was not stored anyway, beyond the list being stepped
through.

Creation and removal are both heard within a tick or two of happening rather than within
those eighteen seconds, and just as quickly on maps where the cycle runs to minutes. What the
reading costs per tick has not changed: it is the same 64 units, and the last section of this
document says what could now be done about that.

Looking for this turned up a third thing the events never catch: **loaders**. A loader does
appear in the feeding belt's `belt_neighbours.outputs`, measured, and `output_refuses` treats
it as something that refuses, so a loader built in front of a belt makes that belt a dead
end -- but `onModifyEntity` acts only on the four belt types, so no build event for a loader
reached anything and only the background reading put it right.

Being precise about what that changes took a wrong turn first. A loader can only be built
where there was nothing standing, so a belt that gains a loader in front of it was *already*
a dead end and nothing about it changes. What a loader really changes is the answer for
whatever else feeds the belt the loader feeds: one feeder is a corner, which flows, and a
second makes both of them side loads, which stick. That is the case `test/ft/created.lua`
builds, and it establishes the premise with a full re-read of the map before testing the
event path, so a fixture mistake cannot pass for a fix.

Both halves are now closed: the filter lets loaders through, which is the cheap half and
catches a player building one, and the `created_effect` on the loader prototypes catches a
script doing it silently.

## What is heard by nothing at all

Measured, and all of them silent -- no trigger, no event, nothing:

- a belt turned by script, `entity.direction = ...`
- a linked pair joined by script, `connect_linked_belts`
- a belt put under circuit control by script, `circuit_enable_disable = true`

Also confirmed: a belt cannot be teleported. `teleport` returns false and the belt does not
move, which is what the comment beside the `script_raised_*` handlers already says.

These three are what no amount of cleverness reaches, and they are the reason a background
reading cannot go away entirely. What it can do is stop being the thing that catches
everything and become the thing that catches only these, which changes how often it has to
come round: a belt built or removed silently matters within a tick, and a belt quietly wired
to a circuit is a much rarer event that a slower cycle can afford.

## Asking, for the ones that are heard by nothing

The custom event above is a channel the *engine* fills in, and it only ever carries what the
engine knows. For a circuit condition set by script there is nothing to carry, so the only
route left is the mod that did it telling us, and there are two shapes for that.

The mod already had the first: `remote.call("belt-overflow", "refreshPosition", position,
surface)` and `refreshChunk`. That is a complete answer for a mod that is willing to say so.

The second is a custom event again, but the other way round -- one the other mod raises and
we listen to. A `custom-event` prototype serves here as well as it does above, and better
than `script.generate_event_name()` does: a generated id exists only once the game is
running, so a mod that wants to use it has to fetch it from us by remote call first, whereas
a prototype name is a constant that can be written into their source. It is `on_event` on our
side and `script.raise_event("belt-overflow-changed", {...})` on theirs, with nothing
arranged beforehand. That is built, as `belt-overflow-changed`, taking either a `position` or
a `chunk`; the README documents it beside the remote calls. One caution belongs with it:
raising a name no prototype declares is an error -- measured, "Unknown event name" -- so a
mod that might run without this one has to guard on `script.active_mods`.

That `raise_event` would take a custom-event prototype at all was worth checking, because its
documentation names a list of raisable events and does not obviously include them. It does:
measured, `bo-listener` raised one of the probe's custom events by name and the probe
received it with the table it was given intact.

That is the argument for having both: the same mechanism, pointed in two directions.
Neither, though, changes the fact that this half needs the other mod to cooperate, which is
exactly what `created_effect` does not. That asymmetry is the point of the whole document:
creation and removal can be taken from the engine, and the rest has to be asked for.

Raising `script_raised_built` is not the alternative to any of this. It tells every mod on
the map that a belt was built, which is a side effect on somebody else's state, and a mod
that wanted only us to know has no way to arrange that. A trigger on our own prototype is
heard by us alone.

## What was built

1. `prototypes/notification.lua` declares two `custom-event` prototypes:
   `belt-overflow-built`, which the engine raises, and `belt-overflow-changed`, which other
   mods raise. `data-final-fixes.lua` appends a `script` effect naming the first to the
   `created_effect` of every `transport-belt`, `underground-belt`, `linked-belt`, `splitter`,
   `loader` and `loader-1x1` prototype.
2. `onBeltCreated` appends the entity to a list in `storage.pending_builds` and does nothing
   else. It is running inside somebody's `create_entity` and the belt is not joined up yet.
   Being a channel of our own, it needs no check that the effect was ours. A list with an
   integer cursor rather than a table keyed by unit number, for the multiplayer reason set out
   further down; a set beside it, only ever asked about membership, keeps a belt built and
   rebuilt in one tick from being judged twice.
3. `drain_new_belts` runs at the top of `on_tick`, before anything is read, and puts each
   belt through `check_and_update_neighborhood` -- the same call the build events already
   make. It is bounded at 256 belts a tick and whatever is left over waits, so a mod cloning
   a factory cannot turn into a spike.
4. The queue lives in `storage` rather than in a local, because a save can be written between
   the tick the belt appears in and the tick it is looked at -- and because a multiplayer
   client joining in that gap must inherit it. A `LuaEntity` survives the round trip and comes
   back valid, measured, and the drain checks `valid` anyway for the belt that was built and
   taken away in between. Once the drain catches up the queue is dropped outright rather than
   left to grow for as long as the game lasts.
5. `onModifyEntity` now lets loaders through as well as belts, and
   `check_and_update_neighborhood` judges the entity itself only if it is a belt. A loader is
   worth hearing about because a belt handing over to one is a dead end; a loader is not worth
   judging, because `LANES` has no entry for one and it would be watched forever as a
   two-lane dead end.
6. **Every build event is gone.** `on_built_entity`, `script_raised_built`,
   `script_raised_revive`, `on_entity_cloned`, `on_robot_built_entity` and
   `on_space_platform_built_entity` were each telling the mod a second time what the trigger
   had already said, and each cost a second neighborhood check per belt built. One road now,
   not two: every belt is judged on the tick after it appears, by which time whoever built it
   has finished configuring it.

   Not one of the six went on an assumption. The first four were measured in `test/probe`.
   The last two took a working fixture in the suite, and getting there cost two wrong
   beliefs worth recording, because both made a healthy-looking world in which no robot ever
   moved. A roboport's material slots are for repair packs: a robot fetches what it builds
   with from the storage and provider chests of the network, so a roboport stuffed with belts
   and no chest anywhere dispatches nobody. And a roboport sends nobody out until its buffer
   is over `recharge_minimum`, which is 40MJ and fills at the 5MW its input flow limit
   allows, while a roboport whose energy is set by hand and which is on no electric network
   at all reports low power for ever.

   The removal events are all still listened to, and they are not redundant: they report a
   belt while it is still standing, which is when its neighbourhood can be read cheaply.
7. `complain_if_deaf` reads `created_effect` back off the prototypes at startup and writes a
   line to the log naming any belt or loader prototype that no longer carries ours. Appending
   protects against a mod that appends; nothing protects against one that assigns over the
   whole field, and the failure is otherwise completely silent.
8. **The background reading walks what is written down.** It used to walk every chunk of
   every surface and search each one for belts. The belts are all written down now, so it
   steps through those instead and asks the engine for each by unit number, which is 66,981
   units a cycle on the measured save against 105,884, and a cheaper unit at that.

   Walking the map is gone rather than kept as a fallback, which is a deliberate choice and
   not an oversight. It follows that a belt the mod has never met is one it never will: if
   another mod assigns over the trigger on a prototype, belts of that prototype are reported
   by nothing, written down by nothing, and never looked at again. `complain_if_deaf` says so
   in the log and that is all it does. The alternative was carrying a second reading, and a
   second set of state for it, for a case that a line in the log describes perfectly well.
9. **The removal half.** `remember` writes a belt's packed position into
   `storage.belt_positions`, keyed by surface then by unit number, and registers it with
   `register_on_object_destroyed`. It is called for every belt `check_and_update_entity`
   judges -- which is how the ones already standing when the mod arrived are picked up, since
   `refreshData` walks all of them -- and again in the drain, which is the only place a loader
   is ever seen.

   `onObjectDestroyed` looks the number up, drops it, forgets any watch on it, and re-reads
   the spot it stood on. Every ordinary removal has already dropped its own entry through
   `forget`, so anything still in the table when the notice arrives went without a word, and
   a belt that was mined does not have its neighbourhood read a second time.

One consequence worth stating, because it is a behaviour change rather than an
implementation detail: a belt a player builds by hand is now judged on the following tick
instead of within the build itself. For a mod about what comes off the end of a full belt
that is nothing -- items take far longer than a tick to arrive -- but it is the commonest path
there is, so it has tests of its own rather than riding on the silent ones.

**Every test of this is counted in ticks, and none of them may simply wait.** The arena is
small enough that the background reading of the map finds a new belt within about five ticks
by itself, so a test generous enough to give the mod six hundred ticks passes with the whole
feature ripped out. The robot and platform tests were both written that way first and both
passed while the trigger was disabled, which is how the trap was found. What they measure now
is the gap between the tick the belt first exists and the tick it is first watched: one with
the trigger, five without it.

`test/ft/created.lua` covers it, counted in ticks. Every test in it was checked by disabling
the handler and confirming that it fails -- which matters more than it sounds, because the
test arena is small enough that the background reading comes round within a couple of hundred
ticks. Any test generous enough to wait that long passes with the whole feature ripped out.
The end-to-end tests in `lifecycle.lua` are in exactly that position and are no proof of
anything here; one or two ticks is a window only the trigger can meet.

## A player joining a game already in progress

A joining multiplayer client does not run the game from the beginning. It receives the state
at some tick and carries on from there, which means its Lua state was built by deserializing
while everybody else's was built by running. Anything the mod keeps outside `storage` is
therefore re-derived on that client alone and can differ from everyone else's -- which is
exactly why the background reading keeps its chunk iterator out of `storage` and stores only
how far along it is.

The queue of belts waiting to be looked at is in `storage`, so it transfers with everything
else. A client that joins between the tick a belt was built and the tick it is judged
inherits the same queue and judges the same belts on the same tick. Two things about that
were worth measuring rather than assuming, and both were measured on 2.1.17:

- **A `LuaEntity` held in `storage` survives the round trip.** Written into a save and read
  back, it comes back valid with the same `unit_number`. Had it not, the queue would have been
  losing belts on every save and every join, silently.
- **`pairs()` gives the same order after a load as before the save.** Four shapes were tried:
  keys sequential and large, keys scattered so the order is the hash's rather than merely
  ascending, and both of those again after being churned -- filled and partly emptied sixty
  times over, so the table's layout was reached by insertion and deletion rather than by
  inserting the keys it ends up holding. Every one came back in exactly the order it went in.

That second result says the budgeted drain was safe as it stood, because the belts it takes
in a tick would be the same ones on every client. **The drain does not rely on it anyway.**
The queue is a list with an integer cursor rather than a table keyed by unit number, so which
belts a tick takes is a question of arithmetic and not of iteration order. Nothing documents
the ordering guarantee, the failure mode if it ever changed would be a desync rather than a
visible bug, and an index costs nothing. A set keyed by unit number sits beside the list to
keep a belt built and rebuilt in one tick from being judged twice; it is only ever asked
whether it contains something, never iterated.

Nothing else the mod added here lives outside `storage`: the budget is a constant and the
drain is a function of the queue.

## Other things that might have served, and do not

Asked of the API rather than of memory, for the residual gaps below.

**A periodic trigger on the prototype** would be the prize: an engine-driven heartbeat per
belt would replace walking the map for every one of the remaining gaps at once, since it
would re-offer each belt on a schedule without any chunk iteration. `regular_trigger_effect`
exists, and is declared only by `ArtilleryFlarePrototype` and `ParticlePrototype`.
`trigger_interval` belongs to `LandMinePrototype` alone. Neither reaches a belt.

**A sticker** was the last candidate, because `StickerPrototype` carries `update_effects`,
which is periodic, and a sticker attaches to an entity. A belt will not take one: measured,
`create_entity` refuses with "Can't create sticker, target does not accept stickers", and
there is no prototype property to change its mind -- only `sticker_box` and
`stickers_per_square_meter`, neither of which is a permission. It would have been rejected on
cost anyway, since it means one extra entity per belt and 66,981 of them on a real save.

**An event for wires or circuits** does not exist. All 225 events the game has were read;
none mentions a wire, a circuit, or a control behaviour, and none reports a script changing a
belt's direction. `on_player_rotated_entity` and `on_player_flipped_entity` cover the player
doing it and nothing covers a script. The mod's existing claim about this is accurate.

**`dying_trigger_effect`** fires when something is killed by damage, which
`on_entity_died` already reports. It says nothing about `destroy()`, which is the removal case
that is actually missing.

So there is no second mechanism to find. What is left for the gaps below is
`register_on_object_destroyed` for removal, a mod choosing to tell us for the rest, and the
background reading underneath both.

## What the background reading is still for

It is still there, and it should stay. Four things can still put the registry out of date, in
rough order of how likely they are to happen on somebody's map.

### A belt put under circuit control by script

No signal exists, at any cadence, for a wire being connected or a control behaviour changing.
Of every event the game has, none mentions wires or circuits, and the probe confirms that
setting `circuit_enable_disable` is heard by nothing. Three human paths to it are heard -- the
window being closed, settings pasted, a blueprint stamped over the belt -- and a script
arriving at it any other way is not.

### A belt turned by script, or a linked pair joined

`entity.direction = ...` and `connect_linked_belts` are both silent, measured. A player
rotating or flipping a belt is heard. Nothing reaches these but the reading, or a mod saying
so.

### A mod that assigns over the `created_effect`

If another mod replaces the field rather than appending to it, belts of that prototype are
never heard of at all. `complain_if_deaf` names them in the log at startup, and that is the
whole of the response.

**This is the one place the mod now breaks rather than degrading**, and it is a choice. Every
build event has gone, so the trigger is the only creation notice there is; and the background
reading walks what has been written down, so a belt that was never written down is not
revisited either.

It is not quite true that nothing can find such a belt, and the difference is worth knowing,
because it decides how bad the failure looks in practice. Judging a belt means looking at the
belts around it, and every belt looked at is written down. So an unheard belt standing in the
right relation to one that *is* heard gets picked up as a side effect. Measured, in
`test/ft/created.lua`, by forgetting a belt and seeing what picks it up again:

| what happens next to it | picked up |
| --- | --- |
| a belt it feeds is built | yes |
| another belt into the same belt is built | yes |
| a belt that feeds *it* is built | **no** |
| anybody names the spot, by remote call or `belt-overflow-changed` | yes |

The third line is the shape of the hole. `check_and_update_neighborhood` looks at what feeds a
belt, and at the other feeders of what it feeds, and at an underground or linked partner --
but never at what the belt feeds, because building into something does not change that
something's own answer. `refreshPosition` is the wider net: it judges every belt within a tile
and a half rather than following the joins, which is why naming the spot reaches a belt the
neighbour check cannot, and why a belt being *removed* nearby picks up its neighbours too.

So a clobbered prototype in the middle of a working factory will largely be papered over by
ordinary building going on around it. One standing on its own will not be, and that is the
case that stays wrong indefinitely.

Both of the obvious cushions were considered and both were dropped. Keeping the chunk walk as
a fallback means carrying a second reading and a second set of state for it for ever, to serve
a case that has never been observed. Re-registering the build events only for the prototypes
`complain_if_deaf` names is cheaper -- `on_built_entity` takes an event filter, and the
decision would have to be made where handlers are registered rather than in `on_init`, since
registrations do not survive into a session that merely loads a save -- but it is still a
whole second path for the same case. A line in the log describes the fault well enough for
whoever has to fix it, and the fault is somebody else's mod overwriting a field it should have
appended to.

### So the cadence could change now

The reason not to slow the background reading down was the destroy gap: it was the common one
and the reading was the only thing covering it. That is closed, and what is left -- a circuit
condition set by script, a belt turned by script, a linked pair joined, a prototype whose
trigger another mod has overwritten -- is genuinely rare. A longer cycle costs those a slower
answer and costs nothing else.

The change itself is one number, `RESCAN_BUDGET`, and it has deliberately not been made here.
Lowering it from 64 to 16 would quarter what the reading costs every tick and take the cycle
on the measured save from 1,047 ticks to about 4,200, which is a little over a minute. Whether
that trade is the right one is a judgement about how long a belt wired to a circuit may sit
unnoticed, not something the measurements settle, and it does not belong in the same change as
a correctness fix.

The other half of that saving is already taken: the reading walks `storage.belt_positions`
now rather than the chunks, which is the second way the position table pays for itself. There
is a third now. What comes off a belt is offered to a belt touching where it landed, and which
belt stands on a tile is answered out of an index built in the same place the positions are
written down and erased with the same stored position when a belt goes. `test/probe/index.sh`
weighs it: 4.01 bytes a belt, beside the 3.8 the positions cost, and it takes
`find_entities_filtered` out of the overflow path entirely.

Two things also worth writing down about what is *not* a failure mode:

- A belt that was already standing when the mod was added, or when the mod set changed, is
  found by `refreshData`, which walks everything outright. That is a different mechanism from
  the rolling reading and is unaffected by any of this.
- A mod that builds belts in its own `on_init` is heard. Every mod's control script is loaded,
  and so every handler registered, before any `on_init` runs; and this mod's own `on_init`
  reads the whole map regardless.

## What is still unmeasured

- ~~The size of a position table in a real save.~~ Measured, in `test/probe/size.sh`: three
  saves carrying the same ten thousand belts and differing only in what is remembered about
  them, all four generated from one fixed seed so that what is subtracted is the storage and
  not the terrain. The registration costs about 4.6 bytes a belt zipped and the position 3.8,
  so some 550KiB across the 66,981 belt-likes of a real Space Age save, against a file already
  47MB. That is what unblocked the removal half. The tile index added since costs another
  4.01 bytes a belt, measured the same way in `test/probe/index.sh`.
- **What a very large build costs.** The trigger is one Lua call per belt created, the same
  order as the `on_built_entity` handler the mod already runs, and the drain is bounded -- but
  a thousand-belt blueprint revived by bots in a few ticks has not been timed.
- ~~A belt built by a space platform.~~ Measured now, in `test/ft/platforms.lua`, with a
  ghost on a platform and the belts and robots to build it in the hub. The trigger hears it,
  so `on_space_platform_built_entity` went with the rest.
