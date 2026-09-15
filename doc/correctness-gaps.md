# What this mod still gets wrong

Written 2026-09-11, and revised whenever the mod is. Every entry says what the gap is, what
has to happen to hit it, how long it lasts, and what would close it. Anything fixed stops being a gap and
leaves this file, so a stale entry here is itself a bug.

The mod works in three parts, and every gap belongs to one of them:

- **the registry** — which belts might be dead ends, worked out when something changes near
  a belt, when a slice of the map is read in the background, and when the whole map is read
- **the reading** — whether a watched belt is being held up, asked of its front item once
  every time the belt could have brought one item length along
- **the placing** — where what comes off a belt goes: onto the ground by spilling, and then
  onto a belt touching where it landed, if there is one that is not part of the same jam

A gap is *the registry not hearing about a change*, *the reading being late or wrong*, or
*the placing putting something somewhere less useful than it might have*. None of the three
can lose an item or make one any more, which is the one thing this file used to have to say
about the third of them.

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
so about 75 ticks. A belt an inserter picks up from is left a quarter second rather than a
second, so 30 ticks. Nothing beyond that: the reading that finds it puts it back on the short
list, where it is read on its own beat and sheds at the rate the line behind it delivers, so
the delay is in noticing and never in the rate.

That the two add up is not obvious and was not noticed when this was built. With the rolling
look on a one-second cycle, a megabase audit found 26 full dead ends sitting untouched
through its whole 120-tick window where the version before the rolling look had 3. A quarter
second brings it to 4. The suite could not have caught it: its world is small enough that the
whole watch list is walked every tick whatever the cycle is set to.

This used to be what a megabase audit found, and about all it found. Across two Space Age
saves of some 67,000 belts each, six rounds between them reported five full ends that
neither moved nor shed, of four belts -- one on Vulcanus, one on Fulgora, one on Gleba and
one on a space platform. None appeared in more than one round of its save. All four were
watched tick by tick, and every one was this gap.

**The audit now finds nothing.** Two runs of three rounds each on a 67,000 belt Space Age
save, 899 full line ends between them, and not one that neither moved nor shed. What closed
the last of it was noticing which belts the audit kept catching: every one was a dead end
something unloads by hand. Such a belt is empty whenever the inserter is keeping up, so it
backs off to the full second, and then fills while nobody is looking. An inserter picking up
from a belt says in advance what the readings only work out afterwards, so a belt with one is
never left longer than a quarter second -- `SERVED_CAP` against `QUIET_CAP`, and the bound
below is 30 ticks for such a belt rather than 75.

A clean audit is not a proof. The window it judges over is 120 ticks and the bound below is
75, so a belt that jams in the last stretch of the window can still show up by construction,
and a run that finds nothing is a run where none happened to. What it does say is that the
population which used to turn up every time no longer does.

### When it started finding things again, and why it was wrong

Later work put the count back up to four, deterministically: the same four belts in the same
rounds on every run. None of them was a fault in the mod. The mod was traced belt by belt
through the reading and through the disposal, and what the trace showed was the audit falling
behind three separate changes:

* **the water rule** asked whether a tile wore the water collision layer. Gleba's wetlands
  wear it. The mod was destroying overflow that the wetland would have held, which is the mod
  in the wrong, and the tile to ask about turned out to be the item layer instead -- see
  `test/probe/README.md`. One residual, and the only one of the four that was a real fault.
* **overflow reaching a belt by landing beside it.** The mod spills onto the ground and then
  offers each landing to a belt touching it, which picks the item up and carries it off. The
  audit looked for something lying on the ground near the spill spot, found nothing, and
  called it a miss. Three residuals across the rounds; all three were shedding an item every
  eight ticks throughout the window it judged.
* **a lane that filled during the window.** The audit noted where each full lane's front item
  was at the sweep and compared at the reckoning; a lane empty at the sweep had nothing to be
  compared against and so read as one that had not moved. One residual: a Vulcanus belt that
  stood empty for 118 of the 120 ticks and took four items in the last ten. It shed them in
  the next round, once it had been full for a whole one.

The audit now asks about the item layer, replays where a landing would go and asks whether a
belt is there, and notes the heads again halfway through the window so a lane that filled
partway is still judged on the half it spent full. With all three in, three rounds of 512
full line ends report nothing that neither moved nor shed.

