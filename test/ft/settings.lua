--- The two runtime settings: how often the mod looks, and whether it marks the spot.
local world = require("test.ft.world")

local E = defines.direction.east

local function set(name, value)
  settings.global[name] = { value = value }
end

---The indicator setting belongs to the player rather than to the map, so it is set on the
---one player the test save has rather than on the game.
local function set_mine(value)
  settings.get_player_settings(world.player())["belt_overflow_draw_indicators"] =
    { value = value }
end

before_each(world.clear)
after_each(function()
  world.clear()
  set_mine(false)
  set("belt_overflow_spill_stacks", true)
end)

---Four belts going nowhere, being fed.
---@return LuaEntity[]
local function dead_end()
  local belts = {}
  for n = 0, 3 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
  world.refresh()
  world.feed(belts)
  return belts
end

describe("the indicator setting", function()
  it("draws nothing while it is off", function()
    set_mine(false)
    dead_end()
    after_ticks(world.SETTLE, function()
      assert.are.equal(0, world.indicators(), "something was drawn with the setting off")
    end)
  end)

  it("marks the belt that overflows while it is on", function()
    set_mine(true)
    dead_end()
    after_ticks(world.SETTLE, function()
      assert.is_true(world.indicators() > 0, "the overflowing belt was not marked")
    end)
  end)

  it("takes the marks away again when it is turned off", function()
    set_mine(true)
    dead_end()
    after_ticks(world.SETTLE, function()
      assert.is_true(world.indicators() > 0, "nothing was marked to take away")
      set_mine(false)
    end)
    after_ticks(world.SETTLE + world.POLL, function()
      assert.are.equal(0, world.indicators(), "the marks outlived the setting")
    end)
  end)

  it("marks a belt that is given somewhere to go no longer", function()
    set_mine(true)
    dead_end()
    after_ticks(world.SETTLE, function()
      assert.is_true(world.indicators_near(3, 0, 1) > 0, "the dead end was not marked")
      for n = 4, 10 do world.place("transport-belt", n, 0, E) end
      world.refresh()
    end)
    after_ticks(world.SETTLE + world.POLL, function()
      -- only the old end is asked about: the new belts have an end of their own, and it
      -- gets marked in its turn
      assert.are.equal(0, world.indicators_near(3, 0, 1),
        "a belt that leads somewhere is still marked")
      assert.is_true(world.indicators_near(10, 0, 1) > 0,
        "the new end of the line was not marked")
    end)
  end)
end)

-- There was a pair of tests here for a setting that no longer exists. How often a belt is
-- looked at is now worked out from how fast it carries things, because anything less often
-- than that takes away spills that were due. A setting may come back as a share of a tick
-- the mod may spend, which is a different thing to test.

