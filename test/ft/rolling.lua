--- Spreading the looks out.
---
--- The mod does not look at every belt it is watching every tick. Belts that have shed
--- something lately are read on their own beat, and the rest are read a slice at a time,
--- so that what watching a map costs is set by how often the whole list may be walked
--- rather than by how long the list is.
---
--- What that must not cost is any belt's turn. These build more dead ends than the slice
--- holds and ask that every one of them is emptied, and that one that jams long after the
--- mod has settled down is picked up as readily as one that was jammed from the start.
local world = require("test.ft.world")

local E = defines.direction.east

before_each(world.clear)
after_each(world.clear)

---A row of short dead ends, each far enough from the next to have its own patch of ground.
---@param count integer
---@return LuaEntity[][] runs
local function dead_ends(count)
  local runs = {}
  for n = 1, count do
    local y = n * 3
    local run = {}
    for x = 0, 2 do run[#run + 1] = world.place("transport-belt", x, y, E) end
    runs[#runs + 1] = run
  end
  world.refresh()
  return runs
end

describe("a map with more dead ends than one look covers", function()
  it("empties every one of them, not the first few", function()
    local runs = dead_ends(24)
    for _, run in ipairs(runs) do world.feed(run) end
    after_ticks(world.FEED + world.SETTLE, function()
      local quiet = {}
      for n = 1, #runs do
        if world.loose_near(3, n * 3, 1.2) == 0 then quiet[#quiet + 1] = n end
      end
      assert.are.equal(0, #quiet,
        ("%d of %d dead ends never shed anything, the first being number %s"):format(
          #quiet, #runs, tostring(quiet[1])))
    end)
  end)
end)

describe("a belt that jams long after the mod has settled down", function()
  it("is picked up all the same", function()
    -- The far end takes everything to begin with, so this belt is watched but has nothing
    -- to do for hundreds of ticks and has long since dropped off whatever list the busy
    -- ones are kept on. Then the chest fills, the loader stops taking, and it has to come
    -- back to it.
    local run = {}
    for x = 0, 4 do run[#run + 1] = world.place("transport-belt", x, 0, E) end
    world.loader("loader-1x1", 5, 0, E, "input")
    local chest = world.chest(6, 0)
    world.refresh()
    local inventory = chest.get_inventory(defines.inventory.chest)
    --[[@cast inventory LuaInventory]]
    -- one slot, so it fills while the test is still young and stays full afterwards
    inventory.set_bar(2)

    local FLOWING = 300
    local JAMMED = 900
    for n = 1, JAMMED, 4 do
      after_ticks(n, function() world.fill(run) end)
    end
    after_ticks(FLOWING, function()
      assert.is_false(inventory.is_full(), "the chest filled sooner than this test expects")
      assert.are.equal(0, world.loose(),
        "something came off a belt whose far end was taking everything")
    end)
    after_ticks(JAMMED + world.SETTLE, function()
      assert.is_true(inventory.is_full(), "the chest never filled, so the belt never jammed")
      assert.is_true(world.loose() > 0,
        "the belt jammed long after the mod had settled down and it never came back to it")
    end)
  end)
end)

describe("reading the map again", function()
  it("can pick up a chunk iterator where it left off", function()
    -- The background reading normally walks the belts it has written down rather than the
    -- map, and only falls back to walking chunks when another mod has assigned over the
    -- trigger this one puts on the belt prototypes -- because a belt that no longer reports
    -- itself has to be discovered rather than merely revisited.
    --
    -- That fallback keeps its place as a count of chunks rather than as a list of them, and
    -- makes the iterator again from that count whenever it has lost it: after a save is
    -- loaded, or after the surface it was walking went away. It only works while a fresh
    -- iterator gives the same chunks in the same order as the one before it, which is an
    -- assumption about the engine rather than about this mod, so it is worth holding on to
    -- whether or not the fallback is the path normally taken.
    local surface = world.surface()
    local held = surface.get_chunks()
    local seen = {}
    for _ = 1, 5 do
      local chunk = held()
      assert.is_not_nil(chunk, "the surface has fewer than five chunks to walk")
      seen[#seen + 1] = chunk
    end
    after_ticks(30, function()
      -- the one it was holding is still good a moment later
      local next_one = held()
      assert.is_not_nil(next_one, "the iterator gave up after being kept for a while")
      -- and one made afresh and wound past the five already seen agrees about the sixth
      local again = surface.get_chunks()
      for n = 1, 5 do
        local chunk = again()
        assert.are.equal(seen[n].x, chunk.x, ("chunk %d came out somewhere else"):format(n))
        assert.are.equal(seen[n].y, chunk.y, ("chunk %d came out somewhere else"):format(n))
      end
      local sixth = again()
      assert.are.equal(next_one.x, sixth.x, "winding a fresh iterator forward went elsewhere")
      assert.are.equal(next_one.y, sixth.y, "winding a fresh iterator forward went elsewhere")
    end)
  end)
end)

describe("which way the map is read again", function()
  it("walks the belts it has written down, not the chunks, unless something is deaf", function()
    -- The cheap reading looks again at belts the mod has met, and that is enough because it
    -- meets all of them. The expensive one walks chunks and can meet a belt it has never
    -- heard of, which is only wanted when a prototype has lost the trigger that reports it.
    assert.is_falsy(storage.scan_the_whole_map,
      "the map is being walked chunk by chunk although every prototype still carries the "
      .. "trigger, which is the expensive reading for no reason")
    local belt = world.place("transport-belt", 0, 0, E)
    -- A tick, because nothing is judged inside the call that builds it any more: the trigger
    -- writes the belt down for the drain and the drain runs at the top of the next tick.
    after_ticks(1, function()
      local remembered = false
      for _, here in pairs(storage.belt_positions or {}) do
        if here[belt.unit_number] ~= nil then remembered = true end
      end
      assert.is_true(remembered,
        "a belt the mod has judged is not written down, so the cheap reading would never "
        .. "come back to it")
    end)
  end)
end)
