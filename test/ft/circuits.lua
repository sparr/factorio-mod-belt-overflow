--- A belt switched off by a circuit condition.
---
--- A belt that has been switched off is doing what it was told, so it keeps what is on it
--- for as long as the condition stays false. What is behind it is a different matter: those
--- belts have nowhere to put anything, and are dead ends for as long as this one is off.
local world = require("test.ft.world")

local E = defines.direction.east

before_each(world.clear)
after_each(world.clear)

---A line of belts running east with one of them wired to a combinator that never satisfies
---its condition, so that one is switched off and the rest are not.
---
---The switched off belt sits in the middle rather than at the end, so that everything the
---mod does here is about the circuit and not about running out of belt.
---@param at integer which belt along the line is the switched off one
---@return LuaEntity[] belts
---@return LuaEntity switched_off
---@return LuaEntity feeding the belt immediately behind it
local function switched_off_line(at)
  at = at or 5
  local belts = {}
  for n = 0, 6 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
  local last = belts[at]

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
  return belts, last, belts[at - 1]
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

  ---Only the belts up to and including the switched off one are fed, so that anything found
  ---past it got there by itself.
  ---@param belts LuaEntity[]
  local function feed_up_to_it(belts)
    local upstream = {}
    for n = 1, 5 do upstream[#upstream + 1] = belts[n] end
    world.feed(upstream)
  end

  it("keeps its own items, since it was told to stop", function()
    local belts, last = switched_off_line()
    local held
    feed_up_to_it(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      -- Its own count is the claim: the mod takes nothing off a belt that was told to
      -- stop. Where things are lying cannot settle it, because the belt behind this one is
      -- a dead end and its pile spreads past here.
      held = last.get_transport_line(1).get_item_count()
        + last.get_transport_line(2).get_item_count()
      assert.is_true(held > 0, "the switched off belt never got anything to hold")
    end)
    after_ticks(world.FEED + world.SETTLE + 120, function()
      assert.are.equal(held, last.get_transport_line(1).get_item_count()
        + last.get_transport_line(2).get_item_count(),
        "a belt that was switched off was emptied while it sat there")
    end)
  end)

  it("makes a dead end of the belt feeding it, which overflows beside itself", function()
    local belts, _, feeding = switched_off_line()
    feed_up_to_it(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_not_nil(storage.terminal_belts[feeding.unit_number],
        "the belt feeding a switched off one was never taken for a dead end")
      assert.is_true(world.loose_near(4, 0, 0.9) > 0,
        "nothing came off the belt feeding one that had been switched off")
      -- and it is that belt doing it, not one further back
      assert.are.equal(0, world.loose_near(2, 0, 0.9),
        "something came off a belt two or more back from the one switched off")
    end)
  end)

  it("leaves the belts past the switched off one alone, since nothing reaches them",
    function()
      local belts = switched_off_line()
      feed_up_to_it(belts)
      after_ticks(world.FEED + world.SETTLE, function()
        assert.are.equal(0, world.loose_near(6, 0, 0.9),
          "something came off the far end, which nothing can be reaching")
      end)
    end)

  it("makes a dead end of a belt side loading into it too", function()
    -- Arriving from the side is the same problem as arriving from behind: a belt that has
    -- been told to stop takes nothing, whichever way it is offered.
    local _, last = switched_off_line()
    local side = world.place("transport-belt", 4, -1, defines.direction.south)
    world.refresh()
    world.feed({ side })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.are.equal(defines.entity_status.disabled_by_control_behavior, last.status,
        "the belt was not actually switched off, so the rest proves nothing")
      assert.is_not_nil(storage.terminal_belts[side.unit_number],
        "a belt side loading into a switched off one was never taken for a dead end")
      -- That it is being emptied, rather than where what comes off ends up. The spot this
      -- belt aims at is the switched off belt itself, so while that one has any room the
      -- overflow goes onto it and never reaches the ground -- which is a fine place for it
      -- to go, and makes counting what is lying about a poor test of whether the mod is
      -- doing anything.
      local carrying = side.get_transport_line(1).get_item_count()
        + side.get_transport_line(2).get_item_count()
      assert.is_true(carrying < 8,
        ("the side belt is carrying %d and is not being emptied at all"):format(carrying))
    end)
  end)
