# The showroom

One of every situation this mod has an opinion about, built in labelled bays on a surface of
its own, laid out to be walked round rather than asserted about.

```
test/demo/run.sh                 # a graphical session, standing at the first bay
BO_SPACE_AGE=1 test/demo/run.sh  # with the expansion loaded
test/demo/smoke.sh               # headless, prints what each bay managed
```

The game runs out of its own data directory and the repo is symlinked in, so whatever is in
the working tree is what loads. Nothing touches your real mods, saves or settings. The save
is built fresh on every launch and loaded straight into, so there is no menu to pick anything
out of -- and freeplay in particular is the wrong thing to start here, since it runs its own
scenario and puts you beside a crashed ship on Nauvis rather than in the showroom.

One thing has to be switched on by hand. A mod may only write a setting it declared itself,
so the showroom cannot turn on Belt Overflow's **draw indicators**, which puts a mark over
every belt the mod is watching. It is most of what there is to see here, and it is under
Settings, Mod settings, Map. The showroom says so on the way in if it is off.

Each bay runs by itself: an infinity chest feeds it through a loader, anything meant to keep
flowing drains into a second infinity chest set to hold nothing, and what the mod does is
left to happen in front of you. Bays are twenty tiles apart, which is wider than an overflow
reaches, so no bay is ever shown its neighbour's pile.

```
/bo-demo          build it all again, after changing a setting
/bo-demo stacks   turn belt stacking on or off
/bo-demo report   what each bay has put on the ground and onto belts
```

## What is in it

**1 to 9 are about which belts are dead ends** -- the question of what the mod watches.

1. **A belt that stops.** Nothing ahead of it at all.
2. **An underground with no exit.** A way in and nowhere to surface, so all four lanes are a
   dead end, the buried ones included.
3. **An underground pair that ends.** The pair carries fine right up to the exit.
4. **A splitter with nowhere to go.** Both halves back up together, so all eight lanes shed.
5. **A belt into a loader into a full chest.** A loader moves what its chest will take and no
   more, so a full chest makes a dead end of the belt feeding it.
6. **A belt side loading into a busy one.** Squeezing in beside what is already riding past
   means waiting for a gap that may never come.
7. **A fast belt into a slow one.** Not stopped, only throttled. What comes off is the
   surplus and no more -- the slow belt should still be carrying its full load.
8. **A belt a circuit has stopped.** The stopped belt keeps what it holds; the belts feeding
   it are the dead ends. Watch the marks: the stopped one carries none.
9. **A belt loop.** The control. It is seeded once and left alone, nothing is ever stuck on
   it, and nothing should ever come off it.

**10 to 16 are about where the overflow goes** -- the question of what the mod does.

10. **Overflow onto open ground.** The plain case, and the baseline the next two are read
    against.
11. **A belt running past, touching.** The overflow lands on a tile that belt is touching and
    rides away. Most of what comes off this dead end should end up on the belt rather than
    on the ground.
12. **A belt running past, a tile off.** One clear row further away. Nothing gets on it until
    what is on the ground has grown across the gap, so this one starts like bay 10 and
    becomes like bay 11.
13. **Ground that is built over.** Every tile beside the belt is taken, so the overflow has
    to reach past the chests.
14. **Three belts: deepwater, land, shallow.** Three belts stopping at the same place,
    with something different past the end of each. The top one's next tile is deepwater, so
    what comes off it goes in and is gone -- the one place this mod destroys an item on
    purpose. The middle one has a single tile of land past its end, so its overflow is aimed
    at dry ground and lands there as it would anywhere. The bottom one runs into shallow
    water, which wears the same water collision layer as the lake and behaves in the
    opposite way: it holds a dropped item, so the heap builds out across it. What tells the
    two kinds of water apart is the item layer, which deepwater wears and shallow water does
    not -- base leaves it off with the comment "allow egg items in water". Nothing on the
    ground beside the top belt, a heap beside each of the other two.
15. **Two dead ends facing each other.** Neither may be handed the item the other has just
    shed. This is the fault that hid twice, and it hid from every test that looked at where
    items ended up rather than counting them.
16. **A belt that leads back.** The belt beside the spot the overflow lands on runs back into
    the same jam. The overflow does go on it and does ride round, which is what would happen
    if it had simply fallen there; the loop fills up and then jams like anything else.

Bays 15 and 16 are the two halves of one rule, and they come out opposite ways. An overflow
is refused a belt nobody is waiting at the end of, because it can only be shed again a tile
further on; it is allowed a belt that carries it back round to the same jam, because that
comes right on its own -- a belt that is part of a jam is full and refuses it anyway, and one
with room is one the item can genuinely ride. What counts as somebody waiting is the same
question the mod asks before it holds a front stack back: something downstream the map can
see, an inserter picking up, or something having taken from it in the last ten seconds. A
belt draining into a loader is somewhere worth sending an item; a belt with nothing at its
end is not.

**17 and 18 are about how often a belt is looked at.**

Both are fed a burst every ten seconds rather than a stream, and left to stand empty in
between, because the waiting these two are about only ever happens to a belt carrying nothing
at all -- one with anything on it is read on its own beat whatever else is true. Bay 17's
inserter has a full chest to put things in, so it is stalled: something picks up from that
belt, which is what the mod goes by, and the belt fills all the same. That is the belt a
megabase audit kept catching.

17. **A dead end an inserter unloads.** The first stack should come off within about a
    quarter second of a burst arriving.
