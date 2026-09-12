# What this mod still gets wrong

Written 2026-09-11, and revised whenever the mod is. Every entry says what the gap is, what
has to happen to hit it, how long it lasts, and what would close it. Anything fixed stops being a gap and
leaves this file, so a stale entry here is itself a bug.

The mod works in two halves, and every gap belongs to one of them:

- **the registry** — which belts might be dead ends, worked out when something changes near
  a belt, when a slice of the map is read in the background, and when the whole map is read
- **the reading** — whether a watched belt is being held up, asked of its front item once
  every time the belt could have brought one item length along

A gap is either *the registry not hearing about a change*, or *the reading being late*.

**Nothing here is a state a save stays in.** The mod reads the map again of its own accord,
a slice each tick. The slice is a fixed amount of work rather than a fixed share of the map,
so what it costs does not depend on the map and what varies instead is how long it takes to
come round: moments on a small map, around a minute on a large one, longer on the largest
there are. So every gap below that the events cannot close is a delay rather than a
permanent wrong answer.

The whole map is also read outright when the mod is added to a save and when the mod set or
a mod version changes, and a mod that does something the events do not describe — builds a
belt silently, or wires one to a circuit — can put this mod straight at once rather than
waiting out the minute, by naming the spot or the chunk it changed. The README says how.

## Delays, by design

### A belt with nothing on it is looked at up to a second apart

**Trigger:** any watched belt whose lanes are all empty. It is looked at half as often for
each reading that finds nothing, up to once a second.

**Effect:** when items arrive at it, up to a second passes before the first one is shed.

**Duration:** bounded at 60 ticks. A belt carrying anything at all is never left this long,
because that would leave surplus on it and back the line up further than it should.

**Deliberate.** This is part of the price of not reading nine thousand lanes a tick.

### A belt that jams is left up to a second before the first stack comes off

**Trigger:** a watched belt that has shed nothing lately jams. Belts that have shed something
within the last second are read on their own beat every tick; the rest are read a slice at a
time, and the whole watch list is walked within a second.

**Effect:** up to a second between a belt jamming and the first stack coming off it.

**Duration:** bounded at 60 ticks. Nothing beyond that: the reading that finds it puts it
back on the short list, where it is read on its own beat and sheds at the rate the line
behind it delivers, so the delay is in noticing and never in the rate.

**Deliberate.** It is what makes the cost of watching a map depend on how often the list may
be walked rather than on how long the list is.

### A reading is put off while the front item still has ground to cover

**Trigger:** every watched lane's front item is far enough from the end that the belt could
not have carried it off yet.

**Effect:** none. The window a lane is judged over grows to match, and what was written down
is kept, so the reading that does happen acts on the whole stretch.

**Duration:** never longer than the delay above.

## The registry not hearing

### A script that builds or destroys without saying so

**Trigger:** another mod calling `create_entity` or `destroy` without `raise_built` or
`raise_destroy`.

**Effect:** a belt built this way is not watched, so it does not overflow. A belt destroyed
this way leaves the belt behind it believing it still has somewhere to go.

**Duration:** until something else changes nearby, or the background reading of the map
reaches that chunk, whichever comes first. Six tests in `lifecycle.lua` cover both
directions and wait for the reading rather than for an event.

### A belt becoming controlled by a circuit

There is no signal for this at all. Nothing in the game reports a wire being connected or a
control behaviour changing — of every event the game has, none mentions wires or circuits.
So the mod cannot see a belt become circuit controlled; it can only see three other things
happen and guess that this might be why.

**What it does hear:** the player closing the window they set the condition in, settings
copied onto the belt from another entity, and a blueprint stamped over it. Each of those
causes the belts feeding it to be looked at again.

**What it does not hear:**

- another mod setting `circuit_enable_disable` by script
- anything else that arrives at a set condition without one of those three moments

**Effect:** the belts feeding it are not dead ends as far as the mod knows. When the circuit
stops that belt, they back up in silence and nothing is shed.

**Duration:** until something is built or removed near them, or the background reading of the
map reaches that chunk. A test in `circuits.lua` connects a wire with nothing raised at all
and waits for it.

**How sure are we of the part that works:** the copy-paste path has a test, and so does the
blueprint path -- stamping a blueprint over a belt that is already standing there pastes the
settings and raises an event of its own, which `build_from_cursor` does perfectly well with
no display attached. The window path is the one that is believed rather than demonstrated:
`on_gui_closed` cannot be raised by a script, and setting `player.opened` from a script on a
headless game does not open anything, so the event never comes. Showing it wants a real
client, driven through the Xvfb and xdotool harness. What catches it in the end either way is
the background reading of the map, which is tested.

**A circuit condition stops one belt, not a run.** A test in `circuits.lua` wires one belt in
the middle of seven and finds the other six still working and items still moving past it, so
treating each belt separately is right.

