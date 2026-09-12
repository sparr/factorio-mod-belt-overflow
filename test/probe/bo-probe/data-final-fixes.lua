-- A script trigger on every belt-like prototype there is, so the probe can find out which
-- ways of building a belt set it off.
--
-- Both slots are filled, each with its own id, because the event names a source entity and
-- a target entity and it was not obvious which of them a created effect fills in. The
-- answer is both, with the same entity, so the mod itself would want only one of these.
local TYPES = {"transport-belt", "underground-belt", "splitter", "loader", "loader-1x1",
               "linked-belt", "lane-splitter"}

local function trigger(id, slot)
    local t = {type = "direct", action_delivery = {type = "instant"}}
    t.action_delivery[slot] = {{type = "script", effect_id = id}}
    return t
end

local added = 0
for _, type_name in pairs(TYPES) do
    for name, proto in pairs(data.raw[type_name] or {}) do
        local mine = {trigger("bo-probe-src-" .. name, "source_effects"),
                      trigger("bo-probe-tgt-" .. name, "target_effects")}
        local existing = proto.created_effect
        -- A prototype may already have one, and it is either a single trigger or a list of
        -- them. Appending rather than assigning is what keeps this from silently switching
        -- somebody else's effect off.
        if existing == nil then
            proto.created_effect = mine
        elseif existing.type then
            proto.created_effect = {existing, mine[1], mine[2]}
        else
            existing[#existing + 1] = mine[1]
            existing[#existing + 1] = mine[2]
        end
        added = added + 1
    end
end
log("bo-probe: created_effect added to " .. added .. " prototypes")
