# The shape of what is left wrong

Written 2026-09-13, after the registry stopped needing to be told things, and revised the
same day when the Aquilo belt gave up its secret.

`correctness-gaps.md` is the catalog: every gap, what triggers it, how long it lasts, what
would close it. This is the layer above that. It asks what the remaining faults have in
common, why these are the ones that survived, and which of them are worth anybody's time.
Nothing here is a gap in its own right; if you want the particulars, that file has them.

## The mod is three layers, and which layer a fault belongs to decides everything about it

1. **Knowing which belts to watch.** Which belts might be dead ends.
2. **Deciding whether a watched belt is stuck.** Reading a lane and judging it.
3. **Doing something about it.** Taking an item off and putting it somewhere.

A fault in the first layer is a belt that is never looked at. A fault in the second is a belt
looked at and misjudged. A fault in the third changes the world incorrectly -- and that is
the only one of the three that can make items appear or disappear, which is why it is the
layer that matters most and the one with the least room to be clever in.

## Layer one is nearly finished, and all that is left of it has a single cause

Creation and removal are both heard from the engine now, and neither can be refused by the
mod that does them: a `created_effect` on the belt prototypes reports a belt appearing
whatever built it, and `register_on_object_destroyed` reports one going away whatever removed
it. That closed the largest gap this file ever had.

What is left in this layer is not four problems. It is one:

> **The engine has no event for a change to an entity that already exists.**

A wire connected, a circuit condition set, a belt turned by script, a linked pair joined --
every one of them is a belt that was already standing and is now different, and the game says
nothing about any of them. All 225 events it has were read looking for one; none mentions a
wire, a circuit, or a script changing a direction. `on_player_rotated_entity` covers a person
doing it and nothing covers a script.

So the two registry entries in the catalog are the same fault wearing two hats, and the fix
for both is the same shape: an engine event for a control behavior changing, or the other mod
choosing to say so. The first is not coming -- the developers have long since rejected
requests for such an event -- so the second is the whole of it: `belt-overflow-changed` and
the remote calls already exist and cost nothing but somebody else's cooperation, and the
background reading covers everybody who does not.

Both are self-healing. The background reading comes round to every belt the mod knows about
within about eighteen seconds on a large save, so these are delays and not permanent wrong
answers.

## Layer two is inference, and some residue is inherent to that

There is no signal for an item leaving a belt. The mod therefore samples: it asks what is at
the front of a lane and where it sits, waits, and asks again. Everything it concludes about
whether a belt is moving is inferred from two photographs.

Two catalog entries fall out of that and neither is really a bug:

- An arrival that lands at exactly the spot a departure vacated looks like a departure.
- An item id reused after a `uint32` wraps looks like the item that was there before.

These are what sampling costs. They are bounded -- each is worth one reading, and the next
reading corrects it -- and closing them properly would need the engine to report item
movement per belt, which would cost far more than the mistakes do. The right response is to
know they exist and to keep the window they can hide in small, which is what the reading
already does.

The second of those is measured now rather than assumed: `test/probe/ids.sh` found one
monotonic counter per map that survives a save and a load and is never rewound, and a real
265 hour megabase had spent 554.7 million of the four billion, so the wrap is some two
thousand hours of play off at that scale -- and even then a misread wants the one id out of
four billion that a watched lane wrote down at its last reading. The catalog entry has the
particulars.

A third entry used to sit in that section: a belt taking about two per cent of what a
slower belt downstream should have had, the residue of a judgement that once cost fifty per
cent. Measured properly, it is not there. The two per cent was the noise floor of a 450
tick window, where arrival counts are quantised to about half a per cent an item and the
control's own figure sat above the belt's theoretical capacity on a startup transient. Five
copies of the fixture -- three under the mod with feeds staggered a tick apart, two the mod
was kept off -- all delivered exactly 0.250 items a tick, the slow belt's full capacity,
over every window of 1,150 ticks and longer. Leaving the front item alone and taking the one
behind it costs the far end nothing at all.

## Layer three rests on one missing return value

`spill_item_stack` makes an entity for what lands on the ground and nothing at all for what
lands on a belt. An empty answer therefore means either "a belt took it" or "nowhere would
take it", and the mod cannot tell which.

That single ambiguity is the whole of the layer's remaining fault:

- an overflow that nothing will take is lost rather than kept,
- on a space platform, where the floor is small and mostly belt, that case is reached
  routinely rather than rarely,
- and four tests are switched off because they cannot assert what they exist to assert.

The mod guesses "a belt took it" deliberately, because guessing the other way mints items,
and **minting is worse than losing**. That ordering is the one judgement call in this layer
and it is the right way round: a factory that quietly gains iron plates is broken in a way a
player cannot reason about, while one that occasionally drops one is merely lossy.

One API addition closes all of it -- a second return value naming what went onto belts,
requested at <https://forums.factorio.com/viewtopic.php?t=136097>. It is the single highest
value change on this page, and none of it is in this mod's hands.