18. **A dead end nothing unloads.** The same belt with nothing picking up from it, which the
    mod is willing to leave for a whole second.

Over a long enough window both shed everything they are given, so the difference is in how
soon and not in how much.

## The platform half

```
/bo-demo platform    three more exhibits, on a space platform of its own
/bo-demo             back to the ground
```

Wants Space Age, so `BO_SPACE_AGE=1 test/demo/run.sh`. Everything here is about the one thing
a planet has no version of: a hole in the world that an item can be thrown into. What goes
over the side of a platform drifts away and is gone, the same as anything an inserter drops
over the edge.

It is the same rule as a lake, asked the same way. An overflow that has come to rest is
offered to a belt touching it first, and where no belt will have it, what it is lying against
takes it: the edge of a lake, or the edge of the world. An item that landed square in the
middle of its tile is up against nothing and stays where it fell. Over the side it goes the way it was
already leaning -- outward from the middle of the tile it is lying in -- rather than the way
the belt happened to be facing.

Each exhibit gets forty tiles of nothing either side, because a belt whose floor is full
looks as far as thirty-two tiles for somewhere to put an overflow and would otherwise find
its neighbour's floor.

P1. **A belt over the edge, and one that lands on the floor.** Two belts on one patch,
    differing only in how much floor lies past them. The upper one's overflow comes to rest
    against the hole and goes over; the lower one's has floor all round it and stays put.
    Measured at 180 on the floor and 180 drifting.
P2. **A belt along the very edge.** It runs along the rim with plenty of floor ahead of it,
    so what decides is where the item comes to rest rather than where the belt points: what
    lands against the edge goes over, what lands inboard stays. Measured at 75 and 75.
P3. **A dead end with a scrap of floor.** The case where a spill finds nowhere at all and the
    nearest edge is hunted for instead. It is the slow one, and wants **Overflow Lands In
    Stacks turned off** to be seen at all: gathered into heaps there are only two landing
    spots to begin with, so whether anything goes over the side is decided by where those two
    heaps happen to fall. Dropped separately the items lie about nine to a tile and the
    picture is immediate.

`/bo-demo report` counts what is lying on each floor and what is drifting away from each --
drifting rather than gone altogether, since an ejected item has an expiry and drops off that
list once it has drifted far enough.

## Two things that are settings rather than places

A setting is one number for the whole map, so these cannot be laid side by side.

- **Whether overflow gathers into heaps or lies about**, `belt_overflow_spill_stacks`, which
  ships off. Both shed at the same rate and both reach a belt they are touching; what differs
  is how many things end up lying on the ground, and how long a belt with a clear tile in
  between waits for the pile to reach it. Bay 12 is where that shows: loose items cross the
  gap within the 900 ticks the smoke run watches, heaps do not.
- **How far an overflowing item may be carried**, `belt_overflow_spill_reach`. Bay 13, whose
  ground is built over, is the one to watch: at 0 the mod carries an overflow up to
  thirty-two tiles to find somewhere past the chests, and at 2 it has nowhere to go and the
  belt keeps what it cannot shed.

Change one in the mod settings and then `/bo-demo` to build it all again.

## What the figures should look like

`test/demo/smoke.sh` after 900 ticks, on 2.1.17 with the settings left alone, which now means
overflow lying about an item at a time rather than gathered into heaps. These are a rough guide
rather than a test -- what matters is the shape, not the number.

The `in` column counts things on the ground rather than items, so with gathering off it equals
the item count. Turn gathering on and the same overflow becomes a handful of heaps; the script
deletes `mod-settings.dat` before each run so what it reports is what the mod ships with, which
it did not always do -- a stale copy had it reporting heaps for a whole session after the
shipped default stopped making them.

```
 8. A belt a circuit has stopped           ground   11 in 11, belts   52
 9. A belt loop                            ground    0 in  0, belts   16
10. Overflow onto open ground              ground  182 in 182, belts   32
11. A belt running past, touching          ground   32 in 32, belts   89
12. A belt running past, a tile off        ground   99 in 99, belts   73
14. Three belts: deepwater, land, shallow  ground  151 in 151, belts   24
15. Two dead ends facing each other        ground  364 in 364, belts   64
16. A belt that leads back                 ground  137 in 137, belts   77
17. A dead end an inserter unloads         ground   38 in 38, belts    0
18. A dead end nothing unloads             ground   48 in 48, belts    0
```

Bays 11 and 12 are the pair worth reading. Bay 10 is the same dead end with nothing beside it
and puts 182 items on the ground; bay 11, with a belt it touches at once, puts 32 there and 89
on belts. Bay 12 has a clear tile in between and comes out between the two, 99 on the ground
and 73 on belts -- the pile crossing the gap and then behaving like bay 11, which is what its
description says happens and what loose items are able to do. Gathered into heaps it does not
get there, because a heap covers a hundredth of the ground.

Bay 14 holds eight items on each of its three belts, and what is on the ground is beside the
middle and bottom ones only: the top one's overflow went in the lake. It sheds far more than it
keeps, because loose items come to rest against the water on both sides of the causeway and
slide in. Bay 17 sheds less than bay 18 because its inserter is taking a share into the chest.

The loop sheds nothing and still holds the sixteen items it was seeded with. Bay 16 holds more
than its own run, which is the overflow riding round the belt that leads back to it; bay 15
holds less, because two dead ends beside each other are refused each other and everything goes
on the ground.
