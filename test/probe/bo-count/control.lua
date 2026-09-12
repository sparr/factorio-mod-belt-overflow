-- How much map there is to walk, and how many belts are standing on it.
--
-- Those are the two numbers behind every claim about cost in
-- doc/hearing-without-being-told.md: how long the background reading takes to come round on
-- a real save, and how many belts would have to be registered for a destruction notice if
-- it were to stop.
--
--   test/probe/census.sh ~/saves/mine.zip

local OUT = "bo-count.txt"
local function say(line)
    helpers.write_file(OUT, line .. "\n", true)
    log("bo-count| " .. line)
end

-- The four the mod watches, and the two it only judges other belts against. Kept the same
-- as BELT_TYPE_LIST and LOADER_TYPES in control.lua; if those change, change these.
local BELTS = {"transport-belt", "underground-belt", "linked-belt", "splitter"}
local LOADERS = {"loader", "loader-1x1"}

-- Read from control.lua by hand rather than shared, since this mod is not that one.
local RESCAN_BUDGET = 64

script.on_event(defines.events.on_tick, function(event)
    -- A few ticks in, so that a save which generates chunks as it settles has settled.
    if storage.start == nil then storage.start = event.tick + 60 return end
    if event.tick < storage.start or storage.done then return end
    storage.done = true

    local all_chunks, all_belts, all_loaders = 0, 0, 0
    for _, surface in pairs(game.surfaces) do
        local chunks = 0
        for _ in surface.get_chunks() do chunks = chunks + 1 end
        local belts = surface.count_entities_filtered{type = BELTS}
        local loaders = surface.count_entities_filtered{type = LOADERS}
        if chunks > 0 or belts > 0 then
            say(string.format("%-28s chunks %7d   belts %7d   loaders %5d",
                surface.name, chunks, belts, loaders))
        end
        all_chunks = all_chunks + chunks
        all_belts = all_belts + belts
        all_loaders = all_loaders + loaders
    end

    say("")
    say(string.format("all surfaces: %d chunks, %d belt-likes, %d loaders",
        all_chunks, all_belts, all_loaders))
    -- A chunk looked at counts one and so does every belt found in it, which is how
    -- rescan_slice spends its budget.
    local work = all_chunks + all_belts
    say(string.format("the background reading costs %d units a cycle at %d a tick,",
        work, RESCAN_BUDGET))
    say(string.format("so one cycle is %.0f ticks, about %.1f seconds",
        work / RESCAN_BUDGET, work / RESCAN_BUDGET / 60))
    say("COUNT COMPLETE")
end)
