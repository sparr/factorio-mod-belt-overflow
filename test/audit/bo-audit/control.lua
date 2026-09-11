--- Does every full end of a transport line overflow, in a real save?
---
--- The mod is asked nothing. Where a line ends comes from the engine: belt_neighbours
--- lists what a belt feeds, and the underground and linked partners are asked about
--- separately because that list leaves them out on purpose. Whether a belt is full uses
--- the mod's own lane thresholds, so "full" means what it means to the mod. Whether it is
--- overflowing is read off the ground at the exact spot the mod would spill onto, which
--- this file works out for itself from the belt's direction and lane.
---
--- Three rounds, because the first one on its own barely tests anything: in a working
--- factory almost every line end is being emptied by an inserter, so it never fills up.
---
---   1. as loaded
---   2. with every inserter switched off
---   3. with every loader switched off as well
---
--- The ground is swept clean at the moment of each change, and everything that lands
--- after it counts. Sweeping later would throw away the evidence: a line backs up, spills
--- while it does so, and then sits there full with nothing more coming, and a sweep after
--- that leaves a belt that looks stuck and innocent when it has been spilling all along.
--- The factory is then left to back up, and the front item on every full lane is noted
--- shortly before the reckoning, so that what has moved lately can be told from what has
--- not.
---
--- With the inserters and loaders stopped, the mod is the only thing that can take an item
--- off the end of a line, so a full end with nothing spilled beside it is a miss rather
--- than something else's doing. Mining drills keep feeding the belts throughout, which is
--- what keeps the lines under pressure.

--- Ticks to let the factory reach a steady state after each change. Everything spilled
--- over this whole stretch is what a belt is judged on.
local SETTLE = 600
--- Ticks between noting where the front item on each lane sits and looking again, which is
--- how a belt that is still being emptied is told from one that is not.
local WINDOW = 60

local ROUNDS = {
  { name = "as loaded" },
  { name = "with the inserters switched off", stop = { "inserter" } },
  { name = "with the loaders switched off too", stop = { "loader", "loader-1x1" } },
}

--- How many belts a save has to have before it is worth auditing rather than seeding.
local WORTH_AUDITING = 20

local BELT_TYPES = {
  "transport-belt", "underground-belt", "splitter", "linked-belt", "loader", "loader-1x1",
}

-- how many transport lines each kind of thing has
local LINES = {
  ["transport-belt"] = 2,
  ["underground-belt"] = 4,
  ["linked-belt"] = 2,
  ["splitter"] = 8,
  ["loader"] = 2,
  ["loader-1x1"] = 2,
}

-- the mod's own thresholds, so that "full" here means what it means to the mod
local CAPS = {
  ["transport-belt"] = { straight = { 4, 4 }, right = { 5, 2 }, left = { 2, 5 } },
  ["underground-belt"] = { 2, 2, 4, 4 },
  ["linked-belt"] = { 2, 2 },
  ["splitter"] = { nil, nil, nil, nil, 2, 2, 2, 2 },
}

local function caps_for(entity)
  if entity.type == "transport-belt" then
    return CAPS["transport-belt"][entity.belt_shape] or CAPS["transport-belt"].straight
  end
  return CAPS[entity.type]
end

---Whether anything at all is waiting to take items off this entity.
---@param entity LuaEntity
---@return boolean
local function is_end_of_line(entity)
  local kind = entity.type
  if kind == "underground-belt" and entity.belt_to_ground_type == "input" then
    return entity.underground_belt_neighbour == nil
  end
  if kind == "linked-belt" and entity.linked_belt_type == "input" then
    return entity.linked_belt_neighbour == nil
  end
  if (kind == "loader" or kind == "loader-1x1") and entity.loader_type == "input" then
    return entity.loader_container == nil
  end
  local neighbours = entity.belt_neighbours
  return #((neighbours and neighbours.outputs) or {}) == 0
end

---Every belt-like entity on the map, once each.
---@param fn fun(entity: LuaEntity, surface: LuaSurface)
local function each_belt(fn)
  for _, surface in pairs(game.surfaces) do
    for chunk in surface.get_chunks() do
      for _, entity in pairs(surface.find_entities_filtered{
          area = chunk.area, type = BELT_TYPES }) do
        -- a chunk search returns anything overlapping the chunk, so only take each
        -- entity in the chunk its own position falls in
        if math.floor(entity.position.x / 32) == chunk.x
            and math.floor(entity.position.y / 32) == chunk.y then
          fn(entity, surface)
        end
      end
    end
  end
end

