--- What comes off a belt gathers into a pile.
---
--- One item on the ground for every item that comes off a belt is a great many entities on
--- a factory that overflows in earnest, and they are all in the same place anyway. Each
--- terminal belt keeps its own pile and adds to it while it will take more.
local world = require("test.ft.world")

local E = defines.direction.east

before_each(world.clear)
after_each(function()
  settings.global["belt_overflow_spill_stacks"] = { value = false }
  world.clear()
end)

describe("what an overflowing belt leaves on the ground", function()
  it("gathers into piles rather than one item per pile", function()
    -- Asked for rather than assumed. Gathering is what the setting does, not what the mod
    -- does by default: overflow lies about an item at a time unless a player says
    -- otherwise, and a test that leans on the default is really testing the default.
    settings.global["belt_overflow_spill_stacks"] = { value = true }
    local belts = {}
    for n = 0, 3 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
    world.refresh()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      local piles = world.surface().find_entities_filtered{
        type = "item-entity", position = world.ORIGIN, radius = 10 }
      local items = 0
      local biggest = 0
      for _, pile in pairs(piles) do
        if pile.stack.valid_for_read then
          items = items + pile.stack.count
          biggest = math.max(biggest, pile.stack.count)
        end
      end
      assert.is_true(items > 0, "nothing came off the belts at all")
      assert.is_true(biggest > 1,
        ("%d items lying in %d piles, the biggest holding %d: nothing gathered")
          :format(items, #piles, biggest))
      assert.is_true(items > #piles,
        ("%d items in %d piles"):format(items, #piles))
    end)
  end)
end)

describe("a belt that has buried itself in its own overflow", function()
  it("still reaches real ground when the ground beside it is built over", function()
    -- Ground is not endless. A dead end fills the tiles beside it, and the day used to come
    -- when the nearest place its overflow would fit was the belt it had just come off --
    -- nearer than any bare ground, so that is where the game put it, and the belt was
    -- exactly as stuck as before. The mod answered that by taking the next item from the
    -- belt behind instead, and then by coming home again when a spill landed nearer than
    -- the last one, and neither is here any more: the spill is told to leave belts alone,
    -- so there is no gap for it to fall into and nothing to walk away from.
    --
    -- Ringed with chests so that the state arrives at once rather than after some sixteen
    -- thousand ticks of honest filling. Spilling looks past a chest yard, so there is still
    -- ground to be found -- it is simply further out, which is the whole point.
    local line = {}
    for n = 0, 3 do line[#line + 1] = world.place("transport-belt", n, 0, E) end
    for dx = -2, 5 do
      for dy = -2, 2 do
        if dy ~= 0 or dx > 3 then
          world.place("steel-chest", dx, dy, defines.direction.north)
        end
      end
    end
    world.refresh()
    local put = 0
    for n = 1, world.FEED, 4 do
      after_ticks(n, function() put = put + world.fill(line) end)
    end
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0,
        "nothing reached the ground at all, so the belt is keeping its own overflow")
      -- and through all of that, nothing was lost and nothing was made
      assert.are.equal(put, world.on_belts(line) + world.loose(),
        ("%d items went on; %d are on the line and %d on the ground"):format(
          put, world.on_belts(line), world.loose()))
    end)
  end)

  it("goes on shedding once the line behind it has run dry", function()
    -- A dead end whose feed has stopped still has stacks standing on it, and they are going
    -- nowhere. This used to be the case that stuck: what came off was being taken from a
    -- belt further up the line, and once that belt emptied the mod was reading a belt with
    -- nothing on it, finding it quiet, and leaving the full one in front alone for good.
    --
    -- Nothing is taken from anywhere but the belt itself now, so there is no wrong belt to
    -- be reading. Ringed with chests and then cleared, which is a factory whose bots have
    -- tidied up and whose production has stopped.
    local line = {}
    for n = 0, 3 do line[#line + 1] = world.place("transport-belt", n, 0, E) end
    local ring = {}
    for dx = -2, 5 do
      for dy = -2, 2 do
        if dy ~= 0 or dx > 3 then
          ring[#ring + 1] = world.place("steel-chest", dx, dy, defines.direction.north)
        end
      end
    end
    world.refresh()
    local dead_end = line[#line]
    for n = 1, world.FEED, 4 do
      after_ticks(n, function() world.fill(line) end)
    end

    local held
    after_ticks(world.FEED + world.SETTLE, function()
      -- the ground opens up and the factory behind stops
      for _, chest in ipairs(ring) do if chest.valid then chest.destroy() end end
      for n = 1, #line - 1 do
        for lane = 1, 2 do line[n].get_transport_line(lane).clear() end
      end
      held = world.on_belts({ dead_end })
      assert.is_true(held > 0, "the dead end was not holding anything to be emptied of")
    end)

    after_ticks(world.FEED + world.SETTLE + 240, function()
      assert.is_true(world.on_belts({ dead_end }) < held,
        ("the dead end still holds all %d of what it held, with open ground beside it and "
          .. "nothing left on the line behind"):format(held))
      assert.is_true(world.loose() > 0, "and nothing was put down on the open ground")
    end)
  end)

  it("does not hand the belt behind its own item back either", function()
    -- Moving the hand back solves nothing on its own, because the same thing happens
    -- again one belt further up: the reading takes an item off the belt behind, which
    -- makes a gap on it, and that gap is the nearest room there is -- nearer than any bare
    -- ground -- so the item goes straight back into it. One belt takes an item off and
    -- puts it back, round and round, while the dead end in front is never emptied at all.
    --
    -- What let it run was the check for the item coming back. It counted what was riding
    -- on the dead end, which is the right belt to count while the hand is still there and
    -- the wrong one the moment it moves: an item landing on the belt behind changed
    -- nothing on the dead end, so every one of those spills was called a success.
    --
    -- Found on a megabase -- an underground entrance on Aquilo, both lanes full, the hand
    -- one belt back, 148 spills in a row landing on that same belt a tile away and not one
    -- of them noticed. The belt sat full through all three rounds of the audit.
    --
    -- Ground near the end is built over so that the belt is the nearest room and the hand
    -- is driven back at once; ground further up the line is left open, so a hand that
    -- keeps moving back reaches somewhere it can actually put things down. A hand that
    -- sticks never gets there and nothing reaches the ground at all.
    local line = {}
    for n = 0, 9 do line[#line + 1] = world.place("transport-belt", n, 0, E) end
    for dx = 8, 12 do
      for dy = -3, 3 do
        if dy ~= 0 or dx > 9 then
          world.place("steel-chest", dx, dy, defines.direction.north)
        end
      end
    end
    world.refresh()
    local dead_end = line[#line]
    local put = 0
    for n = 1, world.FEED, 4 do
      after_ticks(n, function() put = put + world.fill(line) end)
    end

    after_ticks(world.FEED + world.SETTLE + 600, function()
      local record = storage.terminal_belts[dead_end.unit_number]
      assert.is_not_nil(record, "the dead end was never watched")
      assert.is_true(world.loose() > 0,
        ("nothing at all reached the ground in %d ticks: the line is handing the same "
          .. "item round and round"):format(world.FEED + world.SETTLE + 600))
      -- and nothing was lost or made while it went round
      assert.are.equal(put, world.on_belts(line) + world.loose(),
        ("%d items went on; %d are on the line and %d on the ground"):format(
          put, world.on_belts(line), world.loose()))
    end)
  end)
end)

describe("a dead end beside a dead end", function()
  it("does not hand the one the overflow the other has just shed", function()
    -- A belt nobody is waiting at the end of can only shed an item again, so putting an
    -- overflow on one is work for nothing: an extra reading, an extra spill, and the item
    -- lands on the ground in the end regardless. Only one of the two is fed here, so
    -- anything at all on the other came from this mod and from nowhere else.
    --
    -- Watched for longer than the ten seconds a lane is given before the mod will believe
    -- nobody is taking from it. A lane it has never seen anything take from is treated as
    -- one somebody may still be waiting at, which is the right way round for deciding
    -- whether to hold a front stack back and is inherited here; what it costs is that two
    -- dead ends built beside each other pass items to and fro for their first ten seconds.
    local fed = {}
    for n = 0, 3 do fed[#fed + 1] = world.place("transport-belt", n, 0, E) end
    -- Alongside, and reaching past where the overflow lands, so that it is genuinely
    -- offered the item. Nose to nose across a gap is not a test of anything: the two ends
    -- are then too far apart for a landing to touch either, and the mod never looks.
    local idle = {}
    for n = 0, 4 do idle[#idle + 1] = world.place("transport-belt", n, 1, E) end
    world.refresh()
    local put = 0
    for n = 1, world.FEED, 4 do
      after_ticks(n, function() put = put + world.fill(fed) end)
    end
    -- cleared once the grace is over, so what is counted is what the mod put there after it
    -- had grounds to know better
    after_ticks(world.FEED + 620, function()
      for _, belt in ipairs(idle) do
        for line = 1, 2 do belt.get_transport_line(line).clear() end
      end
    end)
    after_ticks(world.FEED + 700, function()
      assert.is_true(world.loose() > 0, "the fed dead end never overflowed at all")
      assert.are.equal(0, world.on_belts(idle),
        ("%d items were put on a belt that has nowhere to take them"):format(
          world.on_belts(idle)))

    end)
  end)
end)
