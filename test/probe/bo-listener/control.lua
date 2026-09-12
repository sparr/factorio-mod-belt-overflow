-- A second mod, to answer the one question bo-probe cannot ask by itself: can somebody
-- else hear the custom event?
--
-- It defines no prototypes and knows nothing about bo-probe beyond a string. If this writes
-- anything at all, then a custom event named by a created_effect is a channel a mod can
-- publish -- other mods subscribe to it by name, with no remote call to fetch an id and no
-- handshake of any kind.

local OUT = "bo-listener.txt"
local function say(line)
    helpers.write_file(OUT, line .. "\n", true)
    log("bo-listener| " .. line)
end

local seen = 0

script.on_event("bo-probe-belt-built", function(e)
    seen = seen + 1
    -- Only the first few, since the probe builds hundreds of belts in one of its steps.
    if seen <= 5 then
        say(string.format("heard belt %s named %s on surface %s at tick %s",
            tostring(e.source_entity and e.source_entity.unit_number),
            tostring(e.source_entity and e.source_entity.name),
            tostring(e.surface_index), tostring(e.tick)))
    end
end)

-- Whether the shared channel carries the same thing. It should not: the docs say a script
-- effect with a custom_event raises that event *instead of* on_script_trigger_effect.
local shared = 0
script.on_event(defines.events.on_script_trigger_effect, function(e)
    if e.effect_id:sub(1, 16) == "bo-probe-custom-" then shared = shared + 1 end
end)

-- A running tally rather than a final one, because this mod has no way of knowing when the
-- probe has finished. The last of these lines in the file is the total for the run.
script.on_nth_tick(120, function()
    say(string.format("so far: %d through the custom event, and %d of those same effects " ..
        "arriving on on_script_trigger_effect as well", seen, shared))
end)

-- And the other direction: raise one of bo-probe's custom events, knowing nothing but its
-- name, which is what a mod would do to report something the engine never mentions. Whether
-- raise_event accepts a custom-event prototype is not clear from its documentation, so the
-- call is guarded and what it said is written down either way.
script.on_nth_tick(150, function()
    if storage.raised then return end
    storage.raised = true
    local ok, err = pcall(function()
        script.raise_event("bo-probe-told-by-another-mod",
            {position = {12.5, 34.5}, mod_name = "bo-listener"})
    end)
    say("raising bo-probe-told-by-another-mod: " .. (ok and "accepted" or ("REFUSED " .. tostring(err))))
    -- And what happens to a mod that raises a name nothing declares, which is what a mod
    -- guarding on script.active_mods is guarding against.
    local ok2, err2 = pcall(function()
        script.raise_event("bo-probe-no-such-event", {})
    end)
    say("raising a name no prototype declares: " ..
        (ok2 and "accepted silently" or ("REFUSED " .. tostring(err2))))
end)

script.on_init(function()
    helpers.write_file(OUT, "bo-listener, which knows only the string it subscribes by\n")
end)
