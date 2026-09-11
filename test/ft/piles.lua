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
end)
