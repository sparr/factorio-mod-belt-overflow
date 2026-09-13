-- How does the engine hand out DetailedItemOnLine.unique_id?
--
-- The reading trusts the id: a front item wearing the id written down last time is taken
-- to be the same item, and how far it moved is read off the difference in position. That
-- breaks if an id can come round again while a lane is being watched -- a new item wearing
-- a departed item's id, at a position at or behind the old one, reads as a belt that has
-- stopped. Whether that can happen depends entirely on how ids are allocated, which
-- nothing documents. So: measure it.
--
-- At init (which is map creation when run through ids.sh, or the moment the mod joins a
-- save otherwise), four stacks go onto four lanes and their ids are written down. The
-- tick steps then ask, one each:
--   1. Is a stack put onto a lane after a save and a load given the next id, or an old one?
--   2. How many inserts will the back of one lane take in a single tick?
--   3. Do the lanes of one belt, and different belts, draw from one counter or many?
--   4. Does putting items in a chest spend ids, or only stacks on belts?
--   5. When stacks leave a lane, are their ids handed out again to the next arrivals?
--   6. Does a stack keep its id as it rides from one belt onto the next?
--   7. How fast does the counter climb under churn, and where had it got to on this map?
--
-- A transcript, not a test: it asserts nothing. The findings live in the "An item id
-- reused" entry of doc/correctness-gaps.md.

local OUT = "bo-ids.txt"
local function say(line)
  helpers.write_file(OUT, line .. "\n", true)
  log("bo-ids| " .. line)
end

local X, Y = 100, 100
local E = defines.direction.east

local function ids_on(line)
  local out = {}
  for _, detail in ipairs(line.get_detailed_contents()) do
    out[#out + 1] = ("%d@%.2fx%d"):format(
      detail.unique_id, detail.position, detail.stack.count)
  end
  return "[" .. table.concat(out, " ") .. "]"
end