---@param entity LuaEntity
---@return boolean full
---@return table<integer, integer> counts
local function full_lanes(entity)
  local caps = caps_for(entity)
  local full, counts = false, {}
  for line = 1, LINES[entity.type] or 2 do
    local ok, tl = pcall(entity.get_transport_line, line)
    if ok and tl then
      local count = tl.get_item_count()
      counts[line] = count
      local cap = caps and caps[line]
      if cap and count >= cap then full = true end
    end
  end
  return full, counts
end

---Where the front item on each line is sitting, so the same look a moment later says
---whether anything moved.
local function remember_heads(entity, into)
  for line = 1, LINES[entity.type] or 2 do
    local ok, tl = pcall(entity.get_transport_line, line)
    if ok and tl and tl.get_item_count() > 0 then
      local detailed = tl.get_detailed_contents()
      if detailed[1] then into[entity.unit_number * 8 + line] = detailed[1].position end
    end
  end
end

---Whether any line that had a front item has shifted it.
local function anything_moved(entity, before)
  for line = 1, LINES[entity.type] or 2 do
    local was = before[entity.unit_number * 8 + line]
    if was then
      local ok, tl = pcall(entity.get_transport_line, line)
      if ok and tl then
        local detailed = tl.get_detailed_contents()
        if not detailed[1] or math.abs(detailed[1].position - was) > 0.001 then
          return true
        end
      end
    end
  end
  return false
end

---The spot the mod would put an overflowing item, worked out the way the mod works it out:
---about a tile past the end of the belt, a little to one side depending on the lane.
---@param entity LuaEntity
---@param line integer
---@return MapPosition
local function spill_spot(entity, line)
  local dx, dy = 0, 0
  local kind = entity.type
  if (kind == "underground-belt" and entity.belt_to_ground_type == "input")
      or (kind == "linked-belt" and entity.linked_belt_type == "input") then
    dy = dy + 0.25
    dx = dx + ((line % 2) == 0 and 0.65 or -0.65)
  else
    dy = dy - 1.05
    if kind == "splitter" then
      dx = dx + ((line == 5 or line == 6) and -0.5 or 0.5)
    end
    dx = dx + ((line % 2) == 0 and 0.23 or -0.23)
  end
  local d = entity.direction
  local rx, ry
  if d == defines.direction.north then rx, ry = dx, dy
  elseif d == defines.direction.east then rx, ry = -dy, dx
  elseif d == defines.direction.south then rx, ry = -dx, -dy
  else rx, ry = dy, -dx end
  return { x = entity.position.x + rx, y = entity.position.y + ry }
end

---Is anything lying where this belt would spill it? The ground was swept clean when this
---round began, so whatever is there was spilled since, however early in the round that
---was. Asked per lane rather than in a circle round the belt, which would pick up a
---neighbour's overflow.
---Could anything be put down where this belt would spill it? A belt at the spot takes the
---item and carries it off, leaving nothing on the ground to find; and at the edge of a
---space platform, or in a factory where every tile within reach is taken up, nothing will
---take it at all, which the mod answers by leaving the item on the belt.
---
---Asked by trying it and clearing up afterwards, since nothing else gives a straight
---answer.
---@param entity LuaEntity
---@param surface LuaSurface
---@param counts table
---@return string? why nil if something could be put down there
---@return MapPosition? landed where a trial item ended up, which can be some way from the
---spot it was aimed at when that spot is water or is taken up
local function nothing_would_take_it(entity, surface, counts)
  for line, count in pairs(counts) do
    if count > 0 then
      local spot = spill_spot(entity, line)
      if surface.find_entities_filtered{ position = spot, radius = 0.4, limit = 1,
          type = { "transport-belt", "underground-belt", "splitter", "linked-belt" } }[1] then
        return "a belt at the spot carries it away"
      end
      local made = surface.spill_item_stack{
        position = spot, stack = { name = "iron-plate", count = 1 },
        enable_looted = false, allow_belts = true }
      local landed = made[1] and made[1].position
      for _, thing in pairs(made) do thing.destroy() end
      if landed then return nil, landed end
    end
  end
  return "nothing there will take it"
end

local function overflowing(entity, surface, counts)
  for line, count in pairs(counts) do
    if count > 0 then
      local spot = spill_spot(entity, line)
      if #surface.find_entities_filtered{
          type = "item-entity", position = spot, radius = 1.5 } > 0 then
        return true
      end
    end
  end
  return false
end

local function count_ground()
  local total = 0
  for _, surface in pairs(game.surfaces) do
    total = total + #surface.find_entities_filtered{ type = "item-entity" }
  end
  return total
end

local function say(text)
  helpers.write_file("bo-audit.txt", text .. "\n", true)
  log("AUDIT " .. text)
end

---Clear the ground, so that everything found on it later was spilled after this moment.
---@return integer
local function sweep()
  local swept = 0
  for _, surface in pairs(game.surfaces) do
    for _, thing in pairs(surface.find_entities_filtered{ type = "item-entity" }) do
      thing.destroy()
      swept = swept + 1
    end
  end
  return swept
