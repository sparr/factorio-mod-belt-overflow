--- Belts meeting other belt-like things at an angle, or nose to nose.
---
--- These are the awkward joins: the ones where the engine's own rules about what will take
--- an item from where decide whether anything is stuck, and the mod has to agree with them.
local world = require("test.ft.world")

local E = defines.direction.east
local W = defines.direction.west
local S = defines.direction.south

before_each(world.clear)
after_each(world.clear)

describe("a belt side loading into an underground entrance", function()
  it("favours the lane it arrives on", function()
    -- fed only from the side, so only the near lane of the underground ever gets anything
    local side = world.place("transport-belt", 0, -1, S)
    local entrance = world.place("underground-belt", 0, 0, E, { type = "input" })
    world.place("underground-belt", 4, 0, E, { type = "output" })
    -- somewhere for it all to go, so that this is about which lane a side load reaches and
    -- not about what an overflowing exit is doing to the counts
    for n = 5, 16 do world.place("transport-belt", n, 0, E) end
    world.refresh()
    world.feed({ side })
    -- looked at while it is still filling: this is about which lane a side load reaches,
    -- and once the far end starts overflowing the mod is pulling items out of the pair
    -- faster than one belt is putting them in, which is a different question
    after_ticks(world.FEED / 2, function()
      -- which of the two is the near one depends on which side the feeding belt is on,
      -- and that is not the point: the point is that a side load favours the lane it
      -- arrives on. It is not all of one and none of the other -- measured at eleven
      -- against six -- but the near lane carries appreciably more.
      local one = entrance.get_transport_line(3).get_item_count()
      local other = entrance.get_transport_line(4).get_item_count()
      local most, least = math.max(one, other), math.min(one, other)
      assert.is_true(most > 0, "nothing got onto the underground at all")
      assert.is_true(most >= least * 1.5,
        ("both lanes filled much the same: %d and %d"):format(one, other))
    end)
  end)

  it("overflows at the far end rather than where the items went in", function()
    -- the pair has somewhere to put things right up until the exit, which has nothing
    -- after it, so that is where it should be spilling
    local side = world.place("transport-belt", 0, -1, S)
    world.place("underground-belt", 0, 0, E, { type = "input" })
    world.place("underground-belt", 4, 0, E, { type = "output" })
    world.refresh()
    world.feed({ side })
    after_ticks(world.FEED + world.SETTLE, function()
      -- compared rather than required to be nothing: once the ground by the exit fills
      -- up, spilling pushes further out, and some of it ends up near the entrance
      local at_exit = world.loose_near(4, 0, 1.6)
      local at_entrance = world.loose_near(0, -1, 1.2)
      assert.is_true(at_exit > 0, "the exit did not overflow")
      assert.is_true(at_exit > at_entrance,
        ("%d items by the exit against %d by the way in"):format(at_exit, at_entrance))
    end)
  end)
end)

describe("a belt side loading onto an underground exit", function()
  it("overflows, because squeezing in beside what is already there is not smooth",
    function()
      -- The exit has to be busy for this to mean anything. A side load onto an empty exit
      -- goes straight on and rides away; it is only when the pair is carrying a full load
      -- of its own that the belt joining from the side has to wait for a gap.
      local entrance = world.place("underground-belt", 0, 0, E, { type = "input" })
      world.place("underground-belt", 4, 0, E, { type = "output" })
      local side = world.place("transport-belt", 4, -1, S)
      for n = 5, 12 do world.place("transport-belt", n, 0, E) end
      world.refresh()
      world.feed({ side, entrance })
      after_ticks(world.FEED + world.SETTLE, function()
        assert.is_true(world.loose_near(4, -1, 1.4) > 0,
          "a belt side loading an exit held all its items")
      end)
    end)
end)

describe("a belt side loading into a splitter", function()
  it("overflows, and what comes off it lands on the splitter and rides away", function()
    -- nothing feeds the splitter from behind, so anything that reaches the belts past it
    -- was taken off the side belt by the mod rather than carried in
    local side = world.place("transport-belt", 0, 0, S)
    world.place("splitter", 0, 1.5, E)
    local downstream = {}
    for n = 1, 6 do
      downstream[#downstream + 1] = world.place("transport-belt", n, 1, E)
      downstream[#downstream + 1] = world.place("transport-belt", n, 2, E)
    end
    world.refresh()
    world.feed({ side })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.on_belts(downstream) > 0,
        "nothing got past a splitter that will not be side loaded")
      for line = 1, 2 do
        assert.is_true(side.get_transport_line(line).get_item_count() <= 4,
          "the side belt piled up past the point where it should have been spilling")
      end
    end)
  end)
end)

describe("two belts running head on into each other", function()
  it("overflows on both, since neither will take what the other is carrying", function()
    local left = world.place("transport-belt", 0, 0, E)
    local right = world.place("transport-belt", 1, 0, W)
    world.refresh()
    world.feed({ left, right })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose_near(0, 0, 0.9) > 0, "the belt facing east held on")
      assert.is_true(world.loose_near(1, 0, 0.9) > 0, "the belt facing west held on")
    end)
  end)
end)
