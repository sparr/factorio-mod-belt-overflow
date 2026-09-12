-- Which ways of building a belt can this mod hear about without the mod that built it
-- saying anything, and what is it told when it hears?
--
-- Every answer in doc/hearing-without-being-told.md comes from a run of this. It builds
-- belts one way per step, a step every few ticks, and writes down what the trigger channel
-- and the destruction channel had to say about each. Nothing here is a test: it asserts
-- nothing and passes or fails nothing. It is a transcript, to be read, and to be run again
-- against a new version of the game when one appears.
--
--   test/probe/run.sh

local OUT = "bo-probe.txt"
local function say(line)
    helpers.write_file(OUT, line .. "\n", true)
    log("bo-probe| " .. line)
end

--- What the trigger channel heard during the step now running. Cleared at the top of each.
local heard = {}
--- What the destruction channel heard, which arrives later in the tick or in the next one.
local gone = {}
--- A label for what the mod was doing when a trigger arrived, which is how a trigger that
--- fires inside create_entity is told from one that fires after it returns.
local doing

local function pos(p)
    if p == nil then return "nil" end
    return string.format("%.1f,%.1f", p.x or p[1], p.y or p[2])
end

local function ent(e)
    if e == nil then return "nil" end
    if not e.valid then return "INVALID" end
    return string.format("%s#%s dir=%s @%s", e.name, tostring(e.unit_number),
        tostring(e.direction), pos(e.position))
end

