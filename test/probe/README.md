# Asking the engine what it will tell us

This is not part of the test suite and does not run with it. It asserts nothing and passes
or fails nothing. It builds belts every way there is to build one and writes down what the
game had to say about each, so that a claim about what a mod can hear is a transcript rather
than a recollection.

The mod under test is not involved. The probe carries its own prototypes and its own control
script, and `belt-overflow` is deliberately switched off, so what comes out is the engine's
behavior and not this mod's.

```
test/probe/run.sh                       # the small save the test runner ships with
test/probe/run.sh ~/saves/mine.zip      # any save you like
```

The transcript goes to stdout and to `~/.cache/bo-probe/script-output/bo-probe.txt`. The one
from Factorio 2.1.17 is kept here as `transcript-2.1.17.txt`, and what it means is written up
in `doc/hearing-without-being-told.md`.

**Run this again when a new version of the game comes out.** Everything that document claims
is measured rather than documented, and a change to any of it -- a trigger that stops firing
for one of the ways of building a belt, a `belt_neighbours` that becomes usable earlier than
it is now -- would change what the mod should do and would be silent otherwise.

## What it asks

`bo-probe` puts a `created_effect` on every belt-like prototype -- addressed both to the
shared `on_script_trigger_effect` and to a `custom-event` prototype of its own, so the
transcript shows what each channel carries -- and then builds belts
fourteen ways: silently, with events raised, out of a ghost, out of a blueprint, fast
replaced, cloned one at a time and in bulk, from a player's cursor, and on a surface made
the same tick. For each one the transcript says whether the trigger fired, what the event
named, and what could be read off the entity at that moment. It then registers belts and
takes them away again -- destroyed silently, fast replaced, mined, and by deleting the
surface underneath them -- and says what `on_object_destroyed` reported and when. Last it
does the three things nothing hears at all: turning a belt by script, joining a linked pair,
and setting a circuit condition.

`bo-listener` is a second mod that shares no code with the probe and holds nothing but the
custom event's name. It exists to answer the two questions one mod cannot ask by itself:
whether somebody else can subscribe to a custom event a prototype names, and whether
`raise_event` will carry a custom-event prototype back the other way.

## Order across a save, and a multiplayer join

```
test/probe/order.sh
```

`bo-order` writes tables into `storage`, saves, loads the save back twice, and prints the
`pairs()` order each time. A joining multiplayer client builds its Lua state by deserializing
while everybody else's was built by running, so a mod whose behaviour depends on iteration
order can desync on a join and on nothing else. It also checks that a `LuaEntity` kept in
`storage` comes back valid, and asks whether a sticker will attach to a belt -- the last thing
in the prototype API with a periodic trigger that might have reached one.

## Counting a real save

```
test/probe/census.sh ~/saves/megabase.zip
```

`bo-count` counts the chunks and the belts on a save, which is what says how long the
background reading takes to come round on it and how many belts would have to be registered
for a destruction notice if it were to stop. It loads the save with `--benchmark`, which
cannot write to it, so it is safe to point at a save somebody cares about.

## How item ids are handed out

```
test/probe/ids.sh                       # a fresh map, made and then loaded back
test/probe/ids.sh ~/saves/megabase.zip  # any save, for where its counter has got to
```

`bo-ids` measures how `DetailedItemOnLine.unique_id` is allocated, which is what the
reading trusts when it takes a front item wearing the id it wrote down last time to be the
same item. It found one monotonic counter per map, shared by every lane, belt and surface,
untouched by inventories, never rewound when stacks leave belts, and carried along in the
save. With no save named it creates a map and loads it back, so the transcript also shows
the counter surviving the round trip; that transcript from 2.1.17 is kept here as
`ids-transcript-2.1.17.txt`. The findings are in the "An item id reused" entry of
`doc/correctness-gaps.md`.

## What stopping a belt stops

```
test/probe/stopped.sh
```

`bo-stopped` measures the two ways of stopping a belt against what actually happens to the
items. `disabled_by_script` does nothing to them: a disabled belt conveys, a run of nothing
but disabled belts conveys exactly like an untouched one, and a moving belt pushes items
onto a lone disabled belt across a tier boundary, with `status` reading working the whole
time. `active` reads false on every transport belt, stopped or not, so neither field says
anything about a belt's items. The one stop that stops is a circuit condition with a wire,
and it also seals the belt's input: nothing is pushed onto it by the belt behind, which
packs instead, though a scripted `insert_at_back` still lands on it. The transcript from
2.1.17 is kept here as `stopped-transcript-2.1.17.txt`, and the findings are folded into
the notice-delay entry of `doc/correctness-gaps.md`.

## Where a spill goes, and what the belt beside it will take

```
test/probe/spill.sh
```