describe("the stacks setting", function()
  ---What is lying on the ground: how many items, in how many things, and the fullest.
  ---@return integer items
  ---@return integer piles
  ---@return integer biggest
  local function ground()
    local items, piles, biggest = 0, 0, 0
    for _, thing in pairs(world.surface().find_entities_filtered{
        type = "item-entity", position = world.ORIGIN, radius = 20 }) do
      if thing.valid and thing.stack.valid_for_read then
        items = items + thing.stack.count
        piles = piles + 1
        biggest = math.max(biggest, thing.stack.count)
      end
    end
    return items, piles, biggest
  end

  it("gathers what comes off into stacks while it is on", function()
    set("belt_overflow_spill_stacks", true)
    dead_end()
    after_ticks(world.FEED + world.SETTLE, function()
      local items, piles, biggest = ground()
      assert.is_true(items > 0, "nothing came off the belts at all")
      assert.is_true(biggest > 1,
        ("%d items in %d piles, the biggest holding %d: nothing gathered"):format(
          items, piles, biggest))
      assert.is_true(items > piles, ("%d items in %d piles"):format(items, piles))
    end)
  end)

  it("leaves every item lying separately while it is off", function()
    set("belt_overflow_spill_stacks", false)
    dead_end()
    after_ticks(world.FEED + world.SETTLE, function()
      local items, piles, biggest = ground()
      assert.is_true(items > 0, "nothing came off the belts at all")
      assert.are.equal(1, biggest,
        ("something on the ground holds %d items with the setting off"):format(biggest))
      assert.are.equal(items, piles,
        ("%d items lying in %d things, which is not one apiece"):format(items, piles))
    end)
  end)

  it("is taken notice of at once rather than at the next restart", function()
    set("belt_overflow_spill_stacks", true)
    local belts = dead_end()
    after_ticks(world.FEED, function()
      -- what has gathered so far goes, so that what is counted afterwards is only what
      -- came off after the setting changed
      for _, thing in pairs(world.surface().find_entities_filtered{
          type = "item-entity", position = world.ORIGIN, radius = 20 }) do
        if thing.valid then thing.destroy() end
      end
      -- Writing the setting is all that is wanted: the game raises the change itself,
      -- which is just as well, because on_runtime_mod_setting_changed is one of the
      -- events script.raise_event refuses outright.
      set("belt_overflow_spill_stacks", false)
    end)
    for n = world.FEED + 1, world.FEED + 240, 4 do
      after_ticks(n, function() world.fill(belts) end)
    end
    after_ticks(world.FEED + 240 + world.SETTLE, function()
      local items, piles, biggest = ground()
      assert.is_true(items > 0, "nothing came off after the setting changed")
      assert.are.equal(1, biggest,
        ("something holds %d items, so the change was not noticed"):format(biggest))
      assert.are.equal(items, piles, ("%d items in %d things"):format(items, piles))
    end)
  end)

  it("still puts an overflow on a passing belt while it is off", function()
    -- An overflow landing on the belt beside it is the havoc this mod is for. Dropping
    -- items one at a time was briefly made to put them on the ground and nowhere else,
    -- because a belt is often the nearest room there is and a belt that takes the overflow
    -- back is a belt that stays full -- but buying the rate at that price is buying it by
    -- not doing the job. What it costs is in the setting's own description.
    --
    -- A clear tile between the two, which is the case worth holding the mod to. An
    -- overflow reaches a belt by landing on a tile that belt is touching, rather than by
    -- the game hunting two or three tiles out for somewhere with room, so a belt a tile
    -- away is one the pile has to grow across before anything gets on it. It does grow:
    -- what comes off keeps landing further out as the ground near the belt fills.
    --
    -- The passing belt runs on well past the dead end so that what gets on it has somewhere
    -- to be. A six belt stub is a dead end in its own right, and the mod empties it again
    -- about as fast as it fills, so a count taken at one moment finds nothing on it.
    set("belt_overflow_spill_stacks", false)
    world.stacking(3)
    local line = {}
    for n = 0, 5 do line[#line + 1] = world.place("express-transport-belt", n, 0, E) end
    local passing = {}
    for n = 0, 19 do passing[#passing + 1] = world.place("transport-belt", n, 2, E) end
    world.refresh()
    local fed = 0
    for n = 1, 1200 do
      after_ticks(n, function()
        if line[1].get_transport_line(1).insert_at_back({ name = "iron-plate", count = 4 }, 4) then
          fed = fed + 4
        end
      end)
    end
    after_ticks(1250, function()
      assert.is_true(world.on_belts(passing) > 0,
        "nothing at all reached the belt running past, so the overflow is only ever tidy")
      assert.are.equal(fed,
        world.on_belts(line) + world.on_belts(passing) + world.loose(),
        ("%d went on; %d on the line, %d on the passing belt, %d on the ground"):format(
          fed, world.on_belts(line), world.on_belts(passing), world.loose()))
    end)
  end)

  it("still puts an overflow on a passing belt while it is on", function()
    -- An overflow landing on the belt beside it is the havoc this mod is for. Dropping
    -- items one at a time was briefly made to put them on the ground and nowhere else,
    -- because a belt is often the nearest room there is and a belt that takes the overflow
    -- back is a belt that stays full -- but buying the rate at that price is buying it by
    -- not doing the job. What it costs is in the setting's own description.
    --
    -- The same again with the setting at its default, which is the harder half of it.
    -- Gathering tops one heap up until it will hold no more, so most readings make nothing
    -- new on the ground at all -- and what this mod put there is still what fell this
    -- reading, so a belt touching that heap should get it. Without that a dead end
    -- gathering into piles reached a passing belt only on the reading that starts a fresh
    -- heap, which is once every fifty to two hundred items.
    --
    -- Touching, where the one above has a clear tile between the two, and the difference is
    -- the point rather than an oversight. A belt a tile off is reached by the ground filling
    -- up until something lands against it, and a heap covers a hundredth of the ground the
    -- same items would have covered lying loose: 4,800 items make some 48 piles over about
    -- five tiles where the same items lying loose cover five hundred. So a heap does cross a
    -- gap eventually, but not within any span a test should sit through, and a reading that
    -- pretended otherwise would be a reading of nothing.
    --
    -- What this holds the mod to is the part that does not depend on how much has piled up:
    -- a heap being topped up is still offered to a belt it is against, every reading, and
    -- not only on the reading that starts a fresh one.
    --
    -- North of the line rather than south, because only line 1 is fed and line 1 of an east
    -- facing belt is its north lane. The piles come off at y -0.23 and -0.58, so a belt laid
    -- south of the line is two tile rows from them and is never touched however long this
    -- runs. That cost a probe to find: the same test with the belt on the wrong side fails
    -- exactly as it would if the mod had stopped offering heaps to belts at all.
    set("belt_overflow_spill_stacks", true)
    world.stacking(3)
    local line = {}
    for n = 0, 5 do line[#line + 1] = world.place("express-transport-belt", n, 0, E) end
    local passing = {}
    for n = 0, 19 do passing[#passing + 1] = world.place("transport-belt", n, -1, E) end
    world.refresh()
    local fed = 0
    for n = 1, 1200 do
      after_ticks(n, function()
        if line[1].get_transport_line(1).insert_at_back({ name = "iron-plate", count = 4 }, 4) then
          fed = fed + 4
        end
      end)
    end
    after_ticks(1250, function()
      assert.is_true(world.on_belts(passing) > 0,
        "nothing reached the belt running past, so a heap beside one is never offered")
      assert.are.equal(fed,
        world.on_belts(line) + world.on_belts(passing) + world.loose(),
        ("%d went on; %d on the line, %d on the passing belt, %d on the ground"):format(
          fed, world.on_belts(line), world.on_belts(passing), world.loose()))
    end)
  end)
end)