end

---Note where the front item on every full lane is sitting.
---@return integer
local function note_heads()
  storage.heads = {}
  local noted = 0
  each_belt(function(entity)
    if full_lanes(entity) then
      remember_heads(entity, storage.heads)
      noted = noted + 1
    end
  end)
  return noted
end

local function audit(round_name)
  local before = storage.heads or {}
  local totals, buckets, examples = {}, {}, {}
  local ends, ends_full, missed = 0, 0, 0

  each_belt(function(entity, surface)
    local kind = entity.type
    totals[kind] = (totals[kind] or 0) + 1
    if not is_end_of_line(entity) then return end
    ends = ends + 1
    local full, counts = full_lanes(entity)
    if not full then return end
    ends_full = ends_full + 1

    local moved = anything_moved(entity, before)
    local spilling = overflowing(entity, surface, counts)
    local excuse, landed
    if not spilling then
      excuse, landed = nothing_would_take_it(entity, surface, counts)
      -- spilling looks outward from the spot it is aimed at, so over water or over
      -- anything taken up the item ends up some tiles away: look where one actually goes
      if landed and #surface.find_entities_filtered{
          type = "item-entity", position = landed, radius = 1.5 } > 0 then
        spilling = true
      end
    end
    local name = ("%-18s %-6s %s"):format(kind, moved and "moving" or "still",
      spilling and "overflowing" or (excuse and ("nothing to spill onto: " .. excuse))
        or "NOTHING SPILLED")
    buckets[name] = (buckets[name] or 0) + 1
    if not spilling and not moved and not excuse then
      missed = missed + 1
      local shown = {}
      for line, count in pairs(counts) do
        shown[#shown + 1] = ("%d:%d"):format(line, count)
      end
      -- what is standing where the overflow would go, since a spot with a belt on it
      -- takes the item away again and a spot that is not ground never had it
      local at_spot = {}
      for line, count in pairs(counts) do
        if count > 0 then
          local spot = spill_spot(entity, line)
          for _, thing in pairs(surface.find_entities_filtered{
              position = spot, radius = 0.6 }) do
            at_spot[#at_spot + 1] = thing.name
          end
          at_spot[#at_spot + 1] = "on " .. surface.get_tile(spot).name
        end
      end
      examples[#examples + 1] =
        ("%s on %s at %.1f,%.1f dir=%d shape=%s lanes[%s] status=%s spill spot: %s")
          :format(kind, surface.name, entity.position.x, entity.position.y,
            entity.direction, kind == "transport-belt" and entity.belt_shape or "-",
            table.concat(shown, " "), tostring(entity.status),
            table.concat(at_spot, ", "))
    end
  end)

  say("")
  say("=== " .. round_name .. " ===")
  local kinds = {}
  for kind in pairs(totals) do kinds[#kinds + 1] = kind end
  table.sort(kinds)
  local counted = {}
  for _, kind in pairs(kinds) do
    counted[#counted + 1] = ("%s %d"):format(kind, totals[kind])
  end
  say("belt-like entities: " .. table.concat(counted, ", "))
  say(("items spilled since the sweep %d ticks ago: %d")
    :format(game.tick - (storage.swept_at or game.tick), count_ground()))
  say(("ends of transport lines: %d, of them full: %d"):format(ends, ends_full))
  local names = {}
  for name in pairs(buckets) do names[#names + 1] = name end
  table.sort(names)
  for _, name in pairs(names) do
    say(("  %-46s %6d"):format(name, buckets[name]))
  end
  say(("full ends that neither moved nor spilled anything: %d"):format(missed))
  for i = 1, math.min(40, #examples) do say("  " .. examples[i]) end
  if #examples > 40 then say(("  ... and %d more"):format(#examples - 40)) end
end

---Switch these off rather than take them off the map. Destroying thirty thousand
---inserters in one tick stopped a megabase ticking at all, and an inserter that is not
---running serves here just as well: it moves nothing.
---
---2.1 made LuaEntity.active read only and gave the writing side its own name, so this
---sets disabled_by_script rather than active.
---@param types string[]
---@return integer
local function stop(types)
  local stopped = 0
  for _, surface in pairs(game.surfaces) do
    for _, thing in pairs(surface.find_entities_filtered{ type = types }) do
      if thing.valid and not thing.disabled_by_script then
        thing.disabled_by_script = true
        stopped = stopped + 1
      end
    end
  end
  return stopped
end

---A little factory to audit, for when the save has next to no belts in it. The default
---save is a nearly empty one, and a run against it should still exercise all three rounds
---rather than reporting nothing three times.
local function seed()
  local surface = game.surfaces[1]
  local origin = { x = 200.5, y = 200.5 }
  local function at(dx, dy) return { x = origin.x + dx, y = origin.y + dy } end
  local function place(name, dx, dy, direction, extra)
    local args = { name = name, position = at(dx, dy), direction = direction,
                   force = "player", raise_built = true }
    for key, value in pairs(extra or {}) do args[key] = value end
    return surface.create_entity(args)
  end
  local E, S = defines.direction.east, defines.direction.south

  surface.request_to_generate_chunks(origin, 2)
  surface.force_generate_chunk_requests()
  for _, thing in pairs(surface.find_entities_filtered{ position = origin, radius = 40 }) do
    if thing.type ~= "character" then thing.destroy() end
  end

  ---An endless supply of plates.
  local function source(dx, dy)
    local chest = place("infinity-chest", dx, dy, E)
    chest.infinity_container_filters = {
      { index = 1, name = "iron-plate", count = 200, mode = "exactly" },
    }
    return chest
  end

  -- a line fed by a loader, ending in nothing: overflows from the start, and stops being
  -- fed at all once the loaders go
  source(0, 0)
  place("loader", 1.5, 0, E, { type = "output" })
  for n = 3, 8 do place("transport-belt", n, 0, E) end

  -- a line fed by an inserter, ending in nothing: the same, for the round that takes the
  -- inserters away
  source(0, 3)
  place("fast-inserter", 1, 3, defines.direction.west)
  for n = 2, 7 do place("transport-belt", n, 3, E) end

  -- a line whose end is emptied by an inserter, so it only backs up once that goes: this
  -- is the case that makes the first round look better than it is
  source(0, 6)
  place("loader", 1.5, 6, E, { type = "output" })
  for n = 3, 8 do place("transport-belt", n, 6, E) end
  place("fast-inserter", 9, 6, defines.direction.east)
  place("steel-chest", 10, 6, E)

  -- an underground pair with nothing after it, and a splitter with nothing after it
  source(0, 9)
  place("loader", 1.5, 9, E, { type = "output" })
  place("transport-belt", 3, 9, E)
  place("underground-belt", 4, 9, E, { type = "input" })
  place("underground-belt", 8, 9, E, { type = "output" })

  source(0, 12)
  place("loader", 1.5, 12, E, { type = "output" })
  place("transport-belt", 3, 12, E)
  place("splitter", 4, 12.5, E)

  -- and a belt that side loads into a line going somewhere
  source(3, 14)
  place("loader", 4.5, 14, S, { type = "output" })
  place("transport-belt", 4, 16, S)
  for n = 5, 12 do place("transport-belt", n, 17, E) end

  remote.call("belt-overflow", "refreshData")
end

---A game that has been won stops advancing, and a save somebody uploaded after winning
---is exactly that. Told to carry on, it ticks like any other.
local function keep_running()
  if game.finished or game.finished_but_continuing or game.tick_paused then
    game.tick_paused = false
    game.set_game_state{ game_finished = false, can_continue = true }
    return true
  end
  return false
end

script.on_event(defines.events.on_pre_scenario_finished, function()
  log("AUDIT the scenario says it has finished; carrying on regardless")
  game.set_game_state{ game_finished = false, can_continue = true }
end)

script.on_event(defines.events.on_tick, function(event)
  if keep_running() then
    log("AUDIT the game had finished; told it to carry on at tick " .. event.tick)
  end
  if not storage.t0 then
    storage.t0 = event.tick
    local belts = 0
    each_belt(function() belts = belts + 1 end)
    say(("belt-overflow audit, %d belt-like entities on the map"):format(belts))
    if belts < WORTH_AUDITING then
      say("hardly any belts here, so a small factory has been built to audit instead")
      seed()
    end
    return
  end

  local age = event.tick - storage.t0
  if age % 200 == 0 then
    log(("AUDIT tick %d, %d into the run"):format(event.tick, age))
  end
  local per = SETTLE + WINDOW
  for index, round in ipairs(ROUNDS) do
    local starts = (index - 1) * per + 1
    if age == starts then
      if round.stop then
        say(("switched off %d %s"):format(stop(round.stop),
          table.concat(round.stop, " and ")))
      end
      -- swept now rather than later, so that what a belt spills while it backs up is
      -- still lying there to be counted
      say(("swept %d items off the ground, watching for %d ticks")
        :format(sweep(), SETTLE + WINDOW))
      storage.swept_at = event.tick
    elseif age == starts + SETTLE then
      say(("noted the front item on %d full lanes"):format(note_heads()))
    elseif age == starts + SETTLE + WINDOW then
      audit(round.name)
      if index == #ROUNDS then say("AUDIT COMPLETE") end
    end
  end
end)
