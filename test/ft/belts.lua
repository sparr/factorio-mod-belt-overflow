--- Plain belts: where a line of them ends, and where it does not.
local world = require("test.ft.world")

local E = defines.direction.east
local W = defines.direction.west
local N = defines.direction.north
local S = defines.direction.south

before_each(world.clear)
after_each(world.clear)

describe("a line of belts that ends in nothing", function()
  local function dead_end()
    local belts = {}
    for n = 0, 3 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
    world.refresh()
    return belts
  end

  it("overflows once the last one is full", function()
    local belts = dead_end()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "nothing fell off a belt that goes nowhere")
    end)
  end)

  it("keeps overflowing while it stays full", function()
    local belts = dead_end()
    world.feed(belts)
    local first
    after_ticks(world.FEED / 2, function() first = world.loose() end)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(first > 0, "it never started")
      assert.is_true(world.loose() > first,
        ("it stopped after %d items"):format(first))
    end)
  end)

  it("puts what it drops beside the belt, not under it", function()
    local belts = dead_end()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      local last = belts[#belts].position
      for _, thing in pairs(world.surface().find_entities_filtered{
          type = "item-entity", position = world.ORIGIN, radius = 40 }) do
        local dx = math.abs(thing.position.x - last.x)
        local dy = math.abs(thing.position.y - last.y)
        assert.is_true(dx < 3 and dy < 3,
          ("something landed at %.2f,%.2f, a long way from the end of the belt")
            :format(thing.position.x, thing.position.y))
      end
    end)
  end)
end)

describe("a line of belts that leads somewhere", function()
  it("does not overflow while the items have room ahead", function()
    -- four belts east, then a long empty run for them to flow into
    local belts = {}
    for n = 0, 3 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
    for n = 4, 15 do world.place("transport-belt", n, 0, E) end
    world.refresh()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.are.equal(0, world.loose(),
        "items fell off a belt that had somewhere to go")
    end)
  end)

  it("does not overflow where two belts meet head to tail", function()
    world.place("transport-belt", 0, 0, E)
    world.place("transport-belt", 1, 0, E)
    world.refresh()
    after_ticks(world.SETTLE, function()
      assert.are.equal(0, world.loose())
    end)
  end)
end)

describe("a belt that turns a corner", function()
  it("overflows at the end of the turn", function()
    -- east, then north: the second belt is a corner
    local belts = {
      world.place("transport-belt", 0, 0, E),
      world.place("transport-belt", 1, 0, N),
    }
    world.refresh()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "a corner that goes nowhere did not overflow")
    end)
  end)
end)

describe("a corner with one lane full", function()
  it("overflows, though a straight belt of the same length would still have room",
    function()
      -- The inside of a turn holds two items where a straight belt holds four, so a belt
      -- that is measured as if it were straight waits for a fourth item that can never
      -- arrive, and the corner stays jammed for ever.
      local feeder = world.place("transport-belt", 0, 0, E)
      local corner = world.place("transport-belt", 1, 0, N)
      world.refresh()
      assert.are.equal("left", corner.belt_shape, "that is not a corner")
      world.feed_line(feeder, 1)
      after_ticks(world.FEED + world.SETTLE, function()
        assert.is_true(world.loose_near(1, 0, 1.6) > 0,
          "a corner packed as full as its inside goes held its items")
      end)
    end)

  it("overflows when it is the outside of the turn that is full", function()
    local feeder = world.place("transport-belt", 0, 0, E)
    world.place("transport-belt", 1, 0, N)
    world.refresh()
    world.feed_line(feeder, 2)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose_near(1, 0, 1.6) > 0,
        "a corner with its outside lane full held its items")
    end)
  end)
end)

describe("a belt loop", function()
  it("does not overflow, because nothing is ever stuck", function()
    -- a square of four belts feeding each other for ever
    local belts = {
      world.place("transport-belt", 0, 0, E),
      world.place("transport-belt", 1, 0, S),
      world.place("transport-belt", 1, 1, W),
      world.place("transport-belt", 0, 1, N),
    }
    world.refresh()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.are.equal(0, world.loose(), "a loop overflowed, but it is never blocked")
    end)
  end)
end)

describe("a belt with one thing on it, a long way from the end", function()
  it("still spills it when it gets there", function()
    -- The mod skips looking at a belt until its front item could have reached the end: a
    -- belt cannot carry something faster than it carries it, so there is nothing to find
    -- before then. What must not happen is the skipping outlasting the arrival.
    local run = {}
    for n = 0, 7 do run[#run + 1] = world.place("transport-belt", n, 0, E) end
    world.refresh()
    -- one item, at the back of the run, with eight tiles to cross
    run[1].get_transport_line(1).insert_at_back{ name = "iron-plate", count = 1 }
    after_ticks(world.POLL * 2, function()
      assert.are.equal(0, world.loose(),
        "something came off while the item was still on its way")
    end)
    -- eight tiles at a thirty-second of a tile a tick is 256 ticks, and then it has to be
    -- noticed
    after_ticks(400, function()
      assert.is_true(world.loose() > 0,
        "an item that reached the end of a long run was never spilled")
    end)
  end)
end)

describe("a dead end fed by an inserter rather than by another belt", function()
  it("overflows all the same", function()
    -- Items arriving at the very end of a lane, rather than travelling up it, is the
    -- awkward case for anything that works out whether a belt is moving by watching what
    -- is at its front: each drop puts a new thing there. An inserter that needs no power,
    -- so that a test world without electricity in it can have one.
    local run = {}
    for n = 0, 2 do run[#run + 1] = world.place("transport-belt", n, 0, E) end
    world.chest(2, 2, true)
    -- it faces what it takes from and puts behind itself, which is the opposite of what
    -- the word suggests
    local arm = world.inserter(2, 1, defines.direction.south)
    world.refresh()
    after_ticks(world.FEED + world.SETTLE, function()
      assert.are.equal(defines.entity_status.working, arm.status,
        "the inserter never got going, so this proves nothing")
      assert.is_true(world.loose() > 0,
        ("nothing came off a dead end an inserter was filling; %d is on the belt")
          :format(world.on_belts(run)))
    end)
  end)
end)
