--- Underground belts: the pair that has a partner, and the one that has not.
local world = require("test.ft.world")

local E = defines.direction.east
local W = defines.direction.west

before_each(world.clear)
after_each(world.clear)

---An east facing underground, its entrance at dx and its exit `length` tiles further on.
---@param dx number
---@param length number
---@return LuaEntity entrance
---@return LuaEntity exit
local function pair(dx, length)
  local entrance = world.place("underground-belt", dx, 0, E, { type = "input" })
  local exit = world.place("underground-belt", dx + length, 0, E, { type = "output" })
  return entrance, exit
end

describe("an underground belt with no partner", function()
  it("overflows at its mouth", function()
    local entrance = world.place("underground-belt", 0, 0, E, { type = "input" })
    world.refresh()
    world.feed({ entrance })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0,
        "an underground that goes nowhere swallowed everything")
    end)
  end)

  it("overflows just as much when it is the exit half that is alone", function()
    local exit = world.place("underground-belt", 0, 0, E, { type = "output" })
    world.refresh()
    world.feed({ exit })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "a lone exit swallowed everything")
    end)
  end)
end)

describe("a matched pair of undergrounds", function()
  it("does not overflow at the entrance, because the exit takes the items", function()
    local entrance, exit = pair(0, 4)
    assert.are.equal(exit.unit_number, entrance.underground_belt_neighbour.unit_number,
      "the two halves did not pair up")
    for n = 5, 12 do world.place("transport-belt", n, 0, E) end
    world.refresh()
    world.feed({ entrance })
    after_ticks(world.FEED + world.SETTLE, function()
      local near_entrance = 0
      for _, thing in pairs(world.surface().find_entities_filtered{
          type = "item-entity", position = world.at(0, 0), radius = 2 }) do
        near_entrance = near_entrance + thing.stack.count
      end
      assert.are.equal(0, near_entrance, "items fell off an entrance that had an exit")
    end)
  end)

  it("overflows at the exit when nothing follows it", function()
    local entrance, exit = pair(0, 4)
    world.refresh()
    world.feed({ entrance, exit })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "an exit into nothing did not overflow")
      local near_exit = 0
      for _, thing in pairs(world.surface().find_entities_filtered{
          type = "item-entity", position = world.at(4, 0), radius = 3 }) do
        near_exit = near_exit + thing.stack.count
      end
      assert.is_true(near_exit > 0, "nothing fell off near the exit")
    end)
  end)

  it("stops overflowing at the entrance once its partner is built", function()
    local entrance = world.place("underground-belt", 0, 0, E, { type = "input" })
    world.refresh()
    world.feed({ entrance })
    after_ticks(world.FEED, function()
      -- pave over what fell off, so anything counted later is new
      for _, thing in pairs(world.surface().find_entities_filtered{
          type = "item-entity", position = world.ORIGIN, radius = 40 }) do
        thing.destroy()
      end
      world.place("underground-belt", 4, 0, E, { type = "output" })
      for n = 5, 12 do world.place("transport-belt", n, 0, E) end
      world.refresh()
    end)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.are.equal(0, world.loose(),
        "it went on overflowing after it was given somewhere to go")
    end)
  end)
end)

describe("an underground belt facing the wrong way", function()
  it("overflows on the belt feeding its exit end, which will not take items", function()
    -- a belt running east into the output half of a westward pair: the output end of an
    -- underground takes nothing from behind
    local belt = world.place("transport-belt", 0, 0, E)
    world.place("underground-belt", 1, 0, W, { type = "output" })
    world.refresh()
    world.feed({ belt })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "a belt feeding a closed end did not overflow")
    end)
  end)
end)
