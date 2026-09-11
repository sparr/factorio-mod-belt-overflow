--- Belts carrying stacked items.
---
--- Space Age lets a belt carry several items in one stack, so a lane that holds four
--- things holds four stacks rather than four items. A mod that counts the items on a lane
--- and compares that with how many will fit therefore thinks a belt is full when it is
--- carrying one stack and has room for three more.
local world = require("test.ft.world")

local E = defines.direction.east

before_each(function()
  world.stacking(0)
  world.clear()
end)
after_each(function()
  settings.global["belt_overflow_spill_stacks"] = { value = false }
  world.stacking(0)
  world.clear()
end)

describe("a belt carrying stacks", function()
  it("takes a whole stack off at once, rather than an item at a time", function()
    -- How full the lane is does not come into it any more: a stack that has reached the end
    -- and stopped is stuck whether there are three more behind it or none. What matters
    -- here is that the whole stack comes off together, so the ground gets one pile of four
    -- rather than four piles of one. Which needs the gathering setting asked for, since
    -- what ships is an item at a time.
    settings.global["belt_overflow_spill_stacks"] = { value = true }
    world.stacking(3)
    local belt = world.place("transport-belt", 0, 0, E)
    world.refresh()
    belt.get_transport_line(1).insert_at_back({ name = "iron-plate", count = 4 }, 4)
    after_ticks(world.POLL * 6, function()
      assert.are.equal(0, belt.get_transport_line(1).get_item_count(),
        "the stack sat there instead of coming off")
      local piles, items = 0, 0
      for _, thing in pairs(world.surface().find_entities_filtered{
          type = "item-entity", position = world.ORIGIN, radius = 10 }) do
        piles = piles + 1
        items = items + thing.stack.count
      end
      assert.are.equal(4, items, ("%d items reached the ground, not four"):format(items))
      assert.are.equal(1, piles, ("they landed as %d piles, not one"):format(piles))
    end)
  end)

  it("still overflows once it is full of them", function()
    world.stacking(3)
    local belt = world.place("transport-belt", 0, 0, E)
    world.refresh()
    world.feed_stacks({ belt }, 4)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0,
        "a dead end full of stacks never overflowed")
    end)
  end)

  it("spills whole stacks, so nothing is left behind or conjured up", function()
    world.stacking(3)
    local belt = world.place("transport-belt", 0, 0, E)
    world.refresh()
    local put = 0
    for n = 1, world.FEED, 4 do
      after_ticks(n, function()
        if belt.get_transport_line(1).insert_at_back({ name = "iron-plate", count = 4 }, 4) then
          put = put + 4
        end
      end)
    end
    after_ticks(world.FEED + world.SETTLE, function()
      local on_belt = world.on_belts({ belt })
      assert.are.equal(put, on_belt + world.loose(),
        ("%d items went on, %d are on the belt and %d on the ground"):format(
          put, on_belt, world.loose()))
    end)
  end)
end)
