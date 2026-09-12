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

### An item nothing will take is lost

**Trigger:** a spill that lands nowhere at all. `spill_item_stack` makes an entity for what
lands on the ground and nothing whatsoever for what lands on a belt, so an empty answer means
either that a belt has the item or that nowhere would have it. The mod assumes the first and
does nothing, which loses the item when it was in fact the second.

**Why that way round:** assuming the second means putting the item back, which makes an item
that never existed whenever a belt really had taken it -- and that was happening constantly.
Every belt feeding a loader was doing it: the spill went onto the loader, the check for "a
belt at the spot" did not count loaders, and a copy went back on the belt. Minting items is
worse than losing them, and the losing is far rarer than the minting was.

**How rare:** spilling takes the nearest free slot and keeps looking outward, and the ground
takes a great deal. Nine hundred spills into open ground never once failed and reached only
seven tiles, and that was one item at a time, without the mod's own habit of topping a heap
up to a full stack first. A chest on every tile of a thirteen by thirteen yard did not stop
it either. "Nowhere at all" wants the reach setting turned down by hand and then water or a
hole in every direction within it. Two tests in `nowhere.lua` arrange exactly that and are
switched off until the engine will say what a spill put on a belt.

**On a space platform it is not rare.** The floor is small, finite and mostly belt, so
nowhere is reached routinely. An overflow there used to go over the nearest edge; it is now
lost instead, because throwing it over the side when a belt had in fact taken it threw a
second copy. A belt pointed off the edge still throws what comes off it clear, since nothing
is being guessed there. Two tests in `platforms.lua` are switched off for it.

**Would close it:** a second return value from `spill_item_stack` naming what it put on
belts, asked for at https://forums.factorio.com/viewtopic.php?t=136097. It becomes
`local made, on_belts = surface.spill_item_stack{...}` and the guess goes away, along with
all four switched-off tests; `on_belts == nil` tells an engine that has it from one that does
not, so no version check is wanted either.

**Already ruled out:** placing the item on the neighbouring belt deliberately.
`create_entity` ignores belt spacing entirely -- a lane of a tile that holds four accepted
twelve at one position -- and `insert_at_back` means the back of the whole merged run, which
can be a long way upstream. Counting the items on every belt within reach either side of the
spill does tell the cases apart exactly, and was measured doing so, but the count has to be
taken before the spill and so is paid on every one of them.

### A belt taking what the far end could have had

**Trigger:** a belt that is a dead end because what it hands over to is *slower*, rather than
because it takes nothing. A fast belt handing over to a slow one is the case; so is a belt
feeding a loader, which the mod calls a dead end whatever the loader is doing.

**Effect:** the far end gets about half of what it should. Measured on the `mixed.lua`
fixture -- four express belts into six yellow ones into a loader and a chest -- the chest
takes 0.253 items a tick with the mod kept off and 0.124 with it watching, while 648 items
go on the ground.

**Why:** `poll_interval_of` works the window out from `belt_speed_of(entity)`, the speed of
the belt being watched. An item's turn to leave comes round at the speed of whatever is
taking it. Express to yellow is a window of three ticks against a turn that comes every
eight, so five readings in eight find an item that has simply not been called yet and take
it. The comment on that function already says what is wrong with that: "a window shorter
than that calls an item held up before its turn has even come round -- which means taking it
before whatever is at the end of the line has had its chance at it."

**How it hid:** the same fixture was duplicating items at the loader, because spilling put
them on the loader, the mod could not tell, and put a copy back on the belt. The two were
within a few percent of each other, so the test that exists to catch exactly this passed.
Both are old. Neither would have hidden the other if the test had measured against what the
fixture delivers with the mod switched off, rather than against a figure worked out from
belt speeds, which counterfeit items satisfy just as well.

**What recognises it:** the speed of the *second* item along the lane, which is the
throughput of the join and can be read off the belt without knowing anything about what is
ahead. Measured over 120 ticks on an express belt: no second item at all when running
freely, 0.03125 tiles a tick when metered by a yellow belt -- the yellow belt's own speed --
and 0.00000 when there is nothing ahead at all. The front item cannot say this, because it
stops at the end of the lane on every belt that hands over, flowing or not. It also gives
the amount rather than only the fact, `(belt_speed - observed) / ITEM_SPACING` items a tick,
which is the surplus and no more, and it answers the loader with no rule about loaders: a
receiver of equal speed leaves nothing over.

**Not yet built.** The signal is clean averaged over a hundred ticks and too noisy over one
reading interval, since a metered belt's second item either moves a whole step or none at
all depending where in the receiver's cycle the look lands.

### An item id reused

**Trigger:** enough items passing over belts for a `uint32` to wrap.

**Effect:** a reading could take a new item for the one that was there, and call a working
belt held up.

**Unverified.** Nothing has been measured about how ids are allocated or whether they are
reused.
