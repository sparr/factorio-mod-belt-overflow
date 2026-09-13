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

**Nothing here is a state a save stays in.** The mod goes back over the belts it knows about
of its own accord, a slice each tick. The slice is a fixed amount of work rather than a fixed
share of them, so what it costs does not depend on the map and what varies instead is how long
it takes to come round: moments on a small map, under twenty seconds on a large one. So every
gap below that the events cannot close is a delay rather than a permanent wrong answer.

The one exception, and it is not listed below because it is somebody else's doing rather than
this mod's: a prototype whose `created_effect` another mod has assigned over instead of
appended to is never heard from, and the reading will not find it either, because the reading
goes over belts this mod has met rather than searching the ground. All the mod does about it is
name the prototype in the log at startup.

Such a belt is still picked up if a belt it feeds is built beside it, or another belt into the
same belt, or if anybody names the spot — judging a belt writes down the belts around it. What
is not picked up is a lone one, or one that is only ever fed into.
`doc/hearing-without-being-told.md` has the measured table.

The whole map is also read outright when the mod is added to a save and when the mod set or
a mod version changes, and a mod that does something the events do not describe — wires a
belt to a circuit, or turns one by script — can put this mod straight at once rather than
waiting out the minute, by naming the spot or the chunk it changed. The README says how.
Building and destroying a belt silently are no longer on that list: the engine reports both
of its own accord, through a `created_effect` on the belt prototypes and a destruction notice
on every belt the mod has seen, and no cooperation is wanted for either.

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

**Duration:** bounded at the two waits added together -- up to a second of having been left
alone for being quiet, and up to a quarter second for the rolling look to come round --
so about 75 ticks. Nothing beyond that: the reading that finds it puts it back on the short
list, where it is read on its own beat and sheds at the rate the line behind it delivers, so
the delay is in noticing and never in the rate.

That the two add up is not obvious and was not noticed when this was built. With the rolling
look on a one-second cycle, a megabase audit found 26 full dead ends sitting untouched
through its whole 120-tick window where the version before the rolling look had 3. A quarter
second brings it to 4. The suite could not have caught it: its world is small enough that the
whole watch list is walked every tick whatever the cycle is set to.

This is now the only thing a megabase audit finds. Across two Space Age saves of some 67,000
belts each, six rounds between them reported five full ends that neither moved nor shed,
of four belts -- one on Vulcanus, one on Fulgora, one on Gleba and one on a space platform.
None appeared in more than one round of its save. All four have now been watched tick by
tick, and every one is this gap.

The platform one is the plainest. Its lane had been empty long enough for the backoff to
reach the cap, so it was on a 60 tick beat with its last reading 44 ticks behind it. An item
arrived and reached the end of the lane about ten ticks later, where it stood. The next
reading came 16 ticks after that, and only wrote down where the front was sitting, because
there was nothing to compare against -- the lane had been empty at the reading before. The
one after it, eight ticks later on the beat a busy belt gets, found the item where it had
left it and shed it. So the whole delay is the cap, plus one interval to have something to
compare against, and none of it is in the rate: from the first reading on, that belt was
being emptied as fast as anything arrived.

The other three read the same way. The Gleba belt, a yellow stub whose inserters were
switched off, shed within a beat or two of its front item stopping, cycle after cycle. The
Fulgora one, an express stub feeding a bulk inserter, filled and then sat out the quiet
cap: 56 ticks from the lane filling to the first stack coming off, inside the bound above.
Its trace first read as a belt disabled by script -- `active` reads false on it -- until
`test/probe/stopped.sh` showed that `active` reads false on every transport belt, stopped
or not, and that `disabled_by_script` does nothing whatever to a belt's items: a disabled
belt conveys, a run of nothing but disabled belts conveys, and a moving belt pushes items
onto a lone disabled one across a tier boundary, with `status` reading working throughout.
The one stop that stops is the circuit one, and it also seals the belt's input: nothing is
pushed onto a circuit-stopped belt by the belt behind, which stands and packs instead --
though a scripted `insert_at_back` still lands on it, so a spill allowed onto belts can
put an item on a stopped one, where it stays. The Vulcanus one has a bulk inserter setting
its rhythm: the lane fills
whenever the inserter pauses and is drained a stack a reading as soon as the backoff lets
the mod look, which is a high duty cycle for being caught mid-delay, and why it showed up
in both audits of that world.

A backoff bounded by how long a lane takes to fill rather than by a flat cap would shorten
it: a lane found empty cannot present a stopped item at the end until the belt has carried
one along its length, which is 32 ticks on a yellow belt and 11 on an express one. It is not
obviously worth it. On the two belts measured the bound would have been reached only a tick
or two before the cap was, because neither lane filled from truly empty -- an item arrived
partway along -- and it would double what every empty belt on the map costs. The cap is the
dial, and this is what turning it would buy.

