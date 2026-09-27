--- Hearing about a belt nobody announced.
---
--- Every event the game raises for a belt appearing is raised because somebody chose to
--- raise it, and a script calling create_entity without raise_built chooses not to. What
--- hears those is the created_effect this mod puts on the belt prototypes, which belongs to
--- the prototype rather than to the caller and so fires whatever built the belt.
---
--- Nothing here calls world.refresh after the thing under test happens, except where a test
--- says outright that it is establishing what a full re-read thinks. Refreshing is the mod
--- reading the whole map, which is the thing these tests exist to stop it needing.
---
--- Every test here is counted in ticks, and that is the whole of what makes them worth
--- having. The arena is small enough that the background reading of the map comes round
--- within a couple of hundred ticks, so any test that gives the mod that long passes with
--- this feature ripped out -- as the end-to-end ones in lifecycle.lua do. One or two ticks
--- is a window only the trigger can meet. Every test below was checked by disabling the
--- handler and confirming it fails.
local world = require("test.ft.world")

local E = defines.direction.east
local S = defines.direction.south

before_each(world.clear)
after_each(function()
  -- sit_down as well as clear, because tests here move the player and fill its hands, and a
  -- character left standing in the arena blocks the next test's belts -- which is what
  -- world.stand_at's own comment warns about.
  world.sit_down()
  world.clear()
end)

---A belt conjured into place the way a careless script does it: nothing raised at all.
---@param name string
---@param dx number
---@param dy number
---@param direction defines.direction
---@param extra table?
---@return LuaEntity
local function conjure(name, dx, dy, direction, extra)
  local args = { name = name, position = world.at(dx, dy), direction = direction,
                 force = "player" }
  for key, value in pairs(extra or {}) do args[key] = value end
  local made = world.surface().create_entity(args)
  assert.is_not_nil(made, ("could not conjure a %s at %d,%d"):format(name, dx, dy))
  return made
end

---@param entity LuaEntity
---@return boolean
local function watched(entity)
  return storage.terminal_belts ~= nil
    and storage.terminal_belts[entity.unit_number] ~= nil
end

describe("a belt built without a word", function()
  it("is not judged in the tick it appears", function()
    -- Deliberately so. The trigger fires inside create_entity, before the engine has joined
    -- the belt to anything, and a belt whose neighbours are all unknown looks like a dead
    -- end whether it is one or not. What the handler does is write it down.
    local dead_end = conjure("transport-belt", 0, 0, E)
    assert.is_false(watched(dead_end),
      "the belt was judged inside the call that built it, where nothing can be known")
  end)

  it("is watched on the very next tick", function()
    local dead_end = conjure("transport-belt", 0, 0, E)
    after_ticks(1, function()
      assert.is_true(watched(dead_end),
        "a tick was not enough, so the mod is back to waiting for the background reading")
    end)
  end)

  it("is let go of again when something gives it somewhere to go", function()
    local dead_end = conjure("transport-belt", 0, 0, E)
    after_ticks(1, function()
      assert.is_true(watched(dead_end), "it was never watched, so this proves nothing")
      -- and now a way out, conjured just as quietly
      conjure("transport-belt", 1, 0, E)
    end)
    after_ticks(2, function()
      assert.is_false(watched(dead_end),
        "the belt is still watched as a dead end although it now hands over to another")
    end)
  end)

  it("is heard on a surface the mod has never seen", function()
    local elsewhere = world.elsewhere()
    local dead_end = elsewhere.create_entity{ name = "transport-belt",
      position = world.at(0, 0), direction = E, force = "player" }
    assert.is_not_nil(dead_end, "nothing was built on the other surface")
    after_ticks(1, function()
      assert.is_true(watched(dead_end), "a belt on another surface went unheard")
    end)
  end)

  it("is heard for every kind of belt there is", function()
    local made = {
      conjure("transport-belt", 0, 0, E),
      conjure("underground-belt", 0, 3, E, { type = "input" }),
      conjure("splitter", 0, 6.5, E),
      conjure("linked-belt", 0, 9, E),
    }
    after_ticks(1, function()
      for _, entity in ipairs(made) do
        assert.is_true(watched(entity),
          ("a %s built without a word went unheard"):format(entity.name))
      end
    end)
  end)

end)

