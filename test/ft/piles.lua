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
  it("brings the hand home again when the line behind runs dry", function()
    -- The hand moves back up the line for a belt buried in its own overflow, and it used
    -- to come home by one route only: a spill landing nearer than the last one, which says
    -- the ground has opened up. That route cannot be reached from a dry belt. A hand held
    -- over an empty belt takes nothing, so nothing is spilled, so no landing is measured,
    -- so nothing ever says to come back -- and the dead end sits full for good while the
    -- mod reads the wrong belt and finds it quiet.
    --
    -- Found on a megabase, where four dead ends were being read every few ticks with four
    -- stacks standing on them, both lanes on the watch list, and the count that decides
    -- whether a belt is carrying anything taken from a belt further up that had emptied.
    --
    -- Ringed with chests to drive the hand back at once, and then the ring is taken away
    -- and the line behind emptied, which is a factory whose bots have tidied up and whose
    -- production has stopped. The old route home cannot fire here: it wants a spill to
    -- land, and nothing is being spilled.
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
      local record = storage.terminal_belts[dead_end.unit_number]
      assert.is_not_nil(record, "the dead end was never watched")
      assert.is_not_nil(record.sources and record.sources[1],
        "the hand never moved back up the line, so the rest proves nothing")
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

  it("takes from further back rather than handing itself its own item", function()
    -- Ground is not endless. A dead end fills the tiles beside it, and the day comes when
    -- the nearest place its overflow will fit is the belt it just came off -- nearer than
    -- any bare ground, so that is where the game puts it, and the belt is exactly as stuck
    -- as before. Taking from the belt behind instead leaves this one with no gap to put
    -- anything in, so the game has to look further out; the putting down stays at the end
    -- of the line, where the pile has always been growing.
    --
    -- Ringed with chests here so that there is no ground at all and the state arrives at
    -- once. Left to fill honestly it takes some sixteen thousand ticks, and the difference
    -- it makes was measured there: a line still shedding at its full rate after twenty two
    -- thousand ticks, against one whose rate had halved.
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
    local dead_end = line[#line]
    local put = 0
    for n = 1, world.FEED, 4 do
      after_ticks(n, function() put = put + world.fill(line) end)
    end
    after_ticks(world.FEED + world.SETTLE, function()
      local record = storage.terminal_belts[dead_end.unit_number]
      assert.is_not_nil(record, "the dead end was never watched")
      local source = record.sources and record.sources[1]
      assert.is_not_nil(source,
        "the mod kept taking from the belt it was handing the item straight back to")
      assert.is_true(source ~= dead_end, "the hand never moved back up the line")
      -- and through all of that, nothing was lost and nothing was made
      assert.are.equal(put, world.on_belts(line) + world.loose(),
        ("%d items went on; %d are on the line and %d on the ground"):format(
          put, world.on_belts(line), world.loose()))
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