The lesson is worth keeping separately from the fixes: two of the three were the audit
reporting the mod for working, and the mod would have looked broken for as long as nobody
checked which. A residue that is deterministic is worth tracing rather than bisecting --
one instrumented run named all four causes exactly, where reverting features one at a time
would have taken four runs to get a correlation.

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
though a scripted insert still lands on it, so an overflow handed to a belt a circuit has
stopped sits there until the circuit lets it go. The Vulcanus one has a bulk inserter setting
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

**It used to cost that belt half its rate, and does not now.** Taking the front stack gives
the one behind a clear run into the length just vacated. It arrives exactly as the next
reading comes round and is still moving when that reading asks, so a lane judged by whether
it moved reads as one that is flowing and nothing is taken -- a stack off every other
reading, 0.0625 items a tick a lane against a belt that carries 0.125.

A lane nobody is waiting at the end of is not judged that way any more. Nothing will ever
take what reaches the end of it, so a stack that has arrived there is stuck by construction
and one that has not is going to be; the reading asks where the front item is rather than
whether it moved, and no reading is spent discovering that an item is still on its way.
Measured at 0.1250, which is the whole of what the belt carries, and flat across the ten
second mark where it used to halve.

Two things were tried first and are worth not trying again. Delaying the next reading by a
tick gets 0.111, because the stack then comes off exactly on the deferred tick -- moving the
delay gives 0.0625 at none, 0.111 at one, 0.100 at two. Reading at the ordinary interval and
then again a tick later gets the same 0.111 and pays an extra look for it, since the reading
at the ordinary interval can never take anything.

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

### An inserter built beside a dead end is not noticed until the belt is judged again

**Trigger:** an inserter built next to a watched belt so that it picks up from it, or taken
away again.

**Effect:** none on what is shed, only on how often the belt is looked at while it stands
empty -- a second rather than a quarter second, or the other way about.

**Why:** whether anything unloads a belt is worked out when the belt is judged, and the mod
hears about belts and loaders being built rather than inserters. Subscribing to inserters
would mean taking back the build events the mod went to some trouble to stop needing.

**Duration:** until anything belt-like near it changes, or the background reading comes round
to that belt, which is under twenty seconds on a large save.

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

## The placing

### An overflow aimed into water is destroyed

**Trigger:** a belt whose very next tile is water.

**Effect:** what comes off it falls in and is gone.

**Why:** spilling on its own looks outward for somewhere it can put the item down and finds
the bank a few tiles off, so a belt running into a lake made a heap on the shore rather than
dropping anything in. That is not what happens to anything else dropped in water, and not
what a player who pointed a belt at a lake would expect to see.

**This is the one place the mod destroys an item on purpose**, which is why it is asked of
the aimed tile and of nothing else: a lake further out is something an overflow is carried
past as before. A hole in the world answers to the same collision layer and is deliberately
excluded -- over the side of a space platform an item is thrown clear, and a hole anywhere
else is somewhere the item is kept.

**An overflow that comes to rest against water goes in as well**, and that is asked of where
it landed rather than where it was aimed, the same way a belt is offered one. The margin it
takes is a quarter of a tile less a hundredth, and it has to fit in a window four hundredths
wide: given room a spill lays its nearest items 0.23 of a tile from the waterline, and hemmed
in on a causeway one tile wide it manages no nearer than 0.27. Under 0.23 nothing is ever
destroyed and the feature is quietly dead; over 0.27 a belt on a causeway loses everything it
sheds. Both ends are pinned by a test.

**Duration:** for good, by design.



### An overflow reaches a belt only once what has been put down reaches it

**Trigger:** a belt running past a dead end with clear ground between it and wherever the
overflow is landing.

**Effect:** that belt gets nothing until the overflow has grown across the gap.

**Why:** the mod picks the belt itself now rather than letting the spill pick one. An
overflow goes on the ground, and afterwards the tiles it is touching -- none, one or three
of them, by which third of its tile it sits in -- are looked up in the index of which belt
stands where. `spill_item_stack` used to do the picking and would reach two or three tiles
for a belt, which looked more generous and was not: it preferred a belt to ground further
off, would squeeze an item onto a lane already full, and could not be told which belts were
the jam it had just come from. `test/probe/spill.sh` has all of that measured.

