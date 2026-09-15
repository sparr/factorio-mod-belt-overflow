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
- **full** counts stacks against the mod's own lane thresholds, so it means what it means to the mod. Stacks rather than items: where belt stacking is researched a lane position carries several items, and counting items called every lane carrying one stack full
- **moving** is the front item on each lane having shifted over the last stretch of the round, noted at the sweep and again halfway through the window, so that a belt still being emptied is told apart from one that has not shifted in a while and a lane that filled partway through is still judged on the part of the window it spent full
- **overflowing** is something lying within about three tiles of the spot the mod would spill onto, rather than on the spot itself: spilling searches outward when the aimed tile will not take the item, and the mod tops up the pile it made last time rather than making a new one, so most spills leave nothing new at the spot at all. The ground is swept clean at the start of the stretch this judges, so anything within reach was spilled during it. It is a compromise -- too wide and a belt is credited with its neighbour's overflow -- and if it starts letting misses through, the fix is for the mod to say where it put things rather than to widen the circle again. Formerly this was something lying on the exact spot, rather than anything within a circle of the belt, which would pick up a neighbour's overflow. The spot comes from the engine, `get_line_item_position` on the lane, which is how the mod works it out too; it used to be a second copy of the arithmetic the mod applied by hand, and drifted the moment the mod stopped doing it that way
- **over the side** counts as overflowing. On a space platform an overflow aimed at empty space is thrown clear and drifts away on purpose, so there is nothing on any ground to find. What the platform keeps is a list of everything that has gone overboard, and each entry carries where it is, how fast it is drifting and when it was made, which winds back to the spot it was thrown from
- **into the water** counts as overflowing too, and for the same reason: the mod destroys an overflow that is aimed straight into water or that comes to rest against it, so there is nothing to find. Whether a tile swallows an item is the item collision layer, not the water layer -- oil oceans, wetlands and shallow water wear the water layer and hold an item perfectly well, measured on all 28 of them in `test/probe/water-transcript-2.1.17.txt`. Without this a belt pointed at a lake reads as a belt that did nothing, and on a Space Age save that is three planets' worth
- **a belt beside where it lands** is an excuse rather than evidence. The mod does not spill onto belts; it spills onto the ground and then, at the end of the tick, offers each landing to a belt touching it, which carries the item off and leaves nothing behind. That is the mod working, but it looks from outside exactly like a belt that did nothing, so the audit replays where a spill would land and asks whether a belt is there. It cannot see that it happened, only that it would have
- **only just filled** is the one excuse the audit gives without looking at what is around the belt, so it is kept narrow: the lane has to have been empty both when the window opened and at its halfway mark. A lane with nothing on it has no earlier reading to be judged against and so reads as one that has not moved, when what it has done is fill up in the meantime -- measured on a Vulcanus belt that stood empty for 118 of the 120 ticks and took four items in the last ten. That belt shed promptly in the next round, once it had been full for a whole one

The sweep happens once the factory has backed up, and only what is spilled over the short stretch after it counts, which is the same stretch the movement check covers. The worry with sweeping late is a line that spills while it backs up and then sits there full with nothing more coming, looking stuck and innocent. That belt does not exist: the mod empties a dead end that nothing refills, a stack at a time, until it is no longer full and drops out of the reckoning. A belt still full at the end is one something is still feeding, so it should be spilling now and not only earlier. Watching a short stretch also keeps an item that lands on a belt from riding out of sight before anyone looks.

A full end that neither moved nor spilled anything is the thing worth looking at, and every one of them is printed with its position.

## Saves

The save has to load without the mods it was made with, so a vanilla one. Space Age, quality, elevated rails and the recycler are switched off in the `mod-list.json` the script writes; a Space Age save needs them switched back on, and any other mod a save wants has to be dropped into `~/.cache/bo-audit/mods` first.

Factorio 2.1 will not open a save older than 1.0.

With no save named, it uses the nearly empty one the test runner ships with. There is almost nothing to audit there, so the mod builds a small factory instead: two lines fed by a loader and by an inserter, one whose end an inserter empties until round two takes it away, an underground pair and a splitter that both end in nothing, and a belt side loading into a line that goes somewhere. That way the default run exercises all three rounds rather than reporting nothing three times.

## Knobs

`BO_FACTORIO` the game binary, `BO_AUDIT_DATA` the throwaway data directory, `BO_AUDIT_MEMMAX` the memory ceiling (a megabase wants some room). `SETTLE` and `WINDOW` at the top of `bo-audit/control.lua` are how long each round waits and watches; the runner reads them back out to work out how many ticks to ask for.
