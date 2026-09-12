--- Does closing a belt's window say so, and say which belt?
---
--- Nothing in the game reports a wire being connected or a circuit condition being set, so
--- the mod listens for the moment a player closes the window they set the condition in and
--- looks again at whatever feeds that belt. Two things are taken on trust there: that
--- closing the window raises on_gui_closed at all, and that the event names the belt. A game
--- with no client cannot answer either -- `player.opened = belt` sets nothing when there is
--- no GUI to open -- and `on_gui_closed` is one of the events a script is not allowed to
--- raise, so the headless suite cannot reach it from the other end either.
---
--- One belt, one window, one keypress. The shell watches for the markers this prints and
--- answers them with xdotool.
local RESULTS = "bo-gui-results.lua"
local SENTINEL = "BO-GUI-COMPLETE"
--- how long to wait on a keypress that may never arrive, in ticks
local PATIENCE = 600

local E = defines.direction.east
local report = { steps = {} }

---@param name string
---@param ok boolean
---@param detail string?
local function note(name, ok, detail)
  report.steps[#report.steps + 1] = { name = name, ok = ok, detail = detail }
  log(("BO-GUI %-28s %s%s"):format(name, ok and "ok" or "FAILED",
    detail and ("  " .. detail) or ""))
end

local function finish()
  local body = { "return {" }
  local all_ok = true
  for _, step in ipairs(report.steps) do
    if not step.ok then all_ok = false end
    body[#body + 1] = ("  { name = %q, ok = %s, detail = %q },")
      :format(step.name, tostring(step.ok), step.detail or "")
  end
  body[#body + 1] = ("  passed = %s,"):format(tostring(all_ok))
  body[#body + 1] = "}"
  helpers.write_file(RESULTS, table.concat(body, "\n"), false)
  log(SENTINEL)
end

--- The belt a circuit may switch off, and the one feeding it.
local function build()
  local surface = game.surfaces[1]
  local player = game.players[1]
  local origin = { x = 0, y = 0 }
  surface.build_checkerboard{ { origin.x - 16, origin.y - 16 }, { origin.x + 16, origin.y + 16 } }
  for _, thing in pairs(surface.find_entities_filtered{
      area = { { origin.x - 16, origin.y - 16 }, { origin.x + 16, origin.y + 16 } },
      type = { "transport-belt", "constant-combinator" } }) do
    thing.destroy()
  end

  local belts = {}
  for n = 0, 6 do
    belts[#belts + 1] = surface.create_entity{ name = "transport-belt",
      position = { origin.x + n + 0.5, origin.y + 0.5 }, direction = E,
      force = player.force, raise_built = true }
  end
  local wired = belts[5]
  local behaviour = wired.get_or_create_control_behavior()
  --[[@cast behaviour LuaTransportBeltControlBehavior]]
  behaviour.circuit_enable_disable = true
  behaviour.circuit_condition = { comparator = "=",
    first_signal = { type = "virtual", name = "signal-A" }, constant = 1 }
  local source = surface.create_entity{ name = "constant-combinator",
    position = { origin.x + 4.5, origin.y + 3.5 }, force = player.force, raise_built = true }
  wired.get_wire_connector(defines.wire_connector_id.circuit_red, true)
    .connect_to(source.get_wire_connector(defines.wire_connector_id.circuit_red, true))

  player.teleport({ origin.x + 4.5, origin.y + 2.5 }, surface)
  return wired
end

local state = { phase = "build", waited = 0 }

script.on_event(defines.events.on_gui_closed, function(event)
  if state.phase ~= "closing" then return end
  local entity = event.entity
  note("the window closing is heard", true,
    ("gui_type=%s entity=%s"):format(tostring(event.gui_type),
      entity and entity.valid and entity.name or "none"))
  note("it names an entity", entity ~= nil and entity.valid,
    entity and entity.valid and entity.name or "no entity on the event")
  note("and that entity is the belt", entity ~= nil and entity.valid
    and entity.unit_number == state.wired.unit_number,
    ("expected %s, got %s"):format(tostring(state.wired.unit_number),
      entity and entity.valid and tostring(entity.unit_number) or "nothing"))
  note("it is the entity kind of window", event.gui_type == defines.gui_type.entity,
    ("gui_type=%s, entity is %s"):format(tostring(event.gui_type),
      tostring(defines.gui_type.entity)))
  state.phase = "done"
  finish()
end)

script.on_event(defines.events.on_tick, function()
  local player = game.players[1]
  if state.phase == "build" then
    if not (player and player.valid and player.connected) then return end
    state.wired = build()
    state.phase = "opening"
    state.waited = 0
    return
  end

  if state.phase == "opening" then
    -- Asked of the game first. On a headless run this sets nothing at all, which is what
    -- puts this test on a real client in the first place; if it works here then the only
    -- thing missing there was the GUI itself.
    if state.waited == 0 then
      player.opened = state.wired
      note("player.opened takes with a client attached", player.opened ~= nil,
        player.opened == nil and "still nil, so the window has to be opened by hand" or "")
    end
    state.waited = state.waited + 1
    if player.opened ~= nil then
      state.phase = "closing"
      state.waited = 0
      log("BO-GUI-AWAIT-CLOSE")
    elseif state.waited == 2 then
      -- fall back to a real keypress over the belt
      log("BO-GUI-AWAIT-OPEN")
    elseif state.waited > PATIENCE then
      note("the window opened", false, "neither the script nor the keypress opened it")
      finish()
      state.phase = "done"
    end
    return
  end

  if state.phase == "closing" then
    state.waited = state.waited + 1
    if state.waited > PATIENCE then
      note("the window closing is heard", false,
        "the window was open and no on_gui_closed arrived within " .. PATIENCE .. " ticks")
      finish()
      state.phase = "done"
    end
  end
end)