**Which is more than the tiles it is touching, when the overflow is gathered into heaps.**
A heap is one thing on one spot however much is in it, so the ground it stands for is worked
out rather than looked at -- nine items to a tile, spread over a disc -- and the search goes
out that far, to three tiles at most. Without that, which of the two ways of dropping is
chosen would decide whether a dead end pollutes the bus beside it, and that setting is meant
to decide how tidy the ground looks and nothing else. Items left lying separately get no
such ring: they cover the ground they are on, and they reach a belt further off by the pile
growing until something lands against it.

**Duration:** until what is on the ground reaches the belt, which for a busy dead end is
seconds. It shrinks again of its own accord when somebody clears the heap away.

**Deliberate.** An item falls where it falls, and a belt catches what lands on it.

### An overflow put on a belt that carries it back round to the same jam

**Trigger:** a belt touching where an overflow landed which feeds, eventually, the belt it
came off, and which has room on it.

**Effect:** the item rides round and arrives back at the dead end, to be shed again.

**Why it is allowed:** because it comes right on its own. A belt that is part of a jam is
full, so the question never arises -- `can_insert_at` refuses it without being asked twice.
A belt with room on it is one the item can genuinely ride, and putting it there fills the
loop up; once the loop is full it is a jam like any other and sheds to the ground from
wherever it stands. That is also what would happen if the item had simply fallen there.

This used to be refused, by walking forward up to eight belts from every candidate looking
for the one the overflow came off. The walk is gone and so is the arbitrary eight. What is
still refused is the belt the item came off itself, where putting it back is not a loop but
a no-op, and a belt nobody is waiting at the end of, which is the entry below.

**Duration:** one trip round, and then the loop is one item fuller.

### An overflow put on a belt that can only shed it again

**Trigger:** a belt touching where an overflow landed which is itself a dead end with
nothing waiting at the end of it.

**Effect:** none any more. It used to happen, and two dead ends beside each other passed the
same items to and fro across the gap between them.

**Why:** an item put on such a belt only rides to its end and is shed again a tile or two
further on, having cost a reading and a spill to get there. What counts as somebody waiting
is the same question the mod asks before holding a front stack back: something downstream the
map can see, an inserter picking up, or something having taken from it in the last ten
seconds. A belt draining into a loader passes that test and is a fine place to send an item;
a belt with nothing at its end does not.

**Residue:** a lane the mod has never seen anything take from is treated as one somebody may
still be waiting at, which is the right way round for deciding whether to hold a front stack
back. So two dead ends built beside each other do pass items to and fro for their first ten
seconds, and then stop. A test in `piles.lua` waits that out.

### An overflow is carried at most thirty-two tiles, where the engine would carry it further

**Trigger:** a belt with no free ground within thirty-two tiles -- walled in by water, or
standing on a space platform whose floor has been built up -- and the reach setting left
alone.

**Effect:** the item stays on the belt. Given no limit the engine would have gone further:
measured, it reached 136 tiles to the corner of a drowned patch and put the item down there.

**Why:** it is not a choice. `spill_item_stack` with no `max_radius` does not return at all
when nothing in the surface's generated chunks will take the item -- not slowly, not with an
error, but never, until the process is killed. So a bound is always passed, and thirty-two is
far beyond anything a factory reaches: nine hundred spills into open ground reached seven,
and a belt with everything near it covered reached three and a half. A player who wants more
can set the reach setting as high as sixty-four.

**Duration:** until the ground near the belt opens up.

**Would close it:** the engine returning from an unbounded call. `test/probe/freeze.sh` has
the reproduction and says plainly if a later version has fixed it, and then `SPILL_CEILING`
can go and the setting's zero can mean "as far as it takes" again.

### A belt with nowhere at all to put an overflow is left a second between tries

**Trigger:** a belt walled in by water, or standing on a space platform whose floor is full.

**Effect:** up to sixty ticks between the world opening up and the belt shedding again.

**Why:** finding that there is nowhere costs a search of everything within reach, and the
answer does not change until the world does. A belt that finds nowhere is left alone for a
second and taken off the list of belts read every tick.

**Duration:** sixty ticks.
