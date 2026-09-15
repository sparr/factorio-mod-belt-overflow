# The shape of what is left wrong

Written 2026-09-13, after the registry stopped needing to be told things, revised the same
day when the Aquilo belt gave up its secret, and revised again when the whole of layer three
was rebuilt and the thing this page called the single highest value change turned out not to
need the engine at all.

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

## Layer two is inference, except where it need not be

There is no signal for an item leaving a belt. The mod therefore samples: it asks what is at
the front of a lane and where it sits, waits, and asks again. Everything it concludes about
whether a belt is moving is inferred from two photographs.

**Except on a lane nobody is waiting at the end of**, where the inference is not needed and
was costing half the belt's rate. Nothing will ever take what reaches the end of such a lane,
so a stack that has arrived there is stuck by construction; the reading asks where the front
item sits rather than what it did since last time, and one photograph is enough. The
difference is not small -- 0.0625 items a tick a lane against 0.1250, which is everything the
belt carries -- and it came of noticing that the map already answers the question the
readings were working to infer. Where something *is* waiting at the end, the sampling stays,
because there the question is not "is this stuck" but "how much of this is surplus", and
only two photographs can say.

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

## Layer three used to rest on one missing return value, and does not any more

For most of this mod's life, what it did with an item it had taken off a belt was hand it to
`spill_item_stack` and hope. That call makes an entity for what lands on the ground and
nothing at all for what lands on a belt, so an empty answer meant either "a belt took it" or
"nowhere would take it", and the mod could not tell which. This page said, in its own words,
that getting a second return value out of the engine was the single highest value change
available and that none of it was in this mod's hands.

Both halves of that were wrong, and `test/probe/spill.sh` is what showed it. Ten rows asked
the engine what it actually does with a spill, and three answers between them undid the whole
arrangement:

- **A belt near the aimed spot beats ground further away.** With the ground beside a belt
  covered, a spill goes onto the belt rather than looking two tiles further out.
- **Being full does not stop it.** It squeezes an item onto a lane already carrying its four,
  at a spacing of 0.078 where the lane's own is 0.25 -- one item per lane, and then no more.
- **The outward search is not what gives up.** The same covered ground with `allow_belts` off
  finds ground three tiles out on the first try.

So the mod had been asking one call to do two different jobs -- find a belt, and find ground
-- letting it pick between them by distance, being told about only one of them, and having no
way to say which belts were the jam the item had just come from. Every round-and-round fault
in this mod's history comes out of that, the Aquilo belt below included.

**The two jobs are separate now.** The spill is told `allow_belts = false`, which is a job it
does perfectly: it always finds ground, and with `use_start_position_on_failure` off it says
so plainly when there is none. Then, once every reading of the tick has put its overflow
down, each landing is offered to a belt -- the nought, one or three tiles it is touching,
looked up in an index of which belt stands where, and never the belt the item came off nor one
nobody is waiting at the end of.

The order of that settling is itself load-bearing, and in three places:

- **belts before the void.** An overflow the floor of a space platform will not take is
  thrown over the side, but only after a belt running past has refused it. Thrown first, it
  would be thrown past a belt that would have carried it away.
- **belts before the takes.** Nothing comes off any belt until every overflow of the tick has
  been dealt with, so no reading leaves a hole for another reading's spill to fall into.
- **the ground before either.** Whether the ground would have it is the one question with an
  honest answer, so it is asked first and everything else is decided out of what it said.

What that closed:

- **The ambiguity**, which is what this section used to be about. An empty answer means
  nowhere and means nothing else.
- **Losing items.** A belt with nowhere to put its overflow keeps it. The four tests that were
  switched off waiting on the engine are switched back on.
- **The space platform.** Throwing an overflow over the side came back, because "nothing took
  it" is known rather than guessed.
- **The round-and-round faults, all of them.** Nothing is taken off any belt until every
  overflow of the tick has been put down, so no reading can leave a hole for another reading's
  spill to fall into -- which is the Aquilo fault with two belts instead of one, and it was
  reachable on any map with two dead ends within a few tiles of each other.

