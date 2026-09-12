-- Ask the engine to say when a belt is built, whoever builds it.
--
-- Every event the game raises for a belt appearing is raised because somebody chose to
-- raise it. A script calling create_entity without raise_built tells nobody, and a belt
-- built that way used to sit unwatched until the mod next read that part of the map --
-- about half a minute on a real save, and minutes on a big one.
--
-- EntityPrototype::created_effect is not like that. It belongs to the prototype rather than
-- to the caller, so the engine fires it whatever made the entity and whatever that thing
-- did or did not raise. Measured in test/probe on 2.1.17, it fires for a silent
-- create_entity, for one with create_build_effect_smoke = false, for a ghost revived, for a
-- fast replace, for cloning one at a time and in bulk, for a player building out of the
-- cursor, and on a surface made the same tick.
--
-- Here rather than in data.lua because other mods add belts, and the ones added in data
-- and data-updates are only all present by the time this stage runs.

--- The four kinds of belt the mod has an opinion about, and the two kinds of loader, which
--- it judges belts against: a lane handing over to a loader is a dead end, so a loader
--- appearing changes the answer for the belt behind it.
---
--- Deliberately not lane-splitter, which this mod does not handle anywhere else either.
local TYPES = {"transport-belt", "underground-belt", "linked-belt", "splitter",
               "loader", "loader-1x1"}

--- Raise belt-overflow-built, and nothing else. The effect is in source_effects because the
--- event names the same entity as source, target and cause, so one of the two slots is
--- enough and filling both would only say everything twice.
---
--- custom_event is what keeps this off on_script_trigger_effect, which is shared by every
--- mod and takes no event filter. Measured: of 239 belts built with both arranged, 239
--- arrived on the custom event and none of them on the shared one as well.
local function notice()
    return {
        type = "direct",
        action_delivery = {
            type = "instant",
            source_effects = {
                {
                    type = "script",
                    -- Carried in the event, and required whether or not it is read. A
                    -- single custom event could tell a loader from a belt by this, if it
                    -- ever wanted to, without a second prototype.
                    effect_id = "belt-overflow-built",
                    custom_event = "belt-overflow-built",
                },
            },
        },
    }
end

for _, type_name in pairs(TYPES) do
    for _, proto in pairs(data.raw[type_name] or {}) do
        local existing = proto.created_effect
        if existing == nil then
            proto.created_effect = notice()
        else
            -- A prototype may already have one, and a Trigger is either a single trigger or
            -- a list of them. Appending rather than assigning is what keeps this from
            -- quietly switching somebody else's effect off; a mod that assigns over this
            -- one in its own data-final-fixes would switch ours off just as quietly, which
            -- is why control.lua counts the prototypes that still carry it on startup.
            local list = existing.type and {existing} or existing
            list[#list + 1] = notice()
            proto.created_effect = list
        end
    end
end
