# factorio-mod-belt-overflow
A mod for the game Factorio, causing full belts to overflow at the end.

## What?

Whenever items on a belt are unable to proceed ahead smoothly, they will fall off the belt onto a nearby tile. That tile might be empty, or it could be onto another belt, wreaking havoc on your production line.

Items can fall off at the end of a series of belts (and splitters and underground belts), at a side loading location, at a splitter being used to combine two belts, and a few other places that items can get stuck.

Items that spill near unwalkable tiles (ocean, lava, etc) will fall in and be lost. Items that spill near the edge of a space platform will fall off and be lost.

## Settings

* **Belt Overflow Indicators** Draw red highlights over belts that have the potential to overflow. Default off.
* **Overflow Spill Reach** How many tiles an overflowing item may be carried to find somewhere it fits. 0 uses the default set by the mod. Default 0.
* **Overflow Lands In Stacks** Spill items into item stacks instead of individual items, so 900 iron plates take up 1 tile instead of 100 tiles. A heap covers less ground, so it reaches a nearby belt more slowly. Default off.

## This is impossible!?

Suggested approaches for avoiding overflowing belts:
* Ensure demand exceeds supply, e.g. more assemblers than furnaces
* Use buffer chests
  * Monitor them with alarm circuits
* Return unused materials back to the main bus
* Pull items directly from your main bus
* Use logistic bots
* Use belt loops everywhere, so inserters won't put items on full belts
* Use direct insertion between buildings, furnace to assembler to assembler
* Use circuits and/or smart inserters to avoid over-production

Suggested approaches for minimizing damage from overflow:
* Ensure no belt terminates near another belt
* Use splitter filters or smart inserters to filter trash from belts before they reach your assemblers

## For other mods

This mod works out which belts might overflow when it hears a belt built, rotated or removed nearby.

**You do not have to raise anything when you build a belt.** The mod puts a `created_effect` on every belt, underground, splitter, linked belt and loader prototype, so the engine tells it whenever one of those is created, whatever created it and whether or not `raise_built` was passed. It hears the belt on the tick it appears and looks it over on the next one. Nothing is asked of you. Raising `script_raised_built` to inform this mod is not merely unnecessary now but has no effect: it listens to no build event at all any more. `on_built_entity`, `script_raised_built`, `script_raised_revive`, `on_entity_cloned`, `on_robot_built_entity` and `on_space_platform_built_entity` are all gone, because the trigger was measured reporting every belt each of them named.

If your mod replaces the `created_effect` on a belt prototype rather than adding to it, this mod will never hear of belts made from that prototype at all, and will say so in the log at startup. Append to that field rather than assigning over it.

**You do not have to raise anything when you destroy one either.** The mod writes down where every belt it has seen stands and asks the engine to tell it when one of them goes, so `destroy()` with nothing raised is heard within a tick or two and the belt behind it starts overflowing.

What it still cannot see is a belt that is turned by script, a linked pair joined by `connect_linked_belts`, and a belt wired to a circuit or given a condition by script. The game raises nothing for any of those. It goes back over the belts it knows about in the background to catch them, at a fixed cost per tick, so nothing stays wrong indefinitely; a small map comes round in moments and a large one in under twenty seconds. To have one of them picked up at once instead, say so:

```lua
script.raise_event("belt-overflow-changed", { position = position, surface_index = 1 })
script.raise_event("belt-overflow-changed", { chunk = chunk_position, surface_index = 1 })
```

`belt-overflow-changed` is a `custom-event` prototype, so its name is a constant you can write straight into your source and there is no id to fetch first. Guard the call with `script.active_mods["belt-overflow"]`, since raising an event no prototype declares is an error. Give it either a `position` or a `chunk`, and `surface_index` or `surface`; a `position` is the cheaper of the two and covers the usual case.

The same work is reachable by remote call, which is the older door to the same room:

```lua
remote.call("belt-overflow", "refreshPosition", position, surface)  -- one spot
remote.call("belt-overflow", "refreshChunk", chunk_position, surface)  -- one chunk
remote.call("belt-overflow", "refreshData")  -- every belt on every surface
remote.call("belt-overflow", "watching", unit_number)  -- is this belt a dead end to it?
```

`surface` is a `LuaSurface`, an index, or a name, and may be omitted for the first surface. The first two return `false` if that surface does not exist. `refreshPosition` looks at the tile and the belts beside it, which covers a belt appearing or disappearing there. `refreshChunk` looks at the chunk and two tiles beyond its edges. `refreshData` walks every chunk of every surface and takes seconds on a large map, so prefer the narrower ones. `watching` answers whether this mod takes that belt for a dead end, which is the question behind "will anything ever be taken off it".

Known bugs:
https://github.com/sparr/factorio-mod-belt-overflow/issues