end)

describe("a belt wired up after the mod has already looked at the line", function()
  it("is noticed when a blueprint carrying the condition is stamped over it", function()
    -- Stamping a blueprint over a belt that is already standing there does not build
    -- anything: it pastes the settings, and the game says so in an event of its own. That
    -- is one of the three moments a condition can arrive by that the mod can hear.
    local belts = {}
    for n = 0, 6 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
    local feeding = belts[4]

    -- a belt away from the line, wearing the condition, to take a blueprint of
    local pattern = world.place("transport-belt", 0, 8, E)
    local behaviour = pattern.get_or_create_control_behavior()
    --[[@cast behaviour LuaTransportBeltControlBehavior]]
    behaviour.circuit_enable_disable = true
    behaviour.circuit_condition = { comparator = "=",
      first_signal = { type = "virtual", name = "signal-A" }, constant = 1 }

    world.stand_at(1, 3)
    local player = world.player()
    player.cursor_stack.set_stack{ name = "blueprint" }
    player.cursor_stack.create_blueprint{ surface = world.surface(), force = player.force,
      area = { { world.ORIGIN.x - 2, world.ORIGIN.y + 6 },
               { world.ORIGIN.x + 2, world.ORIGIN.y + 10 } }, include_entities = true }
    assert.is_true(player.cursor_stack.is_blueprint_setup(), "nothing went into the blueprint")

    world.refresh()
    assert.is_nil(storage.terminal_belts[feeding.unit_number],
      "a belt in the middle of a working line was already being watched")

    player.build_from_cursor{ position = world.at(4, 0) }
    local pasted = belts[5].get_control_behavior()
    --[[@cast pasted LuaTransportBeltControlBehavior]]
    assert.is_true(pasted.circuit_enable_disable,
      "the blueprint did not put the condition on the belt, so the rest proves nothing")
    assert.is_not_nil(storage.terminal_belts[feeding.unit_number],
      "stamping the condition on did not make the mod look at what feeds it")
  end)

  it("is noticed when the setting is pasted onto it", function()
    -- Nothing tells a mod that a wire has been connected or a condition set, so a belt
    -- that becomes circuit controlled after the mod last read the map would otherwise be
    -- invisible, and the belts feeding it would go on thinking they had somewhere to put
    -- things. Three moments are heard: a player closing the window they set the condition
    -- in, settings copied from another entity, and a blueprint pasted over it. Only the
    -- second can be brought about from a test, since the window closing cannot be raised
    -- by a script and a blueprint paste needs a player holding one.
    local belts = {}
    for n = 0, 6 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
    world.refresh()
    local feeding = belts[4]
    assert.is_nil(storage.terminal_belts[feeding.unit_number],
      "a belt in the middle of a working line was already being watched")

    -- a belt off to one side, set up to be switched off, to copy the settings from
    local pattern = world.place("transport-belt", 0, 6, E)
    local behaviour = pattern.get_or_create_control_behavior()
    --[[@cast behaviour LuaTransportBeltControlBehavior]]
    behaviour.circuit_enable_disable = true
    behaviour.circuit_condition = { comparator = "=",
      first_signal = { type = "virtual", name = "signal-A" }, constant = 1 }
    -- still nothing heard: the mod has no way to know that happened
    assert.is_nil(storage.terminal_belts[feeding.unit_number],
      "the mod somehow heard about a condition being set on another belt")

    belts[5].copy_settings(pattern, world.player())
    assert.is_not_nil(storage.terminal_belts[feeding.unit_number],
      "pasting the setting on did not make the mod look at what feeds it")
  end)
end)

