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
    -- Not yet judged rather than never going to be: the created_effect has written it down
    -- and the next tick would look at it. No tick passes here, so what finds it is the call.
    assert.is_nil(storage.terminal_belts[dead_end.unit_number],
      "the mod judged a belt inside the call that built it")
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

  it("takes the surface itself, and not only its name", function()
    -- The signature has always invited a LuaSurface and this brought the game down when it
    -- was given one: a LuaSurface is not a table as far as type() is concerned, so it fell
    -- through to indexing game.surfaces with the surface. Nothing caught it because every
    -- test here named its surface with a string, and the mod's own call named an index.
    local elsewhere = world.elsewhere()
    local dead_end = elsewhere.create_entity{ name = "transport-belt",
      position = world.at(0, 28), direction = E, force = "player" }
    assert.is_true(remote.call("belt-overflow", "refreshPosition", world.at(0, 28),
      elsewhere))
    assert.is_not_nil(storage.terminal_belts[dead_end.unit_number],
      "a spot named by the surface itself was not looked at")
    -- and a table that is not a surface at all answers no rather than raising
    assert.is_false(remote.call("belt-overflow", "refreshPosition", world.at(0, 28),
      { x = 1, y = 2 }))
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

describe("being told by the custom event instead", function()
  -- The same work, reached by raising belt-overflow-changed rather than by a remote call.
  -- Worth having because the name of a custom-event prototype is a constant another mod can
  -- write into its own source: nothing has to be fetched from this mod first, and more than
  -- one mod may listen.
  --
  -- The belt is destroyed and the event raised in the same tick, before anything else could
  -- have acted: a belt built without a word is heard by the created_effect on the next tick,
  -- and one destroyed without a word by the destruction notice at the end of this one, so
  -- asking in between is what leaves only the raised event to have done the work.
  it("finds the belt behind one that has gone", function()
    local feeding = conjure(0, 16)
    conjure(1, 16)
    world.refresh()
    assert.is_nil(storage.terminal_belts[feeding.unit_number],
      "a belt with somewhere to go was being watched")
    world.surface().find_entity("transport-belt", world.at(1, 16)).destroy()
    script.raise_event("belt-overflow-changed", { position = world.at(1, 16) })
    assert.is_not_nil(storage.terminal_belts[feeding.unit_number],
      "raising the event did not put the mod straight about the spot")
  end)

  it("takes a chunk as well as a spot", function()
    local feeding = conjure(0, 20)
    conjure(1, 20)
    world.refresh()
    world.surface().find_entity("transport-belt", world.at(1, 20)).destroy()
    local here = world.at(0, 20)
    script.raise_event("belt-overflow-changed",
      { chunk = { x = math.floor(here.x / 32), y = math.floor(here.y / 32) } })
    assert.is_not_nil(storage.terminal_belts[feeding.unit_number],
      "naming the chunk did not put the mod straight about it")
  end)

  it("takes a surface, and minds neither a missing one nor an empty table", function()
    local elsewhere = world.elsewhere()
    local dead_end = elsewhere.create_entity{ name = "transport-belt",
      position = world.at(0, 24), direction = E, force = "player" }
    script.raise_event("belt-overflow-changed",
      { position = world.at(0, 24), surface_index = elsewhere.index })
    assert.is_not_nil(storage.terminal_belts[dead_end.unit_number],
      "a spot on another surface was not looked at")
    -- Nothing useful in any of these, and a mod that raises one should not bring the game
    -- down with it.
    script.raise_event("belt-overflow-changed", {})
    script.raise_event("belt-overflow-changed", { position = world.at(0, 24),
      surface_index = 4242 })
    script.raise_event("belt-overflow-changed", { position = "not a position" })
  end)
end)
