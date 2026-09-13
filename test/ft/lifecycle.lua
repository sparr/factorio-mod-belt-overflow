--- How a belt arrives, and how it leaves.
---
--- The mod hears about belts through events and remembers what it finds. Every way of
--- putting one down and taking one away is a different event, or in some cases no event at
--- all, and each has to leave the mod's idea of the world matching the world.
---
--- Nothing here calls world.refresh after the thing under test happens: refreshing is the
--- mod re-reading the whole map, which is exactly what these tests must not lean on.
local world = require("test.ft.world")

local E = defines.direction.east

before_each(world.clear)
after_each(function()
  world.sit_down()
  world.clear()
end)

---A dead end of each kind, described rather than built, so that every way of building can
---build the same thing.
local FIXTURES = {
  {
    name = "a line of belts",
    parts = {
      { name = "transport-belt", dx = 0, dy = 0, direction = E },
      { name = "transport-belt", dx = 1, dy = 0, direction = E },
      { name = "transport-belt", dx = 2, dy = 0, direction = E },
    },
  },
  {
    name = "an underground belt with no exit",
    parts = {
      { name = "transport-belt", dx = 0, dy = 0, direction = E },
      { name = "underground-belt", dx = 1, dy = 0, direction = E, type = "input" },
    },
  },
  {
    name = "a splitter with nothing after it",
    parts = {
      { name = "transport-belt", dx = 0, dy = 0, direction = E },
      { name = "splitter", dx = 1, dy = 0.5, direction = E },
    },
  },
}

---Build the fixture with the engine's own quiet creation, for taking a blueprint of.
---@param fixture table
local function conjure(fixture)
  for _, part in ipairs(fixture.parts) do
    world.surface().create_entity{
      name = part.name, position = world.at(part.dx, part.dy),
      direction = part.direction, force = "player", type = part.type }
  end
end

local WAYS_IN = {
  {
    name = "the player puts it down by hand",
    build = function(fixture)
      world.stand_at(1, 3)
      for _, part in ipairs(fixture.parts) do
        world.hold(part.name)
        world.player().build_from_cursor{
          position = world.at(part.dx, part.dy), direction = part.direction }
      end
    end,
  },
  {
    name = "a script builds it and says so",
    build = function(fixture)
      for _, part in ipairs(fixture.parts) do
        world.place(part.name, part.dx, part.dy, part.direction, { type = part.type })
      end
    end,
  },
  {
    name = "a script builds it without saying so",
    -- create_entity with no raise_built tells nobody, and for a long time nothing here
    -- heard it: what found the belt was the mod reading the map again in the background,
    -- which this test used to be given the better part of a minute for. It is heard at
    -- once now, by the created_effect on the belt prototypes, so the allowance is gone.
    --
    -- Dropping it does not prove the trigger works, and it is worth being plain about
    -- that: this arena is small enough that the background reading comes round inside the
    -- window the test already waits, so it passed without the allowance even before there
    -- was a trigger. What proves the trigger is test/ft/created.lua, which counts in ticks.
    build = conjure,
  },
  {
    name = "a blueprint is stamped down and the ghosts are built",
    build = function(fixture)
      world.stand_at(1, 3)
      conjure(fixture)
      world.blueprint_arena()
      for _, thing in pairs(world.belts()) do thing.destroy() end
      world.build_held(1, 0)
      local ghosts = world.surface().find_entities_filtered{
        type = "entity-ghost", position = world.ORIGIN, radius = 40 }
      assert.is_true(#ghosts > 0, "the blueprint laid down no ghosts")
      for _, ghost in pairs(ghosts) do ghost.revive{ raise_revive = true } end
    end,
  },
  {
    name = "a blueprint is stamped down in the map editor, which builds it at once",
    build = function(fixture)
      world.stand_at(1, 3)
      conjure(fixture)
      -- into the editor before the blueprint is taken, since changing controller empties
      -- the player's hands
      world.player().toggle_map_editor()
      world.blueprint_arena()
      for _, thing in pairs(world.belts()) do thing.destroy() end
      world.build_held(1, 0)
      assert.are.equal(0, #world.surface().find_entities_filtered{
        type = "entity-ghost", position = world.ORIGIN, radius = 40 },
        "the editor left ghosts behind instead of building")
    end,
  },
}

