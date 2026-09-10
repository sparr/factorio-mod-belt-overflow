--- Loaders, which the mod does not know about.
---
--- These are the real vanilla loaders, unhidden by the bo-tests gate mod rather than
--- imitated with an inserter, because an inserter dressed as a loader has no transport
--- lines and would prove nothing about a mod that reads them.
---
--- The mod looks for a belt, an underground, a linked belt or a splitter ahead of a belt
--- and calls the belt terminal when it finds none of them. A loader is none of them, so a
--- belt feeding one is treated as a dead end. That is only visible when the loader stops
--- draining the belt, which is what the full chest here is for.
local world = require("test.ft.world")

local E = defines.direction.east

before_each(world.clear)
after_each(world.clear)

describe("a belt feeding a loader", function()
  it("does not overflow while the chest behind the loader has room", function()
    local belts = {}
    for n = 0, 3 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
    local loader = world.loader("loader", 4, 0, E, "input")
    world.chest(6, 0)
    world.refresh()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_not_nil(loader.loader_container, "the loader never found its chest")
      assert.are.equal(0, world.loose(),
        "items fell off a belt that a loader was emptying")
    end)
  end)

  it("overflows once that chest is full", function()
    local belts = {}
    for n = 0, 3 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
    world.loader("loader", 4, 0, E, "input")
    world.chest(6, 0, true)
    world.refresh()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "a belt into a blocked loader did not overflow")
    end)
  end)

  it("does the same for a one tile loader", function()
    local belts = {}
    for n = 0, 3 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
    world.loader("loader-1x1", 4, 0, E, "input")
    world.chest(5, 0, true)
    world.refresh()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0,
        "a belt into a blocked one tile loader did not overflow")
    end)
  end)
end)

describe("a loader unloading onto belts", function()
  it("overflows at the end of the belts it feeds", function()
    world.chest(0, 0)
    -- a loader's link to its chest is not resolved on the tick it is built, so what it
    -- is attached to is worth asking about only once the fixture has run
    local loader = world.loader("loader", 1, 0, E, "output")
    local belts = {}
    for n = 3, 6 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
    world.refresh()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_not_nil(loader.loader_container, "the loader found no chest to pull from")
      assert.is_true(world.loose() > 0, "a dead end fed by a loader did not overflow")
    end)
  end)
end)

describe("a loader with nowhere to put things", function()
  it("keeps them, because the mod does not watch loaders", function()
    -- the loader's own lanes are stuck, and nothing is done about it: loaders are not
    -- among the types the mod tracks, so this is a gap rather than a decision
    world.chest(0, 0)
    local loader = world.loader("loader", 1, 0, E, "output")
    world.refresh()
    world.feed({ loader })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.are.equal(0, world.loose(), "a loader overflowed, which it never used to")
      assert.is_true(world.on_belts({ loader }) > 0, "the loader did not hold anything")
    end)
  end)
end)