describe("a belt a player builds by hand", function()
  -- The mod listened to on_built_entity for this until the trigger made it a second telling
  -- of the same news, and it is the commonest way a belt ever appears. So it gets its own
  -- test rather than riding on the silent ones: if the trigger ever stops firing for a player
  -- building out of the cursor, this is what says so.
  it("is watched a tick later, not in the tick it was built", function()
    world.stand_at(0, 3)
    world.hold("transport-belt")
    world.player().build_from_cursor{ position = world.at(0, 0), direction = E }
    local belt = world.surface().find_entity("transport-belt", world.at(0, 0))
    assert.is_not_nil(belt, "the player built nothing")
    assert.is_false(watched(belt),
      "judged inside the build, where the belt is not joined to anything yet")
    after_ticks(1, function()
      assert.is_true(watched(belt),
        "a belt a player built by hand is not watched, so nothing heard it")
    end)
  end)

  it("stops being watched a tick after the player extends the line", function()
    world.stand_at(0, 3)
    world.hold("transport-belt")
    world.player().build_from_cursor{ position = world.at(0, 0), direction = E }
    local first = world.surface().find_entity("transport-belt", world.at(0, 0))
    after_ticks(1, function()
      assert.is_true(watched(first), "it was never watched, so this proves nothing")
      world.player().build_from_cursor{ position = world.at(1, 0), direction = E }
    end)
    after_ticks(2, function()
      assert.is_false(watched(first),
        "the first belt is still a dead end although the player gave it somewhere to go")
    end)
  end)
end)

