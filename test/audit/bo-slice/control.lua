--- Cut a small save out of a large one.
---
--- A megabase takes minutes to load and minutes more to run a round of the audit, which is
--- a poor loop to chase one belt in. This keeps the chunks around a spot and deletes every
--- other chunk on every surface, then saves what is left. The belts that were full stay
--- full -- nothing is feeding them any more, but a belt the mod is failing to empty is not
--- waiting on anything being fed to it -- and the mod's own notes about them survive in the
--- save with everything else, which is the point: the state being chased comes with it.
---
--- Written next to this file by slice.sh, and absent when this mod is only here to make
--- up the numbers. Both runners carry both mods so that the set of mods does not change
--- between cutting a slice and auditing it: it changing is a configuration change, and this
--- mod answers one of those by reading the whole map again from scratch, which throws away
--- every note it had made about the belts the slice was cut to preserve.
local ok_where, where = pcall(require, "where")
if not ok_where or type(where) ~= "table" then return end

--- How many chunks to throw away in a tick. All of them, which makes the game sit still for
--- a minute or so and look hung, and is worth it.
---
--- Spreading the work over ticks means the game runs for that many ticks, and the mod under
--- test runs with it -- and a belt stuck in the state a slice is being cut to capture is
--- exactly the sort of thing it may sort out in the seventy-odd ticks that took. The first
--- slice cut that way came out with nothing wrong in it. Game time is what has to be kept
--- short here, not wall clock.
local PER_TICK = 1000000

local function say(line)
  log(line)
  helpers.write_file("bo-slice.txt", line .. "\n", true)
end

