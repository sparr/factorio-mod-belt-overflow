-- What does it cost to find the belt beside a spilled item?
--
-- An overflow lands on the ground and then wants moving onto a belt, if a belt is touching
-- the tile it landed on. Items on the ground sit on a grid of about a third of a tile, so
-- an item is in the low third, the middle third or the high third of its tile on each axis:
-- middle on both means no belt is touching it and nothing need be looked up, one edge means
-- one neighbouring tile, a corner means three. Over the nine combinations that averages
-- sixteen ninths, about 1.8 lookups per overflow.
--
-- Three ways to do the looking, and this times all of them against one another:
--
--   point   find_entities_filtered with a position, once per neighbouring tile
--   area    find_entities_filtered with the 2x2 tile block around the corner, once
--   index   a table of every belt-like entity kept by tile, looked up directly
--
-- The index is the one that costs something to keep rather than to ask: it has to be built,
-- carried in the save and maintained, and the mod already hears every belt built and every
-- belt destroyed, so maintaining it is a write per event. What is asked here is whether the
-- asking is enough cheaper to be worth that.
--
-- The field is meant to look like a factory rather than an empty map: belt runs every third
-- row with chests between them, some four and a half thousand entities over 96 by 96 tiles,
-- so the engine's own spatial lookup has a realistic amount to sort through.
--
-- A transcript, not a test. Timings are non-deterministic; the rounds are interleaved so
-- that drift in the machine's load falls on every variant alike.

-- Which of the two jobs this run is doing. Written by test/probe/index.sh, the same way
-- test/probe/size.sh hands its own mode over, because a mod cannot read the environment.
local ok_mode, MODE = pcall(require, "mode")
if not ok_mode then MODE = "bench" end

local OUT = "bo-index.txt"
local function say(line)
  helpers.write_file(OUT, line .. "\n", true)
  log("bo-index| " .. tostring(line))
end
---Say something with a profiler in it, which cannot be turned into a string from Lua.
local function say_timed(label, profiler)
  helpers.write_file(OUT, {"", "  " .. label .. " ", profiler, "\n"}, true)
  log{"", "bo-index|   " .. label .. " ", profiler}
end

local X, Y = 200, 200
local FIELD = 96
local E = defines.direction.east
local BELT_TYPE_LIST = {"transport-belt", "underground-belt", "linked-belt", "splitter"}

local ROUNDS = 5
local SAMPLES = 2000

---The key a tile gets in the index. The same packing the mod already uses for belt
---positions: one number, so the table is a hash of integers rather than of strings.
local function tile_key(tx, ty)
  return (tx + 1048576) * 2097152 + (ty + 1048576)
end

---Build the index from scratch, the way an on_init or a rebuild would.
---@return integer how many tiles were written
local function build_index(surface)
  local here = {}
  storage.index = { [surface.index] = here }
  local n = 0
  for _, belt in pairs(surface.find_entities_filtered{
      area = {{X - 2, Y - 2}, {X + FIELD + 2, Y + FIELD + 2}}, type = BELT_TYPE_LIST }) do
    -- Every tile the entity stands on, so a splitter answers on both of its.
    local box = belt.bounding_box
    for tx = math.floor(box.left_top.x), math.ceil(box.right_bottom.x) - 1 do
      for ty = math.floor(box.left_top.y), math.ceil(box.right_bottom.y) - 1 do
        here[tile_key(tx, ty)] = belt
        n = n + 1
      end
    end
  end
  return n
end

