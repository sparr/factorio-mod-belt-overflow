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
