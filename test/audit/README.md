# Auditing a real save

This is not part of the test suite and does not run with it. It takes minutes and a great
deal of memory, and it is for when a question is worth asking of a real factory: while
chasing something the suite cannot reach, or once more before a release. Anything it finds
belongs back in `test/ft` as a small test, which is where a fix gets its proof.

The suite in `test/ft` builds its own belts. This one takes somebody else's factory and asks one question of it: is every end of a transport line that is full of items overflowing?

```
test/audit/run.sh                        # the small save the test runner ships with
test/audit/run.sh ~/saves/megabase.zip   # any save you like
```

The report goes to stdout and to `~/.cache/bo-audit/script-output/bo-audit.txt`.

## What it does

Three rounds. Each one sweeps the ground clean, changes the map, leaves the factory to back up, and then asks what has landed since the sweep:

1. **as loaded**
2. **with the inserters switched off**
3. **with the loaders switched off too**

The rounds after the first are the point. In a working factory almost every line end is being emptied by an inserter, so it never fills up and there is nothing to see: on a 10k SPM megabase the first round found 862 full ends but only 8 of them sitting still, which is a one percent sample. Switch the inserters off and 1,229 of the 1,241 ends fill up. Switch the loaders off too and nothing but the mod can move an item off the end of a line, so a full end with nothing spilled beside it is a miss and not somebody else's doing. Mining drills keep running throughout, which is what keeps the belts under pressure. They are switched off rather than taken off the map: destroying thirty thousand inserters in one tick stopped a megabase ticking at all, and an inserter that is not running moves nothing either way.

## What it counts

- **the end of a line** comes from the engine, not from the mod: `belt_neighbours` lists what a belt feeds, and underground and linked partners are asked about separately because that list leaves them out on purpose
- **full** uses the mod's own lane thresholds, so it means what it means to the mod
- **moving** is the front item on each lane having shifted over the last stretch of the round, noted shortly before the reckoning rather than at the sweep, so that a belt still being emptied is told apart from one that has not shifted in a while
- **overflowing** is something lying on the exact spot the mod would spill onto, worked out from the belt's direction and lane rather than by looking in a circle, which would pick up a neighbour's overflow

The sweep happens at the moment of the change, not later, and everything spilled for the rest of the round counts. Sweeping later throws the evidence away: a line backs up, spills while it does so, and then sits there full with nothing more coming, and a sweep after that leaves a belt looking stuck and innocent when it has been spilling all along.

A full end that neither moved nor spilled anything is the thing worth looking at, and every one of them is printed with its position.

## Saves

The save has to load without the mods it was made with, so a vanilla one. Space Age, quality, elevated rails and the recycler are switched off in the `mod-list.json` the script writes; a Space Age save needs them switched back on, and any other mod a save wants has to be dropped into `~/.cache/bo-audit/mods` first.

Factorio 2.1 will not open a save older than 1.0.

With no save named, it uses the nearly empty one the test runner ships with. There is almost nothing to audit there, so the mod builds a small factory instead: two lines fed by a loader and by an inserter, one whose end an inserter empties until round two takes it away, an underground pair and a splitter that both end in nothing, and a belt side loading into a line that goes somewhere. That way the default run exercises all three rounds rather than reporting nothing three times.

## Knobs

`BO_FACTORIO` the game binary, `BO_AUDIT_DATA` the throwaway data directory, `BO_AUDIT_MEMMAX` the memory ceiling (a megabase wants some room). `SETTLE` and `WINDOW` at the top of `bo-audit/control.lua` are how long each round waits and watches; the runner reads them back out to work out how many ticks to ask for.
