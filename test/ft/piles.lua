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
  it("keeps going, putting what comes off further out", function()
    -- The ground right by a belt holds about a stack and a quarter to the tile and then
    -- takes no more, which a belt at a dead end reaches after a few thousand ticks of
    -- overflowing. Spilling looks only a tile or two from where it is aimed however far it
    -- is told it may go, so that used to be the end of it: the belt stayed full for good
    -- with bare ground three tiles away. Walled in here rather than waited for, since the
    -- state is the same and arriving at it honestly takes fourteen thousand ticks.
    local dead_end = world.place("transport-belt", 0, 0, E)
    for dx = -2, 2 do
      for dy = -2, 2 do
        if not (dx == 0 and dy == 0) then
          world.place("steel-chest", dx, dy, defines.direction.north)
        end
      end
    end
    world.refresh()
    world.feed({ dead_end })
    after_ticks(world.FEED + world.SETTLE, function()
      local still_on = dead_end.get_transport_line(1).get_item_count()
        + dead_end.get_transport_line(2).get_item_count()
      assert.is_true(world.loose() > 0,
        ("nothing came off a belt with no ground to spare beside it; %d on the belt")
          :format(still_on))
      assert.is_true(still_on < 8,
        ("the belt is carrying %d and has stopped draining"):format(still_on))
      -- and it went outside the ring, since inside it there is nowhere for it to be
      assert.are.equal(0, world.loose_near(0, 0, 2),
        "something was put down among the chests")
    end)
  end)
end)
