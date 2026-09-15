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

-- There were four tests here about the lane beside a full one, and about a heap grown
-- across a belt burying whatever was using the lane under it. Both are gone, and neither
-- was ever a thing the mod set out to do: spilling put overflow on the lane alongside
-- because that lane was the nearest room it could find, and the burying was the least bad
-- way of living with it -- a lane reading the ordinary way would have shed those stacks
-- straight back off again, one belt handing the same items round in a circle.
--
-- Nothing lands on a belt by accident any more. The spill is told not to touch belts at
-- all, and what goes onto one is put there deliberately, afterwards, out of what landed on
-- the ground -- never onto the belt the overflow came off. So there is no seeding to
-- forgive and nothing to be buried under.
