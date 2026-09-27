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
local W = defines.direction.west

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

describe("how the map is read again", function()
  it("walks the belts it has written down, so a belt it has met is one it comes back to", function()
    -- The reading steps through what the mod has written down rather than searching the
    -- ground, which is only sound because everything gets written down: refreshData walks
    -- every chunk when the mod arrives, and the trigger on the prototypes reports every belt
    -- built afterwards. A belt that is never written down is never looked at again, and that
    -- is now the whole of what happens if another mod assigns over the trigger.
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
      -- And that the engine will hand it back, which is the half that cannot be taken on
      -- trust. game.get_entity_by_unit_number answers nil for every belt there is unless the
      -- prototype carries "get-by-unit-number" -- the engine says as much: "nil if entity
      -- with such number was not found or prototype does not have
      -- EntityPrototypeFlags::get-by-unit-number flag set" -- and no belt prototype in the
      -- base game sets it. data-final-fixes adds it.
      --
      -- Without the flag the reading walked its whole list every cycle and judged nothing,
      -- for as long as it had been walking belts rather than chunks, and the suite stayed
      -- green throughout. This one assertion is what that cost, so it is made here where the
      -- mechanism is named rather than left to the end-to-end test in circuits.lua.
      local back = game.get_entity_by_unit_number(belt.unit_number)
      assert.is_not_nil(back,
        "the engine would not hand a belt back by its number, so reading the map again "
        .. "fetches nothing and every gap it exists to close is permanent")
      assert.are.equal(belt.unit_number, back.unit_number,
        "the engine handed back something other than the belt asked for")
    end)
  end)
end)

describe("a dead end something unloads by hand", function()
  -- The belt that keeps turning up in a megabase audit is a dead end an inserter empties as
  -- fast as it fills. It reads as carrying nothing, so it is left longer between looks after
  -- every empty reading, up to a second -- and then it fills while nobody is looking, which
  -- is the notice delay with a high duty cycle. An inserter picking up from it says in
  -- advance what the readings would only work out afterwards, so such a belt is never left
  -- the full second.

  it("is noticed as one, and a belt with nothing on it is not", function()
    local served = world.place("transport-belt", 0, 0, E)
    -- An inserter's direction points at the side it picks up from, not the side it drops
    -- to, so this one faces the belt.
    world.place("inserter", 1, 0, W)
    local alone = world.place("transport-belt", 0, 6, E)
    world.refresh()
    after_ticks(2, function()
      local record = storage.terminal_belts[served.unit_number]
      assert.is_not_nil(record, "the belt an inserter unloads was never watched")
      assert.is_true(record.served == true,
        "an inserter picking up from a dead end was not noticed")
      local other = storage.terminal_belts[alone.unit_number]
      assert.is_not_nil(other, "the lone dead end was never watched")
      assert.is_nil(other.served,
        "a dead end with no inserter anywhere near it was called served")
    end)
  end)

  it("is still looked at often once it has been standing empty", function()
    -- Left alone long enough for an unserved belt to have reached the cap of a second.
    local belt = world.place("transport-belt", 0, 0, E)
    world.place("inserter", 1, 0, W)
    world.refresh()
    local looked
    after_ticks(200, function()
      looked = storage.terminal_belts[belt.unit_number].looked
      assert.is_not_nil(looked, "the belt was never read at all")
    end)
    after_ticks(230, function()
      assert.is_true(storage.terminal_belts[belt.unit_number].looked > looked,
        "a belt an inserter unloads went more than thirty ticks without being read")
    end)
  end)
end)
