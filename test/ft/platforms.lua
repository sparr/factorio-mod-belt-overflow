--- Belts on a space platform.
---
--- A platform is not a planet. Its floor is foundation with nothing at all beyond the edge,
--- and an overflow aimed past that edge is thrown clear and drifts away rather than being
--- put down, the same as anything an inserter drops over the side. None of this exists
--- without Space Age, so every test here stands aside when it is not loaded, and the suite
--- has to be run with it on for any of them to mean anything.
local world = require("test.ft.world")

local E = defines.direction.east
local W = defines.direction.west

local SPACE_AGE = script.active_mods["space-age"] ~= nil

---Make a platform with a patch of floor on it, and hand back its surface.
---
---Built rather than wished into being: a platform starts as a hub on a scrap of foundation,
---and the floor these tests stand on has to be laid.
---@param radius integer how many tiles of floor either side of the middle
---@return LuaSurface
---@return LuaSpacePlatform
local function platform_with_floor(radius)
  local force = game.forces.player
  force.unlock_space_platforms()
  local existing = game.surfaces["bo-platform"]
  if existing and existing.platform then
    return existing, existing.platform
  end
  local platform = force.create_space_platform{
    name = "bo-platform", planet = "nauvis",
    starter_pack = "space-platform-starter-pack" }
  assert.is_not_nil(platform, "no platform was made")
  platform.apply_starter_pack()
  local surface = platform.surface
  assert.is_not_nil(surface, "the platform has no surface yet")
  local tiles = {}
  for x = -radius, radius do
    for y = -radius, radius do
      tiles[#tiles + 1] = { name = "space-platform-foundation", position = { x, y } }
    end
  end
  surface.set_tiles(tiles)
  return surface, platform
end

if not SPACE_AGE then
  describe("belts on a space platform", function()
    it("needs Space Age, which is not loaded", function() end)
  end)
  return
end

local surface, platform

before_each(function()
  surface, platform = platform_with_floor(12)
  for _, thing in pairs(surface.find_entities_filtered{
      position = { 0, 0 }, radius = 30, type = { "transport-belt", "underground-belt",
      "splitter", "linked-belt", "item-entity" } }) do
    if thing.valid then thing.destroy() end
  end
  platform.clear_ejected_items()
  remote.call("belt-overflow", "refreshData")
end)

describe("a belt the platform builds for itself", function()
  -- on_space_platform_built_entity is the event a platform raises for what it builds, and it
  -- is raised by nobody else. The question is whether the created_effect on the prototype
  -- hears the same thing, which is what decides whether that handler is still earning its
  -- place.
  --
  -- Counted in ticks, and it has to be: the arena is small enough that the background
  -- reading of the map finds a new belt within a few ticks by itself, so a test that simply
  -- waits passes with the whole feature ripped out. What is measured is the gap between the
  -- tick the belt first exists and the tick it is first watched.
  it("is heard the tick after it appears, not whenever the map is read again", function()
    local hub = platform.hub
    assert.is_not_nil(hub, "the platform has no hub")
    local inventory = hub.get_inventory(defines.inventory.hub_main)
    assert.is_not_nil(inventory, "the hub has no inventory to build from")
    inventory.insert{ name = "transport-belt", count = 10 }
    inventory.insert{ name = "construction-robot", count = 5 }

    local where = { 4.5, 4.5 }
    surface.create_entity{ name = "entity-ghost", inner_name = "transport-belt",
      position = where, direction = E, force = "player" }

    local built_on, watched_on
    for n = 5, 600 do
      after_ticks(n, function()
        local made = surface.find_entity("transport-belt", where)
        if made == nil then return end
        built_on = built_on or n
        if watched_on == nil and storage.terminal_belts[made.unit_number] ~= nil then
          watched_on = n
        end
      end)
    end

    after_ticks(601, function()
      assert.is_not_nil(built_on,
        "the platform never built the ghost, so this proves nothing about hearing it")
      assert.is_not_nil(watched_on, "the belt the platform built was never watched at all")
      assert.is_true(watched_on - built_on <= 2,
        ("the belt appeared on tick %d and was not watched until %d, %d ticks later: that "
          .. "is the background reading finding it rather than anything hearing it built")
          :format(built_on, watched_on, watched_on - built_on))
    end)
  end)
end)

---Put a belt on the platform, told to the mod the way a built one would be.
---@param x number
---@param y number
---@param direction defines.direction
---@return LuaEntity
local function belt(x, y, direction)
  local made = surface.create_entity{ name = "transport-belt", position = { x + 0.5, y + 0.5 },
    direction = direction, force = "player", raise_built = true }
  assert.is_not_nil(made, ("no belt at %d,%d"):format(x, y))
  return made
end

local function feed(entities)
  for n = 1, world.FEED, 4 do
    after_ticks(n, function()
      for _, entity in pairs(entities) do
        if entity.valid then
          for line = 1, 2 do
            entity.get_transport_line(line).insert_at_back{ name = "iron-plate", count = 1 }
          end
        end
      end
    end)
  end
end

local function loose_on_platform()
  local total = 0
  for _, thing in pairs(surface.find_entities_filtered{
      type = "item-entity", position = { 0, 0 }, radius = 30 }) do
    if thing.valid and thing.stack.valid_for_read then total = total + thing.stack.count end
  end
  return total
end

describe("belts on a space platform", function()
  it("overflows onto the floor at a dead end in the middle", function()
    -- nothing special about this one: solid foundation all round, so it should behave
    -- exactly as a belt on a planet does
    local dead_end = belt(0, 0, E)
    remote.call("belt-overflow", "refreshData")
    feed({ dead_end })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(loose_on_platform() > 0,
        "a dead end in the middle of a platform never overflowed")
    end)
  end)

  it("throws what comes off the edge clear, rather than putting it down", function()
    -- the belt runs off the last tile of floor, so what leaves it has nowhere to land
    local edge = belt(12, 0, E)
    remote.call("belt-overflow", "refreshData")
    feed({ edge })
    after_ticks(world.FEED + world.SETTLE, function()
      local overboard = #platform.ejected_items
      assert.is_true(overboard > 0,
        ("nothing went over the side; %d items are lying on the floor instead")
          :format(loose_on_platform()))
    end)
  end)

    -- Off until the game will say what a spill put on a belt.
    --
    -- An empty answer from spill_item_stack means either that a belt took the item or
    -- that nowhere would have it, and the mod now assumes the first, because assuming
    -- the second and putting the item back makes an item that never existed whenever a
    -- belt in fact has it. On a platform there is frequently nowhere, so the mod now supposes a
    -- belt has taken it and the throwing over the side never happens. It used to throw a
    -- second copy into space whenever a belt really had taken it, which is why the guess
    -- was changed rather than the throwing kept.
    --
    -- Asked for at https://forums.factorio.com/viewtopic.php?t=136097. When it lands,
    -- turn this back on.
  it.skip("throws it over the side when there is no floor left to put it on", function()
    -- A platform's floor runs out, and what is left of it here is taken up. On a planet
    -- spilling would keep looking outward until it found bare ground; there is no bare
    -- ground to find on a platform, so an overflow that cannot be put down has to go over
    -- the side rather than back onto a belt that is already stuck.
    local floor = {}
    for x = -1, 1 do
      floor[#floor + 1] = { name = "space-platform-foundation", position = { x, 0 } }
    end
    -- everything else goes back to nothing, so the strip is all the floor there is
    local void = {}
    for x = -14, 14 do
      for y = -14, 14 do
        if not (y == 0 and x >= -1 and x <= 1) then
          void[#void + 1] = { name = "empty-space", position = { x, y } }
        end
      end
    end
    surface.set_tiles(void)
    surface.set_tiles(floor)
    -- the two tiles either side of the belt are taken, so nothing can be put down at all
    for _, x in ipairs({ -1, 1 }) do
      surface.create_entity{ name = "steel-chest", position = { x + 0.5, 0.5 },
        force = "player" }
    end
    local stuck = belt(0, 0, E)
    remote.call("belt-overflow", "refreshData")
    feed({ stuck })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.are.equal(0, loose_on_platform(),
        "something was put down on a platform with no floor to spare")
      assert.is_true(#platform.ejected_items > 0,
        "a belt with nowhere to put its overflow kept it instead of throwing it clear")
    end)
  end)

    -- Off until the game will say what a spill put on a belt.
    --
    -- An empty answer from spill_item_stack means either that a belt took the item or
    -- that nowhere would have it, and the mod now assumes the first, because assuming
    -- the second and putting the item back makes an item that never existed whenever a
    -- belt in fact has it. A floor that will take no more is the same case: nothing goes over the
    -- side any more, and the belt keeps what it cannot shed.
    --
    -- Asked for at https://forums.factorio.com/viewtopic.php?t=136097. When it lands,
    -- turn this back on.
  it.skip("goes over the side once its own spill has filled the floor around it", function()
    -- Ground is not endless, but it takes a great deal: a tile holds about a stack and a
    -- quarter, and a belt spends thousands of ticks filling the floor beside it before that
    -- floor will take no more. What happens then is the question, and it used to be that
    -- the game put the item back on the belt, the mod counted that as having dealt with it,
    -- and the belt stayed full for good. Two tiles of floor rather than a yard of it, so
    -- that the answer arrives while a test is still watching.
    local floor = {
      { name = "space-platform-foundation", position = { 0, 0 } },
      { name = "space-platform-foundation", position = { 1, 0 } },
    }
    local void = {}
    for x = -14, 14 do
      for y = -14, 14 do
        if not (y == 0 and (x == 0 or x == 1)) then
          void[#void + 1] = { name = "empty-space", position = { x, y } }
        end
      end
    end
    surface.set_tiles(void)
    surface.set_tiles(floor)

    local buried = belt(0, 0, E)
    remote.call("belt-overflow", "refreshData")
    for n = 1, 1800, 2 do
      after_ticks(n, function()
        if buried.valid then
          for line = 1, 2 do
            buried.get_transport_line(line).insert_at_back{ name = "iron-plate", count = 1 }
          end
        end
      end)
    end
    after_ticks(1900, function()
      local still_on = buried.get_transport_line(1).get_item_count()
        + buried.get_transport_line(2).get_item_count()
      assert.is_true(#platform.ejected_items > 0,
        ("the floor would take no more and nothing went over the side; %d items are on "
          .. "the ground and %d on the belt"):format(loose_on_platform(), still_on))
      -- and it is still moving: a jammed belt sits at four to the lane
      assert.is_true(still_on < 8,
        ("the belt is carrying %d and has stopped draining"):format(still_on))
    end)
  end)

  it("does not lose what it throws, nor keep it on the belt", function()
    local edge = belt(12, 0, W)
    remote.call("belt-overflow", "refreshData")
    feed({ edge })
    after_ticks(world.FEED + world.SETTLE, function()
      -- facing west it runs inward, so this one is an ordinary dead end on the floor
      assert.is_true(loose_on_platform() > 0,
        "a belt facing inward from the edge did not overflow onto the floor")
    end)
  end)
end)