`bo-spill` asks what `spill_item_stack` does with the one-item gap this mod opens on a belt
when it takes an item off before looking for somewhere to put it. Ten rows, from a full lane
with a gap in it to a full lane on an island with nowhere else at all.

What it found, in the order it matters:

- **A belt near the aimed spot beats ground further away, and capacity does not stop it.**
  With the ground beside a belt covered, a spill goes onto the belt even though the lane is
  already full: it squashes an item in at a spacing of 0.078 where the lane's own is 0.25.
- **The squashing has a floor of exactly one item per lane.** A lane of four takes a fifth
  and then refuses. Once both lanes of a belt hold five, every further spill reaches real
  ground about three tiles out. So a belt absorbs its own overflow up to a bound and no
  further -- but a mod that takes an item off after every spill reopens that slot every
  time, so the bound never arrests anything.
- **The outward search is not what gives up.** The same covered ground with `allow_belts`
  off finds ground 2.5 to 2.9 tiles out on the first try. The belt wins in the other rows
  because it is nearer, not because the search stops.
- **Aiming past the pile stops the belt competing.** The same fixture with the spill aimed
  2.5 tiles further out lands on the ground every time and never touches the belt.
- **With open ground beside the belt, the gap is not taken at all.** Ground half a tile away
  beats a belt slot half a tile away, so this only goes wrong once the near ground is full,
  which is what the failure reports said.
- **A spill never joins a stack already on a belt.** A stack of two aimed at directly stayed
  a stack of two and the item went to the ground beside it.
- **`tl[n]` goes stale the moment the line changes.** After an insert ahead of it, the stack
  that was read from `tl[2]` reads `valid_for_read == false` -- neither the stack it named
  nor whatever now sits at that index. `remove_item` takes from the front and will span two
  stacks to make up a count exactly.

- **`can_insert_at` is exact, and `insert_at` agrees with it.** On a full lane every
  position answers false and `insert_at` refuses. Clear one slot and only that position
  answers true, and `insert_at` there succeeds and lands exactly on it. On a lane squashed
  past its capacity every position answers false again. So "a belt with room" is a question
  that can be asked and acted on, which spilling gives no way to do.
- **A ground-only spill always lands.** With the ground near a belt covered, six spills with
  `allow_belts` off all reached ground about 3.5 tiles out and not one came back empty. So
  an empty answer from a ground-only spill means "nowhere at all" and nothing need be
  guessed. (The fixture's cover loop stops at 400 items, so the disc is covered rather than
  saturated; what the row shows is that the search goes past the cover, not where it ends.)
- **A linear position can be found by sampling, within `line_length`.** A curved belt's two
  lanes are 0.414 and 1.152 long, and `get_line_item_position` clamps anything past the end
  to the end -- three different positions on the short lane all returned the same spot. The
  mapping is monotone along each lane, so sampling or a binary search inverts it, as long as
  the samples are bounded by `line_length` rather than assumed to run to 1.

- **A ground-only spill with nowhere at all says so, if it is asked to.** On an island with
  the reach turned down, `use_start_position_on_failure = false` returns empty and creates
  nothing, leaving the belt exactly as it was. Left at its default of `true` the same call
  puts an item down at the aimed spot regardless -- on deepwater, in that fixture -- so it
  never comes back empty and never loses anything either. Either answer is usable; they
  differ in whether "nowhere" is reported or papered over.

The transcript from 2.1.17 is kept here as `spill-transcript-2.1.17.txt`.

## What it costs to find the belt beside a spilled item

```
test/probe/index.sh
```

An overflow that has landed on the ground wants moving onto a belt if one is touching the
tile it landed on. Spilled items sit on a grid of about a third of a tile, so on each axis an
item is in the low third, the middle third or the high third: middle on both axes means no
belt is touching it, one edge means one neighbouring tile, a corner means three. Over the
nine combinations that averages sixteen ninths, about 1.8 tiles to look at per overflow.

`bo-index` times the three ways of looking, over a field of 3,072 belts and 1,536 chests on
96 by 96 tiles, five interleaved rounds of 2,000 landings each. Net of an arithmetic-only
baseline, on 2.1.17:

| way of looking | per landing |
|---|---|
| three point queries | 4.13 us |
| one area query over the 2x2 block | 1.64 us |
| a point query per edge, an area query per corner | 1.57 us |
| three index lookups | 0.33 us |
| index lookups over the real spread | 0.31 us |

So **one area query beats three point queries by 2.5x**, and **an index beats the best
`find_entities_filtered` strategy by 5.2x**. The index costs **4.01 bytes of save per belt**,
measured the way `size.sh` measures, which is about 269KB on the 66,981 belt-likes
`census.sh` counts on a real Space Age save, and beside the 3.8 bytes the mod already spends
remembering where each belt stands. Building one from a bare map costs about 1.2 us a belt,
which only matters on a full rebuild, since every build and every destroy is already heard.

