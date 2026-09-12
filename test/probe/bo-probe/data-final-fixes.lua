-- A script trigger on every belt-like prototype there is, so the probe can find out which
-- ways of building a belt set it off.
--
-- Both slots are filled, each with its own id, because the event names a source entity and
-- a target entity and it was not obvious which of them a created effect fills in. The
-- answer is both, with the same entity, so the mod itself would want only one of these.
local TYPES = {"transport-belt", "underground-belt", "splitter", "loader", "loader-1x1",
               "linked-belt", "lane-splitter"}

local function trigger(id, slot, custom_event)
    local t = {type = "direct", action_delivery = {type = "instant"}}
    t.action_delivery[slot] = {{type = "script", effect_id = id, custom_event = custom_event}}
    return t
end

local added = 0
for _, type_name in pairs(TYPES) do
    for name, proto in pairs(data.raw[type_name] or {}) do
        local mine = {trigger("bo-probe-src-" .. name, "source_effects"),
                      trigger("bo-probe-tgt-" .. name, "target_effects"),
                      -- The same effect again, but addressed to a channel of our own
                      -- rather than to the one every mod shares. Which of the two a mod
                      -- should use is the question test/probe was extended to answer.
                      trigger("bo-probe-custom-" .. name, "source_effects",
                          "bo-probe-belt-built")}
        local existing = proto.created_effect
        -- A prototype may already have one, and it is either a single trigger or a list of
        -- them. Appending rather than assigning is what keeps this from silently switching
        -- somebody else's effect off.
        if existing == nil then
            proto.created_effect = mine
        else
            -- A single trigger becomes the first of a list; a list is added to.
            local list = existing.type and {existing} or existing
            for _, t in pairs(mine) do list[#list + 1] = t end
            proto.created_effect = list
        end
        added = added + 1
    end
end
log("bo-probe: created_effect added to " .. added .. " prototypes")
