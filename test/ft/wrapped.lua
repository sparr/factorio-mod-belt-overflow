--- What one wrapped item id costs, simulated by forging the collision it would cause.
---
--- test/probe/ids.sh measured ids as one monotonic counter per map, so a reused id means
--- the counter has gone all the way round `uint32` -- two thousand hours of play on the
--- megabase measured -- and then handed a new stack the exact id a watched lane wrote
--- down at its last reading. The engine's own behaviour at the top of the counter cannot
--- be reached from here; what can be is the mod's, because everything the collision
--- changes is in the mod's memory of the lane. The reading trusts `expect[line]` to name
--- the stack it saw last time and `heads[line]` to say where that stack stood, so a
--- collision is exactly: a different stack wearing the expected id, judged against the
--- departed stack's position. This test writes that state directly and watches what one
--- reading makes of it.
---
--- Predicted from the reading: the forged position reads as creep at or below zero, the
--- lane is judged stuck, and one stack comes off a belt that was working -- then the
--- reading writes down the new stack's true id and position, so the next one is honest.
--- The claims worth pinning are that the cost is real but bounded: something is shed, the
--- shedding stops by itself, the line goes on delivering, and nothing is minted or lost.
local world = require("test.ft.world")

local E = defines.direction.east

before_each(world.clear)
after_each(world.clear)

describe("an item id that has come round again", function()
  it("costs a stack or two and a reading, and nothing more", function()
    -- Four express belts into six yellow ones into a loader and a chest, fed at 0.1 items
    -- a tick against the yellow belt lane's 0.125: under capacity, so the join creeps
    -- freely and the mod, judging honestly, sheds nothing at all.
    local express, all = {}, {}
    for n = 0, 3 do
      express[#express + 1] = world.place("express-transport-belt", n, 0, E)
      all[#all + 1] = express[#express]
    end
    for n = 4, 9 do all[#all + 1] = world.place("transport-belt", n, 0, E) end
    all[#all + 1] = world.loader("loader-1x1", 10, 0, E, "input")
    local chest = world.chest(11, 0)
    world.refresh()

    local fed = 0
    for n = 1, 1400, 10 do
      after_ticks(n, function()
        local line = express[1].get_transport_line(1)
        if line.insert_at_back{ name = "iron-plate", count = 1 } then fed = fed + 1 end
      end)
    end

    after_ticks(400, function()
      assert.are.equal(0, world.loose(),
        "an under-capacity line shed something before any id was forged")
      local watched = 0
      for _, belt in ipairs(express) do
        if storage.terminal_belts[belt.unit_number] then watched = watched + 1 end
      end
      assert.is_true(watched > 0, "no express belt is watched, so there is nothing to forge")
    end)

    -- The collision, re-forged every tick until a reading consumes it, because nothing
    -- can force a reading from here and a single forge could be spoiled by the front
    -- stack departing first. Stops the tick the first shed shows, so the honest state
    -- the shedding reading wrote down is left alone from then on -- at worst one stale
    -- forge from the same tick survives it, which is why the claim below says a stack
    -- or two rather than exactly one.
    local forged_done = false
    for n = 420, 560 do
      after_ticks(n, function()
        if forged_done then return end
        if world.loose() > 0 then forged_done = true return end
        for _, belt in ipairs(express) do
          local entry = storage.terminal_belts[belt.unit_number]
          if entry then
            local front = belt.get_transport_line(1).get_detailed_contents()[1]
            if front then
              entry.expect = entry.expect or {}
              entry.heads = entry.heads or {}
              entry.expect[1] = front.unique_id
              -- where the departed stack was remembered standing: at the very end
              entry.heads[1] = 0
            end
          end
        end
      end)
    end

    local shed, chest_then
    after_ticks(900, function()
      shed = world.loose()
      chest_then = chest.get_inventory(defines.inventory.chest).get_item_count("iron-plate")
      assert.is_true(shed > 0,
        "the forged collision was never misread, so this simulates nothing")
      assert.is_true(shed <= 2, ("one collision shed %d items, which is not bounded"):format(shed))
    end)

    after_ticks(1400, function()
      assert.are.equal(shed, world.loose(),
        "the shedding went on after the reading had honest state again")
      local chest_now = chest.get_inventory(defines.inventory.chest).get_item_count("iron-plate")
      assert.is_true(chest_now > chest_then,
        "the line stopped delivering after the misread")
      assert.are.equal(fed, chest_now + world.on_belts(all) + world.loose(),
        ("%d items went on; %d arrived, %d riding, %d on the ground"):format(
          fed, chest_now, world.on_belts(all), world.loose()))
    end)
  end)
end)
