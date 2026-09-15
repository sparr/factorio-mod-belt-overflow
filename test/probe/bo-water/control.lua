-- Which water can an item lie on?
--
-- The mod destroys an overflow that lands against water, on the grounds that an item
-- resting on a bank slides in. It asks the tile whether it collides with "water_tile".
-- That layer turns out to be worn by a great deal more than a lake: Gleba's wetlands,
-- Fulgora's oil oceans, Vulcanus lava and Aquilo's ammoniacal ocean all carry it, and on a
-- Space Age save the rule therefore fires across three planets rather than at the edge of
-- a pond.
--
-- Not all of them swallow things. The prototypes differ in whether they also carry the
-- "item" layer, and that is the layer that decides whether an item can rest on the tile at
-- all -- base leaves it off shallow water with the comment "allow egg items in water".
-- So the question this asks the engine is not what the data files say but what actually
-- happens:
--
--   1. every tile prototype that collides with water_tile, and whether it also collides
--      with item, empty_space, or lava_tile.
--   2. for each of those, can an item-on-ground entity be made on it?
--   3. for each of those, does spill_item_stack aimed at it leave an item there?
--
-- 2 and 3 are the ones that matter. If an item can lie on Gleba wetland then a spill that
-- reaches one has not been lost, and destroying it is the mod inventing a loss that the
-- game would not have. If it cannot, the tile is a place items go to die and the rule is
-- doing what it says.
--
-- A transcript, not a test.

local OUT = "bo-water.txt"
local function say(line)
  helpers.write_file(OUT, line .. "\n", true)
  log("bo-water| " .. line)
end

local X, Y = 200, 200

script.on_init(function()
  helpers.write_file(OUT, "", false)
  say("bo-water on " .. (script.active_mods["space-age"] or "no space age"))
  say("")

  local surface = game.surfaces[1]
  surface.request_to_generate_chunks({ X, Y }, 4)
  surface.force_generate_chunk_requests()

  -- Every tile that wears the water layer, and what else it wears with it.
  local watery = {}
  for name, proto in pairs(prototypes.tile) do
    local mask = proto.collision_mask and proto.collision_mask.layers or {}
    -- Either layer, so the two sets can be compared: the rule asks about water_tile
    -- today and the question is whether it should be asking about item instead.
    -- Every tile that wears any of the three, so the three sets can be compared. The
    -- README tells a player the rule is "tiles you cannot walk on", which is only honest if
    -- player and item name the same set.
    if mask.water_tile or mask.item or mask.player then watery[#watery + 1] = name end
  end
  table.sort(watery)

  say(("%-28s %-5s %-6s %-6s %-6s %-5s %-8s %s"):format(
    "tile", "item", "water", "player", "ground", "lava", "outofmap", "spaceish"))
  for _, name in ipairs(watery) do
    local mask = prototypes.tile[name].collision_mask.layers
    say(("%-28s %-5s %-6s %-6s %-6s %-5s %-8s %s"):format(name,
      mask.item and "yes" or "-", mask.water_tile and "yes" or "-",
      mask.player and "yes" or "-",
      mask.ground_tile and "yes" or "-", mask.lava_tile and "yes" or "-",
      mask.out_of_map and "yes" or "-", mask.empty_space and "yes" or "-"))
  end
  say("")

  -- Lay each one down on a patch of its own and try to put an item on it, two ways.
  local x = X
  say(("%-28s %-12s %-12s %-10s"):format("tile", "create_entity", "spill_lands", "collides_item"))
  for _, name in ipairs(watery) do
    local ok = pcall(function()
      local patch = {}
      for dx = 0, 4 do for dy = 0, 4 do
        patch[#patch + 1] = { name = name, position = { x + dx, Y + dy } }
      end end
      surface.set_tiles(patch, true, true, false, false)
    end)
    if not ok then
      say(("%-28s %s"):format(name, "could not be laid down"))
    else
      local here = { x + 2.5, Y + 2.5 }
      -- 1. straight creation, which is what an item lying on the ground is.
      local made = surface.create_entity({ name = "item-on-ground", position = here,
        stack = { name = "iron-plate", count = 1 } })
      local created = made ~= nil and made.valid
      if created then made.destroy() end

      -- 2. what a spill actually does when aimed at the middle of the patch. A reach of 0
      -- keeps it from wandering off the patch onto real ground.
      surface.spill_item_stack({ position = here,
        stack = { name = "copper-plate", count = 1 },
        enable_looted = false, allow_belts = false,
        use_start_position_on_failure = false, max_radius = 2 })
      local left = surface.find_entities_filtered({
        area = { { x - 1, Y - 1 }, { x + 6, Y + 6 } }, name = "item-on-ground" })
      local landed = 0
      for _, e in pairs(left) do
        if e.stack.valid_for_read and e.stack.name == "copper-plate" then landed = landed + 1 end
        e.destroy()
      end
      local mask = prototypes.tile[name].collision_mask.layers
      say(("%-28s %-12s %-12s %-10s"):format(name,
        created and "yes" or "no",
        landed > 0 and ("yes (" .. landed .. ")") or "no",
        mask.item and "yes" or "no"))
    end
    x = x + 8
  end

  say("")
  say("DONE")
end)
