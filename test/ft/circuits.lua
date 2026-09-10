--- A belt switched off by a circuit condition.
---
--- This is a known gap rather than a puzzle. The mod decides whether a belt is the end of
--- the line by looking at what is built around it, and a belt that has been switched off
--- still has a belt ahead of it, so nothing is ever spilled: the items sit there for as
--- long as the condition stays false. A player watching it sees a full belt going nowhere,
--- which is the thing the mod exists to deal with.
---
--- Expect this to fail until the mod learns to ask whether a belt is running as well as
--- what is next to it.
local world = require("test.ft.world")

local E = defines.direction.east

before_each(world.clear)
after_each(world.clear)

---A line of belts running east, the last of which is wired to a combinator that never
---satisfies its condition, so it is switched off.
---@return LuaEntity[] belts
---@return LuaEntity switched_off
local function switched_off_line()
  local belts = {}
  for n = 0, 3 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
  local last = belts[#belts]

  local behaviour = last.get_or_create_control_behavior()
  --[[@cast behaviour LuaTransportBeltControlBehavior]]
  behaviour.circuit_enable_disable = true
  behaviour.circuit_condition = {
    comparator = "=",
    first_signal = { type = "virtual", name = "signal-A" },
    constant = 1,
  }

  -- an empty combinator sends nothing, so signal-A is zero and the condition never holds
  local source = world.place("constant-combinator", 0, 2, E)
  last.get_wire_connector(defines.wire_connector_id.circuit_red, true)
    .connect_to(source.get_wire_connector(defines.wire_connector_id.circuit_red, true))

  world.refresh()
  return belts, last
end

describe("a belt a circuit has switched off", function()
  it("is switched off, and the belts behind it fill up", function()
    local belts, last = switched_off_line()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.are.equal(defines.entity_status.disabled_by_control_behavior, last.status,
        "the belt was not actually switched off, so the rest proves nothing")
      assert.is_true(world.on_belts(belts) > 0, "nothing piled up on the line")
    end)
  end)

  it("overflows, because its items are going nowhere", function()
    local belts = switched_off_line()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0,
        "a belt switched off by a circuit held its items instead of overflowing")
    end)
  end)
end)
