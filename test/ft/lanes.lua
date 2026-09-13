--- What each lane of a dead end does with what comes off the other one, and what becomes
--- of the stack standing at the very end.
---
--- Both questions came out of a belt fed at full rate by an infinity loader, where a player
--- saw one stack welded to the end of the belt for ever, the stack behind it shed over and
--- over, overflow landing on the empty lane beside it and being shed straight off again,
--- and a stutter every few seconds as the hand marched back up the line.
local world = require("test.ft.world")

local E = defines.direction.east

---How long the mod leaves the front of a lane alone after something else took from it.
---Kept in step with HANDED_WINDOW in control.lua by the tests here, which say what they
---are waiting for rather than waiting a round number of ticks.
local HANDED_WINDOW = 600

local function set(name, value)
  settings.global[name] = { value = value }
end

before_each(function()
  world.stacking(0)
  world.clear()
end)
after_each(function()
  world.stacking(0)
  set("belt_overflow_spill_reach", 0)
  world.clear()
end)

---The id of whatever is at the front of a lane, or nil if there is nothing there.
---@param entity LuaEntity
---@param line integer
---@return integer?
local function front_id(entity, line)
  local detailed = entity.get_transport_line(line).get_detailed_contents()
  return detailed[1] and detailed[1].unique_id or nil
end