describe("a circuit condition", function()
  it("stops the belt it is wired to and no other", function()
    -- Worth knowing rather than assuming, because the mod treats every belt separately: if
    -- one condition stopped a whole run, a great deal of that would be wrong.
    local run = {}
    for n = 0, 6 do run[#run + 1] = world.place("transport-belt", n, 0, E) end
    local wired = run[4]
    local behaviour = wired.get_or_create_control_behavior()
    --[[@cast behaviour LuaTransportBeltControlBehavior]]
    behaviour.circuit_enable_disable = true
    behaviour.circuit_condition = { comparator = "=",
      first_signal = { type = "virtual", name = "signal-A" }, constant = 1 }
    local source = world.place("constant-combinator", 3, 2, defines.direction.north)
    wired.get_wire_connector(defines.wire_connector_id.circuit_red, true)
      .connect_to(source.get_wire_connector(defines.wire_connector_id.circuit_red, true))
    world.refresh()
    world.feed(run)
    after_ticks(120, function()
      for index, belt in ipairs(run) do
        if belt == wired then
          assert.are.equal(defines.entity_status.disabled_by_control_behavior, belt.status,
            "the wired belt was not stopped")
        else
          assert.are.equal(defines.entity_status.working, belt.status,
            ("the belt at %d stopped as well, so one condition stops more than one belt")
              :format(index - 1))
        end
      end
      -- and things still move along the part of the line past it
      assert.is_true(world.on_belts({ run[7] }) > 0,
        "nothing reached the far end, so the whole line had stopped")
    end)
  end)
end)

describe("a belt wired up with nothing raised at all", function()
  --- How long to leave the fixture standing before touching the wire.
  ---
  --- The whole point of the test, and it was missing. Everything a test body does happens in
  --- one tick, and every belt built in it is written down by the trigger and judged by the
  --- drain at the top of the next one -- neighbourhood and all. So a wire connected in the
  --- body is a wire that is already on when the drain comes round, and the drain finds it.
  --- That is what this test used to measure: it passed for years of commits while the
  --- background reading was fetching nothing at all and could not have found anything.
  ---
  --- Waiting first is what separates the two. By the time the wire goes on, every build has
  --- drained, every belt has been judged, and nothing in the game will mention the wire, so
  --- the only thing left that can notice is the reading.
  local SETTLED = 120

  it("is found when the mod next reads the map", function()
    -- Connecting a wire raises no event, and neither does setting a condition. The window
    -- closing and a setting being pasted are heard, but a script that does it directly is
    -- not, and there is nothing in the game that could be listened for instead. What finds
    -- it is the mod reading the belts it has written down in the background, which it
    -- undertakes to get all the way round in under twenty seconds on a real save.
    local belts = {}
    for n = 0, 6 do belts[#belts + 1] = world.place("transport-belt", n, 0, E) end
    -- Built now rather than beside the wire, so that nothing whatever is created in the tick
    -- the condition is set: a combinator raises no trigger this mod hears, but a test that
    -- rests on that is a test resting on something it does not assert.
    local source = world.place("constant-combinator", 0, 2, E)
    world.refresh()
    local feeding = belts[4]
    local last = belts[5]

    after_ticks(SETTLED, function()
      assert.is_nil(storage.terminal_belts[feeding.unit_number],
        "a belt in the middle of a working line was already being watched")

      local behaviour = last.get_or_create_control_behavior()
      --[[@cast behaviour LuaTransportBeltControlBehavior]]
      behaviour.circuit_enable_disable = true
      behaviour.circuit_condition = { comparator = "=",
        first_signal = { type = "virtual", name = "signal-A" }, constant = 1 }
      last.get_wire_connector(defines.wire_connector_id.circuit_red, true)
        .connect_to(source.get_wire_connector(defines.wire_connector_id.circuit_red, true))
      -- and nothing is said about any of that
      assert.is_nil(storage.terminal_belts[feeding.unit_number],
        "the mod somehow heard a wire being connected")
    end)

    -- Fed from after the wire goes on, so that the line is pressing on the switched off belt
    -- when the reading comes round and there is something to shed once it does.
    for n = SETTLED + 1, SETTLED + world.FEED, 4 do
      after_ticks(n, function() world.fill(belts) end)
    end

    after_ticks(SETTLED + world.FEED + world.SETTLE + world.RESCAN, function()
      assert.are.equal(defines.entity_status.disabled_by_control_behavior, last.status,
        "the belt was not actually switched off, so the rest proves nothing")
      assert.is_not_nil(storage.terminal_belts[feeding.unit_number],
        "reading the map again did not find the belt feeding a switched off one")
      assert.is_true(world.loose_near(4, 0, 0.9) > 0,
        "nothing came off the belt feeding one that had been switched off")
    end)
  end)
end)
