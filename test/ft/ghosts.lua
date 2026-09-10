--- Ghosts of belt-like things, which the mod has crashed on more than once.
---
--- A ghost has no transport lines and nothing can be stuck on it, so none of these expect
--- an overflow. What they are for is the looking: the mod reads the type and the ends of
--- whatever it finds ahead of a belt, and a ghost answers those questions differently.
local world = require("test.ft.world")

local E = defines.direction.east

before_each(world.clear)
after_each(world.clear)

---Put a ghost of a belt-like thing down.
---@param name string
---@param dx number
---@param dy number
---@param direction defines.direction
---@param extra table?
---@return LuaEntity
local function ghost(name, dx, dy, direction, extra)
  return world.place("entity-ghost", dx, dy, direction,
    { inner_name = name, type = extra and extra.type or nil })
end

describe("a belt running into a ghost", function()
  it("survives a belt ghost", function()
    local belts = { world.place("transport-belt", 0, 0, E) }
    ghost("transport-belt", 1, 0, E)
    world.refresh()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() >= 0)
    end)
  end)

  it("survives an underground ghost, either half", function()
    local belts = { world.place("transport-belt", 0, 0, E) }
    ghost("underground-belt", 1, 0, E, { type = "input" })
    ghost("underground-belt", 5, 0, E, { type = "output" })
    world.refresh()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() >= 0)
    end)
  end)

  it("survives an underground whose partner is only a ghost", function()
    -- the pairing the mod asks about is real on one side and a ghost on the other, which
    -- is what the old crashes were made of
    local entrance = world.place("underground-belt", 0, 0, E, { type = "input" })
    ghost("underground-belt", 4, 0, E, { type = "output" })
    world.refresh()
    world.feed({ entrance })
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0,
        "an underground whose partner is only a ghost has nowhere to put things")
    end)
  end)

  it("survives a linked belt ghost", function()
    local belts = { world.place("transport-belt", 0, 0, E) }
    ghost("linked-belt", 1, 0, E)
    world.refresh()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() >= 0)
    end)
  end)

  it("survives a splitter ghost", function()
    local belts = { world.place("transport-belt", 0, 0, E) }
    ghost("splitter", 1, 0.5, E)
    world.refresh()
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() >= 0)
    end)
  end)

  it("starts overflowing again when a ghost ahead of it is removed", function()
    local belts = { world.place("transport-belt", 0, 0, E) }
    local mark = ghost("transport-belt", 1, 0, E)
    world.refresh()
    after_ticks(world.POLL, function()
      mark.destroy()
      world.refresh()
    end)
    world.feed(belts)
    after_ticks(world.FEED + world.SETTLE, function()
      assert.is_true(world.loose() > 0, "the belt did not notice the ghost had gone")
    end)
  end)
end)
