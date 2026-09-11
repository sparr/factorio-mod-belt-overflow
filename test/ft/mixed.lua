--- Belts of different speeds, and belts joining other belts from the side.
local world = require("test.ft.world")

local E = defines.direction.east
local S = defines.direction.south

before_each(world.clear)
after_each(world.clear)

describe("a fast belt running onto a slower one", function()
  it("overflows, because the slow belt is setting the pace", function()
    -- A slow belt with somewhere to go meters a fast one rather than blocking it: the head
    -- item on the fast belt keeps moving, but at the slow belt's pace and not its own. That
    -- is what being held up looks like -- a line position advances by the belt's own speed
    -- each tick when nothing is in the way -- and it is worth spilling over, because the
    -- fast belt is carrying a third of what it could.
    local fast = {}
    for n = 0, 3 do fast[#fast + 1] = world.place("express-transport-belt", n, 0, E) end
    for n = 4, 15 do world.place("transport-belt", n, 0, E) end
    world.refresh()
    world.feed(fast)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose_near(3.5, 0, 2) > 0,
        "a fast belt handing over to a slow one did not overflow at the join")
    end)
  end)

  it("overflows when the slow belt is backed up as well", function()
    -- and when the slow belt has nowhere to go the head stops dead rather than being
    -- metered, which the same measurement catches: no advance at all is less than the
    -- belt's own speed, the same as a partial one
    local fast = {}
    for n = 0, 3 do fast[#fast + 1] = world.place("express-transport-belt", n, 0, E) end
    for n = 4, 5 do world.place("transport-belt", n, 0, E) end
    world.refresh()
    world.feed(fast)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0,
        "a fast belt handing over to a blocked slow one did not overflow")
    end)
  end)

  it("does not overflow the other way round", function()
    -- asked about the junction rather than the whole fixture on purpose: the far end of
    -- any run of belts is a dead end and will overflow in its own right given long enough,
    -- which says nothing about whether a slow belt can hand over to a fast one
    local slow = {}
    for n = 0, 3 do slow[#slow + 1] = world.place("transport-belt", n, 0, E) end
    for n = 4, 15 do world.place("express-transport-belt", n, 0, E) end
    world.refresh()
    world.feed(slow)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.are.equal(0, world.loose_near(3.5, 0, 2),
        "a slow belt overflowed where it met a fast one")
    end)
  end)
end)

describe("a belt handing over faster than the far end can take it", function()
  it("never takes what the far end could have had", function()
    -- The design in one measurement, and it took two goes to measure it. A yellow belt
    -- carries an eighth of an item a tick to a lane and can carry no more whatever anyone
    -- does, so what matters is that it is still carrying that much while the mod is taking
    -- the surplus off the front of the express belt. The mod and the slow belt are
    -- competing for the same item, and the mod must lose that competition every time the
    -- slow belt is able to win it.
    --
    -- Asked as a rate over a stretch in the middle, not as a share of what went in. What
    -- goes in is not fixed: a lane refuses an item at its back while something is sitting
    -- there, so the more the mod takes off the front the more the fixture accepts, and a
    -- share of the total rises and falls with the mod's own appetite while the belt at the
    -- end carries exactly what it always carried.
    local fast = {}
    for n = 0, 3 do fast[#fast + 1] = world.place("express-transport-belt", n, 0, E) end
    for n = 4, 9 do world.place("transport-belt", n, 0, E) end
    world.loader("loader-1x1", 10, 0, E, "input")
    local chest = world.chest(11, 0)
    world.refresh()
    for n = 1, 1200, 2 do
      after_ticks(n, function()
        for _, belt in pairs(fast) do
          for line = 1, 2 do
            belt.get_transport_line(line).insert_at_back{ name = "iron-plate", count = 1 }
          end
        end
      end)
    end
    local function arrived()
      return chest.get_inventory(defines.inventory.chest).get_item_count("iron-plate")
    end
    local at_800
    after_ticks(800, function() at_800 = arrived() end)
    after_ticks(1250, function()
      local rate = (arrived() - at_800) / 450
      -- two lanes at an eighth of an item a tick each
      local carries = prototypes.entity["transport-belt"].belt_speed / 0.25 * 2
      assert.is_true(rate > carries * 0.9,
        ("the far end took %.3f items a tick where the belt can carry %.3f; the mod is "
          .. "taking what should have got through"):format(rate, carries))
      assert.is_true(world.loose() > 0, "and nothing at all came off the fast belt")
    end)
  end)
end)

describe("a belt joining another from the side", function()
  it("does not overflow when the belt it joins is a corner", function()
    -- nothing feeds the target from behind, so it turns rather than being side loaded
    local feed = world.place("transport-belt", 0, 0, S)
    world.place("transport-belt", 0, 1, E)
    for n = 1, 12 do world.place("transport-belt", n, 1, E) end
    world.refresh()
    world.feed({ feed })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.are.equal(0, world.loose(), "a corner overflowed while it had room ahead")
    end)
  end)

  it("overflows when the belt it joins is already fed from behind", function()
    -- a proper T junction: the target is a straight belt with a belt behind it, so the
    -- one arriving from the side has to squeeze in, and can get stuck
    local feed = world.place("transport-belt", 0, 0, S)
    local line = {}
    for n = -1, 12 do line[#line + 1] = world.place("transport-belt", n, 1, E) end
    world.refresh()
    world.feed(line)
    world.feed({ feed })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "a blocked T junction did not overflow")
    end)
  end)
end)

describe("undergrounds of every tier", function()
  for _, name in ipairs({ "underground-belt", "fast-underground-belt",
                          "express-underground-belt", "turbo-underground-belt" }) do
    it(("a lone %s overflows"):format(name), function()
      if not prototypes.entity[name] then return end
      local entrance = world.place(name, 0, 0, E, { type = "input" })
      world.refresh()
      world.feed({ entrance })
      after_ticks(world.FEED + world.SETTLE, function()
        assert.is_true(world.loose() > 0, ("a lone %s swallowed everything"):format(name))
      end)
    end)
  end
end)
