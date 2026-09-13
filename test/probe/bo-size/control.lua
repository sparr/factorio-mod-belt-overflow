-- What does it cost a save to remember where every belt stands?
--
-- Hearing that a belt has been destroyed without anybody raising anything means
-- register_on_object_destroyed, and that event carries a number and nothing else: the entity
-- is invalid by the time it arrives, so re-reading the belts around where it stood means
-- having written down where it stood. On a real Space Age save that is 66,981 entries, and
-- whether that is affordable was the open question this settles.
--
-- Three saves are made and their sizes compared, so that each cost is separated from the
-- others:
--
--   belts     only the belts, which is the floor to measure against
--   register  the same belts, each registered for a destruction notice
--   remember  the same again, and a table of where each one stands
--   walk      and the list of unit numbers the background reading steps through, which is
--             held for one surface at a time and so is bounded by the largest surface
--
--   test/probe/size.sh

local HOW_MANY = 10000
local MODE = require("mode")

--- Where a belt stands, packed into one number per belt rather than a table per belt.
---
--- Kept per surface, so the surface index does not have to be squeezed in beside the
--- coordinates: tile x and y with a million either side of zero need 21 bits each, and a
--- double holds 53 bits exactly, which leaves no room to be careless with.
local function packed(x, y)
  return (math.floor(x) + 1048576) * 2097152 + (math.floor(y) + 1048576)
end

script.on_init(function()
  local surface = game.surfaces[1]
  local force = game.forces.player
  -- A clear field to build on, and no trees to swell the save differently between runs.
  local area = {{-5, -5}, {5 + HOW_MANY / 50, 5 + 50 * 2}}
  for _, e in pairs(surface.find_entities_filtered{area = area}) do
    if e.type ~= "character" then e.destroy() end
  end

  storage.positions = {}
  local made = 0
  for i = 0, HOW_MANY - 1 do
    -- Two tiles apart in both directions so no belt touches another, which keeps the engine
    -- from building transport lines that join up and makes the saves comparable.
    local x, y = (i % 100) * 2, math.floor(i / 100) * 2
    local belt = surface.create_entity{name = "transport-belt", position = {x + 0.5, y + 0.5},
      force = force, direction = defines.direction.east}
    if belt then
      made = made + 1
      if MODE ~= "belts" then
        script.register_on_object_destroyed(belt)
      end
      if MODE == "remember" or MODE == "walk" then
        local per_surface = storage.positions[belt.surface.index]
        if per_surface == nil then per_surface = {} storage.positions[belt.surface.index] = per_surface end
        per_surface[belt.unit_number] = packed(belt.position.x, belt.position.y)
      end
    end
  end

  if MODE == "walk" then
    local list = {}
    for _, here in pairs(storage.positions) do
      for unit_number in pairs(here) do list[#list + 1] = unit_number end
    end
    storage.walk_list = list
  end

  helpers.write_file("bo-size.txt",
    string.format("mode=%s belts=%d\n", MODE, made))
  log(string.format("bo-size| mode=%s belts=%d", MODE, made))
end)
