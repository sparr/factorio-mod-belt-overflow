--- Belts with nowhere to put what comes off them.
---
--- The mod takes an item off the belt and puts it on the ground beside it. Sometimes there
--- is no ground to be had: the edge of a space platform is empty space, and a factory can
--- be packed tightly enough that every tile within reach is taken up, often by what this
--- mod has already dropped there. An item that cannot be put down has to stay on the belt.
--- A jammed belt is a nuisance; an item that stops existing is a hole in the factory.
---
--- Getting the game to refuse takes a little arranging. Spilling looks outward from the
--- spot it is given, so the fixture is an island: one tile of land with the belt on it and
--- water around it. The mod keeps its spilling within about a tile of where it aims, so
--- the water only has to reach a little further than that.
local world = require("test.ft.world")

local E = defines.direction.east
--- A little further than the mod will look for somewhere to put something down.
local LAKE = 3

before_each(world.clear)
after_each(function()
  local tiles = {}
  for dx = -LAKE, LAKE do
    for dy = -LAKE, LAKE do
      tiles[#tiles + 1] = { name = "grass-1", position = world.at(dx, dy) }
    end
  end
  world.surface().set_tiles(tiles)
  world.clear()
end)

---One tile of land in the middle of a lake, with a belt standing on it.
---@return LuaEntity
local function island()
  local belt = world.place("transport-belt", 0, 0, E)
  local water = {}
  for dx = -LAKE, LAKE do
    for dy = -LAKE, LAKE do
      if not (dx == 0 and dy == 0) then
        water[#water + 1] = { name = "deepwater", position = world.at(dx, dy) }
      end
    end
  end
  world.surface().set_tiles(water)
  world.refresh()
  return belt
end

---Everything still in the world around the island: on the belt, and on the ground.
---@param belt LuaEntity
---@return integer
local function still_here(belt)
  return world.on_belts({ belt }) + world.loose()
end

describe("a belt on an island in a lake", function()
  it("has nowhere to spill, which is what makes the rest of this worth asking", function()
    island()
    local made = world.surface().spill_item_stack{
      position = world.at(1, 0), stack = { name = "iron-plate", count = 1 },
      enable_looted = false, allow_belts = true, max_radius = 1.5 }
    for _, thing in pairs(made) do thing.destroy() end
    assert.are.equal(0, #made,
      "something could be put down after all, so this fixture proves nothing")
  end)

  it("keeps every item it is given rather than dropping any in the water", function()
    -- counted in and counted out: nothing else on this island can take an item, so
    -- whatever went on and is no longer here was thrown away. Counting rather than
    -- comparing two later moments matters, because the belt jams after losing only its
    -- first item or two and then sits there looking settled.
    local belt = island()
    local put = 0
    for n = 1, world.FEED, 4 do
      after_ticks(n, function() put = put + world.fill({ belt }) end)
    end
    after_ticks(world.FEED + 30 + world.SETTLE * 4, function()
      assert.is_true(put > 0, "nothing got onto the belt at all")
      assert.are.equal(put, still_here(belt),
        ("%d items went onto the belt and %d are left"):format(put, still_here(belt)))
    end)
  end)
end)
