--- Cut a small save out of a large one.
---
--- A megabase takes minutes to load and minutes more to run a round of the audit, which is
--- a poor loop to chase one belt in. This keeps the chunks around a spot and deletes every
--- other chunk on every surface, then saves what is left. The belts that were full stay
--- full -- nothing is feeding them any more, but a belt the mod is failing to empty is not
--- waiting on anything being fed to it -- and the mod's own notes about them survive in the
--- save with everything else, which is the point: the state being chased comes with it.
---
--- Written next to this file by slice.sh, and absent when this mod is only here to make
--- up the numbers. Both runners carry both mods so that the set of mods does not change
--- between cutting a slice and auditing it: it changing is a configuration change, and this
--- mod answers one of those by reading the whole map again from scratch, which throws away
--- every note it had made about the belts the slice was cut to preserve.
local ok_where, where = pcall(require, "where")
if not ok_where or type(where) ~= "table" then return end

--- How many chunks to throw away in a tick. All of them, which makes the game sit still for
--- a minute or so and look hung, and is worth it.
---
--- Spreading the work over ticks means the game runs for that many ticks, and the mod under
--- test runs with it -- and a belt stuck in the state a slice is being cut to capture is
--- exactly the sort of thing it may sort out in the seventy-odd ticks that took. The first
--- slice cut that way came out with nothing wrong in it. Game time is what has to be kept
--- short here, not wall clock.
local PER_TICK = 1000000

local function say(line)
  log(line)
  helpers.write_file("bo-slice.txt", line .. "\n", true)
end

local function plan()
  local doomed, kept = {}, 0
  local middle = { x = math.floor(where.x / 32), y = math.floor(where.y / 32) }
  for _, surface in pairs(game.surfaces) do
    local ours = surface.name == where.surface
    for chunk in surface.get_chunks() do
      local near = ours
        and math.abs(chunk.x - middle.x) <= where.chunks
        and math.abs(chunk.y - middle.y) <= where.chunks
      if near then
        kept = kept + 1
      else
        doomed[#doomed + 1] = { surface = surface, x = chunk.x, y = chunk.y }
      end
    end
  end
  say(("slice: keeping %d chunks around %s %d,%d, throwing away %d"):format(
    kept, where.surface, where.x, where.y, #doomed))
  return doomed
end

-- A hosted game with nobody on it pauses itself, and a paused game never ticks, so this
-- mod never runs and the whole thing sits there looking busy. auto_pause in the server
-- settings is meant to cover it and did not on one run, so this says so again from inside.
-- Both of these fire when the mod set changes, which cutting a slice always does.
local function unpause() game.tick_paused = false end
script.on_init(unpause)
script.on_configuration_changed(unpause)

script.on_event(defines.events.on_tick, function(event)
  if storage.doomed == nil then
    if event.tick < 2 then return end
    -- said before any of the work, so that a run which is not ticking can be told from one
    -- that is merely slow
    -- counted with a loop: game.surfaces is a custom table, which is userdata, and
    -- table_size refuses it
    local surfaces = 0
    for _ in pairs(game.surfaces) do surfaces = surfaces + 1 end
    say(("slice: ticking, about to look at every chunk on %d surfaces"):format(surfaces))
    storage.doomed = plan()
    storage.at = 1
    return
  end
  if storage.at <= #storage.doomed then
    local last = math.min(storage.at + PER_TICK - 1, #storage.doomed)
    for i = storage.at, last do
      local one = storage.doomed[i]
      if one.surface.valid then one.surface.delete_chunk({ one.x, one.y }) end
    end
    storage.at = last + 1
    if storage.at % 30000 < PER_TICK then
      say(("slice: %d of %d thrown away"):format(storage.at, #storage.doomed))
    end
    return
  end
  if not storage.saved then
    storage.saved = true
    -- Saving at all wants a game that is being hosted. A --benchmark run writes nothing
    -- whichever of these is called -- server_save and auto_save both return quietly and
    -- leave the saves directory empty -- so slice.sh starts a server instead.
    say("slice: saving " .. where.save)
    game.server_save(where.save)
    say("SLICE COMPLETE")
  end
end)