What went out with them: the taking hand that walked back up the line, the measuring of how
far each spill landed, the counting of items on two belts to see whether one had come back,
and the hold that let a heap grown across a belt bury the lane under it. Every one of those
existed to survive the guess.

What it cost: an overflow reaches a belt by what is on the ground reaching it, rather than by
the engine hunting two or three tiles out for the nearest thing with room. A belt with a clear
tile between it and the pile is one the pile has to grow across first. Where the overflow is
gathered into heaps rather than left lying about, the ground a heap stands for is worked out
instead of looked at, so that the tidiness setting does not quietly decide whether a dead end
pollutes the bus beside it. That is in the catalog, and it is the honest version of what was
happening anyway.

## The delays are trades and should not be read as faults, and one of them has a cure

The belt a megabase audit kept catching was always the same shape -- a dead end an inserter
empties as fast as it fills, so it reads as empty, backs off to the full second, and fills
again while nobody is looking. That one is answered now, and cheaply: an inserter picking up
from a belt is a thing the map will say, where the readings could only work it out after the
fact, and a belt with one is never left longer than a quarter second. Two audits of a 67,000
belt save since, 899 full line ends between them, report nothing at all.

The lesson there is the same one as layer three's, from the other end. The delay had been
described, bounded and filed as deliberate, and all of that was true -- but "bounded and
deliberate" is not the same as "as good as it can be", and the population it was actually
costing had a property nobody had looked for.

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

The fix at the time counted both belts, the dead end and the one the item had been taken
from, and two audits of the same save stopped showing the belt. That fix is gone with the
machinery it patched, and so is the fault: the hand no longer moves, nothing is taken off any
belt until every overflow of the tick has been put down, and a spill is not allowed onto a
belt at all. A regression test in `piles.lua` still builds the trap and holds the mod to
reaching real ground.

Worth keeping in view is how narrow that fix was. It counted two belts because two was enough
for the case in hand; the same fault with two dead ends near each other, each falling into the
gap the other had just made, would have walked straight past it. The real answer was never a
better count but not making the gap while anything was looking.

The other lesson it leaves behind: both of the round-and-round faults were invisible to every
test that looked at where items ended up, and were found only by counting items against
what the ground gained. What the audits still find is in `correctness-gaps.md` under the
notice delay. One of those, a transport belt on Vulcanus, showed up in both post-fix
audits -- the two saves are the same world some minutes apart, so it is the same belt --
and its own tick-by-tick trace says why it keeps being caught: a bulk inserter at its end
empties it in normal running, the lane fills whenever the inserter pauses, and the mod
drains it a stack a reading as soon as the backoff lets it look. It is the delay gap with a
high duty cycle, not a fault, and nothing on it is lost. The Fulgora and Gleba belts have
since been watched the same way and read the same, so all four of the audits' residual
finds are now traced; the catalog's delay entry has the particulars. A later round of work
put the residue back up to four and then showed that three of the four were the audit
reporting the mod for working -- that account is in `correctness-gaps.md` too, and the habit
it argues for is tracing a deterministic residue rather than bisecting it. Chasing a red herring
in the Fulgora trace also settled what stopping a belt stops: `disabled_by_script` does
nothing to a belt's items and `active` reads false on every belt, so only the circuit stop
stops, and it seals the belt's input while it does -- `test/probe/stopped.sh` has the
measurements.

## Two that are not this mod's to fix

**An unbounded spill does not come back.** `spill_item_stack` with no `max_radius` never
returns when nothing in a surface's generated chunks will take the item -- not slowly, not
with an error, but never, until the process is killed. It does not grow the world to look
further either. This was found the moment layer three stopped allowing spills onto belts,
because a belt had always been a candidate and the search had never had to discover there was
nothing; a belt on a built-up platform floor then had no candidate at all and the test suite
hung on it.

