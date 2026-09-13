--- The two runtime settings: how often the mod looks, and whether it marks the spot.
local world = require("test.ft.world")

local E = defines.direction.east

local function set(name, value)
  settings.global[name] = { value = value }
end

before_each(world.clear)
after_each(function()
  world.clear()
  set("belt_overflow_draw_indicators", false)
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
    set("belt_overflow_draw_indicators", false)
    dead_end()
    after_ticks(world.SETTLE, function()
      assert.are.equal(0, world.indicators(), "something was drawn with the setting off")
    end)
  end)

  it("marks the belt that overflows while it is on", function()
    set("belt_overflow_draw_indicators", true)
    dead_end()
    after_ticks(world.SETTLE, function()
      assert.is_true(world.indicators() > 0, "the overflowing belt was not marked")
    end)
  end)

  it("takes the marks away again when it is turned off", function()
    set("belt_overflow_draw_indicators", true)
    dead_end()
    after_ticks(world.SETTLE, function()
      assert.is_true(world.indicators() > 0, "nothing was marked to take away")
      set("belt_overflow_draw_indicators", false)
    end)
    after_ticks(world.SETTLE + world.POLL, function()
      assert.are.equal(0, world.indicators(), "the marks outlived the setting")
    end)
  end)

  it("marks a belt that is given somewhere to go no longer", function()
    set("belt_overflow_draw_indicators", true)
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

  it("keeps up with the belt while it is off", function()
    -- Dropping items separately used to cost most of the belt's rate. Every stack that
    -- came off had to be spilled, the ground beside the belt filled with single items
    -- within seconds, and the nearest room left was the gap the reading had just made on
    -- the belt, so the item came straight back and the hand walked away up the line.
    -- Measured at 0.36 items a tick against 1.30 with piles. Items dropped separately now
    -- go on the ground and nowhere else, which costs nothing.
    set("belt_overflow_spill_stacks", false)
    local line = {}
    for n = 0, 5 do line[#line + 1] = world.place("express-transport-belt", n, 0, E) end
    world.refresh()
    local fed = 0
    for n = 1, 900 do
      after_ticks(n, function()
        if line[1].get_transport_line(1).insert_at_back{ name = "iron-plate", count = 1 } then
          fed = fed + 1
        end
      end)
    end
    after_ticks(950, function()
      local landed = world.loose()
      assert.are.equal(fed, landed + world.on_belts(line),
        ("%d went on, %d on the ground and %d riding"):format(
          fed, landed, world.on_belts(line)))
      -- a yellow belt lane carries an eighth of an item a tick and this is fed one a
      -- tick, so anything near the feed rate means the mod is keeping up with it
      assert.is_true(landed > fed * 0.75,
        ("only %d of %d fed reached the ground, so the belt is being held up"):format(
          landed, fed))
    end)
  end)
end)