describe("the stack at the end of a belt that goes nowhere", function()
  it("is shed in its turn rather than standing there for ever", function()
    -- The front item of a lane is held back for whoever waits at the end of it, because
    -- taking it costs them the whole length the next one has to slide up. Where nothing
    -- waits at all, holding it means a dead end fed for ever keeps one stack for ever,
    -- which is what a player sees as a stack welded to the end of the belt.
    local line = {}
    for n = 0, 3 do line[#line + 1] = world.place("transport-belt", n, 0, E) end
    world.refresh()
    local dead_end = line[#line]
    for n = 1, HANDED_WINDOW + 500 do
      after_ticks(n, function()
        line[1].get_transport_line(1).insert_at_back{ name = "iron-plate", count = 1 }
      end)
    end

    local first
    after_ticks(200, function()
      first = front_id(dead_end, 1)
      assert.is_not_nil(first, "nothing reached the end of the line at all")
    end)
    after_ticks(HANDED_WINDOW + 400, function()
      local now = front_id(dead_end, 1)
      assert.is_not_nil(now, "the end of the line went empty, which is not what was asked")
      assert.are_not.equal(first, now,
        "the same stack stood at the end while the one behind it was shed over and over")
    end)
  end)
end)

describe("the stack at the end of a belt with somebody waiting", function()
  it("is kept for them, however long they take", function()
    -- A belt a circuit has stopped takes nothing at all and may start taking again at any
    -- moment, so what feeds it is a dead end with somebody at the end of it. The front
    -- stack is theirs and must still be there when they want it, however long that is.
    local line = {}
    for n = 0, 4 do line[#line + 1] = world.place("transport-belt", n, 0, E) end
    local stopped = world.place("transport-belt", 5, 0, E)
    local behaviour = stopped.get_or_create_control_behavior()
    --[[@cast behaviour LuaTransportBeltControlBehavior]]
    behaviour.circuit_enable_disable = true
    behaviour.circuit_condition = {
      comparator = "=",
      first_signal = { type = "virtual", name = "signal-A" },
      constant = 1,
    }
    local source = world.place("constant-combinator", 5, 2, E)
    stopped.get_wire_connector(defines.wire_connector_id.circuit_red, true)
      .connect_to(source.get_wire_connector(defines.wire_connector_id.circuit_red, true))
    world.refresh()

    local feeding = line[#line]
    for n = 1, HANDED_WINDOW + 800 do
      after_ticks(n, function()
        line[1].get_transport_line(1).insert_at_back{ name = "iron-plate", count = 1 }
      end)
    end

    local first
    after_ticks(500, function()
      assert.are.equal(defines.entity_status.disabled_by_control_behavior, stopped.status,
        "the belt ahead was not actually switched off, so the rest proves nothing")
      first = front_id(feeding, 1)
      assert.is_not_nil(first, "nothing reached the belt feeding the stopped one")
    end)
    after_ticks(HANDED_WINDOW + 700, function()
      assert.are.equal(first, front_id(feeding, 1),
        "the stack the stopped belt is waiting for was shed out from under it")
      assert.is_true(world.loose() > 0,
        "nothing was shed at all, so the front stack staying put means nothing")
    end)
  end)
end)

describe("the lane beside a full one", function()
  ---A lone dead end with its ground built over, so that what comes off lane 1 has nowhere
  ---to go but the lane beside it. Lone on purpose: with no belt behind it, nothing can
  ---ever be queued against lane 2, which is the one thing besides the factory itself that
  ---makes the mod shed a lane it has seeded.
  ---@return LuaEntity belt
  ---@return LuaEntity[] chests
  local function crowded()
    set("belt_overflow_spill_reach", 2)
    world.stacking(3)
    local belt = world.place("transport-belt", 0, 0, E)
    local chests = {}
    for dx = -2, 3 do
      for dy = -2, 2 do
        if dx ~= 0 or dy ~= 0 then
          chests[#chests + 1] = world.place("steel-chest", dx, dy, defines.direction.north)
        end
      end
    end
    world.refresh()
    return belt, chests
  end

  it("keeps what the overflow puts on it rather than shedding it again", function()
    -- Spilling finds the nearest room there is, and on a crowded belt carrying one thing
    -- that is the empty lane alongside. That lane is a dead end too, so reading it the
    -- ordinary way sheds those stacks straight back off again: one belt handing the same
    -- items round in a circle, with the belt never emptying and the ground gaining nothing.
    local belt = crowded()
    for n = 1, 900 do
      after_ticks(n, function()
        belt.get_transport_line(1).insert_at_back({ name = "iron-plate", count = 4 }, 4)
      end)
    end

    local caught
    after_ticks(400, function()
      caught = belt.get_transport_line(2).get_item_count()
      assert.is_true(caught > 0,
        "nothing landed on the lane alongside, so this test is not testing anything")
    end)
    after_ticks(800, function()
      assert.is_true(belt.get_transport_line(2).get_item_count() >= caught,
        ("the lane alongside was shed back down from %d, which is the circle this is "
          .. "meant to stop"):format(caught))
    end)
  end)

  it("sheds again once the factory puts something on it", function()
    -- Holding it is right only while it holds nothing but this mod's leavings. The moment
    -- the factory itself puts something on that lane it is a working lane again, and a full
    -- working lane backs the line up exactly as any other would.
    local belt, chests = crowded()
    for n = 1, 1400 do
      after_ticks(n, function()
        belt.get_transport_line(1).insert_at_back({ name = "iron-plate", count = 4 }, 4)
      end)
    end

    after_ticks(400, function()
      assert.is_true(belt.get_transport_line(2).get_item_count() > 0,
        "nothing landed on the lane alongside")
      -- somewhere for what comes off to go, so that shedding can be seen rather than
      -- inferred from a lane that merely emptied
      for _, chest in pairs(chests) do
        if chest.valid then chest.destroy() end
      end
    end)
    for n = 420, 1400 do
      after_ticks(n, function()
        belt.get_transport_line(2).insert_at_back({ name = "copper-plate", count = 4 }, 4)
      end)
    end
    after_ticks(1450, function()
      assert.is_true(world.loose("copper-plate") > 0,
        "the lane alongside never shed anything once the factory started using it")
    end)
  end)

  it("stays buried while the heap that buried it is still there", function()
    -- What the overflow puts on the lane alongside is a heap of plates lying across the
    -- belt, and a belt under a heap does not carry on underneath it. So the factory's own
    -- items on that lane wait, however long the heap lasts: letting them through would be
    -- the belt tunnelling under its own spoil.
    set("belt_overflow_spill_reach", 2)
    local line = {}
    for n = 0, 3 do line[#line + 1] = world.place("transport-belt", n, 0, E) end
    for dx = 1, 6 do
      for dy = -2, 2 do
        if dy ~= 0 or dx > 3 then world.place("steel-chest", dx, dy, defines.direction.north) end
      end
    end
    world.refresh()
    for n = 1, 1200 do
      after_ticks(n, function()
        line[1].get_transport_line(1).insert_at_back{ name = "iron-plate", count = 1 }
        if n >= 420 then
          line[1].get_transport_line(2).insert_at_back{ name = "copper-plate", count = 1 }
        end
      end)
    end
    after_ticks(1250, function()
      assert.are.equal(0, world.loose("copper-plate"),
        "the copper was let out from under the heap of iron lying over its lane")
      assert.is_true(world.loose("iron-plate") > 0,
        "no iron reached the ground at all, so there is no heap in this story")
    end)
  end)

  it("is uncovered again once the heap is cleared", function()
    -- The other half of the same picture. The mod already watches for the ground opening
    -- up, because a spill landing nearer than the last one is a heap picked up, mined or
    -- built over, and that is what brings the taking hand home. The buried lane comes back
    -- with it, or a heap cleared by hand would leave the lane under it blocked for good.
    local belt = crowded()
    for n = 1, 1600 do
      after_ticks(n, function()
        belt.get_transport_line(1).insert_at_back({ name = "iron-plate", count = 4 }, 4)
      end)
    end

    after_ticks(400, function()
      assert.is_true(belt.get_transport_line(2).get_item_count() > 0,
        "nothing landed on the lane alongside, so nothing is buried")
      -- the player comes along and clears up: the heap goes, and so do the chests that
      -- were leaving nowhere else for it to go
      for _, thing in pairs(world.surface().find_entities_filtered{
          position = world.ORIGIN, radius = 40 }) do
        if thing.valid and (thing.type == "item-entity" or thing.name == "steel-chest") then
          thing.destroy()
        end
      end
    end)
    after_ticks(1650, function()
      assert.are.equal(0, belt.get_transport_line(2).get_item_count(),
        "the lane stayed buried after the heap over it had been cleared away")
    end)
  end)
end)
