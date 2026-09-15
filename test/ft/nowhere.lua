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

  -- This used to assert the opposite, and was right to at the time: an overflow with nowhere
  -- at all to go was kept on the belt rather than lost. A belt whose very next tile is water
  -- is not that case, and is now treated as what it looks like -- it drops what comes off it
  -- into the lake. The island is the extreme of it, water on every side.
  it("drops what comes off it into the water rather than keeping it", function()
    local belt = island()
    local put = 0
    for n = 1, world.FEED, 4 do
      after_ticks(n, function() put = put + world.fill({ belt }) end)
    end
    after_ticks(world.FEED + 30 + world.SETTLE * 4, function()
      assert.is_true(put > 0, "nothing got onto the belt at all")
      assert.are.equal(0, world.loose(),
        ("%d items were put down somewhere instead of going in"):format(world.loose()))
      assert.is_true(still_here(belt) < put,
        ("the belt kept all %d of what it was given, so nothing went in"):format(put))
    end)
  end)
end)

describe("a belt aimed at a hole that is not on a space platform", function()
  -- On again, for the reason above: a ground-only spill that comes back empty is nowhere at
  -- all, plainly, and the item stays where it is.
  it("keeps what it is carrying rather than dropping it into nothing", function()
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

describe("a belt running straight into water", function()
  local LAKE_EDGE = 6

  ---Water from `from` tiles east of the belt outward, land between.
  local function shore(from, what)
    local belt = world.place("transport-belt", 0, 0, E)
    local water = {}
    for dx = from, LAKE_EDGE do
      for dy = -LAKE_EDGE, LAKE_EDGE do
        water[#water + 1] = { name = what or "deepwater", position = world.at(dx, dy) }
      end
    end
    world.surface().set_tiles(water)
    world.refresh()
    return belt
  end

  after_each(function()
    local tiles = {}
    for dx = -LAKE_EDGE, LAKE_EDGE do
      for dy = -LAKE_EDGE, LAKE_EDGE do
        tiles[#tiles + 1] = { name = "grass-1", position = world.at(dx, dy) }
      end
    end
    world.surface().set_tiles(tiles)
    world.clear()
  end)

  it("drops what comes off it in, rather than making a heap on the bank", function()
    -- The tile past the end of the belt is water, so that is where an overflow goes and
    -- that is the end of it. Spilling on its own would have looked outward, found the bank
    -- and made a heap there, which is not what happens to anything else dropped in a lake.
    local belt = shore(1)
    local put = 0
    for n = 1, world.FEED, 4 do
      after_ticks(n, function() put = put + world.fill({ belt }) end)
    end
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(put > 0, "nothing got onto the belt at all")
      assert.are.equal(0, world.loose(),
        ("%d items were put down on the bank instead of going in"):format(world.loose()))
      assert.is_true(world.on_belts({ belt }) < put,
        "the belt kept everything, so nothing was shed at all")
    end)
  end)

  it("makes a heap on shallow water, which holds an item fine", function()
    -- Not every tile that answers to the water layer swallows what is put on it. Shallow
    -- water and mud here, Fulgora's oil oceans and all of Gleba's wetlands elsewhere, hold
    -- an item exactly as dry ground does -- measured on all 28 of them in
    -- test/probe/water-transcript-2.1.17.txt. Asking about the water layer destroyed
    -- overflow on three planets that the game would have left lying there, so the rule asks
    -- about the item layer instead, and this is the tile that tells the two apart.
    local belt = shore(1, "water-shallow")
    local put = 0
    for n = 1, world.FEED, 4 do
      after_ticks(n, function() put = put + world.fill({ belt }) end)
    end
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "nothing was put down on the shallow water at all")
      assert.are.equal(put, world.on_belts({ belt }) + world.loose(),
        ("%d went on; %d on the belt and %d on the ground, so %d went under"):format(
          put, world.on_belts({ belt }), world.loose(),
          put - world.on_belts({ belt }) - world.loose()))
    end)
  end)

  it("makes a heap as usual when there is a strip of land before the water", function()
    -- One tile of land between the end of the belt and the lake. The overflow is aimed at
    -- that tile, which is dry, so nothing is destroyed and everything lands as usual.
    local belt = shore(2)
    local put = 0
    for n = 1, world.FEED, 4 do
      after_ticks(n, function() put = put + world.fill({ belt }) end)
    end
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0,
        "nothing reached the strip of land between the belt and the water")
      assert.are.equal(put, world.on_belts({ belt }) + world.loose(),
        ("%d went on; %d on the belt and %d on the ground"):format(
          put, world.on_belts({ belt }), world.loose()))
    end)
  end)
