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
  set("belt_overflow_poll_frequency", 20)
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

describe("the polling frequency setting", function()
  ---How many separate ticks items were seen landing on, over a stretch of time.
  ---@param ticks number
  ---@param done fun(bursts: integer)
  local function count_bursts(ticks, done)
    local seen, bursts = 0, 0
    for n = 1, ticks do
      after_ticks(n, function()
        local now = world.loose()
        if now > seen then bursts = bursts + 1 end
        seen = now
        if n == ticks then done(bursts) end
      end)
    end
  end

  it("drops no more often than the belt can bring another item along", function()
    -- Asking to look every tick does not make things come off faster: a yellow belt brings
    -- one item length forward every eight ticks, and there is nothing to see in between.
    -- The setting is a limit on how often the mod looks, not a lever on how fast a belt
    -- empties.
    set("belt_overflow_poll_frequency", 60)
    dead_end()
    count_bursts(120, function(bursts)
      assert.is_true(bursts > 4,
        ("looking every tick only dropped things on %d ticks"):format(bursts))
      assert.is_true(bursts <= 120 / 8 + 1,
        ("dropped things on %d ticks, which is oftener than a yellow belt can deliver")
          :format(bursts))
    end)
  end)

  it("drops rarely when it is asked to look rarely, without a restart", function()
    -- the point of this one is the "without a restart": the interval used to be worked
    -- out once while the mod loaded, so moving the slider did nothing until then
    set("belt_overflow_poll_frequency", 1)
    dead_end()
    count_bursts(120, function(bursts)
      assert.is_true(bursts <= 3,
        ("looking once a second still dropped things on %d ticks"):format(bursts))
    end)
  end)
end)