local function plan()
  local doomed, kept = {}, 0
  local middle = { x = math.floor(where.x / 32), y = math.floor(where.y / 32) }
  for _, surface in pairs(game.surfaces) do
    local ours = surface.name == where.surface
    for chunk in surface.get_chunks() do
      local near = ours
        and math.abs(chunk.x - middle.x) <= where.chunks
        and math.abs(chunk.y - middle.y) <= where.chunks
      if near then
        kept = kept + 1
      else
        doomed[#doomed + 1] = { surface = surface, x = chunk.x, y = chunk.y }
      end
    end
  end
  say(("slice: keeping %d chunks around %s %d,%d, throwing away %d"):format(
    kept, where.surface, where.x, where.y, #doomed))
  return doomed
end

-- A hosted game with nobody on it pauses itself, and a paused game never ticks, so this
-- mod never runs and the whole thing sits there looking busy. auto_pause in the server
-- settings is meant to cover it and did not on one run, so this says so again from inside.
-- Both of these fire when the mod set changes, which cutting a slice always does.
local function unpause() game.tick_paused = false end
script.on_init(unpause)
script.on_configuration_changed(unpause)

--- Put the pressure back that cutting the slice took away.
---
--- The belts this is cut around are only interesting while something keeps feeding them.
--- A slice severs whatever was doing that, so the belt drains, stops being a full end, and
--- audits clean -- which is what two slices of a save with forty-six stuck dead ends in it
--- did. So every belt left with nothing feeding it gets an infinity chest and a loader,
--- which need no power and never run out, and the line is under pressure again.
---
--- What each chest holds is read off the belt it feeds, so the slice carries on carrying
--- what it was carrying. A belt with nothing on it to read gets iron plates, which is a
--- guess, but a belt with nothing on it was not the one being chased.
---@param surface LuaSurface
---@param area BoundingBox
---@return integer
local function feed_the_edges(surface, area)
  local BEHIND = {
    [defines.direction.north] = { 0, 1 },
    [defines.direction.east] = { -1, 0 },
    [defines.direction.south] = { 0, -1 },
    [defines.direction.west] = { 1, 0 },
  }
  local placed = 0
  for _, belt in pairs(surface.find_entities_filtered{ area = area,
      type = { "transport-belt", "underground-belt", "splitter", "linked-belt" } }) do
    local step = BEHIND[belt.direction]
    local fed = #((belt.belt_neighbours or {}).inputs or {}) > 0
    -- an underground exit is fed by its own far half, and a loader already feeds whatever
    -- it points at, so neither wants another feeder
    if belt.type == "underground-belt" and belt.belt_to_ground_type == "output" then
      fed = fed or belt.underground_belt_neighbour ~= nil
    end
    if belt.valid and step and not fed and belt.type ~= "linked-belt" then
      local what
      local lines = belt.type == "splitter" and 8
        or belt.type == "underground-belt" and 4 or 2
      for line = 1, lines do
        local contents = belt.get_transport_line(line).get_contents()
        for _, stack in pairs(contents) do what = what or stack.name end
      end
      local at = belt.position
      local mouth = { at.x + step[1], at.y + step[2] }
      local behind = { at.x + step[1] * 2, at.y + step[2] * 2 }
      -- Only where both tiles are already clear. Clearing them instead was the first
      -- try and it destroyed the belt being fed: the tile behind a two-tile entity is
      -- the entity, and a destroyed belt goes on being iterated over.
      local clear = true
      for _, spot in ipairs({ mouth, behind }) do
        for _, in_the_way in pairs(surface.find_entities_filtered{ position = spot,
            radius = 0.45 }) do
          if in_the_way.valid and in_the_way.type == "item-entity" then
            in_the_way.destroy()
          elseif in_the_way.valid and in_the_way.type ~= "character" then
            clear = false
          end
        end
      end
      local loader = clear and surface.create_entity{ name = "loader-1x1", position = mouth,
        direction = belt.direction, force = belt.force, type = "output" }
      local chest = loader and surface.create_entity{ name = "infinity-chest",
        position = behind, force = belt.force }
      if loader and chest then
        chest.infinity_container_filters = {
          { index = 1, name = what or "iron-plate", count = 100, mode = "exactly" } }
        placed = placed + 1
      else
        if loader then loader.destroy() end
        if chest then chest.destroy() end
      end
    end
  end
  return placed
end

script.on_event(defines.events.on_tick, function(event)
  if storage.doomed == nil then
    if event.tick < 2 then return end
    -- said before any of the work, so that a run which is not ticking can be told from one
    -- that is merely slow
    -- counted with a loop: game.surfaces is a custom table, which is userdata, and
    -- table_size refuses it
    local surfaces = 0
    for _ in pairs(game.surfaces) do surfaces = surfaces + 1 end
    say(("slice: ticking, about to look at every chunk on %d surfaces"):format(surfaces))
    storage.doomed = plan()
    storage.at = 1
    return
  end
  if storage.at <= #storage.doomed then
    local last = math.min(storage.at + PER_TICK - 1, #storage.doomed)
    for i = storage.at, last do
      local one = storage.doomed[i]
      if one.surface.valid then one.surface.delete_chunk({ one.x, one.y }) end
    end
    storage.at = last + 1
    if storage.at % 30000 < PER_TICK then
      say(("slice: %d of %d thrown away"):format(storage.at, #storage.doomed))
    end
    return
  end
  if not storage.fed then
    storage.fed = true
    if where.feed ~= false then
      local kept = {
        { (math.floor(where.x / 32) - where.chunks) * 32,
          (math.floor(where.y / 32) - where.chunks) * 32 },
        { (math.floor(where.x / 32) + where.chunks + 1) * 32,
          (math.floor(where.y / 32) + where.chunks + 1) * 32 },
      }
      local surface = game.surfaces[where.surface]
      say(("slice: put %d chests and loaders where the feed was cut"):format(
        surface and feed_the_edges(surface, kept) or 0))
    end
    return
  end

  if not storage.looked then
    storage.looked = true
    -- What the belts around the spot look like at the moment of the cut, so that a slice
    -- which audits clean can be told from a state that was never there to capture.
    local surface = game.surfaces[where.surface]
    for _, belt in pairs(surface and surface.find_entities_filtered{
        position = { where.x, where.y }, radius = 8,
        type = { "transport-belt", "underground-belt", "splitter" } } or {}) do
      local lanes, total = {}, 0
      local n = belt.type == "splitter" and 8 or belt.type == "underground-belt" and 4 or 2
      for line = 1, n do
        local c = belt.get_transport_line(line).get_item_count()
        total = total + c
        lanes[#lanes + 1] = ("%d:%d"):format(line, c)
      end
      local outs = #((belt.belt_neighbours or {}).outputs or {})
      local known = remote.interfaces["belt-overflow"]
        and remote.interfaces["belt-overflow"].watching
        and remote.call("belt-overflow", "watching", belt.unit_number)
      if total > 0 or outs == 0 then
        say(("slice: at cut, %s %.1f,%.1f [%s] outputs=%d watched=%s"):format(
          belt.name, belt.position.x, belt.position.y, table.concat(lanes, " "), outs,
          tostring(known)))
      end
    end
    return
  end

  if not storage.saved then
    storage.saved = true
    -- Saving at all wants a game that is being hosted. A --benchmark run writes nothing
    -- whichever of these is called -- server_save and auto_save both return quietly and
    -- leave the saves directory empty -- so slice.sh starts a server instead.
    say("slice: saving " .. where.save)
    game.server_save(where.save)
    say("SLICE COMPLETE")
  end
end)
