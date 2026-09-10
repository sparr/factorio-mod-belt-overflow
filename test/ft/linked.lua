--- Linked belts, which carry items to their partner wherever it is.
local world = require("test.ft.world")

local E = defines.direction.east

before_each(world.clear)
after_each(world.clear)

---Two linked belts, connected to each other.
---@param dx number where the input goes
---@param away number how far off the output is
---@return LuaEntity input
---@return LuaEntity output
local function linked(dx, away)
  local input = world.place("linked-belt", dx, 0, E)
  local output = world.place("linked-belt", dx + away, 0, E)
  input.linked_belt_type = "input"
  output.linked_belt_type = "output"
  input.connect_linked_belts(output)
  return input, output
end

describe("a linked belt with no partner", function()
  it("overflows", function()
    local input = world.place("linked-belt", 0, 0, E)
    input.linked_belt_type = "input"
    world.refresh()
    world.feed({ input })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "an unconnected linked belt swallowed everything")
    end)
  end)
end)

describe("a connected pair of linked belts", function()
  it("does not overflow at the input while the far end has room", function()
    local input, output = linked(0, 10)
    assert.is_not_nil(output.linked_belt_neighbour, "the pair did not connect")
    for n = 11, 20 do world.place("transport-belt", n, 0, E) end
    world.refresh()
    world.feed({ input })
    after_ticks(world.FEED + world.SETTLE, function()
      local near_input = 0
      for _, thing in pairs(world.surface().find_entities_filtered{
          type = "item-entity", position = world.at(0, 0), radius = 2 }) do
        near_input = near_input + thing.stack.count
      end
      assert.are.equal(0, near_input, "items fell off an input that had a way out")
    end)
  end)

  it("overflows at the far end when nothing follows it", function()
    local input, output = linked(0, 10)
    world.refresh()
    world.feed({ input, output })
    after_ticks(world.FEED + world.SETTLE, function()
      local near_output = 0
      for _, thing in pairs(world.surface().find_entities_filtered{
          type = "item-entity", position = world.at(10, 0), radius = 3 }) do
        near_output = near_output + thing.stack.count
      end
      assert.is_true(near_output > 0, "a linked belt output into nothing did not overflow")
    end)
  end)
end)
