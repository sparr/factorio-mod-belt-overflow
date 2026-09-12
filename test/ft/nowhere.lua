--- Belts with nowhere to put what comes off them.
---
--- The mod takes an item off the belt and puts it on the ground beside it. Sometimes there
--- is no ground to be had: the edge of a space platform is empty space, and a factory can
--- be packed tightly enough that every tile within reach is taken up, often by what this
--- mod has already dropped there. An item that cannot be put down has to stay on the belt.
--- A jammed belt is a nuisance; an item that stops existing is a hole in the factory.
---
--- Getting the game to refuse takes a little arranging. Spilling looks outward from the
--- spot it is given and keeps going, which in a factory is what you want: an item that
--- cannot go down beside the belt should keep looking rather than jam the line. That makes
--- "nowhere at all" hard to arrange, so these tests turn the reach setting down to a
--- couple of tiles and put the belt on an island barely larger than that.
local world = require("test.ft.world")

local E = defines.direction.east
--- A little further than the mod will look for somewhere to put something down.
local LAKE = 3

before_each(function()
  world.clear()
  -- a couple of tiles rather than the whole map, so that a small lake is enough
  settings.global["belt_overflow_spill_reach"] = { value = 2 }
end)
after_each(function()
  settings.global["belt_overflow_spill_reach"] = { value = 0 }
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

    -- Off until the game will say what a spill put on a belt.
    --
    -- An empty answer from spill_item_stack means either that a belt took the item or
    -- that nowhere would have it, and the mod now assumes the first, because assuming
    -- the second and putting the item back makes an item that never existed whenever a
    -- belt in fact has it. This island is the corner where the second is true, so the guess goes
    -- the wrong way and the items are lost rather than kept.
    --
    -- Asked for at https://forums.factorio.com/viewtopic.php?t=136097. When it lands,
    -- turn this back on.
  it.skip("keeps every item it is given rather than dropping any in the water", function()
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

describe("a belt aimed at a hole that is not on a space platform", function()
    -- Off until the game will say what a spill put on a belt.
    --
    -- An empty answer from spill_item_stack means either that a belt took the item or
    -- that nowhere would have it, and the mod now assumes the first, because assuming
    -- the second and putting the item back makes an item that never existed whenever a
    -- belt in fact has it. A hole in a planet is the same corner: nowhere will have the item,
    -- and the mod now supposes a belt has it.
    --
    -- Asked for at https://forums.factorio.com/viewtopic.php?t=136097. When it lands,
    -- turn this back on.
  it.skip("keeps what it is carrying rather than dropping it into nothing", function()
    -- Only a space platform can throw something clear of itself. The same tile on a planet
    -- is not somewhere to put an item, it is somewhere an item would cease to exist.
    -- Nothing in the game puts it there, but a mod may, and a belt that quietly eats iron
    -- plates would be a poor answer to it.
    -- the tile only exists with Space Age loaded, and without it there is no hole to make
    if not prototypes.tile["empty-space"] then return end
    local surface = world.elsewhere()
    local hole = {}
    for x = 2, 12 do
      for y = -6, 6 do
        hole[#hole + 1] = { name = "empty-space", position = { world.at(x, y).x,
          world.at(x, y).y } }
      end
    end
    surface.set_tiles(hole)
    assert.is_nil(surface.platform, "the test surface turned out to be a platform")
    assert.is_true(surface.get_tile(world.at(3, 0).x, world.at(3, 0).y)
      .collides_with("empty_space"), "the hole was not laid")

    local belt = world.place("transport-belt", 0, 0, E, { surface = surface })
    world.place("transport-belt", 1, 0, E, { surface = surface })
    world.refresh()
    local put = 0
    for n = 1, world.FEED, 4 do
      after_ticks(n, function()
        for line = 1, 2 do
          if belt.get_transport_line(line).insert_at_back{ name = "iron-plate", count = 1 } then
            put = put + 1
          end
        end
      end)
    end
    after_ticks(world.FEED + world.SETTLE, function()
      local on_belts, loose = 0, 0
      for _, thing in pairs(surface.find_entities_filtered{
          position = world.ORIGIN, radius = 40 }) do
        if thing.type == "item-entity" and thing.stack.valid_for_read then
          loose = loose + thing.stack.count
        elseif thing.type == "transport-belt" then
          for line = 1, 2 do
            on_belts = on_belts + thing.get_transport_line(line).get_item_count()
          end
        end
      end
      assert.is_true(put > 0, "nothing was put on the belt at all")
      assert.are.equal(put, on_belts + loose,
        ("%d items went on; %d are on the belts and %d on the ground"):format(
          put, on_belts, loose))
    end)
  end)
end)