local function raw_ids(line)
  local out = {}
  for _, detail in ipairs(line.get_detailed_contents()) do
    out[#out + 1] = detail.unique_id
  end
  return out
end

-- The same entities every session: found again by position rather than kept in storage,
-- so a session that loaded the save can talk about the belts the create session made.
local surface, dead_end, other, runway, chest

local function find_or_build()
  surface = game.surfaces[1]
  local function belt_at(x, y)
    local standing = surface.find_entities_filtered{
      position = {x, y}, radius = 0.4, type = "transport-belt" }[1]
    return standing or surface.create_entity{name = "transport-belt",
      position = {x, y}, force = "player", direction = E}
  end
  dead_end = belt_at(X + 0.5, Y + 0.5)
  other = belt_at(X + 4.5, Y + 0.5)
  runway = {}
  for n = 0, 3 do runway[#runway + 1] = belt_at(X + n + 0.5, Y + 4.5) end
  chest = surface.find_entities_filtered{
    position = {X + 8.5, Y + 0.5}, radius = 0.4, name = "iron-chest" }[1]
    or surface.create_entity{name = "iron-chest",
      position = {X + 8.5, Y + 0.5}, force = "player"}
end

local function put(line, count)
  local made = 0
  for _ = 1, count do
    if line.insert_at_back{ name = "iron-plate", count = 1 } then made = made + 1 end
  end
  return made
end

script.on_init(function()
  helpers.write_file(OUT, ("bo-ids on %s, joining at tick %d\n")
    :format(helpers.game_version, game.tick))
  surface = game.surfaces[1]
  surface.request_to_generate_chunks({X, Y}, 2)
  surface.force_generate_chunk_requests()
  for _, thing in pairs(surface.find_entities_filtered{
      area = {{X - 8, Y - 8}, {X + 16, Y + 8}} }) do
    if thing.valid and thing.type ~= "character" then thing.destroy() end
  end
  find_or_build()
  say("at init: one stack onto each of four lanes")
  say("  dead end lane 1: " .. (put(dead_end.get_transport_line(1), 1) == 1
    and ids_on(dead_end.get_transport_line(1)) or "refused"))
  say("  dead end lane 2: " .. (put(dead_end.get_transport_line(2), 1) == 1
    and ids_on(dead_end.get_transport_line(2)) or "refused"))
  say("  other lane 1:    " .. (put(other.get_transport_line(1), 1) == 1
    and ids_on(other.get_transport_line(1)) or "refused"))
  say("  other lane 2:    " .. (put(other.get_transport_line(2), 1) == 1
    and ids_on(other.get_transport_line(2)) or "refused"))
end)

local step = 0
local watching_until, last_id

script.on_event(defines.events.on_tick, function(event)
  if game.tick_paused then game.tick_paused = false end

  -- step 6 watches every tick while it runs; everything else is a step every 10
  if watching_until then
    if event.tick > watching_until then
      watching_until = nil
    else
      for n, belt in ipairs(runway) do
        local details = belt.get_transport_line(1).get_detailed_contents()
        for _, detail in ipairs(details) do
          local tag = ("belt%d id=%d at %.2f"):format(n, detail.unique_id, detail.position)
          if detail.unique_id ~= last_id then
            say(("  tick %d CHANGED %s (was %s)"):format(
              event.tick, tag, tostring(last_id)))
            last_id = detail.unique_id
          elseif event.tick % 10 == 0 then
            say(("  tick %d         %s"):format(event.tick, tag))
          end
        end
      end
      return
    end
  end

  if event.tick % 10 ~= 0 then return end
  step = step + 1

  if step == 1 then
    find_or_build()
    say("step 1: this session loaded what init saved; the next stack's id says whether "
      .. "the counter came along")
    say("  standing from init: " .. ids_on(dead_end.get_transport_line(1)) .. " "
      .. ids_on(dead_end.get_transport_line(2)) .. " "
      .. ids_on(other.get_transport_line(1)) .. " "
      .. ids_on(other.get_transport_line(2)))
    put(runway[4].get_transport_line(2), 1)
    say("  fresh stack on the runway: " .. ids_on(runway[4].get_transport_line(2)))

  elseif step == 2 then
    say("step 2: eight inserts at the back of one lane in one tick")
    local line = dead_end.get_transport_line(1)
    local took = put(line, 8)
    say(("  the lane took %d of 8, now %s"):format(took, ids_on(line)))

  elseif step == 3 then
    say("step 3: nothing; lanes and belts drawing from one counter is already on show "
      .. "in the init and step 1 lines")

  elseif step == 4 then
    say("step 4: forty items into a chest, then one more stack onto a lane")
    chest.get_inventory(defines.inventory.chest).insert{ name = "iron-plate", count = 40 }
    local two = other.get_transport_line(2)
    put(two, 1)
    say("  lane now: " .. ids_on(two))

  elseif step == 5 then
    say("step 5: clear a lane and refill it, watching for reused ids")
    local line = dead_end.get_transport_line(1)
    local before = raw_ids(line)
    line.clear()
    put(line, 8)
    local after = raw_ids(line)
    local seen = {}
    for _, id in ipairs(before) do seen[id] = true end
    local reused = 0
    for _, id in ipairs(after) do if seen[id] then reused = reused + 1 end end
    say(("  cleared %d stacks, refilled, ids reused: %d, now %s"):format(
      #before, reused, ids_on(line)))

  elseif step == 6 then
    say("step 6: one stack at the back of a four belt run, watched to the far end")
    put(runway[1].get_transport_line(1), 1)
    last_id = nil
    watching_until = event.tick + 150

  elseif step == 7 then
    say("step 7: a thousand rounds of fill and clear on one lane")
    local line = other.get_transport_line(1)
    line.clear()
    local first, last
    for _ = 1, 1000 do
      put(line, 4)
      local ids = raw_ids(line)
      if not first then first = ids[1] end
      last = ids[#ids]
      line.clear()
    end
    local spent = last - first + 1
    say(("  first id %d, last id %d: %d rounds spent %d ids"):format(
      first, last, 1000, spent))
    say(("  the counter stood at about %d on this map; a uint32 wraps after %d more "
      .. "stacks enter belts, which is %.0f days of a thousand new stacks a second")
      :format(first, 4294967296 - last, (4294967296 - last) / 1000 / 86400))

  elseif step == 8 then
    say("DONE")
  end
end)
