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

  it("does not make items out of nothing, fed without pause", function()
    -- Counted in and counted out. A loader is not one of the things the mod looks for
    -- ahead of a belt, so a belt feeding one is watched as a dead end and taken from --
    -- and what comes off lands on the loader, which makes no entity on the ground, which
    -- the mod could not tell from nothing having happened. It put a copy back on the belt
    -- as well, and every belt feeding a loader in the factory quietly minted items.
    --
    -- Nothing about where things end up catches that: the ground stays clean and the chest
    -- fills either way. Only the total does. A belt fed without pause into a loader that
    -- keeps up is the case that did it, because the belt stays packed and every reading
    -- found something to take.
    local belts = {}
    for n = 0, 3 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
    world.loader("loader", 4, 0, E, "input")
    local chest = world.chest(6, 0)
    world.refresh()

    local put = 0
    for n = 1, 900, 2 do
      after_ticks(n, function() put = put + world.fill(belts) end)
    end
    after_ticks(960, function()
      local inside = chest.get_inventory(defines.inventory.chest)
        .get_item_count("iron-plate")
      local on_belts = world.on_belts(belts)
      local here = inside + on_belts + world.loose()
      assert.is_true(put > 100, ("only %d items went on, so this proves nothing"):format(put))
      assert.is_true(here <= put,
        ("%d items went onto the belts and %d are here afterwards -- %d of them were made "
          .. "out of nothing (%d in the chest, %d on the belts, %d on the ground)")
          :format(put, here, here - put, inside, on_belts, world.loose()))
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
