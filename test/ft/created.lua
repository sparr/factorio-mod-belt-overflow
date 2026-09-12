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
after_each(world.clear)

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
    -- testing the wrong thing rather than testing an event path.
    local feeder = corner_with_room()
    world.chest(-2, 0)
    world.loader("loader", -1, 0, E, "output")
    world.refresh()
    assert.is_true(watched(feeder),
      "a re-read of the map does not think the loader makes a side load of the feeder, so "
      .. "there is no gap here to close")
  end)

  it("is heard when a player builds it", function()
    -- No event about a loader reached anything at all until this was fixed -- a player
    -- building one by hand went unheard exactly as a script did -- so this is the cheaper
    -- half of the fix and has nothing to do with the created_effect.
    local feeder = corner_with_room()
    after_ticks(1, function()
      -- A tick first, so that the belts the fixture built have been through the queue and
      -- out of it. Without that wait they are still in it, and the tick after the loader
      -- appears re-judges the feeder for its own sake and the test passes whether or not
      -- anything heard the loader at all.
      assert.is_false(watched(feeder), "the fixture settled into the wrong state")
      world.chest(-2, 0)
      world.loader("loader", -1, 0, E, "output")
      assert.is_true(watched(feeder),
        "building a loader was not heard, so the belt beside it is still thought to flow")
    end)
  end)

  it("is heard when a script builds it without a word", function()
    local feeder = corner_with_room()
    after_ticks(1, function()
      assert.is_false(watched(feeder), "the fixture settled into the wrong state")
      world.chest(-2, 0)
      conjure("loader", -0.5, 0, E, { type = "output" })
    end)
    after_ticks(2, function()
      assert.is_true(watched(feeder), "a loader conjured into place was not heard")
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
  end)
end)