end)

describe("an overflow that lands against water", function()
  local POOL = 6

  after_each(function()
    settings.global["belt_overflow_spill_stacks"] = { value = false }
    local tiles = {}
    for dx = -POOL, POOL do
      for dy = -POOL, POOL do
        tiles[#tiles + 1] = { name = "grass-1", position = world.at(dx, dy) }
      end
    end
    world.surface().set_tiles(tiles)
    world.clear()
  end)

  it("stays on a causeway, because the engine lays it clear of the edges", function()
    -- A causeway one tile wide with water either side of it, so everything that comes off
    -- the belt lands on that strip and every tile of it borders water.
    --
    -- None of it goes in, and that is the point. Hemmed in like this the engine lays its
    -- items at 0.27 and 0.73 of a tile and no nearer an edge, so nothing ever comes to rest
    -- over the brink. An item slides in when it is actually against the water, not when it
    -- is merely on a tile that touches it -- which at a third of a tile it was, and a belt
    -- on a causeway lost everything it shed.
    --
    -- Dropped separately rather than gathered, because what is being measured is where
    -- things land and gathering leaves only two places anything ever lands: one heap a lane,
    -- topped up in the same spot for ever.
    settings.global["belt_overflow_spill_stacks"] = { value = false }
    local belt = world.place("transport-belt", 0, 0, E)
    local water = {}
    for dx = -POOL, POOL do
      for dy = -POOL, POOL do
        if dy ~= 0 then
          water[#water + 1] = { name = "deepwater", position = world.at(dx, dy) }
        end
      end
    end
    world.surface().set_tiles(water)
    world.refresh()
    local put = 0
    for n = 1, world.FEED, 4 do
      after_ticks(n, function() put = put + world.fill({ belt }) end)
    end
    after_ticks(world.FEED + world.SETTLE, function()
      local left = world.on_belts({ belt }) + world.loose()
      assert.is_true(put > 0, "nothing got onto the belt at all")
      assert.is_true(world.loose() > 0, "nothing was left lying on the causeway at all")
      assert.are.equal(put, left,
        ("%d items went on and only %d are still here: something went in the water that "
          .. "was not against it"):format(put, left))
    end)
  end)

  it("stays put when it lands clear of the water", function()
    -- The same lake, and open ground between it and the belt. What lands in the middle of
    -- that ground is against nothing and stays where it fell.
    local belt = world.place("transport-belt", 0, 0, E)
    local water = {}
    for dx = 4, POOL do
      for dy = -POOL, POOL do
        water[#water + 1] = { name = "deepwater", position = world.at(dx, dy) }
      end
    end
    world.surface().set_tiles(water)
    world.refresh()
    local put = 0
    for n = 1, world.FEED, 4 do
      after_ticks(n, function() put = put + world.fill({ belt }) end)
    end
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "nothing was left on the open ground at all")
    end)
  end)
end)

describe("an overflow on an open shore", function()
  local POOL = 10

  after_each(function()
    settings.global["belt_overflow_spill_stacks"] = { value = false }
    local tiles = {}
    for dx = -POOL, POOL do
      for dy = -POOL, POOL do
        tiles[#tiles + 1] = { name = "grass-1", position = world.at(dx, dy) }
      end
    end
    world.surface().set_tiles(tiles)
    world.clear()
  end)

  it("slides in where the pile reaches the waterline", function()
    -- The other end of the causeway test. Given room, a spill packs its items in rows and
    -- the nearest of them come to rest 0.23 of a tile from the water, which is near enough
    -- to be against it. Hemmed in on a causeway the nearest it manages is 0.27, which is
    -- not. The whole of the difference between this test and that one is those four
    -- hundredths, and the threshold has to sit between them.
    settings.global["belt_overflow_spill_stacks"] = { value = false }
    local belt = world.place("transport-belt", 0, 0, E)
    local water = {}
    for dx = -POOL, POOL do
      for dy = 2, POOL do
        water[#water + 1] = { name = "deepwater", position = world.at(dx, dy) }
      end
    end
    world.surface().set_tiles(water)
    world.refresh()
    local put = 0
    for n = 1, 1500, 4 do
      after_ticks(n, function() put = put + world.fill({ belt }) end)
    end
    after_ticks(1560, function()
      local left = world.on_belts({ belt }) + world.loose()
      assert.is_true(put > 0, "nothing got onto the belt at all")
      assert.is_true(world.loose() > 0, "the whole pile went in, which is the other fault")
      assert.is_true(left < put,
        ("%d items went on and all %d are still here: the pile reached the water and "
          .. "nothing went in"):format(put, left))
    end)
  end)
end)