--- How the belt is joined to the ones around it. The number that decides whether a mod can
--- work out what feeds what at the moment it is told, or has to write the belt down and
--- come back to it.
local function joins(e)
    if e == nil or not e.valid then return "invalid" end
    local ok, n = pcall(function() return e.belt_neighbours end)
    if not ok then return "ERROR " .. tostring(n) end
    if n == nil then return "none" end
    return string.format("in=%d out=%d", n.inputs and #n.inputs or 0,
        n.outputs and #n.outputs or 0)
end

--- Everything else worth knowing about a belt at the moment the trigger fires.
local function looks_like(e)
    if e == nil or not e.valid then return "n/a" end
    local bits = {joins(e)}
    local ok, items = pcall(function()
        local c = 0
        for i = 1, 2 do c = c + #e.get_transport_line(i) end
        return c
    end)
    bits[#bits + 1] = ok and ("lines readable, items=" .. items) or ("lines ERROR " .. tostring(items))
    local ok2, near = pcall(function()
        return #e.surface.find_entities_filtered{position = e.position, radius = 2,
            type = {"transport-belt", "underground-belt", "splitter", "linked-belt"}}
    end)
    bits[#bits + 1] = ok2 and ("belts within two tiles=" .. near) or ("find ERROR " .. tostring(near))
    local ok3, st = pcall(function() return e.status end)
    bits[#bits + 1] = ok3 and ("status=" .. tostring(st)) or "status ERROR"
    return table.concat(bits, "; ")
end

script.on_event(defines.events.on_script_trigger_effect, function(e)
    heard[#heard + 1] = {
        id = e.effect_id,
        doing = doing,
        source = e.source_entity,
        -- Worked out here and kept, rather than asked of the entity later. A LuaEntity
        -- handed out of a handler and read afterwards answers about the world as it is
        -- then, not as it was, and reading one back after create_entity had returned is
        -- what made two earlier runs of this look like they disagreed.
        joined = joins(e.source_entity),
        line = string.format(
            "TRIGGER id=%s while=%s surface=%s src=[%s] tgt=[%s] cause=[%s] | %s",
            e.effect_id, tostring(doing), tostring(e.surface_index),
            ent(e.source_entity), ent(e.target_entity), ent(e.cause_entity),
            looks_like(e.source_entity)),
    }
end)

-- The same effect, addressed to a channel of our own. Subscribed to by the prototype's
-- name, the way a custom input is, because custom events share that namespace.
script.on_event("bo-probe-belt-built", function(e)
    heard[#heard + 1] = {
        id = "CUSTOM EVENT",
        doing = doing,
        source = e.source_entity,
        joined = joins(e.source_entity),
        line = string.format(
            "CUSTOM name=%s effect_id=%s while=%s surface=%s src=[%s] tgt=[%s] | %s",
            tostring(e.name), tostring(e.effect_id), tostring(doing),
            tostring(e.surface_index), ent(e.source_entity), ent(e.target_entity),
            joins(e.source_entity)),
    }
end)

--- What another mod said, if raise_event will carry a custom-event prototype at all.
local told = {}
script.on_event("bo-probe-told-by-another-mod", function(e)
    told[#told + 1] = string.format("name=%s tick=%s from=%s position=%s",
        tostring(e.name), tostring(e.tick), tostring(e.mod_name), pos(e.position))
end)

script.on_event(defines.events.on_object_destroyed, function(e)
    gone[#gone + 1] = string.format("DESTROYED reg=%s useful_id=%s type=%s tick=%s",
        tostring(e.registration_number), tostring(e.useful_id), tostring(e.type),
        tostring(e.tick))
end)

local function note(tag)
    return function(e)
        heard[#heard + 1] = {id = tag, doing = doing, source = e.entity,
            line = string.format("EVENT %s while=%s entity=[%s]", tag, tostring(doing),
                ent(e.entity or e.destination))}
    end
end
script.on_event(defines.events.on_built_entity, note("on_built_entity"))
script.on_event(defines.events.on_robot_built_entity, note("on_robot_built_entity"))
script.on_event(defines.events.script_raised_built, note("script_raised_built"))
script.on_event(defines.events.script_raised_revive, note("script_raised_revive"))
script.on_event(defines.events.script_raised_destroy, note("script_raised_destroy"))
script.on_event(defines.events.on_entity_cloned, note("on_entity_cloned"))

--- Only the source-slot triggers, which is one per belt built rather than two.
local function triggers()
    local n = 0
    for _, h in pairs(heard) do
        if h.id:sub(1, 12) == "bo-probe-src" then n = n + 1 end
    end
    return n
end

local w = {}
local steps = {}
local function step(name, fn) steps[#steps + 1] = {name = name, fn = fn} end
local function surf() return game.surfaces[1] end
local function fo() return game.forces.player end

local function belt(x, y, dir)
    return surf().create_entity{name = "transport-belt", position = {x + 0.5, y + 0.5},
        force = fo(), direction = dir or defines.direction.east}
end

-- ---------------------------------------------------------------- which ways are heard

step("create_entity, with nothing raised", function()
    w.a = belt(100, 100)
    say("    returned " .. ent(w.a))
end)

step("create_entity with raise_built = true", function()
    w.c = belt(98, 100)
    say("    returned " .. ent(w.c))
    say("    (this one asked for the event as well, so both should show above)")
end)

step("create_entity with create_build_effect_smoke = false", function()
    local e = surf().create_entity{name = "transport-belt", position = {105.5, 100.5},
        force = fo(), direction = defines.direction.east, create_build_effect_smoke = false}
    say("    built " .. ent(e) .. "; triggers heard: " .. triggers())
    say("    (mods pass this constantly, and it does not silence the trigger)")
end)

step("an underground belt", function()
    say("    returned " .. ent(surf().create_entity{name = "underground-belt",
        position = {104.5, 103.5}, force = fo(), direction = defines.direction.east,
        type = "input"}))
end)

step("a splitter", function()
    local p = surf().find_non_colliding_position("splitter", {110.5, 100.5}, 8, 0.5)
    say("    returned " .. ent(surf().create_entity{name = "splitter", position = p,
        force = fo(), direction = defines.direction.east}))
end)

step("a loader", function()
    local p = surf().find_non_colliding_position("loader", {114.5, 100.5}, 8, 0.5)
    say("    returned " .. ent(surf().create_entity{name = "loader", position = p,
        force = fo()}))
end)

step("a linked belt", function()
    say("    returned " .. ent(surf().create_entity{name = "linked-belt",
        position = {118.5, 100.5}, force = fo(), direction = defines.direction.east}))
end)

step("a ghost revived with nothing raised", function()
    local g = surf().create_entity{name = "entity-ghost", inner_name = "transport-belt",
        position = {100.5, 106.5}, force = fo(), direction = defines.direction.east}
    say("    ghost " .. ent(g) .. "; triggers so far: " .. triggers())
    doing = "revive"
    local _, e = g.revive()
    doing = nil
    say("    revived " .. ent(e))
    say("    (a ghost is an entity-ghost, not a belt, so only the reviving is heard)")
end)

step("a belt fast replaced by a faster one", function()
    local e = surf().create_entity{name = "fast-transport-belt", position = {100.5, 100.5},
        force = fo(), direction = defines.direction.east, fast_replace = true}
    say("    returned " .. ent(e))
    say("    the one that stood there: " .. ent(w.a))
end)

step("belts cloned in bulk", function()
    local sources = surf().find_entities_filtered{area = {{97, 99}, {107, 102}},
        type = "transport-belt"}
    surf().clone_entities{entities = sources, destination_offset = {0, 10}}
    say("    cloned " .. #sources .. " belts; triggers heard: " .. triggers())
end)

step("an area cloned in bulk", function()
    surf().clone_area{source_area = {{97, 99}, {107, 102}},
        destination_area = {{97, 119}, {107, 122}}, destination_surface = surf()}
    say("    triggers heard: " .. triggers())
    say("    belts that landed: " .. #surf().find_entities_filtered{
        area = {{97, 119}, {107, 122}}, type = "transport-belt"})
end)

step("belts cloned with a brush", function()
    -- The third way of cloning, and the one the mod stopped listening to on_entity_cloned
    -- for. clone_entities and clone_area were both measured; this is the one left, and it
    -- takes a list of tile positions rather than an area.
    local sources = surf().find_entities_filtered{area = {{97, 99}, {107, 102}},
        type = "transport-belt"}
    local tiles = {}
    for _, e in pairs(sources) do
        tiles[#tiles + 1] = {math.floor(e.position.x), math.floor(e.position.y)}
    end
    surf().clone_brush{source_offset = {0, 0}, destination_offset = {0, 30},
        source_positions = tiles, destination_surface = surf()}
    say("    brushed " .. #tiles .. " tiles; triggers heard: " .. triggers())
    say("    belts that landed: " .. #surf().find_entities_filtered{
        area = {{95, 128}, {110, 134}}, type = "transport-belt"})
end)

step("a belt built by a player out of the cursor", function()
    local p = game.players[1]
    if p == nil then say("    no player in this save") return end
    p.teleport({100.5, 130.5})
    p.cursor_stack.set_stack{name = "transport-belt", count = 10}
    doing = "build_from_cursor"
    local ok, err = pcall(function()
        p.build_from_cursor{position = {100.5, 129.5}, direction = defines.direction.east}
    end)
    doing = nil
    if not ok then say("    build ERROR " .. tostring(err)) end
    say("    there now: " .. ent(surf().find_entity("transport-belt", {100.5, 129.5})))
end)

step("a belt built on a surface made this tick", function()
    local s = game.surfaces["bo-probe-surface"] or game.create_surface("bo-probe-surface")
    say("    returned " .. ent(s.create_entity{name = "transport-belt", position = {0.5, 0.5},
        force = fo(), direction = defines.direction.east}))
    say("    that surface is index " .. s.index)
end)

step("a blueprint stamped onto bare ground", function()
    local p = game.players[1]
    if p == nil then say("    no player in this save") return end
    local inv = game.create_inventory(1)
    inv[1].set_stack{name = "blueprint", count = 1}
    inv[1].create_blueprint{surface = surf(), force = fo(), area = {{97, 99}, {103, 102}}}
    p.teleport({100.5, 140.5})
    p.cursor_stack.set_stack(inv[1])
    doing = "blueprint"
    pcall(function()
        p.build_from_cursor{position = {100.5, 141.5}, direction = defines.direction.north}
    end)
    doing = nil
    inv.destroy()
    say("    belts that landed: " .. #surf().find_entities_filtered{
        area = {{95, 138}, {108, 146}}, type = "transport-belt"})
    say("    ghosts that landed: " .. #surf().find_entities_filtered{
        area = {{95, 138}, {108, 146}}, ghost_type = "transport-belt"})
    say("    (a stamp onto bare ground makes ghosts, so there is nothing to hear yet)")
end)

-- --------------------------------------------------- what it is told, and when it is told

step("a belt built beside one that was already standing there", function()
    w.down = belt(200, 100)
    say("    the downstream belt first, on its own: " .. joins(w.down))
end)

step("and now the belt that feeds it", function()
    w.up = belt(199, 100)
    for _, h in pairs(heard) do
        if h.id:sub(1, 12) == "bo-probe-src" then
            say("    inside the trigger, the new belt was joined: " .. h.joined)
        end
    end
    say("    once create_entity had returned: feeder " .. joins(w.up) ..
        ", fed " .. joins(w.down))
    say("    (the feeder wants out=1 and the one it feeds wants in=1, and does not have")
    say("     them until the call that made it has returned)")
end)

step("the same pair a tick later", function()
    say("    feeder " .. joins(w.up) .. ", fed " .. joins(w.down))
end)

step("a run of eight laid down in one tick", function()
    w.run = {}
    for i = 0, 7 do w.run[#w.run + 1] = belt(200 - i, 104) end
    local t = {}
    for _, h in pairs(heard) do
        if h.id:sub(1, 12) == "bo-probe-src" then
            t[#t + 1] = (#t + 1) .. ":" .. h.joined:gsub("in=", ""):gsub(" out=", "/")
        end
    end
    say("    what each trigger was shown, in/out: " .. table.concat(t, " "))
end)

step("that run a tick later", function()
    local t = {}
    for i, e in pairs(w.run) do
        t[#t + 1] = i .. ":" .. joins(e):gsub("in=", ""):gsub(" out=", "/")
    end
    say("    " .. table.concat(t, " "))
    say("    (a belt in the middle of a run wants 1/1, and the two ends one apiece)")
end)

step("a loader put in front of a belt", function()
    local b = belt(220, 100)
    local l = surf().create_entity{name = "loader", position = {221.5, 100.5},
        force = fo(), direction = defines.direction.east, type = "input"}
    local names = {}
    for _, out in pairs((b.belt_neighbours or {}).outputs or {}) do
        names[#names + 1] = out.name .. " (" .. out.type .. ")"
    end
    say("    the loader is " .. ent(l))
    say("    what the belt says it hands over to: " ..
        (#names > 0 and table.concat(names, ", ") or "nothing"))
    say("    (this decides whether building a loader can turn the belt behind it into a")
    say("     dead end, which is a thing the built events are not told about)")
end)

step("a belt turned round by the script that built it", function()
    local e = belt(207, 100)
    local shown
    for _, h in pairs(heard) do
        if h.id:sub(1, 12) == "bo-probe-src" then shown = h.source.direction end
    end
    e.direction = defines.direction.south
    w.turned = e
    say("    the trigger was shown direction " .. tostring(shown) ..
        "; it ended up " .. tostring(e.direction))
end)

step("that belt a tick later", function()
    say("    direction now " .. tostring(w.turned.valid and w.turned.direction))
    say("    (which is why a belt has to be written down and looked at afterwards)")
end)

-- -------------------------------------------------------------- and going away again

step("a registered belt destroyed with nothing raised", function()
    local e = belt(100, 150)
    local reg, useful, ty = script.register_on_object_destroyed(e)
    say(string.format("    registered reg=%s useful=%s type=%s, its unit_number is %s",
        tostring(reg), tostring(useful), tostring(ty), tostring(e.unit_number)))
    e.destroy()
    say("    destroyed during tick " .. game.tick)
end)

step("a registered belt fast replaced", function()
    local e = belt(101, 150)
    script.register_on_object_destroyed(e)
    surf().create_entity{name = "fast-transport-belt", position = {101.5, 150.5},
        force = fo(), direction = defines.direction.east, fast_replace = true}
    say("    replaced during tick " .. game.tick)
end)

step("a registered belt mined by a player", function()
    local e = belt(102, 150)
    local p = game.players[1]
    if p == nil then say("    no player in this save") return end
    script.register_on_object_destroyed(e)
    say("    mined: " .. tostring(pcall(function() return p.mine_entity(e, true) end)))
end)

step("a surface deleted out from under registered belts", function()
    local s = game.create_surface("bo-probe-doomed")
    local n = 0
    for i = 1, 5 do
        local e = s.create_entity{name = "transport-belt", position = {i + 0.5, 0.5},
            force = fo(), direction = defines.direction.east}
        script.register_on_object_destroyed(e)
        n = n + 1
    end
    say("    made and registered " .. n .. " belts on " .. s.name)
    game.delete_surface(s)
    say("    asked for the surface to go during tick " .. game.tick)
end)

step("registering a great many at once", function()
    local made = {}
    for i = 0, 199 do
        local e = belt(300 + (i % 20), 100 + math.floor(i / 20))
        if e then made[#made + 1] = e end
    end
    local n = 0
    for _, e in pairs(made) do
        if script.register_on_object_destroyed(e) then n = n + 1 end
    end
    say("    built " .. #made .. " belts and registered " .. n .. " of them in one tick")
    local again = 0
    for _, e in pairs(made) do
        if script.register_on_object_destroyed(e) then again = again + 1 end
    end
    say("    registering the same ones again returned " .. again .. " numbers, and the " ..
        "docs say they are the same numbers")
end)

-- ------------------------------------------------------------- what is not heard at all

step("a belt turned round by script, long after it was built", function()
    w.up.direction = defines.direction.south
    say("    triggers heard: " .. triggers() .. ", events heard: " .. #heard)
end)

step("a linked pair joined by script", function()
    local a = surf().create_entity{name = "linked-belt", position = {210.5, 100.5}, force = fo()}
    local b = surf().create_entity{name = "linked-belt", position = {212.5, 100.5}, force = fo()}
    local building = triggers()
    heard = {}
    b.linked_belt_type = "output"
    a.connect_linked_belts(b)
    say("    building the pair was heard " .. building .. " times; joining them was heard "
        .. triggers() .. " times")
end)

step("a belt put under circuit control by script", function()
    local e = belt(214, 100)
    heard = {}
    e.get_or_create_control_behavior().circuit_enable_disable = true
    say("    setting circuit_enable_disable was heard " .. triggers() .. " times")
end)

step("a belt teleported by script", function()
    say("    teleport returned " .. tostring(w.c.teleport({95.5, 100.5})))
    say("    it is still at " .. pos(w.c.position))
end)

step("what the two channels are called at runtime", function()
    say("    the custom event's id is " .. tostring(script.get_event_id("bo-probe-belt-built")))
    say("    and its name is " .. tostring(script.get_event_name("bo-probe-belt-built")))
    say("    on_script_trigger_effect is " .. defines.events.on_script_trigger_effect)
    say("    the number is handed out after the built-in ones and is not to be relied on:")
    say("    it depends on what else is installed. The name is the stable half, and a name")
    say("    is all another mod needs -- no remote call to fetch an id, and no handshake")
end)

step("what another mod told us, the other way round", function()
    if #told == 0 then
        say("    nothing arrived on bo-probe-told-by-another-mod")
        say("    (either raise_event refused the custom-event prototype, or bo-listener")
        say("     failed to call it -- its own output says which)")
    end
    for _, t in pairs(told) do
        say("    " .. t)
        say("    (so a mod can raise a custom-event prototype, knowing only its name, and")
        say("     that is the shape for telling us what the engine never mentions)")
    end
end)

step("nothing at all, to show how quiet the channel is otherwise", function()
    say("    anything below this line came from the game rather than from the probe")
end)

-- ---------------------------------------------------------------------------- the loop

local EVERY = 10
local start

script.on_event(defines.events.on_tick, function(event)
    -- The tick of a save that has been played is not zero, so the steps are counted from
    -- whenever this mod was first asked about a tick rather than from the start of time.
    if start == nil then start = event.tick + 30 end
    if event.tick < start then return end
    local phase = (event.tick - start) % EVERY
    local index = math.floor((event.tick - start) / EVERY) + 1
    if index > #steps then
        if not w.finished then
            w.finished = true
            say("")
            say("PROBE COMPLETE")
        end
        return
    end
    if phase == 0 then
        heard, gone = {}, {}
        say("")
        say(index .. ". " .. steps[index].name)
        doing = "the step itself"
        local ok, err = pcall(steps[index].fn)
        doing = nil
        if not ok then say("    STEP ERROR " .. tostring(err)) end
        for _, h in pairs(heard) do say("    " .. h.line) end
        w.seen = #heard
    elseif phase == EVERY - 1 then
        -- Destruction is reported at the end of the tick it happened in or the end of the
        -- next one, so it is asked after rather than during.
        for i = (w.seen or 0) + 1, #heard do say("    later in the step: " .. heard[i].line) end
        for _, g in pairs(gone) do say("    " .. g) end
    end
end)

script.on_init(function()
    helpers.write_file(OUT, "bo-probe against Factorio " .. script.active_mods.base .. "\n")
    for _, e in pairs(game.surfaces[1].find_entities_filtered{
            area = {{90, 95}, {330, 160}}, type = {"tree", "simple-entity", "fish"}}) do
        e.destroy()
    end
end)
