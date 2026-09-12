# Hearing about a belt without being told

Written 2026-09-12. Everything stated as measured here came out of `test/probe/run.sh`
against Factorio 2.1.17; the transcript it produced is `test/probe/transcript-2.1.17.txt`.
Run it again against a new version and see whether this still holds.

Two of the gaps in `correctness-gaps.md` are the same gap wearing different hats: a script
that builds or destroys a belt without raising anything. The mod cannot hear it, so it reads
the whole map in the background instead, a slice a tick, forever. On a real save that costs
a fixed 64 units of work every tick of the game's life and takes about 28 seconds to come
round. This is what it would take to hear those changes as they happen and stop paying for
the reading.

The short of it: **creation can be heard exactly, and removal can be heard exactly, and
neither needs the mod that did it to cooperate.** What is left over -- a circuit condition
set by script, a belt turned by script, a linked pair joined by script -- has no signal of
any kind behind it, and is the only thing a background reading is still the cure for.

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
            custom_event = "belt-overflow-belt-built",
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
data:extend({{type = "custom-event", name = "belt-overflow-belt-built"}})
```

and the control script subscribes to it by that name, the way it would a custom input, since
custom events share that namespace:

```lua
script.on_event("belt-overflow-belt-built", onBeltBuilt)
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
| `clone_entities` and `clone_area`, in bulk | yes, one per belt |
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

That is the real price of this half, and it is a table of every belt on the map. On the save
measured below that is 66,981 entries. Packed as one integer per belt, surface and position
folded together, it is a number-to-number table of that size in `storage`, which is not free
but is small next to a save that is already 47MB. It has not been measured, and it should be
before this is built.

It pays for itself twice, though: a table of every belt the mod knows about is also something
it can walk directly, which is a cheaper thing to walk than every chunk of every surface.

## What this would do to the background reading

On `_autosave-platform-9s-first-trip-to-solar-system-edge.zip`, eleven surfaces:

```
all surfaces: 38903 chunks, 66981 belt-likes
the background reading costs 105884 units a cycle at 64 a tick,
so one cycle is 1654 ticks, about 27.6 seconds
```

Of the things the reading is there to catch, creation and removal would both be heard within
a tick instead of within 28 seconds, and would be heard on maps where the cycle runs to
minutes just as quickly.

Looking for this turned up a third thing the events never catch: **loaders**. A loader does
appear in the feeding belt's `belt_neighbours.outputs`, measured, and `output_refuses` treats
it as something that refuses, so a loader built in front of a belt makes that belt a dead
end -- but `onModifyEntity` acts only on the four belt types, so no build event for a loader
reaches anything and only the background reading puts it right. That is now its own entry in
`correctness-gaps.md`, and it does not need any of this to fix: widening that filter closes
it. Worth knowing here only because a `created_effect` on the loader prototypes closes it
too, for free, on the way past.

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

## Asking, for the three that are heard by nothing

The custom event above is a channel the *engine* fills in, and it only ever carries what the
engine knows. For a circuit condition set by script there is nothing to carry, so the only
route left is the mod that did it telling us, and there are two shapes for that.

The mod already has the first: `remote.call("belt-overflow", "refreshPosition", position,
surface)` and `refreshChunk`, which the README documents. That is a complete answer for a mod
that is willing to say so.

The second is a custom event again, but the other way round -- one the other mod raises and
we listen to. A `custom-event` prototype serves here as well as it does above, and better
than `script.generate_event_name()` does: a generated id exists only once the game is
running, so a mod that wants to use it has to fetch it from us by remote call first, whereas
a prototype name is a constant that can be written into their source. It is `on_event` on our
side and `script.raise_event("belt-overflow-changed", {...})` on theirs, with nothing
arranged beforehand.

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

## What would have to be settled before building it

- **The size of the position table in a real save.** Estimated small, not measured. Build a
  copy of a big save with the table in it and compare.
- **Space platform construction.** Not measured, because the probe runs vanilla. The mod
  keeps its `on_space_platform_built_entity` handler either way, so this is a question of
  whether the trigger is redundant there rather than whether anything is missed.
- **What a big build costs.** The trigger is one Lua call per belt created, which is the same
  order as the `on_built_entity` handler the mod already runs, but a thousand-belt blueprint
  revived by bots in a few ticks is worth timing.
- **A mod that assigns over `created_effect` in its own `data-final-fixes`.** Appending
  protects against a mod that appends; nothing protects against one that assigns. Worth a
  check at the top of `on_init` that the effect is still on the prototypes, and a complaint
  in the log if it is not.

## What it would look like

1. `data` declares one `custom-event` prototype, `belt-overflow-belt-built`, and
   `data-final-fixes` appends one `script` effect naming it to the `created_effect` of every
   belt-like and loader prototype.
2. `script.on_event("belt-overflow-belt-built", ...)` writes the entity into a queue and does
   nothing else, because it is running inside `create_entity` and the belt is not joined up
   yet. Being a channel of our own, it needs no check that the effect was ours.
3. The top of `on_tick` drains the queue through `check_and_update_neighborhood`, which is
   what the build events already call, and registers each belt with
   `register_on_object_destroyed`, remembering its packed position.
4. `on_object_destroyed` looks the number up, and if it is a belt we knew about, re-reads the
   neighborhood of where it stood.
5. The existing build and mine handlers stay as they are. They arrive at the same queue, and
   a belt that turns up twice in one tick is looked at once.
6. The background reading stays, for circuits and script rotations and linked pairs, and its
   cycle gets very much longer. The six tests in `lifecycle.lua` that wait for the reading
   become tests that expect an answer in a tick, which is the acceptance test for all of the
   above.
7. A second `custom-event` prototype, raised by anyone who cares to, for those three. The
   README gains its name beside the remote calls it already documents.