**Deliberate.** It is what makes the cost of watching a map depend on how often the list may
be walked rather than on how long the list is.

### The stack at the end of a belt that goes nowhere waits ten seconds to be shed

**Trigger:** a lane whose belt has nothing whatever downstream, whose front stack has just
come to a stand.

**Effect:** the stack at the very end is left alone for ten seconds after the last time
anything else took from that lane. Everything behind it is shed as usual throughout, so
this is one stack held, not a belt left full.

**Why:** the front stack is the one whoever waits at the end is about to be handed, and
taking it first costs them the whole length the next one has to slide up. `belt_neighbours`
says whether a belt, a loader or a splitter is waiting, and that is enough for all of them
-- but an inserter or a mining drill unloading the end of a line appears in no such list
and can only be seen taking. So the map is asked first, and where it says nobody is there
the readings are asked as well: ten seconds with nothing taken is what stands for nobody.

**Duration:** ten seconds, once, and only on a belt where the map already says nothing is
ahead.

**Residue:** something that unloads the end of a lane less often than once every ten
seconds can lose the stack it was about to take to an overflow. Nothing is lost by it --
the stack is on the ground beside the belt -- and the next reading holds the new front
again as soon as one pickup is seen.

### A reading is put off while the front item still has ground to cover

**Trigger:** every watched lane's front item is far enough from the end that the belt could
not have carried it off yet.

**Effect:** none. The window a lane is judged over grows to match, and what was written down
is kept, so the reading that does happen acts on the whole stretch.

**Duration:** never longer than the delay above.

## The registry not hearing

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

**Duration:** until something is built or removed near them, or the background reading comes
round to that belt. A test in `circuits.lua` connects a wire with nothing raised at all and
waits for it.

**How sure are we of the part that works:** all three paths are now demonstrated. The
copy-paste path has a test. So does the blueprint path -- stamping a blueprint over a belt
that is already standing there pastes the settings and raises an event of its own, which
`build_from_cursor` does perfectly well with no display attached. The window path is tested
in `test/integration`, which drives a real client on a private display and closes the window
with an actual keypress: `player.opened` does take once there is a client, closing the window
raises `on_gui_closed`, and the event names the belt with `gui_type` of
`defines.gui_type.entity`. What catches all of them in the end anyway is the background
reading of the map, which is tested too.

**A circuit condition stops one belt, not a run.** A test in `circuits.lua` wires one belt in
the middle of seven and finds the other six still working and items still moving past it, so
treating each belt separately is right.

### A script changing a belt's direction, or connecting a linked belt pair

**Trigger:** `entity.direction = ...` or `connect_linked_belts` from another mod. A player
rotating or flipping a belt is heard; a script doing the same silently is not.

**Effect:** what feeds what changes without the registry being told.

**Duration:** until something near it changes, or the background reading comes round to that
belt.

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

### An item id reused

**Trigger:** enough stacks entering belts for a `uint32` to wrap, and then a new stack
drawing the exact id a watched lane's front was wearing, arriving on that lane between two
readings at a position no nearer the end than the old one.

**Effect:** one reading takes the new stack for the old one standing still, and a working
belt sheds one stack it should not have. The next reading is comparing against the new
stack either way, so the mistake does not compound. Simulated in `wrapped.lua`, which
forges the exact state a collision leaves -- the expected id worn by a different stack,
judged against the departed stack's position -- into the mod's memory of a lane on a line
running under capacity: the reading shed one item onto the ground, the shedding stopped by
itself, the line went on delivering, and every item fed was accounted for at the end.

**Measured** on 2.1.17 by `test/probe/ids.sh`. Ids come from a single counter per map:
lanes, belts and surfaces all draw from it in sequence, items in inventories do not spend
it, an id is never handed out again when its stack leaves a belt, a stack keeps its id from
one belt to the next, and the counter rides along in the save rather than starting over on
load. So reuse means a genuine wrap of the whole range. A 265 hour megabase had spent 554.7
million ids -- about 9.7 new stacks a tick -- which puts the wrap around two thousand hours
of play at that scale. Reachable for a long-lived map, but the wrap alone costs nothing:
the collision also needs the one id out of four billion that a watched lane wrote down last
reading, so the expected cost is a handful of misjudged stacks per wrap, each worth one
reading. What the probe cannot say is what the engine itself does when the counter tops
out, `unique_id` being documented as a `uint32`; nothing short of four billion real stacks
will answer that.
