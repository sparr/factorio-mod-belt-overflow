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
