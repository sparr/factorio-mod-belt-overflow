--- Building belts in a real game, and looking at what fell off them.
---
--- Items are put straight onto the transport lines rather than fed in by an inserter. An
--- inserter takes thousands of ticks to back a belt up, which is a long time to wait for a
--- test and a vague thing to assert about. A lane still only accepts one item at a time at
--- its back, so world.feed puts them on over and over while the fixture runs, which is as
--- close to a real source as these tests need.
local world = {}

--- Where fixtures are built. Far enough from the origin of the test save that nothing else
--- is standing there.
world.ORIGIN = { x = 100.5, y = 100.5 }

--- The mod polls rather than reacting, so a test has to let a poll happen. Its default is
--- twenty checks a second, so three ticks; this is comfortably more than one poll.
world.POLL = 20

--- How long to keep feeding a fixture before asking what fell off, and how long to leave
--- it afterwards.
---
--- A lane will only take one item at a time at its back: insert_at_back refuses until what
--- is already there has moved along. So a fixture is fed over and over, the way a real
--- source would feed it, rather than filled in one go -- one go puts a single item on each
--- lane and proves nothing.
world.FEED = 240
world.SETTLE = 90

--- How long to wait for the mod to read the map again of its own accord.
---
--- Some things that change the answer are never announced: a script that builds or
--- destroys a belt without raising anything, a wire connected, a condition set. The mod
--- walks the whole map in the background for those, and undertakes to get all the way round
--- within a minute however big the map is. A test that turns one of them off has to wait
--- that long, and nothing shorter is a promise the mod has made.
world.RESCAN = 60 * 60 + 120

---@return LuaSurface
function world.surface() return game.surfaces[1] end

---Somewhere else entirely, for the tests about telling one surface from another. Every
---planet and every space platform has its own tile at the same coordinates, and a belt on
---one has nothing to do with the belt on the other.
---@return LuaSurface
function world.elsewhere()
  local surface = game.surfaces["bo-elsewhere"] or game.create_surface("bo-elsewhere")
  surface.request_to_generate_chunks(world.ORIGIN, 3)
  surface.force_generate_chunk_requests()
  return surface
end

