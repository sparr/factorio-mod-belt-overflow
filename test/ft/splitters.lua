--- Splitters: two lanes in, two lanes out, and no such thing as half stuck.
local world = require("test.ft.world")

local E = defines.direction.east
local W = defines.direction.west
local S = defines.direction.south

before_each(world.clear)
after_each(world.clear)

--- A splitter's position is the corner between its two tiles, so an east facing one built
--- at 0,0 covers the tiles at 0,0 and 0,1.
local ACROSS = 0.5

describe("a splitter with nothing after it", function()
  it("overflows", function()
    local splitter = world.place("splitter", 0, ACROSS, E)
    world.refresh()
    world.feed({ splitter })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "a splitter that goes nowhere did not overflow")
    end)
  end)

  it("overflows even when only one of its outputs is blocked", function()
    -- one side runs away down a long belt, the other stops dead
    local splitter = world.place("splitter", 0, ACROSS, E)
    for n = 1, 12 do world.place("transport-belt", n, 0, E) end
    world.refresh()
    world.feed({ splitter })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0,
        "a splitter with one dead output did not overflow")
    end)
  end)
end)

describe("a splitter that leads somewhere", function()
  it("does not overflow while both of its outputs have room", function()
    local splitter = world.place("splitter", 0, ACROSS, E)
    for n = 1, 12 do
      world.place("transport-belt", n, 0, E)
      world.place("transport-belt", n, 1, E)
    end
    world.refresh()
    world.feed({ splitter })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.are.equal(0, world.loose(), "a splitter with room ahead overflowed")
    end)
  end)
end)

describe("a splitter used to merge two belts", function()
  it("overflows on the belts feeding it once it is blocked", function()
    local feeds = {
      world.place("transport-belt", -1, 0, E),
      world.place("transport-belt", -1, 1, E),
    }
    world.place("splitter", 0, ACROSS, E)
    world.refresh()
    world.feed(feeds)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "a blocked merge did not overflow")
    end)
  end)
end)

describe("a belt aimed at the side of a splitter", function()
  it("overflows, because a splitter takes nothing from the side", function()
    local belt = world.place("transport-belt", 0, 0, S)
    world.place("splitter", 0, 1 + ACROSS, E)
    world.refresh()
    world.feed({ belt })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0,
        "a belt side loading a splitter did not overflow")
    end)
  end)

  it("overflows when it is aimed at the splitter's face", function()
    local belt = world.place("transport-belt", 1, 0, W)
    world.place("splitter", 0, ACROSS, E)
    world.refresh()
    world.feed({ belt })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "a belt nose to nose with a splitter held on")
    end)
  end)
end)
