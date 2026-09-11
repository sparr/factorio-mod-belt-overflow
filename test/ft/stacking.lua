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
  it("does not overflow while it still has room for more", function()
    world.stacking(3)
    local belt = world.place("transport-belt", 0, 0, E)
    world.refresh()
    -- one stack of four on a lane that holds four stacks: three quarters empty
    belt.get_transport_line(1).insert_at_back({ name = "iron-plate", count = 4 }, 4)
    after_ticks(world.POLL * 4, function()
      assert.are.equal(0, world.loose(),
        "a belt carrying a single stack spilled as though it were full")
      assert.are.equal(4, belt.get_transport_line(1).get_item_count(),
        "the stack did not stay on the belt")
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
