-- What does stopping a belt actually stop?
--
-- Watching a megabase belt that a script had disabled (`active` read false in the save),
-- items from the moving belt behind rode onto it at full speed and stood at its end --
-- so "disabled" did not mean what it seemed to. The engine has two ways to stop a belt
-- and nothing documents what either does to the items:
--
--   disabled_by_script    the writable side of `active` since 2.1
--   circuit_enable_disable with an unmet condition and a wire
--
-- Five rows, one question each:
--   A. a run of belts with its middle belt script-disabled: do items cross it?
--   B. a run with every belt script-disabled: does anything move at all?
--   C. a run with its middle belt circuit-stopped: do items cross, and where do they stand?
--   D. a moving belt feeding a script-disabled belt of another tier, so their lines
--      cannot merge: are items pushed across the boundary onto the stopped line?
--   E. an untouched run, so the others have something to be compared with.
--
-- Also asked along the way: what `status` and `active` read in each state, whether the
-- wire splits the transport line where the script disable does not, and whether
-- insert_at_back will put an item onto a stopped line.
--
-- A transcript, not a test. The findings feed the circuit entry and the notice-delay
-- entry of doc/correctness-gaps.md.

local OUT = "bo-stopped.txt"
local function say(line)
  helpers.write_file(OUT, line .. "\n", true)
  log("bo-stopped| " .. line)
end

local X, Y = 100, 100
local E = defines.direction.east

local rows -- [key] = { belts = {...}, special = entity or nil }

local function lane(entity) return entity.get_transport_line(1) end

local function carried(entity)
  return lane(entity).get_item_count() + entity.get_transport_line(2).get_item_count()
end

local function front_of(entity)
  local detailed = lane(entity).get_detailed_contents()
  return detailed[1] and ("%.2f"):format(detailed[1].position) or "-"
end

local function state_of(entity)
  return ("status=%s active=%s"):format(tostring(entity.status), tostring(entity.active))
end

local function same_line(a, b)
  local ok, answer = pcall(function() return lane(a).line_equals(lane(b)) end)
  if ok then return tostring(answer) end
  return "line_equals unavailable: " .. tostring(answer)
end

local function build_row(y, count, name)
  local belts = {}
  for n = 0, count - 1 do
    belts[#belts + 1] = game.surfaces[1].create_entity{
      name = name or "transport-belt", position = {X + n + 0.5, y + 0.5},
      force = "player", direction = E }
  end
  return belts
end

script.on_init(function()
  helpers.write_file(OUT, ("bo-stopped on %s\n"):format(helpers.game_version))
  local surface = game.surfaces[1]
  surface.request_to_generate_chunks({X, Y + 8}, 3)
  surface.force_generate_chunk_requests()
  for _, thing in pairs(surface.find_entities_filtered{
      area = {{X - 4, Y - 4}, {X + 12, Y + 24}} }) do
    if thing.valid and thing.type ~= "character" then thing.destroy() end
  end

  rows = {}
  rows.A = { belts = build_row(Y, 6) }
  rows.A.special = rows.A.belts[3]
  rows.B = { belts = build_row(Y + 4, 6) }
  rows.C = { belts = build_row(Y + 8, 6) }
  rows.C.special = rows.C.belts[3]
  rows.D = { belts = build_row(Y + 12, 2, "express-transport-belt") }
  rows.D.belts[3] = surface.create_entity{ name = "transport-belt",
    position = {X + 2.5, Y + 12.5}, force = "player", direction = E }
  rows.D.special = rows.D.belts[3]
  rows.E = { belts = build_row(Y + 16, 6) }
  storage.built = true

  say("before anything is stopped:")
  say("  A middle " .. state_of(rows.A.special))
  say("  C middle " .. state_of(rows.C.special))
  say("  A: middle and its neighbour share a line: "
    .. same_line(rows.A.belts[2], rows.A.special))

  rows.A.special.disabled_by_script = true
  for _, belt in pairs(rows.B.belts) do belt.disabled_by_script = true end
  rows.D.special.disabled_by_script = true

  local behaviour = rows.C.special.get_or_create_control_behavior()
  behaviour.circuit_enable_disable = true
  behaviour.circuit_condition = {
    comparator = "=",
    first_signal = { type = "virtual", name = "signal-A" },
    constant = 1,
  }
  -- an empty combinator sends nothing, so signal-A is zero and the condition never holds
  local source = surface.create_entity{ name = "constant-combinator",
    position = {X + 2.5, Y + 10.5}, force = "player", direction = E }
  rows.C.special.get_wire_connector(defines.wire_connector_id.circuit_red, true)
    .connect_to(source.get_wire_connector(defines.wire_connector_id.circuit_red, true))

  say("the moment after stopping (the circuit one needs a tick to take):")
  say("  A middle " .. state_of(rows.A.special))
  say("  C middle " .. state_of(rows.C.special))
end)

