-- spill_item_stack never returns when nothing anywhere will take the item and no max_radius
-- is given.
--
-- The commands in commands.lua are the repro as a player would type them into the console. They are run here verbatim, through load(), one per tick, with a line written on
-- both sides of each -- so "the third one never comes back" is a missing line in a
-- transcript rather than an impression of the game being slow.
--
-- test/probe/README.md is the write-up, and has what the six variants measured.
local WHICH = require("scenario")
local COMMANDS = require("commands")[WHICH]
local OUT = "bo-freeze.txt"
local function say(line)
  helpers.write_file(OUT, line .. "\n", true)
  log("bo-freeze| " .. line)
end
script.on_event(defines.events.on_tick, function(event)
  if game.tick_paused then game.tick_paused = false end
  if not storage.t0 then
    storage.t0 = event.tick
    helpers.write_file(OUT, ("bo-freeze on %s, scenario %s\n"):format(
      helpers.game_version, WHICH))
    return
  end
  local step = event.tick - storage.t0
  local which = math.floor(step / 3)
  if step % 3 ~= 0 or which < 1 or which > #COMMANDS then
    if which > #COMMANDS then say("DONE") end
    return
  end
  local command = COMMANDS[which]
  say(("BEFORE command %d"):format(which))
  local ok, err = pcall(load(command))
  say(("AFTER  command %d  ok=%s%s"):format(which, tostring(ok),
    ok and "" or (" err=" .. tostring(err))))
end)