### A script changing a belt's direction, or connecting a linked belt pair

**Trigger:** `entity.direction = ...` or `connect_linked_belts` from another mod. A player
rotating or flipping a belt is heard; a script doing the same silently is not.

**Effect:** what feeds what changes without the registry being told.

**Duration:** until something near it changes, or the background reading of the map reaches
that chunk.

## The reading being wrong

### An item put on a belt by something other than the belt behind it

**Trigger:** an inserter, a loader, or a script dropping an item nearer the end of a lane
than the item already at its front, between two readings.

**Effect:** none any more, but the case is narrow enough to be worth watching. The front
item's id changing is read as a departure unless the new front is *nearer* the end than the
old one, which is what tells an arrival from a departure. A test covers an inserter filling
a dead end.

**Residual:** an arrival that lands at exactly the position the departing item vacated is
indistinguishable from a departure. It costs one reading.

### An item spilled onto a belt that is not the one it was aimed at

**Trigger:** the tile a belt aims at will not take the item, spilling searches outward, and
what it finds is another belt rather than bare ground.

**Effect:** spilling makes no entity when an item lands on a belt, so the mod cannot tell
that from nothing having happened. It checks whether the item came back to the belt it left,
and whether a belt stands where it was aimed, but a belt further out is neither.

**Consequence:** **the one remaining way the mod can make an item that did not exist**, by
two routes. On a planet the item is put back on the belt it came from, having also been put
on the other belt. On a space platform the branch below runs first and throws a second copy
over the side instead.

**How near it is:** spilling takes the nearest free slot, belt or ground, and does not reach
past free ground for a belt. Measured with open ground all round, a belt one tile from the
spot took nothing at all in ten tries while every item landed on the ground at the spot
itself; a belt standing on the spot took six of ten. So this needs no free ground nearer
than the nearest belt with room, and that belt further from the spot than the tile the mod
checks. That is a local condition rather than a buried map, and a jammed dead end works its
way towards it: its pile grows outward from the same spot, and when the frontier passes a
neighbouring belt that belt becomes the nearest free slot and stays one. Moving the taking
further up the line does not help, since the putting down stays where it was.

How long that takes is the saving grace. The ground is filled a stack at a time, not an item
at a time: each spill tops up the heap this belt made last time until it holds a full stack,
so the frontier does not move at all for fifty to two hundred items, and `reaches` does not
either. A yellow belt fills one heap in about seven seconds and a tile's worth of them in
half a minute, which puts a belt two tiles off some thousands of items away -- minutes of
unbroken jamming at best, hours at an ordinary rate. And the other half of the condition
keeps it rarer still: a dead end with open ground in front lands every spill at the spot
itself and never touches a belt at all.

**Where it bites hardest:** a space platform, whose floor is small, finite and mostly belt,
so "nothing on this floor will take it" is reached routinely and every such reading is a
chance for a belt to have taken it.

**What is actually missing:** only the report. `spill_item_stack` puts the item on the belt
perfectly well -- measured on a stopped belt, it lays items down one per call at spaced
positions, three to a lane, and on the call after the lane fills it returns a ground entity
instead, so it honours spacing and capacity and falls back to the ground by itself. What it
will not say is which of the two it did. A request for a second return value naming the
items it put on belts is filed at https://forums.factorio.com/viewtopic.php?t=136097; if it
lands, this entry closes with `local made, on_belts = surface.spill_item_stack{...}` and
nothing else, and `on_belts == nil` distinguishes an engine that has it from one that does
not, so no version check is wanted either.

**Stopgaps, none yet taken:**

- *Count the belts within reach before and after the spill.* Exact, demonstrated on a belt
  three tiles off with the ground between it buried, and no change to what a player sees.
  Costs a `find_entities_filtered` and a `get_item_count` per lane on every spill, which is
  only affordable if the radius is kept small -- and it can be, since the last landing
  distance is already tracked for the marker-move-back and bounds where the next one can go.
  The spill's own `max_radius` has to be tied to the radius searched, or the bound is a
  guess rather than a fact.
- *Let the item be destroyed when nothing takes it.* Two deletions and the duplication
  becomes impossible, since the stack leaves the lane once and is never put back. It turns a
  belt whose surroundings have filled from something that jams visibly into something that
  quietly consumes everything reaching it, and it does not help the space platform branch,
  where doing nothing and throwing the item overboard are different actions.

**Already ruled out:** handing the item to a neighbouring belt deliberately. Placing it with
`create_entity` ignores belt spacing entirely -- a lane of a tile that holds four accepted
twelve at one position -- and `insert_at_back` means the back of the whole merged run, which
can be a long way upstream.

### An item id reused

**Trigger:** enough items passing over belts for a `uint32` to wrap.

**Effect:** a reading could take a new item for the one that was there, and call a working
belt held up.

**Unverified.** Nothing has been measured about how ids are allocated or whether they are
reused.