---Clear the ground so one test cannot see another's belts.
function world.clear()
  local surfaces = { world.surface() }
  if game.surfaces["bo-elsewhere"] then
    surfaces[#surfaces + 1] = game.surfaces["bo-elsewhere"]
  end
  for _, surface in pairs(surfaces) do
    for _, thing in pairs(surface.find_entities_filtered{
        position = world.ORIGIN, radius = 40 }) do
      if thing.valid and thing.type ~= "character" then thing.destroy() end
    end
  end
  -- and tell the mod, so its caches do not keep pointing at what has gone
  remote.call("belt-overflow", "refreshData")
end

---Absolute position from an offset in tiles.
---@param dx number
---@param dy number
---@return {x: number, y: number}
function world.at(dx, dy)
  return { x = world.ORIGIN.x + dx, y = world.ORIGIN.y + dy }
end

---Put a belt-like entity down.
---
---raise_built matters: the mod learns which belts might be terminal from build events, and
---an entity made by a script raises none of them by default.
---@param name string
---@param dx number
---@param dy number
---@param direction defines.direction
---@param extra table? anything else create_entity should be told, such as type
---@return LuaEntity
function world.place(name, dx, dy, direction, extra)
  local args = {
    name = name,
    position = world.at(dx, dy),
    direction = direction,
    force = "player",
    raise_built = true,
  }
  local surface = world.surface()
  for key, value in pairs(extra or {}) do
    if key == "surface" then surface = value else args[key] = value end
  end
  local entity = surface.create_entity(args)
  assert.is_not_nil(entity, ("could not place a %s at %d,%d"):format(name, dx, dy))
  return entity
end

---Put a chest down, for the loaders to load.
---@param dx number
---@param dy number
---@param full boolean? fill it to the brim, so nothing more will go in
---@return LuaEntity
function world.chest(dx, dy, full)
  local chest = world.place("steel-chest", dx, dy, defines.direction.north)
  if full then
    local inventory = chest.get_inventory(defines.inventory.chest)
    for slot = 1, #inventory do
      inventory[slot].set_stack{ name = "iron-plate", count = 100 }
    end
  end
  return chest
end

---Put a loader down, with the belt end pointing whichever way `direction` says.
---
---The long loaders are two tiles end to end, so their centre falls on a tile boundary
---rather than in a tile; dx and dy still name the tile the structure sits in, and the belt
---half is the next tile along.
---@param name string
---@param dx number
---@param dy number
---@param direction defines.direction
---@param loader_type "input"|"output"
---@return LuaEntity
function world.loader(name, dx, dy, direction, loader_type)
  local long = name ~= "loader-1x1"
  local ax, ay = dx, dy
  if long then
    local away = { [defines.direction.north] = { 0, -0.5 }, [defines.direction.south] = { 0, 0.5 },
                   [defines.direction.east] = { 0.5, 0 }, [defines.direction.west] = { -0.5, 0 } }
    ax, ay = dx + away[direction][1], dy + away[direction][2]
  end
  return world.place(name, ax, ay, direction, { type = loader_type })
end

---Put down an inserter that needs no power, taking from one spot and putting to another.
---
---An inserter takes from the tile it faces and puts to the tile behind it, which is the
---opposite of what the word "facing" suggests and has caught this project out twice.
---@param dx number the inserter's own tile
---@param dy number
---@param direction defines.direction which way it hands things on
---@return LuaEntity
function world.inserter(dx, dy, direction)
  return world.place("bo-test-inserter", dx, dy, direction)
end

---The one player the headless save has.
---@return LuaPlayer
function world.player()
  local player = game.players[1]
  assert.is_not_nil(player, "the test save has no player to build with")
  return player
end

---Put the player next to the fixture, so that what they build is within reach.
---
---Where they were is remembered the first time, and world.sit_down puts them back, since a
---character left standing in the middle of the arena blocks the next test's belts.
---@param dx number
---@param dy number
function world.stand_at(dx, dy)
  local player = world.player()
  world.home = world.home or (player.character and player.character.position)
  player.teleport(world.at(dx, dy))
end

---Put the player back where they started.
function world.sit_down()
  local player = game.players[1]
  if player and player.controller_type == defines.controllers.editor then
    player.toggle_map_editor()
  end
  if player and world.home then player.teleport(world.home) end
  if player and player.cursor_stack and player.cursor_stack.valid_for_read then
    player.cursor_stack.clear()
  end
end

---Put something in the player's hand, and enough of it in their pockets to build with.
---@param name string
---@param count integer?
function world.hold(name, count)
  local player = world.player()
  count = count or 20
  player.insert{ name = name, count = count }
  player.cursor_stack.set_stack{ name = name, count = count }
end

---Take a blueprint of whatever is standing in the arena, and leave it in the player's hand.
---
---A real blueprint rather than a hand rolled list of ghosts: what the mod hears when one is
---stamped down depends on the game's own building, not on what a test asks for.
---@param radius number?
function world.blueprint_arena(radius)
  radius = radius or 20
  local player = world.player()
  player.cursor_stack.set_stack{ name = "blueprint" }
  player.cursor_stack.create_blueprint{
    surface = world.surface(),
    force = player.force,
    area = {
      { world.ORIGIN.x - radius, world.ORIGIN.y - radius },
      { world.ORIGIN.x + radius, world.ORIGIN.y + radius },
    },
    include_entities = true,
  }
  assert.is_true(player.cursor_stack.is_blueprint_setup(),
    "nothing went into the blueprint")
end

---Stamp whatever is in the player's hand down at this spot.
---@param dx number
---@param dy number
function world.build_held(dx, dy)
  world.player().build_from_cursor{ position = world.at(dx, dy) }
end

---Tell the mod to look at the world again, for entities it did not see being built.
function world.refresh()
  remote.call("belt-overflow", "refreshData")
end

---Fill every lane of these entities as full as they will go.
---@param entities LuaEntity[]
---@param item string?
---@return integer how many items went on
function world.fill(entities, item)
  item = item or "iron-plate"
  local put = 0
  for _, entity in pairs(entities) do
    local lines = entity.type == "splitter" and 8
      or entity.type == "underground-belt" and 4
      or 2
    for line = 1, lines do
      local tl = entity.get_transport_line(line)
      -- until it refuses, which is what full means
      for _ = 1, 16 do
        if not tl.insert_at_back{ name = item, count = 1 } then break end
        put = put + 1
      end
    end
  end
  return put
end

---Keep putting items on these entities for a while, as a chest and inserter would.
---
---Scheduled rather than looped: filling in a single tick cannot saturate a belt, because
---a lane takes one item at a time and needs the intervening ticks to carry it away.
---@param entities LuaEntity[]
---@param item string?
function world.feed(entities, item)
  for n = 1, world.FEED, 4 do
    after_ticks(n, function() world.fill(entities, item) end)
  end
end

---Every belt-like thing standing in the arena, however it got there.
---@return LuaEntity[]
function world.belts()
  return world.surface().find_entities_filtered{
    position = world.ORIGIN, radius = 40,
    type = { "transport-belt", "underground-belt", "splitter", "linked-belt" } }
end

---Keep putting items on one lane of one entity, the way a belt that only ever carries
---things on one side of itself does.
---@param entity LuaEntity
---@param line integer
---@param item string?
function world.feed_line(entity, line, item)
  for n = 1, world.FEED, 4 do
    after_ticks(n, function()
      entity.get_transport_line(line).insert_at_back{ name = item or "iron-plate", count = 1 }
    end)
  end
end

---Let belts carry stacked items, the way the research does.
---
---Set on the force rather than researched, since what matters here is how many items ride
---in one stack and not how a factory came by that.
---@param bonus integer how many extra items ride in a stack, so 3 makes stacks of four
function world.stacking(bonus)
  game.forces.player.belt_stack_size_bonus = bonus
end

---Keep putting stacks of items on these entities, rather than loose ones.
---@param entities LuaEntity[]
---@param size integer how many items ride in one stack
---@param item string?
function world.feed_stacks(entities, size, item)
  for n = 1, world.FEED, 4 do
    after_ticks(n, function()
      for _, entity in pairs(entities) do
        if entity.valid then
          local lines = entity.type == "splitter" and 8
            or entity.type == "underground-belt" and 4 or 2
          for line = 1, lines do
            entity.get_transport_line(line).insert_at_back(
              { name = item or "iron-plate", count = size }, size)
          end
        end
      end
    end)
  end
end

---Everything lying on the ground around the fixture.
---@param item string?
---@return integer
function world.loose(item)
  local total = 0
  for _, thing in pairs(world.surface().find_entities_filtered{
      type = "item-entity", position = world.ORIGIN, radius = 40 }) do
    if thing.valid and thing.stack.valid_for_read
        and (not item or thing.stack.name == item) then
      total = total + thing.stack.count
    end
  end
  return total
end

---Everything lying on the ground near one spot, rather than anywhere in the fixture.
---@param dx number
---@param dy number
---@param radius number
---@return integer
function world.loose_near(dx, dy, radius)
  local total = 0
  for _, thing in pairs(world.surface().find_entities_filtered{
      type = "item-entity", position = world.at(dx, dy), radius = radius }) do
    if thing.valid and thing.stack.valid_for_read then
      total = total + thing.stack.count
    end
  end
  return total
end

---Every mark the mod has drawn, and where each one sits.
---
---Asked of the engine rather than found by searching the map: a mark is a drawing, not an
---entity, so there is nothing on the map to find. Each is drawn over the belt it belongs
---to, so where it is is where that belt is.
---@return { object: LuaRenderObject, position: MapPosition }[]
function world.indicator_marks()
  local marks = {}
  for _, object in pairs(rendering.get_all_objects("belt-overflow")) do
    if object.valid then
      local target = object.target
      local belt = target and target.entity
      if belt and belt.valid then
        marks[#marks + 1] = { object = object, position = belt.position }
      end
    end
  end
  return marks
end

---How many overflow indicators are drawn near one spot.
---@param dx number
---@param dy number
---@param radius number
---@return integer
function world.indicators_near(dx, dy, radius)
  local spot = world.at(dx, dy)
  local near = 0
  for _, mark in pairs(world.indicator_marks()) do
    local ex, ey = mark.position.x - spot.x, mark.position.y - spot.y
    if (ex * ex) + (ey * ey) <= radius * radius then near = near + 1 end
  end
  return near
end

---Everything still riding on the given entities.
---@param entities LuaEntity[]
---@return integer
function world.on_belts(entities)
  local total = 0
  for _, entity in pairs(entities) do
    if entity.valid then
      local lines = entity.type == "splitter" and 8
        or entity.type == "underground-belt" and 4
        or 2
      for line = 1, lines do total = total + entity.get_transport_line(line).get_item_count() end
    end
  end
  return total
end

---How many overflow indicators are drawn.
---@return integer
function world.indicators()
  return #world.indicator_marks()
end

return world
