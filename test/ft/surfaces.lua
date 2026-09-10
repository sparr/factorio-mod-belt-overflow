--- More than one surface, which is every Space Age game and plenty of others.
---
--- Every planet and every space platform has its own tile at any given coordinates, so a
--- belt on one has nothing to do with a belt at the same place on another. A mod that
--- remembers belts by position alone cannot tell them apart, and the one it hears about
--- last wins.
local world = require("test.ft.world")

local E = defines.direction.east
local W = defines.direction.west
local N = defines.direction.north
local S = defines.direction.south

before_each(world.clear)
after_each(world.clear)

describe("a dead end with a belt at the same coordinates on another surface", function()
  it("still overflows when the other one has somewhere to go", function()
    -- the other surface first: a long run, so the belt at each of these coordinates has
    -- somewhere ahead of it and is nobody's dead end
    local elsewhere = world.elsewhere()
    for n = 0, 8 do
      world.place("transport-belt", n, 0, E, { surface = elsewhere })
    end
    -- and here: four belts ending in nothing, the last of them at the same coordinates as
    -- one of the belts over there
    local belts = {}
    for n = 0, 3 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
    world.refresh()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0,
        "a belt on another surface was mistaken for this one and the dead end was forgotten")
    end)
  end)

  it("does not spill the other one, which is going round in a circle", function()
    -- a loop over there, passing through the very tile where the dead end over here
    -- finishes: nothing on a loop is ever stuck, so nothing of theirs should fall off
    local elsewhere = world.elsewhere()
    local loop = {
      world.place("transport-belt", 3, 0, E, { surface = elsewhere }),
      world.place("transport-belt", 4, 0, S, { surface = elsewhere }),
      world.place("transport-belt", 4, 1, W, { surface = elsewhere }),
      world.place("transport-belt", 3, 1, N, { surface = elsewhere }),
    }
    local belts = {}
    for n = 0, 3 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
    world.refresh()
    world.feed(loop)
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "the dead end over here stopped overflowing")
      local dropped = #elsewhere.find_entities_filtered{
        type = "item-entity", position = world.ORIGIN, radius = 20 }
      assert.are.equal(0, dropped, "items fell off a belt that goes round in a circle")
    end)
  end)
end)