script.on_init(function()
  helpers.write_file(OUT, ("bo-index on %s\n"):format(helpers.game_version))
  local surface = game.surfaces[1]
  surface.request_to_generate_chunks({X + FIELD / 2, Y + FIELD / 2}, 5)
  surface.force_generate_chunk_requests()
  for _, thing in pairs(surface.find_entities_filtered{
      area = {{X - 4, Y - 4}, {X + FIELD + 4, Y + FIELD + 4}} }) do
    if thing.valid and thing.type ~= "character" then thing.destroy() end
  end

  -- A field that looks like a factory: belt runs every third row, chests in between.
  local belts, chests = 0, 0
  for dy = 0, FIELD - 1 do
    for dx = 0, FIELD - 1 do
      if dy % 3 == 0 then
        if surface.create_entity{ name = "transport-belt",
            position = {X + dx + 0.5, Y + dy + 0.5}, force = "player", direction = E }
        then belts = belts + 1 end
      elseif dy % 3 == 1 and dx % 2 == 0 then
        if surface.create_entity{ name = "wooden-chest",
            position = {X + dx + 0.5, Y + dy + 0.5}, force = "player" }
        then chests = chests + 1 end
      end
    end
  end
  say(("field: %d belts, %d chests over %dx%d tiles"):format(belts, chests, FIELD, FIELD))
  -- The two size modes differ in this line and nothing else, so subtracting one save from
  -- the other weighs the index and not the map.
  if MODE == "indexed" then
    say(("index: %d tiles written at init"):format(build_index(surface)))
  end
  storage.built = true
end)