for _, way in ipairs(WAYS_IN) do
  describe("when " .. way.name, function()
    for _, fixture in ipairs(FIXTURES) do
      it(("%s overflows"):format(fixture.name), function()
        way.build(fixture)
        local built = world.belts()
        assert.is_true(#built > 0, "nothing was built at all")
        world.feed(built)
        after_ticks(world.FEED + world.SETTLE, function()
          assert.is_true(world.loose() > 0,
            "the mod never noticed the belt, so nothing came off the end of it")
        end)
      end)
    end
  end)
end

describe("when the mod reads a map that has been running a while", function()
  -- refreshData is how the mod meets a world it did not watch being built: a save it has
  -- just been added to, a settings change, an update. That world has been ticking, and what
  -- the engine will say about a belt that has been standing there a while is not always
  -- what it says about one put down a moment ago. Every other fixture here is looked at in
  -- the same tick it is built, so nothing else would notice the difference.
  local SETTLED = 300
  for _, fixture in ipairs(FIXTURES) do
    it(("%s overflows"):format(fixture.name), function()
      conjure(fixture)
      after_ticks(SETTLED, function()
        world.refresh()
        assert.is_true(#world.belts() > 0, "nothing was built at all")
      end)
      -- spelled out rather than handed to world.feed, so that every one of these is
      -- counted from the start of the test: what after_ticks means inside another
      -- after_ticks is not worth leaning on
      for n = SETTLED + 1, SETTLED + world.FEED, 4 do
        after_ticks(n, function() world.fill(world.belts()) end)
      end
      after_ticks(SETTLED + world.FEED + world.SETTLE, function()
        assert.is_true(world.loose() > 0,
          "the mod did not find the end of a belt that had been standing a while")
      end)
    end)
  end

  it("spills at the end of a long run rather than along it", function()
    -- The other tests here ask whether anything came off at all, which a mod that spilled
    -- from every belt on the map would satisfy handsomely. This one asks where: a
    -- saturated run is stuck only at its far end, and the fifteen belts behind that one
    -- have somewhere to put what they are carrying, namely the belt in front.
    local run = {}
    for n = 0, 15 do
      run[#run + 1] = world.surface().create_entity{
        name = "transport-belt", position = world.at(n, 0),
        direction = E, force = "player" }
    end
    after_ticks(SETTLED, function() world.refresh() end)
    for n = SETTLED + 1, SETTLED + world.FEED, 4 do
      after_ticks(n, function() world.fill(run) end)
    end
    after_ticks(SETTLED + world.FEED + world.SETTLE, function()
      assert.is_true(world.loose_near(15, 0, 3) > 0, "the end of the run did not overflow")
      for _, along in ipairs({ 0, 4, 8 }) do
        assert.are.equal(0, world.loose_near(along, 0, 1.2),
          ("something came off the belt %d tiles from the end of the run"):format(15 - along))
      end
    end)
  end)
end)

--- A line with somewhere to go, and one thing standing between it and the long run ahead.
--- Take that thing away and the belt behind it is the end of the line.
---@param ahead string
---@return LuaEntity[] feeding
---@return LuaEntity gate
local function line_with_a_gate(ahead)
  local feeding = {}
  for n = 0, 2 do feeding[#feeding + 1] = world.place("transport-belt", n, 0, E) end
  local gate
  if ahead == "underground-belt" then
    gate = world.place("underground-belt", 3, 0, E, { type = "input" })
    world.place("underground-belt", 7, 0, E, { type = "output" })
    for n = 8, 16 do world.place("transport-belt", n, 0, E) end
  elseif ahead == "splitter" then
    gate = world.place("splitter", 3, 0.5, E)
    for n = 4, 16 do
      world.place("transport-belt", n, 0, E)
      world.place("transport-belt", n, 1, E)
    end
  else
    gate = world.place("transport-belt", 3, 0, E)
    for n = 4, 16 do world.place("transport-belt", n, 0, E) end
  end
  world.refresh()
  return feeding, gate
end

local WAYS_OUT = {
  {
    name = "the player mines it",
    take = function(gate)
      world.stand_at(3, 2)
      assert.is_true(world.player().mine_entity(gate, true), "it would not be mined")
    end,
  },
  { name = "it is destroyed outright", take = function(gate) gate.die() end },
  {
    name = "a script kills it with damage",
    take = function(gate) gate.damage(10000, game.forces.enemy, "impact") end,
  },
  {
    name = "a script destroys it and says so",
    take = function(gate) gate.destroy{ raise_destroy = true } end,
  },
  {
    name = "a script destroys it without saying so",
    -- Nothing is raised, and for a long time nothing here heard it: what found the belt
    -- behind was the mod reading the map again in the background, which this was given the
    -- better part of a minute for. It is heard at once now. The mod writes down where every
    -- belt it has seen stands and asks the engine to say when one of them goes, which is the
    -- only way to hear a destroy() that raises nothing.
    --
    -- Dropping the allowance does not prove that, and it is worth being plain about it: this
    -- arena is small enough that the background reading comes round inside the window the
    -- test already waits. What proves it is test/ft/created.lua, which counts in ticks.
    take = function(gate) gate.destroy() end,
  },
}

for _, way in ipairs(WAYS_OUT) do
  describe("when " .. way.name, function()
    for _, ahead in ipairs({ "transport-belt", "underground-belt", "splitter" }) do
      it(("the belt behind a %s starts overflowing"):format(ahead), function()
        local feeding, gate = line_with_a_gate(ahead)
        way.take(gate)
        world.feed(feeding)
        after_ticks(world.FEED + world.SETTLE, function()
          assert.is_true(world.loose_near(2, 0, 1.6) > 0,
            "the belt behind it kept its items, so the mod still thinks there is "
            .. "something ahead")
        end)
      end)
    end
  end)
end

describe("carrying a belt somewhere else", function()
  it("cannot be done at all, so there is nothing for the mod to miss", function()
    -- Worth writing down rather than assuming: the engine refuses to teleport anything a
    -- belt connects to, whatever it is asked. A chest or an inserter moves happily. A mod
    -- that wants a belt somewhere else has to destroy it and build it again, and both of
    -- those the mod hears.
    local chest = world.place("steel-chest", 6, 0, E)
    assert.is_true(chest.teleport(world.at(6, 8)), "a chest would not move")
    for _, made in ipairs({
        { name = "transport-belt", dx = 0, dy = 0 },
        { name = "underground-belt", dx = 1, dy = 0, extra = { type = "input" } },
        { name = "splitter", dx = 3, dy = 0.5 },
        { name = "linked-belt", dx = 5, dy = 0 },
    }) do
      local entity = world.place(made.name, made.dx, made.dy, E, made.extra)
      assert.is_false(entity.teleport(world.at(made.dx, made.dy + 8)),
        made.name .. " was teleported after all, so the mod needs to hear about it")
    end
  end)
end)