describe("a great many belts built in one tick", function()
  -- More than one tick's worth, so the queue has to carry the rest over. The point is that
  -- none are dropped, not that all are judged at once.
  local HOW_MANY = 400

  it("are all watched within a few ticks, none of them dropped", function()
    local made = {}
    for n = 0, HOW_MANY - 1 do
      -- A grid two tiles apart, so no belt touches another and every one of them is a dead
      -- end in its own right. Packed inside the arena rather than laid out in a long line,
      -- because world.clear only sweeps forty tiles around the middle of it: a line of four
      -- hundred belts running off the edge of that survives every later test's clear, and
      -- the first version of this quietly broke the rolling tests that run afterwards.
      made[#made + 1] = conjure("transport-belt",
        -19 + 2 * (n % 20), -19 + 2 * math.floor(n / 20), E)
    end
    assert.are.equal(HOW_MANY, #made, "the fixture did not build what it meant to")
    after_ticks(1, function()
      -- Asserting the budget on purpose, not by accident. A mod cloning a factory must not
      -- turn into one tick that judges everything, because a fixed amount of work per tick
      -- is what the rest of this mod is arranged around. If the budget is ever removed
      -- deliberately, this is the test to delete.
      local done = 0
      for _, entity in ipairs(made) do
        if watched(entity) then done = done + 1 end
      end
      assert.is_true(done > 0, "a tick judged none of them at all")
      assert.is_true(done < HOW_MANY,
        ("one tick judged all %d of them, so nothing is holding the work down"):format(HOW_MANY))
    end)
    after_ticks(6, function()
      local missed = 0
      for _, entity in ipairs(made) do
        if not watched(entity) then missed = missed + 1 end
      end
      assert.are.equal(0, missed,
        ("%d of %d belts were never looked at"):format(missed, HOW_MANY))
    end)
  end)
end)

--- A belt that turns to meet its only feeder, with a long run ahead of it.
---
--- One feeder is a corner, which flows, so the feeder has somewhere to go. A second feeder
--- makes both of them side loads, which have to wait for a gap and so are dead ends. That
--- is the one thing a loader appearing can change: a loader can only be built where there
--- was nothing, so a belt that gains a loader in front of it was already a dead end, and
--- what a loader really changes is the answer for whatever else feeds the belt it feeds.
---@return LuaEntity feeder the belt that turns out to be a side load
local function corner_with_room()
  local feeder = world.place("transport-belt", 1, -1, S)
  world.place("transport-belt", 1, 0, E)
  for n = 2, 16 do world.place("transport-belt", n, 0, E) end
  world.refresh()
  assert.is_false(watched(feeder),
    "the feeder was a dead end before anything was added, so this fixture proves nothing")
  return feeder
end

describe("a loader that becomes a second feeder", function()
  it("is what a full re-read of the map already thought", function()
    -- The premise, established on its own. If this fails then the rest of this block is
    -- testing the wrong thing rather than testing a notification.
    local feeder = corner_with_room()
    world.chest(-2, 0)
    world.loader("loader", -1, 0, E, "output")
    world.refresh()
    assert.is_true(watched(feeder),
      "a re-read of the map does not think the loader makes a side load of the feeder, so "
      .. "there is no gap here to close")
  end)

  -- A player and a script reach this by the same road now. The mod listens to no build event
  -- for a loader -- it listens to no build event for a belt either -- so both of them are
  -- heard by the trigger on the prototype, and both are heard a tick later. Before there was
  -- a trigger, neither was heard at all: onModifyEntity acted on the four belt types only, so
  -- an event naming a loader was dropped, and the background reading was the only cure.
  local WAYS = {
    {
      name = "a player builds it",
      build = function() world.loader("loader", -1, 0, E, "output") end,
    },
    {
      name = "a script conjures it, raising nothing",
      build = function() conjure("loader", -0.5, 0, E, { type = "output" }) end,
    },
  }

  for _, way in ipairs(WAYS) do
    it("is heard a tick after " .. way.name, function()
      local feeder = corner_with_room()
      after_ticks(1, function()
        -- A tick first, so the belts the fixture built have been through the queue and out
        -- of it. Without that wait they are still in it, and the tick after the loader
        -- appears re-judges the feeder for its own sake: the test would pass whether or not
        -- anything heard the loader at all.
        assert.is_false(watched(feeder), "the fixture settled into the wrong state")
        world.chest(-2, 0)
        way.build()
      end)
      after_ticks(2, function()
        assert.is_true(watched(feeder),
          "the loader was not heard, so the belt beside it is still thought to flow")
      end)
    end)
  end
end)

describe("a belt a construction robot builds", function()
  -- The path that has nothing to do with a script: a ghost, a roboport, and a robot that
  -- flies out and turns it into a belt.
  --
  -- Two things about the fixture are worth writing down, because both wasted a long time.
  -- A roboport's material slots are for repair packs; a robot fetches what it builds with
  -- from the storage and provider chests of the network, so a roboport stuffed with belts
  -- and no chest anywhere dispatches nobody. And a roboport will not send anybody out until
  -- its buffer is over recharge_minimum, which is 40MJ and fills at the 5MW its input flow
  -- limit allows, so the buffer is filled outright here. The network still has to exist: a
  -- roboport with a full buffer and no electric network at all reports low power for ever.
  it("is watched, and a robot is what built it", function()
    world.stand_at(25, 25)
    local pole = world.place("medium-electric-pole", 0, 4, defines.direction.north)
    local supply = world.place("electric-energy-interface", 2.5, 3.5, defines.direction.north)
    supply.power_production = 1e7
    local port = world.place("roboport", -0.5, 6.5, defines.direction.north)
    port.get_inventory(defines.inventory.roboport_robot)
      .insert{ name = "construction-robot", count = 5 }
    port.energy = 1e8
    assert.is_not_nil(pole, "no pole")

    -- Inside the roboport's logistics radius of 25, so the network can see what is in it.
    local store = world.place("storage-chest", 3, 6, defines.direction.north)
    store.get_inventory(defines.inventory.chest).insert{ name = "transport-belt", count = 10 }

    after_ticks(30, function()
      assert.is_not_nil(port.electric_network_id, "the roboport is on no electric network")
      local network = port.logistic_network
      assert.is_not_nil(network, "the roboport formed no logistic network")
      assert.is_true(network.get_item_count("transport-belt") > 0,
        "the network cannot see a single belt to build with, so no robot will move")
      local ghost = world.surface().create_entity{ name = "entity-ghost",
        inner_name = "transport-belt", position = world.at(0, 0), direction = E,
        force = "player" }
      assert.is_not_nil(ghost, "no ghost was laid down for the robot to build")
    end)

    -- Counted in ticks rather than waited out. A robot takes a while to arrive and there is
    -- no saying in advance which tick it lands on, so every tick of the window is looked at:
    -- the one the belt first exists on, and the one it is first watched on. What matters is
    -- the gap between them. Given six hundred ticks and no gap to measure, the background
    -- reading of the map finds the belt by itself and the test passes with this whole
    -- feature ripped out -- which is exactly what it did before it was written this way.
    local built_on, watched_on
    for n = 40, 600 do
      after_ticks(n, function()
        local belt = world.surface().find_entity("transport-belt", world.at(0, 0))
        if belt == nil then return end
        built_on = built_on or n
        if watched_on == nil and watched(belt) then watched_on = n end
      end)
    end

    after_ticks(601, function()
      assert.is_not_nil(built_on, "no robot ever built the ghost, so this proves nothing")
      assert.is_not_nil(watched_on,
        "the belt a robot built was never watched at all")
      assert.is_true(watched_on - built_on <= 2,
        ("the belt was built on tick %d and not watched until %d, %d ticks later: that is "
          .. "the background reading finding it, not anything hearing it built")
          :format(built_on, watched_on, watched_on - built_on))
    end)
  end)
end)

describe("a belt destroyed without a word", function()
  -- The other half. A created_effect reports a belt appearing and says nothing about one
  -- going away, so this is register_on_object_destroyed instead: the mod writes down where
  -- every belt it has seen stands, and the engine tells it when one of them is gone.
  --
  -- Counted in ticks like everything else here. The arena is small enough that the
  -- background reading finds these by itself within about five ticks, so a test that merely
  -- waits proves nothing at all.

  ---A line with somewhere to go: the first belt is not a dead end until the second goes.
  ---@return LuaEntity feeding
  ---@return LuaEntity gate
  local function line_with_a_gate()
    local feeding = conjure("transport-belt", 0, 0, E)
    local gate = conjure("transport-belt", 1, 0, E)
    for n = 2, 8 do conjure("transport-belt", n, 0, E) end
    return feeding, gate
  end

  it("leaves the belt behind it watched, on the tick after it goes", function()
    local feeding, gate = line_with_a_gate()
    local gone_on, watched_on
    after_ticks(2, function()
      assert.is_false(watched(feeding),
        "the belt had nowhere to go before anything was destroyed")
      gate.destroy()
      gone_on = 2
    end)
    for n = 3, 40 do
      after_ticks(n, function()
        if watched_on == nil and watched(feeding) then watched_on = n end
      end)
    end
    after_ticks(41, function()
      assert.is_not_nil(watched_on,
        "the belt left with nowhere to go was never watched at all")
      assert.is_true(watched_on - gone_on <= 2,
        ("destroyed on tick %d and not watched until %d, %d ticks later: that is the "
          .. "background reading finding it rather than anything hearing it destroyed")
          :format(gone_on, watched_on, watched_on - gone_on))
    end)
  end)

  it("is let go of itself, rather than remembered as a dead end", function()
    local dead_end = conjure("transport-belt", 0, 6, E)
    local unit_number
    after_ticks(1, function()
      assert.is_true(watched(dead_end), "it was never watched, so this proves nothing")
      unit_number = dead_end.unit_number
      dead_end.destroy()
    end)
    after_ticks(4, function()
      assert.is_nil(storage.terminal_belts[unit_number],
        "the mod is still watching a belt that no longer exists")
    end)
  end)

  it("does not have its neighbourhood read twice when it was mined", function()
    -- An ordinary removal is reported while the belt is still there and is dealt with then.
    -- The destruction notice arrives for it a tick later anyway, since the registration
    -- cannot be cancelled, and this is the entry that stops it doing the work again.
    local feeding, gate = line_with_a_gate()
    world.stand_at(1, 3)
    after_ticks(2, function()
      assert.is_false(watched(feeding), "the fixture settled into the wrong state")
      local unit_number = gate.unit_number
      assert.is_true(world.player().mine_entity(gate, true), "it would not be mined")
      assert.is_true(watched(feeding),
        "mining was not heard at once, which is what the pre-mined events are for")
      local remembered = false
      for _, here in pairs(storage.belt_positions or {}) do
        if here[unit_number] ~= nil then remembered = true end
      end
      assert.is_false(remembered,
        "the mined belt is still written down, so its destruction notice will re-read a "
        .. "neighbourhood that has already been read")
    end)
  end)
end)

describe("a belt the mod has never heard of", function()
  -- There is one way for this to happen: another mod assigning over the created_effect on a
  -- prototype instead of appending to it, so belts made from it are reported by nothing. The
  -- background reading will not find them either, since it goes over what has been written
  -- down rather than searching the ground.
  --
  -- It is not quite true that nothing can find them, though, and the difference is worth
  -- pinning down. Judging a belt means looking at the belts around it, and every belt looked
  -- at is written down. So an unheard belt standing in the right relation to a belt that *is*
  -- heard gets picked up as a side effect of that one being judged.
  --
  -- Forgetting a belt is how that is arranged here. It leaves the mod in exactly the state it
  -- would be in for a belt it had never heard of: not written down, and not watched.
  ---@param entity LuaEntity
  local function forget(entity)
    for _, here in pairs(storage.belt_positions or {}) do
      here[entity.unit_number] = nil
    end
    storage.terminal_belts[entity.unit_number] = nil
    for _, here in pairs(storage.belt_positions or {}) do
      assert.is_nil(here[entity.unit_number], "the belt is still written down")
    end
  end

  ---@param entity LuaEntity
  ---@return boolean
  local function remembered(entity)
    for _, here in pairs(storage.belt_positions or {}) do
      if here[entity.unit_number] ~= nil then return true end
    end
    return false
  end

  it("is found again when something it feeds is built beside it", function()
    local feeder = conjure("transport-belt", 0, 0, E)
    after_ticks(1, function()
      assert.is_true(remembered(feeder), "it was never written down, so this proves nothing")
      forget(feeder)
      -- Something for it to feed. Judging this one looks at whatever feeds it, and looking at
      -- a belt is what writes it down.
      conjure("transport-belt", 1, 0, E)
    end)
    after_ticks(2, function()
      assert.is_true(remembered(feeder),
        "a belt the mod had lost was not picked up by building the belt it feeds")
    end)
  end)

  it("is found again when another belt into the same place is built", function()
    -- Two feeders into one belt, which is the side load the mod cares about: each of them
    -- changes the other's answer, so judging one looks at the other.
    local first = conjure("transport-belt", 0, 10, E)
    conjure("transport-belt", 1, 10, E)
    after_ticks(1, function()
      assert.is_true(remembered(first), "it was never written down, so this proves nothing")
      forget(first)
      conjure("transport-belt", 1, 9, defines.direction.south)
    end)
    after_ticks(2, function()
      assert.is_true(remembered(first),
        "a belt the mod had lost was not picked up by building another into the same belt")
    end)
  end)

  it("is found when any mod names the spot, which is the wider net", function()
    -- refreshPosition judges every belt within a tile and a half rather than following the
    -- joins, so it reaches the ones the neighbour check does not -- including a belt that
    -- other belts merely feed. It is what the remote calls and belt-overflow-changed do, and
    -- what the destruction notice does with the position it remembered, so it is also how a
    -- lost belt gets picked up when a neighbour of it is taken away.
    local target = conjure("transport-belt", 1, 30, E)
    after_ticks(1, function()
      assert.is_true(remembered(target), "it was never written down, so this proves nothing")
      forget(target)
      script.raise_event("belt-overflow-changed", { position = world.at(1, 30) })
      assert.is_true(remembered(target),
        "naming the spot did not pick up the belt standing on it")
    end)
  end)

  it("is not found when all that is built is something feeding it", function()
    -- The limit, and it is worth having written down rather than discovered later. Judging a
    -- belt looks at what feeds it and at the other feeders of what it feeds, but never at
    -- what it feeds. Building into an unheard belt therefore tells the mod nothing about it,
    -- because that belt's own answer has not changed.
    local target = conjure("transport-belt", 1, 20, E)
    after_ticks(1, function()
      assert.is_true(remembered(target), "it was never written down, so this proves nothing")
      forget(target)
      conjure("transport-belt", 0, 20, E)
    end)
    after_ticks(2, function()
      assert.is_false(remembered(target),
        "this passing would be good news: building a belt into a lost one has started "
        .. "picking it up, and the note above is out of date")
    end)
  end)
end)

describe("a loader itself", function()
  it("is never watched, whatever is or is not in front of it", function()
    -- The mod has no opinion about loaders and must not acquire one by accident. A loader
    -- reaches the same code a belt does now, and everything that reads a watched belt --
    -- how many lanes it has, what is on them -- has no answer for a loader. Asked anyway,
    -- it would be called a two-lane dead end and polled forever.
    world.chest(3, 0)
    local loader = world.loader("loader", 1, 0, E, "input")
    local quiet = conjure("loader", 1, 6, E, { type = "input" })
    after_ticks(2, function()
      assert.is_false(watched(loader), "a loader a player built is being watched as a belt")
      assert.is_false(watched(quiet), "a loader a script built is being watched as a belt")
    end)
    -- And again once the background reading has been round. A loader is written down like a
    -- belt, so the reading offers it up along with the belts, and judging one would call it a
    -- two-lane dead end and start shedding what it carries onto the ground. Two ticks only
    -- covers the drain; this covers the reading, which is the path that actually did it. The
    -- arena holds a handful of belts, so 200 ticks is many cycles of it.
    after_ticks(200, function()
      assert.is_false(watched(loader),
        "the background reading judged a loader a player built and is watching it as a belt")
      assert.is_false(watched(quiet),
        "the background reading judged a loader a script built and is watching it as a belt")
    end)
  end)
end)
