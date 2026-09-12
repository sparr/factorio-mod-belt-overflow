-- The names this mod is told things on.
--
-- A custom event prototype is nothing but a name. It is worth having over the events the
-- game already provides for two reasons, both measured in test/probe:
--
-- The shared one, on_script_trigger_effect, takes no event filter, so every mod listening
-- on it is called for every other mod's trigger effects and has to sort them out by string.
-- Naming a custom event in the effect sends it here instead and nowhere else.
--
-- And a name is a constant. Another mod subscribing to this, or raising it, writes the
-- string into its own source; an event id made at run time with generate_event_name exists
-- only once a game is running and has to be fetched from us by remote call first.
data:extend(
    {
        -- Raised by the created_effect this mod puts on every belt and loader prototype,
        -- whatever built it and whether or not that thing raised anything itself. See
        -- data-final-fixes.lua.
        --
        -- The handler runs inside create_entity, before the belt is joined to the ones
        -- around it, so what it carries is only good for writing down.
        {
            type = "custom-event",
            name = "belt-overflow-built",
        },
        -- For the other direction: a mod that has changed something this one cannot see at
        -- all -- a circuit condition set by script, a belt turned by script, a linked pair
        -- joined -- raises this to say where. The README says what to put in it.
        {
            type = "custom-event",
            name = "belt-overflow-changed",
        },
    } --[=[@as data.CustomEventPrototype[]]=]
)