local function find_rows()
  -- The benchmark session starts with fresh Lua state; find everything again by position.
  local surface = game.surfaces[1]
  local function row_at(y, count)
    local belts = {}
    for n = 0, count - 1 do
      belts[#belts + 1] = surface.find_entities_filtered{
        position = {X + n + 0.5, y + 0.5}, radius = 0.4,
        type = "transport-belt" }[1]
    end
    return belts
  end
  rows = {}
  rows.A = { belts = row_at(Y, 6) } rows.A.special = rows.A.belts[3]
  rows.B = { belts = row_at(Y + 4, 6) }
  rows.C = { belts = row_at(Y + 8, 6) } rows.C.special = rows.C.belts[3]
  rows.D = { belts = row_at(Y + 12, 3) } rows.D.special = rows.D.belts[3]
  rows.E = { belts = row_at(Y + 16, 6) }
end

local ROWS = { "A", "B", "C", "D", "E" }

local function report(age)
  for _, key in ipairs(ROWS) do
    local row = rows[key]
    local counts = {}
    for _, belt in ipairs(row.belts) do counts[#counts + 1] = tostring(carried(belt)) end
    local last = row.belts[#row.belts]
    say(("%4d %s per-belt[%s] last_front=%s%s"):format(
      age, key, table.concat(counts, " "), front_of(last),
      row.special and (" special " .. state_of(row.special)) or ""))
  end
end

script.on_event(defines.events.on_tick, function(event)
  if game.tick_paused then game.tick_paused = false end
  if not storage.t0 then storage.t0 = event.tick return end
  local age = event.tick - storage.t0
  if age == 1 then
    find_rows()
    say("a tick after loading:")
    say("  A middle " .. state_of(rows.A.special))
    say("  C middle " .. state_of(rows.C.special))
    say("  A: script-disabled middle still shares a line with its neighbour: "
      .. same_line(rows.A.belts[2], rows.A.special))
    say("  C: circuit-stopped middle still shares a line with its neighbour: "
      .. same_line(rows.C.belts[2], rows.C.special))
    return
  end
  if rows == nil then return end

  -- feed every row from its first belt, one item a lane each 10 ticks
  if age >= 10 and age <= 300 and age % 10 == 0 then
    for _, key in ipairs(ROWS) do
      lane(rows[key].belts[1]).insert_at_back{ name = "iron-plate", count = 1 }
    end
  end
  if age >= 20 and age <= 340 and age % 40 == 0 then report(age) end

  if age == 350 then
    say("at the end:")
    report(age)
    say("  B: insert_at_back onto the first belt of the all-stopped run: "
      .. tostring(lane(rows.B.belts[1]).insert_at_back{ name = "iron-plate", count = 1 }))
    say("  C: insert_at_back onto the circuit-stopped belt itself: "
      .. tostring(lane(rows.C.special).insert_at_back{ name = "iron-plate", count = 1 }))
    say("  A: insert_at_back onto the script-disabled belt itself: "
      .. tostring(lane(rows.A.special).insert_at_back{ name = "iron-plate", count = 1 }))
    say("DONE")
  end
end)
