# What this mod still gets wrong

Written 2026-09-11, against `487fdfe`. Every entry says what the gap is, what has to happen
to hit it, how long it lasts, and what would close it. Anything fixed stops being a gap and
leaves this file, so a stale entry here is itself a bug.

The mod works in two halves, and every gap belongs to one of them:

- **the registry** — which belts might be dead ends, worked out when something changes near
  a belt and when the whole map is read
- **the reading** — whether a watched belt is being held up, asked of its front item once
  every time the belt could have brought one item length along

A gap is either *the registry not hearing about a change*, or *the reading being late*.

**"Until the map is read again" is not much of a reassurance.** The whole map is read when
the mod is added to a save, when the mod set or a mod version changes, and whenever somebody
asks for it:

```
/c remote.call("belt-overflow", "refreshData")
```

There is no periodic rescan. A player who installs this mod and then leaves their mods alone
gets another one only by typing that, which also turns their achievements off, and which
they have no reason to know about unless something has visibly gone wrong. So every gap
below that ends in "waits for the map to be read again" means, for most saves, *waits until
somebody notices and asks* -- and what saves it in practice is the other half of the
sentence, that building or removing anything near the belt puts it right. A belt in the
middle of a factory nobody touches again gets neither.

The interface is also how another mod that does something the events do not describe -- a
script that builds belts silently, or wires one to a circuit -- can put this mod straight
afterwards. That is worth saying in the mod's description, since nothing else will tell
them.

## Delays, by design

### A belt with nothing on it is looked at up to a second apart

**Trigger:** any watched belt whose lanes are all empty. It is looked at half as often for
each reading that finds nothing, up to once a second.

**Effect:** when items arrive at it, up to a second passes before the first one is shed.

**Duration:** bounded at 60 ticks. A belt carrying anything at all is never left this long,
because that would leave surplus on it and back the line up further than it should.

**Deliberate.** This is the one delay accepted as the price of not reading nine thousand
lanes a tick.

### A reading is put off while the front item still has ground to cover

**Trigger:** every watched lane's front item is far enough from the end that the belt could
not have carried it off yet.

**Effect:** none. The window a lane is judged over grows to match, and what was written down
is kept, so the reading that does happen acts on the whole stretch.

**Duration:** never longer than the delay above.

## The registry not hearing

### A script that builds or destroys without saying so

**Trigger:** another mod calling `create_entity` or `destroy` without `raise_built` or
`raise_destroy`. Six tests in `lifecycle.lua` record this and are red on purpose.

**Effect:** a belt built this way is never watched, so it never overflows. A belt destroyed
this way leaves the belt behind it believing it still has somewhere to go.

**Duration:** until something else changes nearby, or the map is read again.

**Would close it:** nothing available. There is no event, and the mod cannot be told about
something that chose not to say anything. A rolling rescan would bound it to one sweep.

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
stops that belt, they back up in silence and nothing is ever shed.

**Duration:** until something is built or removed near them, or the map is read again —
which, per the note above, may be never.

**How sure are we of the part that works:** the copy-paste path has a test. The window path
cannot be tested, because `on_gui_closed` is one of the events a script is not allowed to
raise, so it is believed rather than demonstrated. The blueprint path is untested too, since
it wants a player holding a blueprint.

**Would close it:** only a rescan, rolling or otherwise. There is nothing to listen to.

### A script changing a belt's direction, or connecting a linked belt pair

**Trigger:** `entity.direction = ...` or `connect_linked_belts` from another mod. A player
rotating or flipping a belt is heard; a script doing the same silently is not.

**Effect:** what feeds what changes without the registry being told.

**Duration:** until something near it changes, or the map is read again.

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

**Consequence:** the item is counted as not placed and put back on the belt it came from,
having also been put on the other belt. **This is the one remaining way the mod can make an
item that did not exist.** It needs no ground within reach and another belt just outside the
aimed tile.

**Would close it:** spilling with belts refused, so the answer is unambiguous, and handing
the item to a neighbouring belt deliberately. That was tried and reverted: it means choosing
where on the neighbour's line the item goes, and the only available answer puts it at the
back of a merged run, which can be a long way upstream.

### An item id reused

**Trigger:** enough items passing over belts for a `uint32` to wrap.

**Effect:** a reading could take a new item for the one that was there, and call a working
belt held up.

**Unverified.** Nothing has been measured about how ids are allocated or whether they are
reused.