---Where the overflows landed, as the spill would leave them: on the ground, never on a belt
---tile, and on the third-of-a-tile grid the spilling actually uses.
---
---Walked rather than drawn at random, so that two runs measure the same work.
local function samples()
  local out = {}
  local thirds = { 0.20, 0.52, 0.86 }
  local dx, dy, i, j = 0, 1, 1, 1
  while #out < SAMPLES do
    -- rows 1 and 2 of every three carry no belt, which is where a spill could land
    if dy % 3 ~= 0 then
      out[#out + 1] = { X + dx + thirds[i], Y + dy + thirds[j] }
      i = i % 3 + 1
      if i == 1 then j = j % 3 + 1 end
    end
    dx = dx + 1
    if dx >= FIELD then dx = 0 dy = (dy + 1) % FIELD end
  end
  return out
end

---Which neighbouring tiles a landed item could be touching, and how many.
---Low third or high third on an axis means the tile that way is touched; the middle third
---means it is not. Both axes at an edge is a corner, which touches three.
---@return integer tx, integer ty, number fx, number fy
local function place(at)
  local tx, ty = math.floor(at[1]), math.floor(at[2])
  return tx, ty, at[1] - tx, at[2] - ty
end

local function near(f)
  if f < 0.34 then return -1 end
  if f > 0.66 then return 1 end
  return 0
end

local function bench(label, body)
  local profiler = helpers.create_profiler()
  local found = body()
  profiler.stop()
  profiler.divide(SAMPLES)
  say_timed(("%-13s found=%-6d each"):format(label, found), profiler)
end

local function run_round(surface, spots)
  local index = storage.index[surface.index]

  bench("baseline", function()
    local found = 0
    for k = 1, SAMPLES do
      local tx, ty, fx, fy = place(spots[k])
      found = found + tx + ty + near(fx) + near(fy)
    end
    return found % 1000
  end)

  bench("point x1", function()
    local found = 0
    for k = 1, SAMPLES do
      local tx, ty = place(spots[k])
      found = found + #surface.find_entities_filtered{
        position = {tx + 0.5, ty + 1.5}, type = BELT_TYPE_LIST, limit = 1 }
    end
    return found
  end)

  bench("point x3", function()
    local found = 0
    for k = 1, SAMPLES do
      local tx, ty = place(spots[k])
      for _, spot in ipairs({ {tx + 1.5, ty + 0.5}, {tx + 0.5, ty + 1.5},
                              {tx + 1.5, ty + 1.5} }) do
        found = found + #surface.find_entities_filtered{
          position = spot, type = BELT_TYPE_LIST, limit = 1 }
      end
    end
    return found
  end)

  bench("area x1", function()
    local found = 0
    for k = 1, SAMPLES do
      local tx, ty = place(spots[k])
      found = found + #surface.find_entities_filtered{
        area = {{tx, ty}, {tx + 2, ty + 2}}, type = BELT_TYPE_LIST }
    end
    return found
  end)

  bench("index x3", function()
    local found = 0
    for k = 1, SAMPLES do
      local tx, ty = place(spots[k])
      if index[tile_key(tx + 1, ty)] then found = found + 1 end
      if index[tile_key(tx, ty + 1)] then found = found + 1 end
      if index[tile_key(tx + 1, ty + 1)] then found = found + 1 end
    end
    return found
  end)

  -- and the two that would actually be run, over the real spread of landings: nothing at
  -- all when the item is mid-tile, one neighbour at an edge, three at a corner
  bench("real point", function()
    local found = 0
    for k = 1, SAMPLES do
      local tx, ty, fx, fy = place(spots[k])
      local sx, sy = near(fx), near(fy)
      if sx ~= 0 or sy ~= 0 then
        local spots_to_try = {}
        if sx ~= 0 then spots_to_try[#spots_to_try + 1] = {tx + sx + 0.5, ty + 0.5} end
        if sy ~= 0 then spots_to_try[#spots_to_try + 1] = {tx + 0.5, ty + sy + 0.5} end
        if sx ~= 0 and sy ~= 0 then
          spots_to_try[#spots_to_try + 1] = {tx + sx + 0.5, ty + sy + 0.5}
        end
        for _, spot in ipairs(spots_to_try) do
          found = found + #surface.find_entities_filtered{
            position = spot, type = BELT_TYPE_LIST, limit = 1 }
        end
      end
    end
    return found
  end)

  -- The best that can be done with find_entities_filtered, now that the rows above say an
  -- area query beats three point ones: a point query when only one neighbour is touched, an
  -- area query over the 2x2 block when three are, and nothing at all mid-tile.
  bench("real area", function()
    local found = 0
    for k = 1, SAMPLES do
      local tx, ty, fx, fy = place(spots[k])
      local sx, sy = near(fx), near(fy)
      if sx ~= 0 and sy ~= 0 then
        local ax, ay = math.min(tx, tx + sx), math.min(ty, ty + sy)
        found = found + #surface.find_entities_filtered{
          area = {{ax, ay}, {ax + 2, ay + 2}}, type = BELT_TYPE_LIST }
      elseif sx ~= 0 then
        found = found + #surface.find_entities_filtered{
          position = {tx + sx + 0.5, ty + 0.5}, type = BELT_TYPE_LIST, limit = 1 }
      elseif sy ~= 0 then
        found = found + #surface.find_entities_filtered{
          position = {tx + 0.5, ty + sy + 0.5}, type = BELT_TYPE_LIST, limit = 1 }
      end
    end
    return found
  end)

  bench("real index", function()
    local found = 0
    for k = 1, SAMPLES do
      local tx, ty, fx, fy = place(spots[k])
      local sx, sy = near(fx), near(fy)
      if sx ~= 0 and index[tile_key(tx + sx, ty)] then found = found + 1 end
      if sy ~= 0 and index[tile_key(tx, ty + sy)] then found = found + 1 end
      if sx ~= 0 and sy ~= 0 and index[tile_key(tx + sx, ty + sy)] then
        found = found + 1 end
    end
    return found
  end)
end

script.on_event(defines.events.on_tick, function(event)
  if game.tick_paused then game.tick_paused = false end
  if not storage.t0 then storage.t0 = event.tick return end
  local age = event.tick - storage.t0
  if not storage.built then return end
  if MODE ~= "bench" then return end
  local surface = game.surfaces[1]

  if age == 1 then
    local profiler = helpers.create_profiler()
    local written = build_index(surface)
    profiler.stop()
    say(("index: %d tiles written"):format(written))
    say_timed("building it from a bare map took", profiler)
    storage.spots = samples()
    say(("%d sample landings, %d rounds each"):format(SAMPLES, ROUNDS))
    say("")
    return
  end

  if age >= 2 and age < 2 + ROUNDS then
    say(("round %d"):format(age - 1))
    run_round(surface, storage.spots)
    say("")
  end

  if age == 2 + ROUNDS then say("DONE") end
end)
