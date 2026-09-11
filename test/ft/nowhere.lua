--- Belts with nowhere to put what comes off them.
---
--- The mod takes an item off the belt and puts it on the ground beside it. Sometimes there
--- is no ground to be had: the edge of a space platform is empty space, and in a tight
--- factory every tile within reach can already be taken up, by buildings or by everything
--- this mod has dropped there already. An item that cannot be put down has to stay on the
--- belt. A jammed belt is a nuisance; an item that stops existing is a hole in the
--- factory, and on a real megabase this was losing hundreds of thousands of items a minute.
local world = require("test.ft.world")

local E = defines.direction.east
local VOID = 12

before_each(world.clear)
after_each(function()
  local tiles = {}
  for dx = -VOID, VOID do
    for dy = -VOID, VOID do
      tiles[#tiles + 1] = { name = "grass-1", position = world.at(dx, dy) }
    end
  end
  world.surface().set_tiles(tiles)
  world.clear()
end)

---A belt on its own scrap of ground, walled in, with nothing beyond it but void, and that
---scrap already covered in items. There is nowhere left within reach to put anything.
---@return LuaEntity
local function nowhere_to_put_it()
  local belt = world.place("transport-belt", 0, 0, E)
  for dx = -1, 1 do
    for dy = -1, 1 do
      if not (dx == 0 and dy == 0) then world.place("stone-wall", dx, dy, E) end
    end
  end
  local void = {}
  for dx = -VOID, VOID do
    for dy = -VOID, VOID do
      if math.abs(dx) > 1 or math.abs(dy) > 1 then
        void[#void + 1] = { name = "out-of-map", position = world.at(dx, dy) }
      end
    end
  end
  world.surface().set_tiles(void)

  -- and cover what ground is left, until it will hold no more
  for _ = 1, 200 do
    if not world.surface().create_entity{ name = "item-on-ground", position = world.at(0, 0),
        stack = { name = "coal", count = 1 } } then break end
  end
  world.refresh()
  return belt
end

describe("a belt with nowhere to put what comes off it", function()
  it("cannot spill, which is worth knowing before the rest of this is believed", function()
    nowhere_to_put_it()
    local made = world.surface().spill_item_stack{
      position = world.at(1, 0), stack = { name = "iron-plate", count = 1 },
      enable_looted = false, allow_belts = true }
    assert.are.equal(0, #made, "something could still be put down, so this proves nothing")
  end)

  it("keeps its items rather than destroying them", function()
    local belt = nowhere_to_put_it()
    world.feed({ belt })
    local held
    after_ticks(world.FEED + 30, function()
      held = world.on_belts({ belt }) + world.loose()
      assert.is_true(world.on_belts({ belt }) > 0, "nothing got onto the belt at all")
    end)
    after_ticks(world.FEED + 30 + world.SETTLE * 4, function()
      local now = world.on_belts({ belt }) + world.loose()
      assert.is_true(now >= held,
        ("%d items became %d: what could not be put down was thrown away")
          :format(held, now))
    end)
  end)
end)