The absolute stake is small -- about 1.3 us per landed overflow -- so this is a question of
which cost is preferred rather than a bottleneck. What the index buys beyond the speed is
that `find_entities_filtered` leaves the overflow path entirely.

Two things an index has to get right, neither of which the query approaches have to think
about: a lookup must check `valid`, because `on_object_destroyed` arrives a tick after the
belt has gone, and an erase must check that the entry still names the belt being erased, or
a fast replace will have the old belt's late notice delete the new belt's entry.

The transcript from 2.1.17 is kept here as `index-transcript-2.1.17.txt`.

## A spill that never returns

```
test/probe/freeze.sh
```

`bo-freeze` is the repro for an engine bug rather than a question about one.
`spill_item_stack` with no `max_radius` does not return when nothing in the surface's
generated chunks will take the item: not slowly, not with an error, but never. It runs the
console commands in `bo-freeze/commands.lua` verbatim, one per tick, writing a line on both
sides of each, so that "the last one never comes back" is a missing line in a transcript. The game is killed after forty-five seconds and that is the expected result; a
run where every command returns means the engine has been fixed, and the script says so.

Two scenarios, both of which hang: `vanilla` drowns every generated chunk of a surface of its
own and wants no expansion, and `platform` takes the floor off a space platform, which is how
this was found.

It is not about platforms, which was the first guess. Drowning every generated chunk of an
ordinary Nauvis save hangs identically; `deepwater` and `empty-space` send the search to the
same spot; and no chunks are generated to look further, the count being the same on both
sides of every call that returns. What is left is "no valid position in the generated
chunks", and a platform is only the easiest way to arrange it.

Six variants of the same call on the same floorless platform, each in its own session,
killed after 45 seconds if it had not returned:

| `max_radius` | `allow_belts` | `use_start_position_on_failure` | result |
|---|---|---|---|
| 8 | default | default | returned, made 1 |
| 8 | `false` | default | returned, made 1 |
| none | default | default | **never returned** |
| none | `false` | default | **never returned** |
| none | `false` | `false` | **never returned** |
| none | `true` | `false` | **never returned** |

So `max_radius` is the whole of what decides it. Neither `allow_belts` nor
`use_start_position_on_failure` makes any difference, and the latter at its default of
`true` does not save the call: whatever the fallback does, the search in front of it never
finishes. What that default does do is put the item down at the aimed spot regardless of
what is there -- on deepwater, in the island fixture of `spill.sh` -- which is why this mod
passes `false` and reads an empty answer as "nowhere at all".

This mod meets the hang by passing a ceiling of 32 tiles whenever the player has not set a
reach. If a later version of the game makes every command return, that ceiling can go back
to being the player's setting alone and `SPILL_CEILING` can be deleted.

Reported to the developers on 2026-09-14.

## Which water an item can lie on

`water.sh`, transcript in `water-transcript-2.1.17.txt`. Needs Space Age.

The mod destroys an overflow that comes to rest against water, and it used to ask the tile
whether it wore the `water_tile` collision layer. A great deal more than a lake wears it.
Every tile that does, asked two ways -- can an `item-on-ground` be made on it, and does a
spill aimed at it leave anything behind:

| swallows an item | holds it |
|---|---|
| `water`, `water-green`, `water-wube`, `deepwater`, `deepwater-green` | `water-shallow`, `water-mud` |
| `lava`, `lava-hot` | `oil-ocean-shallow`, `oil-ocean-deep` (and their `-2` variants) |
| `ammoniacal-ocean`, `brash-ice`, `gleba-deep-lake` | all thirteen `wetland-*` |
| `empty-space`, `out-of-map` | |

Both readings agree with each other on all 28 tiles, and both agree exactly with one thing
in the prototype: whether the tile also wears the `item` layer. Base leaves it off shallow
water with the comment "allow egg items in water". `lava` is the only disagreement between
the two readings, and only in that `create_entity` refuses on it as well, so it falls on the
swallowing side either way.

So the layer to ask about is `item`, not `water_tile`. Every tile wearing `item` wears
`water_tile` too, so the change only ever narrows the rule -- and what it narrows away is
Fulgora's oil oceans, all of Gleba's wetlands and the shallow edges of Nauvis lakes, none of
which lose an item that is put on them.

One more layer agrees with `item` exactly. Across all 28 tiles wearing any of `water_tile`,
`item` or `player`, not one wears `item` without `player` or `player` without `item` -- so
the rule the mod applies is the same rule as **water you cannot walk on**. That is worth
knowing twice over: it is how the behaviour is described to a player, who can check it by
walking at the tile, and it is a second reading of the same question that a future version
of the game could break without breaking the first.
