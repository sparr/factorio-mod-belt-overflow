-- One of every situation Belt Overflow has an opinion about, in labelled bays on a surface
-- of its own.
--
-- The point is to be walked round rather than asserted about. Each bay runs by itself:
-- an infinity chest feeds it through a loader, anything that should keep flowing drains
-- into a second infinity chest set to hold nothing, and what the mod does is left to
-- happen in front of you.
--
-- Bays are twenty tiles apart, which is wider than an overflow reaches, so no bay is shown
-- its neighbour's pile.
--
--   /bo-demo          build it again, after changing a setting
--   /bo-demo stacks   turn belt stacking on or off
--
-- Two of the things worth seeing are settings rather than places, and a setting is one
-- number for the whole map, so they cannot be laid side by side: which way overflow is
-- dropped, and how far it may be carried. The bays that care say so on their labels.

local BAY = 20
local COLS = 6
local ITEM = "iron-plate"

local N, E, S, W = defines.direction.north, defines.direction.east,
                   defines.direction.south, defines.direction.west

local function surface()
  if storage.on_platform then
    local made = storage.platform and game.surfaces[storage.platform]
    if made and made.valid then return made end
  end
  return game.surfaces["bo-demo"]
end

--- Where the two cadence bays want a burst of items dropped on them, filled in as they are
--- built and carried into storage by clear_and_build.
local bursts = {}

--- How often those two get one, and for how long it is poured in. A lane takes one item at
--- its back per tick and refuses until that one has moved along, so a burst is a stretch of
--- ticks rather than a single armful. The quiet between them is long enough that the mod has
--- emptied the belt and gone back to looking at it as rarely as it is willing to, which is
--- the whole of what these two show.
local BURST = 600
local POURING = 90

---@param x number tile
---@param y number tile
local function place(name, x, y, dir, extra)
  local args = { name = name, position = { x + 0.5, y + 0.5 }, direction = dir,
                 force = "player", raise_built = true }
  for key, value in pairs(extra or {}) do args[key] = value end
  local made = surface().create_entity(args)
  if made == nil then
    log(("bo-demo: could not place %s at %d,%d"):format(name, x, y))
  end
  return made
end

---A loader, the ordinary two tile kind a player can build.
---
---The 1x1 loader was used here first, because it takes the tile it is given and no more and
---so is easier to lay a bay out around. It draws the two tile loader's own structure sprite
---over its one tile, which overhangs its neighbour and looks broken, and it is not a thing a
---player can place. So: the real one, and the bays count tiles.
---
---Its middle falls on the boundary between its two tiles rather than in either of them, so
---x and y name the tile the structure sits in and the other half is the next one along the
---direction of travel.
---@param x integer the tile the structure half sits in
---@param kind "input"|"output" whether it takes off a belt or puts onto one
local function loader(x, y, dir, kind, tier)
  local away = { [N] = {0, -0.5}, [E] = {0.5, 0}, [S] = {0, 0.5}, [W] = {-0.5, 0} }
  local made = surface().create_entity{
    name = tier or "loader",
    position = { x + 0.5 + away[dir][1], y + 0.5 + away[dir][2] },
    direction = dir, type = kind, force = "player", raise_built = true }
  if made == nil then
    log(("bo-demo: could not place a loader at %d,%d"):format(x, y))
  end
  return made
end

---A chest that never runs out, and a loader putting what it holds onto the belt ahead.
---
---The 1x1 loader runs at a yellow belt's rate, which is all most bays want. Where a bay
---needs a belt saturated above that -- the one showing a fast belt throttled by a slow one
----- it asks for a faster loader by name, and those are two tiles long, so the belts start
---one tile further along. The number of tiles this takes up is handed back rather than
---counted at each call site.
---A chest that never runs out, and a loader putting what it holds onto the belt ahead.
---
---Three tiles altogether, and the chest is put one tile back from the x it is given so that
---the belts of a bay still start at x + 2 whatever tier of loader is asked for. A bay is
---twenty tiles wide and its contents are sixteen, so there is room at the back for it.
local function source(x, y, dir, tier)
  local back = { [N] = {0, 1}, [E] = {-1, 0}, [S] = {0, -1}, [W] = {1, 0} }
  local chest = place("infinity-chest", x + back[dir][1], y + back[dir][2], dir)
  if chest then
    chest.infinity_container_filters = {
      { index = 1, name = ITEM, count = 1000, mode = "at-least" } }
  end
  -- structure half against the chest, belt half on the next tile, belts from the one after
  loader(x, y, dir, "output", tier)
