-- A channel of our own to be told on, as against the one the whole game shares.
--
-- A script trigger effect normally raises on_script_trigger_effect, which every mod
-- listening receives and which takes no event filter. Naming a custom-event prototype in
-- the effect instead sends it to that event alone. The prototype is nothing but a name: it
-- is the name that control.lua and anybody else subscribes by.
-- The second one points the other way: bo-listener raises it and this mod listens, which is
-- the shape a mod would use to tell us about the things the engine never mentions. Whether
-- raise_event will accept a custom-event prototype at all is the question it answers; the
-- documentation for raise_event names a list of raisable events and does not obviously
-- include them.
data:extend({
    {type = "custom-event", name = "bo-probe-belt-built"},
    {type = "custom-event", name = "bo-probe-told-by-another-mod"},
})
