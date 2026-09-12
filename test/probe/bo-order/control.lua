-- Two questions, both about things that would be invisible until they bit.
--
-- One: is the order of pairs() over a table in storage the same for a client that has been
-- running all along and a client that has just loaded the save? It matters because a joining
-- multiplayer client builds its Lua state by deserializing, while everybody else's was built
-- by running, so anything whose effect on the game depends on iteration order can differ
-- between them. That is a desync.
--
-- Two: can a sticker be attached to a belt? A StickerPrototype is the only thing left in the
-- prototype API with a periodic trigger that might reach an ordinary entity, and a periodic
-- per-belt trigger would be an engine-driven replacement for walking the map.
local OUT = "bo-order.txt"
local function say(l)
  helpers.write_file(OUT, l .. "\n", true)
  log("bo-order| " .. l)
end

local function order(name)
  local keys = {}
  for key in pairs(storage[name]) do keys[#keys + 1] = key end
  local shown = {}
  for i = 1, math.min(#keys, 24) do shown[i] = keys[i] end
  return #keys .. " keys, first 24: " .. table.concat(shown, ",")
end

---Put things in and take some out again, so the table's layout is reached by churn rather
---than by inserting the keys it presently holds. A save writes only the survivors and a
---client loading it inserts those into a fresh table, so this is the shape where the two
---could part company. Taken out in pairs() order and only partly, exactly as a budgeted
---drain does.
---@param name string
---@param key_for fun(n: integer): integer
local function churn(name, key_for)
  storage[name] = {}
  local put, taken = 0, 0
  for _ = 1, 60 do
    for _ = 1, 40 do
      put = put + 1
      storage[name][key_for(put)] = "c" .. put
    end
    local budget = 33
    for key in pairs(storage[name]) do
      if budget <= 0 then break end
      budget = budget - 1
      storage[name][key] = nil
      taken = taken + 1
    end
  end
  say(("%s: %d put in, %d taken out, %d left"):format(name, put, taken, put - taken))
end

local function build()
  -- Sequential and large, which is what a table keyed by unit_number looks like while a
  -- factory is being built.
  storage.sequential = {}
  for i = 0, 400 do storage.sequential[100000 + i] = "s" .. i end

  -- Scattered, so the order is the hash's and not merely ascending.
  storage.scattered = {}
  local k = 7
  for i = 0, 400 do
    k = (k * 31 + 17) % 999983
    storage.scattered[k] = "p" .. i
  end

  -- Churned with consecutive keys, and churned with scattered ones. The second is the
  -- adversarial case: a layout reached by churn whose live keys are also spread out, so
  -- neither insertion order nor an ascending walk of the buckets can rescue it.
  churn("churned", function(n) return 200000 + n end)
  churn("churned_scattered", function(n) return (n * 7919) % 999983 end)
end

script.on_init(function()
  helpers.write_file(OUT, "bo-order\n")
  build()
  storage.kept = game.surfaces[1].create_entity{name = "transport-belt",
    position = {4.5, 4.5}, force = "player", direction = defines.direction.east}
  say("kept a belt in storage: " .. tostring(storage.kept and storage.kept.unit_number))
  for _, name in ipairs({"sequential", "scattered", "churned", "churned_scattered"}) do
    say("AT INIT " .. name .. ": " .. order(name))
  end
end)

script.on_event(defines.events.on_tick, function()
  if storage.reported then return end
  storage.reported = true
  if storage.sequential == nil then
    say("no table at all, so on_init never ran in this session")
    return
  end
  for _, name in ipairs({"sequential", "scattered", "churned", "churned_scattered"}) do
    say("ON TICK " .. name .. ": " .. order(name))
  end

  -- Does a LuaEntity kept in storage survive being written to a save and read back? If it
  -- did not, a queue of belts waiting to be looked at would lose them on every save and on
  -- every multiplayer join, silently.
  if storage.kept == nil then
    say("no belt was kept")
  elseif storage.kept.valid then
    say("the belt kept in storage came back valid, unit_number " .. storage.kept.unit_number)
  else
    say("the belt kept in storage came back INVALID")
  end

  -- And the sticker question, which needs a surface and so cannot be asked at on_init.
  local surface = game.surfaces[1]
  local belt = surface.create_entity{name = "transport-belt", position = {0.5, 0.5},
    force = "player", direction = defines.direction.east}
  if belt == nil then
    say("no belt to try a sticker on")
  else
    local ok, result = pcall(function()
      return surface.create_entity{name = "fire-sticker", position = belt.position,
        target = belt}
    end)
    if not ok then
      say("a sticker on a belt: REFUSED " .. tostring(result))
    else
      say("a sticker on a belt: " .. (result and ("made " .. result.name) or "returned nil"))
    end
  end
  say("ORDER COMPLETE")
end)