end

---A chest that swallows whatever reaches it, so a belt meant to keep flowing does.
---
---The loader stands on the tile before the chest, so a belt run feeding one stops one tile
---short of where the chest goes.
local function sink(x, y, dir)
  local chest = place("infinity-chest", x, y, dir)
  if chest then
    chest.infinity_container_filters = {
      { index = 1, name = ITEM, count = 0, mode = "exactly" } }
  end
  -- Two tiles of loader between the belt and the chest, structure half against the chest.
  -- So a belt run feeding a sink at x stops at x - 3.
  local back = { [N] = {0, 1}, [E] = {-1, 0}, [S] = {0, -1}, [W] = {1, 0} }
  loader(x + back[dir][1] * 2, y + back[dir][2] * 2, dir, "input")
end

---A run of belts from one tile, going one way.
local function run(name, x, y, dir, count)
  local step = { [N] = {0, -1}, [E] = {1, 0}, [S] = {0, 1}, [W] = {-1, 0} }
  local made = {}
  for i = 0, count - 1 do
    made[#made + 1] = place(name, x + step[dir][1] * i, y + step[dir][2] * i, dir)
  end
  return made
end

local function label(x, y, text, note)
  rendering.draw_text{ text = text, surface = surface(), target = { x + 0.5, y + 0.5 },
    color = { 1, 0.9, 0.6 }, scale = 2.2, alignment = "left", scale_with_zoom = false }
  if note then
    rendering.draw_text{ text = note, surface = surface(), target = { x + 0.5, y + 1.7 },
      color = { 0.7, 0.75, 0.8 }, scale = 1.3, alignment = "left", scale_with_zoom = false }
  end
end

--- Every bay: a title, a line of explanation, and what to build in it.
---
--- Each builder is handed the north-west corner of its own twenty by twenty bay and builds
--- eastward from there, so that what comes off a belt lands in the middle of the bay and
--- not in the aisle.
local BAYS = {
  {
    "A belt that stops",
    "nothing ahead of it at all, so everything backs up and comes off the end",
    function(x, y)
      source(x, y + 4, E)
      run("transport-belt", x + 2, y + 4, E, 5)
    end,
  },
  {
    "An underground with no exit",
    "a way in and nowhere to surface: all four lanes are a dead end, buried ones too",
    function(x, y)
      source(x, y + 4, E)
      run("transport-belt", x + 2, y + 4, E, 4)
      place("underground-belt", x + 6, y + 4, E, { type = "input" })
    end,
  },
  {
    "An underground pair that ends",
    "the pair carries fine until the exit, which has nothing after it",
    function(x, y)
      source(x, y + 4, E)
      run("transport-belt", x + 2, y + 4, E, 2)
      place("underground-belt", x + 4, y + 4, E, { type = "input" })
      place("underground-belt", x + 9, y + 4, E, { type = "output" })
    end,
  },
  {
    "A splitter with nowhere to go",
    "both halves back up together, so all eight lanes shed",
    function(x, y)
      source(x, y + 3, E)
      source(x, y + 5, E)
      run("transport-belt", x + 2, y + 3, E, 4)
      run("transport-belt", x + 2, y + 5, E, 4)
      place("splitter", x + 6, y + 4, E)
    end,
  },
  {
    "A belt into a loader into a full chest",
    "a loader moves what its chest will take and no more, so a full chest is a dead end",
    function(x, y)
      source(x, y + 4, E)
      run("transport-belt", x + 2, y + 4, E, 4)
      -- Belts to x+5, loader over x+6 and x+7, chest at x+8. A loader covers the tile it
      -- is given and the next one along, so a gap anywhere in that row leaves it attached
      -- to nothing and the bay demonstrates the wrong thing entirely.
      loader(x + 6, y + 4, E, "input")
      local chest = place("steel-chest", x + 8, y + 4, E)
      if chest then
        local held = chest.get_inventory(defines.inventory.chest)
        for slot = 1, #held do held[slot].set_stack{ name = "stone", count = 100 } end
      end
    end,
  },
  {
    "A belt side loading into a busy one",
    "squeezing in beside what is already riding past means waiting for a gap",
    function(x, y)
      source(x + 4, y, S)
      run("transport-belt", x + 4, y + 2, S, 6)
      sink(x + 4, y + 10, S)
      source(x, y + 5, E)
      run("transport-belt", x + 2, y + 5, E, 2)
    end,
  },
  {
    "A fast belt into a slow one",
    "it is not stopped, only throttled: what comes off is the surplus and no more",
    function(x, y)
      -- fed at an express belt's rate, or the yellow belt downstream would carry the lot
      -- and there would be no surplus to shed
      source(x, y + 4, E, "express-loader")
      run("express-transport-belt", x + 2, y + 4, E, 4)
      run("transport-belt", x + 6, y + 4, E, 4)
      sink(x + 12, y + 4, E)
    end,
  },
  {
    "A belt a circuit has stopped",
    "the stopped belt keeps what it holds; the ones feeding it are the dead ends",
    function(x, y)
      source(x, y + 4, E)
      run("transport-belt", x + 2, y + 4, E, 4)
      local stopped = place("transport-belt", x + 6, y + 4, E)
      run("transport-belt", x + 7, y + 4, E, 2)
      sink(x + 11, y + 4, E)
      if stopped then
        local behaviour = stopped.get_or_create_control_behavior()
        behaviour.circuit_enable_disable = true
        behaviour.circuit_condition = { comparator = "=", constant = 1,
          first_signal = { type = "virtual", name = "signal-A" } }
        -- an empty combinator sends nothing, so the condition never holds
        local combinator = place("constant-combinator", x + 6, y + 6, E)
        if combinator then
          stopped.get_wire_connector(defines.wire_connector_id.circuit_red, true)
            .connect_to(combinator.get_wire_connector(
              defines.wire_connector_id.circuit_red, true))
        end
      end
    end,
  },
  {
    "A belt loop",
    "the control: nothing is ever stuck on it, so nothing should ever come off it",
    function(x, y)
      local belts = {}
      for _, part in ipairs({
          run("transport-belt", x + 2, y + 2, E, 6),
          run("transport-belt", x + 8, y + 2, S, 6),
          run("transport-belt", x + 8, y + 8, W, 6),
          run("transport-belt", x + 2, y + 8, N, 6) }) do
        for _, belt in ipairs(part) do belts[#belts + 1] = belt end
      end
      -- Seeded once and then left alone. A loop fed for ever is not a loop for long: it
      -- fills up, and a full loop is genuinely stuck, which is the opposite of the point.
      for i = 1, #belts, 3 do
        for line = 1, 2 do
          belts[i].get_transport_line(line).insert_at_back{ name = ITEM, count = 1 }
        end
      end
    end,
  },
  {
    "Overflow onto open ground",
    "the plain case: it gathers into heaps, or lies about, depending on the setting",
    function(x, y)
      source(x, y + 4, E)
      run("transport-belt", x + 2, y + 4, E, 4)
    end,
  },
  {
    "A belt running past, touching",
    "an overflow lands on a tile that belt is touching, and rides away",
    function(x, y)
      source(x, y + 3, E)
      run("transport-belt", x + 2, y + 3, E, 5)
      -- Running empty, and draining into a chest that swallows anything. A belt fed at its
      -- own full rate has no room on it, so nothing could get on however close it ran; what
      -- rides this one is overflow and nothing else, which is what makes it worth watching.
      -- The row right beside where the overflow lands, so it is touched at once.
      run("transport-belt", x + 2, y + 4, E, 12)
      sink(x + 16, y + 4, E)
    end,
  },
  {
    "A belt running past, a tile off",
    "nothing gets on it until what is on the ground has grown across the gap",
    function(x, y)
      source(x, y + 3, E)
      run("transport-belt", x + 2, y + 3, E, 5)
      -- empty and draining as above, but one clear row further off, so nothing gets on it
      -- until what is on the ground has grown across the gap
      run("transport-belt", x + 2, y + 5, E, 12)
      sink(x + 16, y + 5, E)
    end,
  },
  {
    "Ground that is built over",
    "the tiles beside the belt are taken, so the overflow has to reach further out",
    function(x, y)
      source(x, y + 4, E)
      run("transport-belt", x + 2, y + 4, E, 4)
      for dx = 6, 11 do
        for dy = 1, 7 do
          if not (dy == 4 and dx < 7) then place("steel-chest", x + dx, y + dy, N) end
        end
      end
    end,
  },
  {
    "Three belts: deepwater, land, shallow",
    "the top goes in the lake, the middle has a tile to land on, the bottom lands on "
      .. "shallow water, which holds it",
    function(x, y)
      local water = {}
      for dx = 1, 15 do
        for dy = 1, 12 do
          water[#water + 1] = { name = "deepwater", position = { x + dx, y + dy } }
        end
        -- Shallow water for the third strip. It wears the same water collision layer as
        -- the lake above it and behaves in the opposite way, which is the whole point of
        -- standing them one above the other: what decides whether an item is swallowed is
        -- the item layer, which deepwater wears and this does not. Base leaves it off with
        -- the comment "allow egg items in water", and all 28 water tiles were measured both
        -- ways in test/probe/water-transcript-2.1.17.txt.
        for dy = 13, 16 do
          water[#water + 1] = { name = "water-shallow", position = { x + dx, y + dy } }
        end
      end
      surface().set_tiles(water)
      -- Land enough to stand a chest, a loader and a belt on, because nothing can reach
      -- across the water to feed them. The upper strip stops at the belt, so the tile the
      -- overflow is aimed at is water. The lower one has one more tile of land, so the
      -- overflow is aimed at dry ground and lands there as it would anywhere.
      local land = {}
      for dx = 4, 7 do
        land[#land + 1] = { name = "refined-concrete", position = { x + dx, y + 3 } }
      end
      -- Three rows rather than one. A causeway one tile wide has water on both sides of it
      -- as well as past the end, so an overflow that lands there is against the water
      -- whichever way it leans and the belt loses nearly everything -- which demonstrates
      -- the wrong thing. This one has a middle to land in.
      for dx = 4, 11 do
        for dy = 8, 10 do
          land[#land + 1] = { name = "refined-concrete", position = { x + dx, y + dy } }
        end
      end
      -- One row for the third belt, stopping where the second one does. Past it is shallow
      -- water rather than bank, so the overflow is aimed at water and lands on it anyway.
      for dx = 4, 7 do
        land[#land + 1] = { name = "refined-concrete", position = { x + dx, y + 14 } }
      end
      surface().set_tiles(land)
      source(x + 5, y + 3, E)
      place("transport-belt", x + 7, y + 3, E)
      source(x + 5, y + 9, E)
      place("transport-belt", x + 7, y + 9, E)
      source(x + 5, y + 14, E)
      place("transport-belt", x + 7, y + 14, E)
    end,
  },
  {
    "Two dead ends facing each other",
    "neither may hand the other the item it has just shed, round and round",
    function(x, y)
      source(x, y + 4, E)
      run("transport-belt", x + 2, y + 4, E, 4)
      source(x + 15, y + 4, W)
      run("transport-belt", x + 13, y + 4, W, 4)
    end,
  },
  {
    "A belt that leads back",
    "the belt beside it feeds the same jam, so an overflow must not be put on it",
    function(x, y)
      source(x, y + 4, E)
      run("transport-belt", x + 2, y + 4, E, 6)
      -- A belt beside the spot the overflow lands on, running back into the same jam: west
      -- along the row below, then north into the run it came off. Six belts from the one
      -- the overflow touches to the dead end, which is inside the eight this mod follows.
      run("transport-belt", x + 8, y + 5, W, 3)
      place("transport-belt", x + 5, y + 5, N)
    end,
  },
  {
    "A dead end an inserter unloads",
    "fed in bursts: the first stack should come off within a quarter second of one landing",
    function(x, y)
      -- No loader on this one. A belt fed without pause is never empty, and the waiting
      -- this pair is about only ever happens to a belt that is: one carrying anything at
      -- all is read on its own beat whatever else is true. So they are given a burst every
      -- ten seconds and left to stand empty in between.
      run("transport-belt", x + 2, y + 4, E, 5)
      place("bo-demo-inserter", x + 7, y + 4, W)
      -- An empty chest, so the inserter is seen doing its job. It cannot keep up with a
      -- burst -- a fast inserter moves a couple of items a second against a belt that
      -- delivers thirty -- so the belt fills anyway, which is the belt a megabase audit
      -- kept catching: something picks up from it, so it stands empty in normal running,
      -- and it fills the moment that something falls behind.
      place("steel-chest", x + 8, y + 4, N)
      bursts[#bursts + 1] = { x + 2, y + 4 }
    end,
  },
  {
    "A dead end nothing unloads",
    "the same, with nothing picking up from it: up to a second before the first comes off",
    function(x, y)
      run("transport-belt", x + 2, y + 4, E, 5)
      bursts[#bursts + 1] = { x + 2, y + 4 }
    end,
  },
}

--- The three things that only happen over a hole in the world, which wants a space platform
--- and so a surface of its own. Each is given forty tiles of nothing either side, because a
--- belt whose floor is full looks as far as thirty-two tiles for somewhere to put an
--- overflow and would otherwise find the next exhibit's floor.
local PLATFORM_BAYS = {
  {
    "A belt over the edge, and one that lands on the floor",
    "the upper one's overflow drifts away; the lower one's lies on the floor beside it",
    function(x, y, floor)
      -- Two belts on one patch of floor, differing only in how much floor is past them.
      -- The upper one ends at the edge, so what comes off it is up against the hole and
      -- goes over. The lower one has floor all round where its overflow lands, so it is up
      -- against nothing and stays there.
      floor(x, y - 5, x + 7, y - 2)
      floor(x, y + 1, x + 11, y + 6)
      source(x + 1, y - 3, E)
      run("transport-belt", x + 3, y - 3, E, 5)
      source(x + 1, y + 3, E)
      run("transport-belt", x + 3, y + 3, E, 5)
    end,
  },
  {
    "A belt along the very edge",
    "it is the side of the floor an overflow is up against, not the end of the belt",
    function(x, y, floor)
      -- The belt runs along the rim rather than at it, with plenty of floor ahead. What
      -- comes off lands beside the belt, against the edge, and goes over there -- which is
      -- the point: what decides is where the item comes to rest, not where the belt points.
      floor(x, y, x + 15, y + 5)
      source(x + 1, y, E)
      run("transport-belt", x + 3, y, E, 9)
    end,
  },
  {
    "A dead end with a scrap of floor",
    "fills what floor it has and then goes over the side -- turn off Overflow Lands In Stacks",
    function(x, y, floor)
      -- A scrap and not a yard built over. Chests do not stop a spill: a tile takes items
      -- round one perfectly well, and nine hundred spills into a thirteen by thirteen yard
      -- of them all landed. What makes a floor full is there being little of it.
      --
      -- Even so it wants the setting turned off to be seen at all promptly. Gathered into
      -- heaps, a tile holds a stack a heap and several heaps, so a couple of tiles swallow
      -- thousands of items: measured, 856 on this floor after 3,600 ticks and not one over
      -- the side. Dropped separately they lie about nine to a tile and this fills in under
      -- a minute. What the setting says it changes is how tidy the ground looks, and that
      -- is all it changes -- but tidy holds a great deal more.
      floor(x, y, x + 6, y)
      floor(x + 7, y - 1, x + 8, y + 1)
      source(x + 1, y, E)
      run("transport-belt", x + 3, y, E, 4)
    end,
  },
}

--- The showroom's platform, if it has one and it is still there.
local function platform_surface()
  local made = storage.platform and game.surfaces[storage.platform]
  return made and made.valid and made or nil
end

---Build the platform half of the showroom, or say why it cannot be.
---@return LuaSurface?
local function build_platform()
  if not script.active_mods["space-age"] then return nil end
  local made = platform_surface()
  if made == nil then
    local force = game.forces.player
    force.unlock_space_platforms()
    local platform = force.create_space_platform{
      name = "bo-showroom", planet = "nauvis",
      starter_pack = "space-platform-starter-pack" }
    if platform == nil then return nil end
    -- Without this a platform never gets a surface at all: the hub is built out of the
    -- starter pack, and until it is there is nothing to stand on.
    platform.apply_starter_pack()
    made = platform.surface
    storage.platform = made.index
  end

  local across = 40
  local from, to = 50, 50 + across * #PLATFORM_BAYS + 20
  for _, thing in pairs(made.find_entities_filtered{
      area = { { from - 10, -20 }, { to, 20 } } }) do
    if thing.valid and thing.type ~= "character" then thing.destroy() end
  end
  for _, drawn in pairs(rendering.get_all_objects("bo-demo")) do
    if drawn.valid and drawn.surface == made then drawn.destroy() end
  end
  -- everything back to nothing, so each exhibit's floor is only what it lays for itself
  local void = {}
  for x = from - 10, to do
    for y = -20, 20 do void[#void + 1] = { name = "empty-space", position = { x, y } } end
  end
  made.set_tiles(void)

  ---Lay a rectangle of foundation.
  local function floor(left, top, right, bottom)
    local tiles = {}
    for x = left, right do
      for y = top, bottom do
        tiles[#tiles + 1] = { name = "space-platform-foundation", position = { x, y } }
      end
    end
    made.set_tiles(tiles)
  end

  storage.on_platform = true
  for i, bay in ipairs(PLATFORM_BAYS) do
    local x = from + (i - 1) * across
    floor(x, -1, x + 1, 1)
    rendering.draw_text{ text = ("P%d. %s"):format(i, bay[1]), surface = made,
      target = { x + 0.5, -6.5 }, color = { 1, 0.9, 0.6 }, scale = 2.2,
      alignment = "left", scale_with_zoom = false }
    rendering.draw_text{ text = bay[2], surface = made, target = { x + 0.5, -5.3 },
      color = { 0.7, 0.75, 0.8 }, scale = 1.3, alignment = "left", scale_with_zoom = false }
    bay[3](x, 0, floor)
  end
  storage.on_platform = nil
  return made
end

local function clear_and_build()
  local made = surface()
  if made == nil then
    made = game.create_surface("bo-demo", { width = 1000, height = 1000 })
  end
  made.always_day = true
  made.request_to_generate_chunks({ (COLS * BAY) / 2, BAY }, math.ceil(COLS * BAY / 32) + 2)
  made.force_generate_chunk_requests()

  local rows = math.ceil(#BAYS / COLS)
  local left, top = -BAY, -BAY
  local right, bottom = COLS * BAY + BAY, rows * BAY + BAY

  for _, thing in pairs(made.find_entities_filtered{
      area = { { left, top }, { right, bottom } } }) do
    if thing.valid and thing.type ~= "character" then thing.destroy() end
  end
  for _, drawn in pairs(rendering.get_all_objects("bo-demo")) do drawn.destroy() end

  local floor = {}
  for x = left, right do
    for y = top, bottom do
      floor[#floor + 1] = { name = "refined-concrete", position = { x, y } }
    end
  end
  made.set_tiles(floor)

  bursts = {}
  for i, bay in ipairs(BAYS) do
    local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
    local x, y = col * BAY, row * BAY
    label(x, y, ("%d. %s"):format(i, bay[1]), bay[2])
    bay[3](x, y + 3)
  end
  storage.bursts = bursts

  storage.built = true
  return made
end

local function settle(player)
  local made = surface()
  if made == nil then return end
  player.teleport({ 2.5, -4.5 }, made)
  player.force.belt_stack_size_bonus = storage.stacks and 3 or 0
  -- A mod may only write a setting it declared itself, so this one has to be asked for
  -- rather than switched on: turning it on draws a mark over every belt this mod is
  -- watching, which is most of what there is to see here.
  if not settings.get_player_settings(player)["belt_overflow_draw_indicators"].value then
    player.print("Turn on Belt Overflow's \"draw indicators\" setting to see which belts "
      .. "it is watching: Settings, Mod settings, Per player.")
  end
  player.print(("%d bays, east and then north. /bo-demo report says what each has managed, "
    .. "/bo-demo stacks turns belt stacking on and off, /bo-demo builds it all again after "
    .. "a setting has been changed."):format(#BAYS))
  log(("bo-demo| settled %s on %s at %.1f,%.1f"):format(
    player.name, player.surface.name, player.position.x, player.position.y))
end

script.on_init(function()
  -- Before anything else, and this is the only moment it works: freeplay builds its crashed
  -- ship in on_player_created rather than on_init, so that a mod can call in first and say
  -- not to. The cutscene is what would otherwise pick the player up and put them back at the
  -- ship a moment after this mod has set them down in the showroom.
  if remote.interfaces.freeplay then
    if remote.interfaces.freeplay.set_disable_crashsite then
      remote.call("freeplay", "set_disable_crashsite", true)
    end
    if remote.interfaces.freeplay.set_skip_intro then
      remote.call("freeplay", "set_skip_intro", true)
    end
  end
  clear_and_build()
  for _, player in pairs(game.players) do settle(player) end
end)

script.on_event(defines.events.on_player_created, function(event)
  if not storage.built then clear_and_build() end
  settle(game.players[event.player_index])
  -- And once more shortly afterwards, in case something else moved them in between. Which
  -- mod's on_player_created runs first is not something to rely on, and freeplay's puts the
  -- player beside a ship on another surface.
  storage.resettle = game.tick + 60
end)


---Every loader that found nothing to load from or into.
---
---A loader with a gap in front of it places perfectly well and then does nothing at all,
---which is invisible in a count of what is lying about: the belt feeding it becomes a dead
---end for the wrong reason, and a belt meant to keep flowing backs up and starts spilling
---instead. Three bays were wrong this way before anybody noticed.
---@param player LuaPlayer?
local function check_loaders(player)
  local made = surface()
  if made == nil then return end
  local loose = 0
  for _, thing in pairs(made.find_entities_filtered{ type = { "loader", "loader-1x1" } }) do
    if thing.valid and thing.loader_container == nil then
      loose = loose + 1
      local line = ("loader at %.1f,%.1f is attached to nothing"):format(
        thing.position.x, thing.position.y)
      if player then player.print(line) else log("bo-demo| " .. line) end
    end
  end
  local line = loose == 0 and "every loader found its container"
    or ("%d loaders found nothing"):format(loose)
  if player then player.print(line) else log("bo-demo| " .. line) end
end

---What the platform half has managed, which is one number per exhibit and one for the lot:
---how much is lying on each floor, and how much has gone over the side altogether.
---@param player LuaPlayer?
local function report_platform(player)
  local made = platform_surface()
  if made == nil then return end
  local say = function(line)
    if player then player.print(line) else log("bo-demo| " .. line) end
  end
  -- What is drifting now rather than what has ever been thrown: an ejected item carries an
  -- expiration tick and drops off this list once it has drifted away.
  local drifting = {}
  for _, gone in pairs(made.platform.ejected_items) do
    local at = gone.position
    if at then
      local which = math.floor((at.x - 50) / 40) + 1
      drifting[which] = (drifting[which] or 0) + 1
    end
  end
  for i, bay in ipairs(PLATFORM_BAYS) do
    local x = 50 + (i - 1) * 40
    local held = 0
    for _, thing in pairs(made.find_entities_filtered{
        area = { { x - 5, -20 }, { x + 20, 20 } }, name = "item-on-ground" }) do
      if thing.stack.valid_for_read then held = held + thing.stack.count end
    end
    say(("P%d. %-40s floor %4d, drifting %3d"):format(i, bay[1], held, drifting[i] or 0))
  end
end

---What each bay has managed to put on the ground, which is the quickest way to see that
---every one of them is doing something.
local function report(player)
  local made = surface()
  if made == nil then return end
  for i, bay in ipairs(BAYS) do
    local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
    local heaps = made.find_entities_filtered{
      area = { { col * BAY, row * BAY }, { col * BAY + BAY, row * BAY + BAY } },
      name = "item-on-ground" }
    local held = 0
    for _, thing in pairs(heaps) do
      if thing.stack.valid_for_read then held = held + thing.stack.count end
    end
    -- and what is riding the belts, which is the whole question in the bays about a belt
    -- running past: one that gets nothing and one that should
    local riding = 0
    for _, belt in pairs(made.find_entities_filtered{
        area = { { col * BAY, row * BAY }, { col * BAY + BAY, row * BAY + BAY } },
        type = { "transport-belt", "underground-belt", "splitter", "linked-belt" } }) do
      for n = 1, 8 do
        local ok, count = pcall(function() return belt.get_transport_line(n).get_item_count() end)
        if not ok then break end
        riding = riding + count
      end
    end
    local line = ("%2d. %-38s ground %4d in %2d, belts %4d"):format(
      i, bay[1], held, #heaps, riding)
    if player then player.print(line) else log("bo-demo| " .. line) end
  end
end

commands.add_command("bo-demo", "rebuild the showroom, toggle belt stacking, or report",
    function(args)
  local player = args.player_index and game.players[args.player_index]
  if args.parameter == "report" then report(player) check_loaders(player) return end
  if args.parameter == "platform" then
    local made = build_platform()
    if made == nil then
      if player then
        player.print("the platform half of the showroom wants Space Age. "
          .. "Run test/demo/run.sh with BO_SPACE_AGE=1.")
      end
      return
    end
    if player then
      player.teleport({ 51.5, -4.5 }, made)
      player.print("three exhibits, east. /bo-demo puts you back on the ground.")
    end
    return
  end
  if args.parameter == "stacks" then
    storage.stacks = not storage.stacks
    game.forces.player.belt_stack_size_bonus = storage.stacks and 3 or 0
    if player then
      player.print(("belt stacking is now %s"):format(storage.stacks and "on" or "off"))
    end
    return
  end
  clear_and_build()
  if player then
    settle(player)
    player.print("showroom rebuilt")
  end
end)

--- Whether test/demo/smoke.sh set this run up, which is absent from an ordinary session.
local SMOKE = pcall(require, "smoke")

--- One handler for both of the things that want a tick, because registering on_tick twice
--- replaces the first with the second rather than adding to it.
script.on_event(defines.events.on_tick, function(event)
  if storage.resettle and event.tick >= storage.resettle then
    storage.resettle = nil
    local made = surface()
    for _, player in pairs(game.players) do
      if made and player.surface ~= made then settle(player) end
    end
  end
  -- The two cadence bays are fed a burst rather than a stream, and are left to stand empty
  -- in between so that the waiting they are about can happen at all.
  if storage.bursts and (event.tick % BURST) < POURING then
    local made = surface()
    for _, where in ipairs(storage.bursts) do
      local belt = made and made.find_entity("transport-belt",
        { where[1] + 0.5, where[2] + 0.5 })
      if belt then
        for line = 1, 2 do
          belt.get_transport_line(line).insert_at_back{ name = ITEM, count = 1 }
        end
      end
    end
  end
  if not SMOKE then return end
  if game.tick_paused then game.tick_paused = false end
  if not storage.t0 then storage.t0 = event.tick return end
  if storage.t0 and event.tick - storage.t0 == 2 then build_platform() end
  if event.tick - storage.t0 == 900 then
    report(nil)
    check_loaders(nil)
    report_platform(nil)
    log("bo-demo| DONE")
  end
end)
