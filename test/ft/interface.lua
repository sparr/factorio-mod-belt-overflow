--- What another mod can ask of this one.
---
--- The events do not describe everything. A mod that builds a belt without saying so, or
--- wires one to a circuit, leaves this mod holding a picture that is out of date, and these
--- are how it can say so without asking for the whole map to be read again.
local world = require("test.ft.world")

local E = defines.direction.east

before_each(world.clear)
after_each(world.clear)

---A belt conjured into place the way a careless script does it, with nothing raised.
---@param dx number
---@param dy number
---@return LuaEntity
local function conjure(dx, dy)
  local made = world.surface().create_entity{ name = "transport-belt",
    position = world.at(dx, dy), direction = E, force = "player" }
  assert.is_not_nil(made, "the belt was not built")
  return made
end

describe("being told about one spot", function()
  it("finds a belt that arrived without a word", function()
    local dead_end = conjure(0, 0)
    assert.is_nil(storage.terminal_belts[dead_end.unit_number],
      "the mod heard about a belt that raised nothing")
    assert.is_true(remote.call("belt-overflow", "refreshPosition", world.at(0, 0)))
    assert.is_not_nil(storage.terminal_belts[dead_end.unit_number],
      "being told about the spot did not find the belt on it")
  end)

  it("finds the belt behind one that has gone", function()
    local feeding = conjure(0, 4)
    conjure(1, 4)
    world.refresh()
    assert.is_nil(storage.terminal_belts[feeding.unit_number],
      "a belt with somewhere to go was being watched")
    world.surface().find_entity("transport-belt", world.at(1, 4)).destroy()
    assert.is_true(remote.call("belt-overflow", "refreshPosition", world.at(1, 4)))
    assert.is_not_nil(storage.terminal_belts[feeding.unit_number],
      "the belt left with nowhere to go was not found")
  end)

  it("takes a surface, and says so when there is none", function()
    local elsewhere = world.elsewhere()
    local dead_end = elsewhere.create_entity{ name = "transport-belt",
      position = world.at(0, 8), direction = E, force = "player" }
    assert.is_true(remote.call("belt-overflow", "refreshPosition", world.at(0, 8),
      elsewhere.name))
    assert.is_not_nil(storage.terminal_belts[dead_end.unit_number],
      "a spot on another surface was not looked at")
    assert.is_false(remote.call("belt-overflow", "refreshPosition", world.at(0, 8),
      "a surface that does not exist"))
  end)
end)

describe("being told about one chunk", function()
  it("finds everything in it", function()
    local made = {}
    for n = 0, 5 do made[#made + 1] = conjure(n, 12) end
    for _, belt in pairs(made) do
      assert.is_nil(storage.terminal_belts[belt.unit_number],
        "the mod heard about a belt that raised nothing")
    end
    local here = world.at(0, 12)
    assert.is_true(remote.call("belt-overflow", "refreshChunk",
      { x = math.floor(here.x / 32), y = math.floor(here.y / 32) }))
    -- the last of the run is the dead end, and is the one that should be watched
    assert.is_not_nil(storage.terminal_belts[made[#made].unit_number],
      "the dead end in the chunk was not found")
  end)
end)