The mod meets it by always passing a bound, thirty-two tiles when the player has not set one.
That is far beyond anything a factory reaches, so it costs nothing in practice -- but it is a
cap where there used to be none, and the engine given no limit will genuinely go 136 tiles.
`test/probe/freeze.sh` is the reproduction, reported to the developers on 2026-09-14, and it
says plainly if a later version returns. When it does, the cap goes.

It is worth noticing what kind of bug this was. It had been reachable in ordinary play for as
long as the mod had existed -- any belt on a platform whose floor is full -- and it was
invisible because a wrong decision elsewhere was masking it. Fixing layer three did not cause
it; it revealed it.

**A prototype whose `created_effect` another mod has overwritten.** Assigned over instead of
appended to, such a belt is
never heard from. There are no build events left to catch it and the reading goes over belts
the mod has met rather than searching the ground, so such belts can go unnoticed
indefinitely. `complain_if_deaf` names the prototype in the log at startup and that is all it
does.

It is partly self-healing, and `hearing-without-being-told.md` has the measured table of
which relationships rescue such a belt and which do not, but a lone one stays wrong. This was
a deliberate trade: the alternative was a second background reading carried for ever against
a case nobody has observed.

## Worst first

1. **Minting items.** Nothing does this. It is first because it is the failure to keep out,
   and because the last of it was found only by counting items in and out rather than by
   looking at where they ended up.
2. **Losing items.** Nothing does this by accident. A belt with nowhere at all to put an
   overflow keeps it, and whether anything took an overflow is known rather than guessed.
   What the mod does destroy, it destroys on purpose: an overflow aimed into water or
   resting against it slides in, and one against the edge of a space platform goes over it.
   Both are the game's own answer for an item put there, and the water they apply to is
   water that will not hold an item -- not Fulgora's oil oceans, Gleba's wetlands or the
   shallow edge of a Nauvis lake, all of which hold one as dry ground does. Asking about the
   water collision layer rather than the item layer had the mod destroying overflow on three
   planets that the game would have left lying, which is the nearest this has come to
   losing something.
3. **Stopping the game.** Nothing does this, and it is on the list because something nearly
   did: an unbounded spill on a surface with nowhere on it never returns. Worked around by
   always passing a bound, and the bound is the only thing standing between this mod and a
   hung game on any built-up space platform.
4. **A permanent wrong answer.** One live case, and it is somebody else's mod overwriting a
   prototype field.
5. **A delay, or an overflow landing somewhere less useful than it might have.** Everything
   else, all bounded, most of them deliberate.

## If you only did one thing

Nothing here is urgent any more. This section used to say: get the second return value out of
`spill_item_stack`, or find another way to learn where a spill went. The second was the
answer, and it is done -- the mod no longer asks the engine where a spill went, because the
spill is no longer allowed anywhere the mod cannot see.

The lesson worth keeping is the one it took three separate faults to learn. **When a call
will not tell you what it did, stop asking it to do the part you need to know about.** Every
attempt to live with the guess -- moving the taking hand up the line, measuring how far each
landing fell, counting the items on two belts before and after -- was more machinery in
service of not knowing, and all of it came out in one go once the mod started placing things
itself.

If you want somewhere to look next, it is the one measured cost of that: an overflow reaches a
belt only by what is on the ground reaching it. Whether a belt a clear tile away ought to
catch things before the pile has grown that far is a question about what this mod is for, not
about what the engine will say.

The other is not a question but a wait: the cap of thirty-two tiles is there to work around an
engine call that hangs, and it can come off when that call returns.

This list used to have four more. Explaining the Aquilo belt and measuring how item ids are
allocated are both done and written up above. Putting a number on the noise around the two per
cent a throttled belt loses is done too, and the answer was that the two per cent was itself
the noise. Asking for an event when a control behavior changes is struck rather than done: the
developers have rejected such requests before, so what is left of layer one rests on the
remote calls and the background reading, which is where it already rests.

Everything else is a trade that has already been made deliberately, and the reasoning is in
`correctness-gaps.md` beside each one.