## The delays are trades and should not be read as faults

Three catalog entries are cadence: an empty belt looked at up to a second apart, a jammed one
left up to about seventy-five ticks before the first stack comes off, a reading deferred
while the front item still has ground to cover. All three are bounded, all three are
deliberate, and all three exist so that what watching a map costs does not depend on how big
the map is.

They are the dial, not the defect. `RESCAN_BUDGET` is the one that is currently untuned on
purpose: the reading costs 64 units a tick and comes round in about 1,047 ticks on a real
Space Age save, and quartering the first would quadruple the second. Nothing about the
remaining gaps argues strongly either way, which is exactly why it has been left alone.

## The defect whose shape was not known, and what it turned out to be

An audit of a real Space Age save reported, every time:

```
underground-belt on aquilo at -31.5,32.5 dir=8 shape=- lanes[1:2 2:2 3:0 4:0]
status=nil feeds[] watched=true spill spot: on concrete, on concrete
```

The mod was watching it. Two of its lanes were full. Nothing fed it. There was somewhere for
its overflow to go, on concrete, in both directions. It never shed anything.

Watched tick by tick, it turned out to be a layer three fault, and a cousin of one already
fixed: the hand had moved back to the belt behind, and taking an item off that belt opened a
one-item gap on it, which was the nearest room the spill could find -- nearer than any bare
ground -- so the item went straight back into the gap it had just left. The check for "did
it come back" counted what was riding on the dead end, which is the right belt to count
while the hand is at home and the wrong one the moment it moves, so 148 spills in a row were
each called a success while one belt handed the same item round and round and the dead end
in front was never emptied.

The fix counts both belts, the dead end and the one the item was taken from, and two is
enough even when the hand is several belts back: the belts between are packed, which is why
the hand moved past them, and the slot just cleared on the source is emptied in the same
tick the spill searches, so it is always the nearest room on the line. A regression test in
`piles.lua` builds the trap and holds the mod to reaching real ground, and two audits of the
same save since the fix no longer show the belt at all.

The lesson it leaves behind: both of the round-and-round faults were invisible to every
test that looked at where items ended up, and were found only by counting items against
what the ground gained. What the audits still find is in `correctness-gaps.md` under the
notice delay. One of those, a transport belt on Vulcanus, showed up in both post-fix
audits -- the two saves are the same world some minutes apart, so it is the same belt --
and its own tick-by-tick trace says why it keeps being caught: a bulk inserter at its end
empties it in normal running, the lane fills whenever the inserter pauses, and the mod
drains it a stack a reading as soon as the backoff lets it look. It is the delay gap with a
high duty cycle, not a fault, and nothing on it is lost. The Fulgora and Gleba belts have
since been watched the same way and read the same, so all four of the audits' residual
finds are now traced; the catalog's delay entry has the particulars. Chasing a red herring
in the Fulgora trace also settled what stopping a belt stops: `disabled_by_script` does
nothing to a belt's items and `active` reads false on every belt, so only the circuit stop
stops, and it seals the belt's input while it does -- `test/probe/stopped.sh` has the
measurements.

## One that is not this mod's to fix

A prototype whose `created_effect` another mod has assigned over instead of appended to is
never heard from. There are no build events left to catch it and the reading goes over belts
the mod has met rather than searching the ground, so such belts can go unnoticed
indefinitely. `complain_if_deaf` names the prototype in the log at startup and that is all it
does.

It is partly self-healing, and `hearing-without-being-told.md` has the measured table of
which relationships rescue such a belt and which do not, but a lone one stays wrong. This was
a deliberate trade: the alternative was a second background reading carried for ever against
a case nobody has observed.

## Worst first

1. **Minting items.** Nothing currently does this. It is first because it is the failure to
   keep out, and because the last of it was found only by counting items in and out rather
   than by looking at where they ended up.
2. **Losing items.** One live case: a spill that nothing will take, routine on a space
   platform. Waiting on an engine change.
3. **A permanent wrong answer.** One live case, and it is somebody else's mod overwriting a
   prototype field.
4. **A delay.** Everything else, all bounded, most of them deliberate.

## If you only did one thing

Get the second return value out of `spill_item_stack`, or find another way to learn where a
spill went. It closes the only live way this mod loses items and switches four tests back
on. It is the last item standing, and it is not in this mod's hands.

This list used to have three more. Explaining the Aquilo belt and measuring how item ids
are allocated are both done and written up above. Putting a number on the noise around the
two per cent a throttled belt loses is done too, and the answer was that the two per cent
was itself the noise. Asking for an event when a control behavior changes is struck rather
than done: the developers have rejected such requests before, so what is left of layer one
rests on the remote calls and the background reading, which is where it already rests.

Everything else is a trade that has already been made deliberately, and the reasoning is in
`correctness-gaps.md` beside each one.
