--- Does every full end of a transport line overflow, in a real save?
---
--- The mod is asked nothing. Where a line ends comes from the engine: belt_neighbours
--- lists what a belt feeds, and the underground and linked partners are asked about
--- separately because that list leaves them out on purpose. Whether a belt is full uses
--- the mod's own lane thresholds, so "full" means what it means to the mod. Whether it is
--- overflowing is read off the ground at the exact spot the mod would spill onto, which
--- this file works out for itself from the belt's direction and lane.
---
--- Three rounds, because the first one on its own barely tests anything: in a working
--- factory almost every line end is being emptied by an inserter, so it never fills up.
---
---   1. as loaded
---   2. with every inserter switched off
---   3. with every loader switched off as well
---
--- The ground is swept clean at the moment of each change, and everything that lands
--- after it counts. Sweeping later would throw away the evidence: a line backs up, spills
--- while it does so, and then sits there full with nothing more coming, and a sweep after
--- that leaves a belt that looks stuck and innocent when it has been spilling all along.
--- The factory is then left to back up, and the front item on every full lane is noted
--- shortly before the reckoning, so that what has moved lately can be told from what has
--- not.
---
--- With the inserters and loaders stopped, the mod is the only thing that can take an item
--- off the end of a line, so a full end with nothing spilled beside it is a miss rather
--- than something else's doing. Mining drills keep feeding the belts throughout, which is
--- what keeps the lines under pressure.
---
--- Except that the mod has three ways of getting rid of an overflow that leave nothing on
--- any ground: over the side of a space platform, into the water a belt is pointed at, and
--- into the water an overflow came to rest against. Each is the mod working, and each looks
--- from the outside exactly like a belt that did nothing, so each is asked about
--- separately -- see overflowing. On a Space Age save that is the difference between a
--- number worth reading and a number that counts every belt on a lake shore.

--- Ticks to let the factory reach a steady state after each change, and to back the lines
--- up. Nothing is judged over this stretch; the ground is swept clean at the end of it.
local SETTLE = 600
--- Ticks watched after that. A belt is judged on what it spills over this stretch and on
--- whether its front item moved over the same one, which is short on purpose: an item that
--- lands on a belt rides away, and the less time it has the nearer it still is.
local WINDOW = 120

--- Absent when this mod is only here to make up the numbers, so that cutting a slice and
--- auditing it are the same set of mods. See bo-slice for why that matters.
local ok_now = pcall(require, "audit-now")
if not ok_now then return end

--- Written next to this file by run.sh, and absent unless it was asked for. True means
--- stop at the first round that finds a miss rather than working through all three.
local ok_stop, stop_at_first = pcall(require, "stop-early")
if not ok_stop then stop_at_first = false end

local ROUNDS = {
  { name = "as loaded" },
  { name = "with the inserters switched off", stop = { "inserter" } },
  { name = "with the loaders switched off too", stop = { "loader", "loader-1x1" } },
}

--- How many belts a save has to have before it is worth auditing rather than seeding.
local WORTH_AUDITING = 20

local BELT_TYPES = {
  "transport-belt", "underground-belt", "splitter", "linked-belt", "loader", "loader-1x1",
}

-- how many transport lines each kind of thing has
local LINES = {
  ["transport-belt"] = 2,
  ["underground-belt"] = 4,
  ["linked-belt"] = 2,
  ["splitter"] = 8,
  ["loader"] = 2,
  ["loader-1x1"] = 2,
}

-- the mod's own thresholds, so that "full" here means what it means to the mod
local CAPS = {
  ["transport-belt"] = { straight = { 4, 4 }, right = { 5, 2 }, left = { 2, 5 } },
  ["underground-belt"] = { 2, 2, 4, 4 },
  ["linked-belt"] = { 2, 2 },
  ["splitter"] = { nil, nil, nil, nil, 2, 2, 2, 2 },
}

local function caps_for(entity)
  if entity.type == "transport-belt" then
    return CAPS["transport-belt"][entity.belt_shape] or CAPS["transport-belt"].straight
  end
  return CAPS[entity.type]
end

---Every platform in the game, since what goes over the side of one is not on any ground.
---@return LuaSpacePlatform[]
local function platforms()
  local found = {}
  for _, surface in pairs(game.surfaces) do
    if surface.platform then found[#found + 1] = surface.platform end
  end
  return found
end

---Forget what has already gone overboard, so that what is there later went over since.
local function clear_ejected()
  for _, platform in pairs(platforms()) do platform.clear_ejected_items() end
end

---Where each item thrown over the side this round went over.
---
---An ejected item drifts, so where it is now is not where it left. It carries the tick it
---was made and the distance it moves each tick, which is enough to wind it back to the spot
---it was thrown from, and that spot is the one a belt aims at.
---@return table<string, MapPosition[]> by surface name
---@return integer how many items in all
local function ejected_origins()
  local by_surface, total = {}, 0
  for _, platform in pairs(platforms()) do
    local name = platform.surface.name
    local list = by_surface[name] or {}
    for _, item in pairs(platform.ejected_items) do
      local age = game.tick - item.creation_tick
      list[#list + 1] = {
        x = item.position.x - (item.movement.x or item.movement[1] or 0) * age,
        y = item.position.y - (item.movement.y or item.movement[2] or 0) * age,
      }
      total = total + 1
    end
    by_surface[name] = list
  end
  return by_surface, total
end

---Was something thrown over the side from this spot?
---@param origins MapPosition[]?
---@param spot MapPosition
---@return boolean
local function thrown_from(origins, spot)
  if not origins then return false end
  for _, origin in pairs(origins) do
    local dx, dy = origin.x - spot.x, origin.y - spot.y
    if (dx * dx) + (dy * dy) <= 4 then return true end
  end
  return false
end

---Whether anything at all is waiting to take items off this entity.
---@param entity LuaEntity
---@return boolean
---Whether the mod is watching this belt, asked of the mod.
---
---Reading its marks instead was the first idea and does not work: they are off unless a
---player turns them on, and a mod may not turn another mod's setting on -- "Settings can
---only be changed by the owning player or the mod that made the setting".
---@param unit_number uint
---@return boolean
local function is_watched(unit_number)
  if not remote.interfaces["belt-overflow"]
      or not remote.interfaces["belt-overflow"].watching then
    return false
  end
  return remote.call("belt-overflow", "watching", unit_number) and true or false
end

local function is_end_of_line(entity)
  local kind = entity.type
  if kind == "underground-belt" and entity.belt_to_ground_type == "input" then
    return entity.underground_belt_neighbour == nil
  end
  if kind == "linked-belt" and entity.linked_belt_type == "input" then
    return entity.linked_belt_neighbour == nil
  end
  if (kind == "loader" or kind == "loader-1x1") and entity.loader_type == "input" then
    return entity.loader_container == nil
  end
  local neighbours = entity.belt_neighbours
  return #((neighbours and neighbours.outputs) or {}) == 0
end

---Every belt-like entity on the map, once each.
---@param fn fun(entity: LuaEntity, surface: LuaSurface)
local function each_belt(fn)
  for _, surface in pairs(game.surfaces) do
    for chunk in surface.get_chunks() do
      for _, entity in pairs(surface.find_entities_filtered{
          area = chunk.area, type = BELT_TYPES }) do
        -- a chunk search returns anything overlapping the chunk, so only take each
        -- entity in the chunk its own position falls in
        if math.floor(entity.position.x / 32) == chunk.x
            and math.floor(entity.position.y / 32) == chunk.y then
          fn(entity, surface)
        end
      end
    end
  end
end

---@param entity LuaEntity
---@return boolean full
---@return table<integer, integer> counts
local function full_lanes(entity)
  local caps = caps_for(entity)
  local full, counts = false, {}
  for line = 1, LINES[entity.type] or 2 do
    local ok, tl = pcall(entity.get_transport_line, line)
    if ok and tl then
      -- Stacks, not items, the same as the mod: a lane holds so many positions, and
      -- where belt stacking is researched each position carries a stack of several
      -- items. Counting items here called every lane carrying one stack full, and then
      -- reported the mod for not spilling from a belt that was three quarters empty.
      local count = #tl
      counts[line] = count
      local cap = caps and caps[line]
      if cap and count >= cap then full = true end
    end
  end
  return full, counts
end

---What each line looked like, so that the same look a moment later says whether anything
---about it changed.
---
---Three things rather than only where the front item sits. The mod takes the item *behind*
---the front one, deliberately, so that whatever is at the end of the line is never kept
---waiting for its next one to slide up -- which means a belt being emptied as fast as the
---mod can empty it has a front item that never budges. Watching only that reported such a
---belt as standing still, and a belt standing still with nothing spilled beside it is what
---this counts as a miss, so the mod working read here as the mod failing.
local function remember_heads(entity, into)
  for line = 1, LINES[entity.type] or 2 do
    local ok, tl = pcall(entity.get_transport_line, line)
    if ok and tl and tl.get_item_count() > 0 then
      local detailed = tl.get_detailed_contents()
      if detailed[1] then
        into[entity.unit_number * 8 + line] = {
          front = detailed[1].position,
          count = #detailed,
          behind = detailed[2] and detailed[2].unique_id or 0,
        }
      end
    end
  end
end

---Whether any line that had something on it has changed since.
---@return boolean moved
---@return boolean judged whether there was anything to judge it against
local function anything_moved(entity, before)
  local judged = false
  for line = 1, LINES[entity.type] or 2 do
    local was = before[entity.unit_number * 8 + line]
    if was then
      judged = true
      local ok, tl = pcall(entity.get_transport_line, line)
      if ok and tl then
        local detailed = tl.get_detailed_contents()
        if not detailed[1]
            or math.abs(detailed[1].position - was.front) > 0.001
            or #detailed ~= was.count
            or (detailed[2] and detailed[2].unique_id or 0) ~= was.behind then
          return true, true
        end
      end
    end
  end
  return false, judged
end

---The spot the mod would put an overflowing item, worked out the way the mod works it out:
---about a tile past the end of the belt, a little to one side depending on the lane.
---@param entity LuaEntity
---@param line integer
---@return MapPosition
local N, E, S, W = defines.direction.north, defines.direction.east,
                   defines.direction.south, defines.direction.west
local AHEAD = { [N] = {0,-1}, [E] = {1,0}, [S] = {0,1}, [W] = {-1,0} }

---How far from the spot a thing has to be before it is not at the spot. Used for every
---question asked about the spill spot, so that what gets printed about a miss is what was
---tested rather than a wider look that turns up a neighbour.
local AT_SPOT = 0.4

---How far from the spot to look for evidence that a belt spilled.
---
---Wider than the spot itself, because what the mod puts down does not always land there.
---Spilling searches outward when the tile it is aimed at will not take the item, and the
---mod then remembers that pile and tops it up rather than making a new one, so every spill
---after the first leaves no new thing to find and the pile may be some tiles off. The
---ground is swept clean at the start of the short stretch this judges, so anything lying
---within reach of a belt was spilled during it.
---
---It is a compromise and worth knowing as one: too wide and a belt gets the credit for its
---neighbour's overflow, too narrow and a working belt is reported for doing nothing. If
---this starts letting misses through, the honest fix is to make the mod say where it put
---things rather than to keep widening the circle.
local EVIDENCE_REACH = 3

---Where the mod would put an item coming off this lane.
---
---Worked out the way the mod works it out, from the engine: position 0 on a transport line
---is the point an item reaches just before it leaves, and get_line_item_position turns that
---into somewhere on the map. This used to be a hand copy of the offsets the mod applied by
---hand, which is two copies of one piece of arithmetic and drifted the moment the mod
---stopped doing it that way.
local function spill_spot(entity, line)
  local pos = entity.position
  local ok, tl = pcall(entity.get_transport_line, line)
  if not ok or not tl then return pos end
  local ahead = AHEAD[entity.direction]
  if not ahead then return pos end
  local front = tl.get_line_item_position(0)
  local kind = entity.type
  if (kind == "underground-belt" and entity.belt_to_ground_type == "input")
      or (kind == "linked-belt" and entity.linked_belt_type == "input") then
    -- beside the way in rather than past it, the same as the mod
    local sx = ahead[1] == 0 and (front.x > pos.x and 0.65 or -0.65) or 0
    local sy = ahead[2] == 0 and (front.y > pos.y and 0.65 or -0.65) or 0
    return { x = pos.x + sx - ahead[1] * 0.25, y = pos.y + sy - ahead[2] * 0.25 }
  end
  return { x = front.x + ahead[1] * 0.55, y = front.y + ahead[2] * 0.55 }
end

---Is anything lying where this belt would spill it? The ground was swept clean when this
---round began, so whatever is there was spilled since, however early in the round that
---was. Asked per lane rather than in a circle round the belt, which would pick up a
---neighbour's overflow.
---How near an edge counts as being against it. The same number the mod uses, and it has to
---stay the same number: this is asking whether the mod's own rule would have fired.
local AT_THE_BRINK = 0.24

---How near an edge counts as touching it, for a belt. The mod's own number.
local NEAR_EDGE = 0.34

---The tiles a thing lying at `at` is touching: its own, and any it is within `margin` of.
---@param at MapPosition
---@param margin number
---@return integer[][]
local function touching_tiles(at, margin)
  local tx, ty = math.floor(at.x), math.floor(at.y)
  local ox, oy = at.x - tx, at.y - ty
  local tiles = { { tx, ty } }
  local sx = ox < margin and -1 or (ox > 1 - margin and 1 or 0)
  local sy = oy < margin and -1 or (oy > 1 - margin and 1 or 0)
  if sx ~= 0 then tiles[#tiles + 1] = { tx + sx, ty } end
  if sy ~= 0 then tiles[#tiles + 1] = { tx, ty + sy } end
  if sx ~= 0 and sy ~= 0 then tiles[#tiles + 1] = { tx + sx, ty + sy } end
  return tiles
end

---Is there a belt where this landed, or in a tile it is touching?
---
---The mod does not spill onto belts. It spills onto the ground, and then, at the end of
---the tick, offers each thing that landed to a belt beside it -- which picks the item up
---and carries it off, leaving nothing on any ground for this to find. A belt doing that is
---a belt overflowing, but it is indistinguishable from the outside from one that did
---nothing, so it goes down as an excuse rather than as evidence: the audit cannot see that
---it happened, only that it would have.
---@param surface LuaSurface
---@param at MapPosition
---@return boolean
local function belt_touching(surface, at)
  for _, tile in pairs(touching_tiles(at, NEAR_EDGE)) do
    if surface.find_entities_filtered{
        area = { { tile[1], tile[2] }, { tile[1] + 1, tile[2] + 1 } }, limit = 1,
        type = { "transport-belt", "underground-belt", "splitter", "linked-belt",
                 "loader", "loader-1x1" } }[1] then
      return true
    end
  end
  return false
end

---Could anything be put down where this belt would spill it? A belt at the spot takes the
---item and carries it off, leaving nothing on the ground to find; and at the edge of a
---space platform, or in a factory where every tile within reach is taken up, nothing will
---take it at all, which the mod answers by leaving the item on the belt.
---
---Asked by trying it and clearing up afterwards, since nothing else gives a straight
---answer.
---@param entity LuaEntity
---@param surface LuaSurface
---@param counts table
---@return string? why nil if something could be put down there
---@return MapPosition? landed where a trial item ended up, which can be some way from the
---spot it was aimed at when that spot is water or is taken up
local function nothing_would_take_it(entity, surface, counts)
  for line, count in pairs(counts) do
    if count > 0 then
      local spot = spill_spot(entity, line)
      if surface.find_entities_filtered{ position = spot, radius = AT_SPOT, limit = 1,
          type = { "transport-belt", "underground-belt", "splitter", "linked-belt" } }[1] then
        return "a belt at the spot carries it away"
      end
      -- Asked the way the mod asks it: onto the ground only, no falling back to the belt
      -- it came off, and no further than the mod will look. A trial with allow_belts on
      -- answers a question the mod no longer asks.
      local made = surface.spill_item_stack{
        position = spot, stack = { name = "iron-plate", count = 1 },
        enable_looted = false, allow_belts = false,
        use_start_position_on_failure = false, max_radius = 32 }
      local landed = made[1] and made[1].position
      for _, thing in pairs(made) do thing.destroy() end
      if landed and belt_touching(surface, landed) then
        return "a belt beside where it lands carries it away"
      end
      if landed then return nil, landed end
    end
  end
  return "nothing there will take it"
end

---Would an item lying here be swallowed?
---
---The mod destroys an overflow that comes to rest against water, and the tile it asks is
---the one the engine asks: whether the tile collides with the item layer. Nothing can be
---put down on such a tile, so an item beside one slides in. Oil oceans, wetlands and
---shallow water wear the water layer without wearing this one and hold an item perfectly
---well -- see test/probe/water-transcript-2.1.17.txt -- so asking about water here would
---call a working belt destroyed.
---
---Holes are left out. What goes over the side of a platform is counted already, by the
---list the platform keeps, and a hole anywhere else is something the mod declines to use.
---@param surface LuaSurface
---@param at MapPosition
---@return boolean
local function swallowed_at(surface, at)
  for _, tile in pairs(touching_tiles(at, AT_THE_BRINK)) do
    local ground = surface.get_tile(tile[1], tile[2])
    if ground.valid and ground.collides_with("item")
        and not ground.collides_with("empty_space") then
      return true
    end
  end
  return false
end

---Is anything lying where this belt would spill it, or did the mod get rid of it on
---purpose?
---
---Three ways a belt can have overflowed and left nothing on the ground to find, and all
---three are the mod working rather than the mod missing:
---
---  * on a space platform an overflow aimed at empty space is thrown clear and drifts
---    away. What the platform keeps instead is a list of what has gone overboard, and each
---    entry winds back to the spot it was thrown from.
---  * a belt aimed straight into water drops what comes off it in.
---  * an overflow that lands against water slides in.
---
---The last two are asked by replaying them: the spot the mod aims at is asked directly,
---and where a trial spill actually comes to rest is asked the way the mod asks it. Without
---this the audit counts a belt pointed at a lake as a belt that did nothing, which on a
---Space Age save is a belt on Nauvis, Vulcanus or Aquilo, and there is no telling those
---from real misses in the report.
---@param entity LuaEntity
---@param surface LuaSurface
---@param counts table
---@param origins MapPosition[]? where things went over the side on this surface
---@return boolean
---@return string? how nil when it landed on the ground the ordinary way
local function overflowing(entity, surface, counts, origins)
  for line, count in pairs(counts) do
    if count > 0 then
      local spot = spill_spot(entity, line)
      if #surface.find_entities_filtered{
          type = "item-entity", position = spot, radius = EVIDENCE_REACH } > 0 then
        return true
      end
      if thrown_from(origins, spot) then return true, "over the side" end
      if swallowed_at(surface, spot) then return true, "into the water" end
      -- Where a spill aimed at this spot actually comes to rest. The tile it is aimed at
      -- may be dry and the bank it is pushed onto may not be.
      local made = surface.spill_item_stack{
        position = spot, stack = { name = "iron-plate", count = 1 },
        enable_looted = false, allow_belts = false,
        use_start_position_on_failure = false, max_radius = 32 }
      local landed = made[1] and made[1].position
      for _, thing in pairs(made) do thing.destroy() end
      if landed and swallowed_at(surface, landed) then return true, "into the water" end
    end
  end
  return false
end

local function count_ground()
  local total = 0
  for _, surface in pairs(game.surfaces) do
    total = total + #surface.find_entities_filtered{ type = "item-entity" }
  end
  return total
end

local function say(text)
  helpers.write_file("bo-audit.txt", text .. "\n", true)
  log("AUDIT " .. text)
end

---Clear the ground, so that everything found on it later was spilled after this moment.
---@return integer
local function sweep()
  local swept = 0
  for _, surface in pairs(game.surfaces) do
    for _, thing in pairs(surface.find_entities_filtered{ type = "item-entity" }) do
      thing.destroy()
      swept = swept + 1
    end
  end
  return swept
end

---Note where the front item on every full lane is sitting.
---@param into string which set of notes to write, "heads" at the start of the window or
---"late" at its halfway mark
---@return integer
local function note_heads(into)
  storage[into] = {}
  local noted = 0
  each_belt(function(entity)
    if full_lanes(entity) then
      remember_heads(entity, storage[into])
      noted = noted + 1
    end
  end)
  return noted
end

local function audit(round_name)
  local before = storage.heads or {}
  local totals, buckets, examples = {}, {}, {}
  local ends, ends_full, missed = 0, 0, 0
  local overboard, thrown = ejected_origins()

  each_belt(function(entity, surface)
    local kind = entity.type
    totals[kind] = (totals[kind] or 0) + 1
    if not is_end_of_line(entity) then return end
    ends = ends + 1
    local full, counts = full_lanes(entity)
    if not full then return end
    ends_full = ends_full + 1

    local moved, judged = anything_moved(entity, before)
    if not judged then
      -- Nothing to judge it on from the start of the window; try the halfway notes.
      moved, judged = anything_moved(entity, storage.late or {})
    end
    local spilling, how = overflowing(entity, surface, counts, overboard[surface.name])
    local excuse, landed
    -- A lane with nothing on it at either of the two notes has no reading to be judged
    -- against, and reads as one that has not moved since -- when what it has done is fill
    -- up in the meantime. Measured on a Vulcanus belt that stood empty for 118 of the 120
    -- ticks and took four items in the last ten: full and still at the reckoning, and
    -- nothing the mod could have shed because there had been nothing there to shed. It is
    -- shed promptly in the next round, once it has been full for a whole one.
    --
    -- This is the one place the audit excuses a belt without looking at what is around it,
    -- so it is kept as narrow as the harness allows: a lane still has to have been empty at
    -- the halfway mark as well to reach it, which puts the most a belt can hide behind it
    -- at half a window.
    local unjudged = not judged
    if not spilling and not unjudged then
      excuse, landed = nothing_would_take_it(entity, surface, counts)
      -- spilling looks outward from the spot it is aimed at, so over water or over
      -- anything taken up the item ends up some tiles away: look where one actually goes
      if landed and #surface.find_entities_filtered{
          type = "item-entity", position = landed, radius = EVIDENCE_REACH } > 0 then
        spilling = true
      end
    end
    local name = ("%-18s %-6s %s"):format(kind,
      moved and "moving" or (unjudged and "new" or "still"),
      spilling and ("overflowing" .. (how and (" " .. how) or ""))
        or (unjudged and "only just filled")
        or (excuse and ("nothing to spill onto: " .. excuse))
        or "NOTHING SPILLED")
    buckets[name] = (buckets[name] or 0) + 1
    if not spilling and not moved and not excuse and not unjudged then
      missed = missed + 1
      local shown = {}
      for line, count in pairs(counts) do
        shown[#shown + 1] = ("%d:%d"):format(line, count)
      end
      -- what is standing where the overflow would go, since a spot with a belt on it
      -- takes the item away again and a spot that is not ground never had it
      local at_spot = {}
      for line, count in pairs(counts) do
        if count > 0 then
          local spot = spill_spot(entity, line)
          for _, thing in pairs(surface.find_entities_filtered{
              position = spot, radius = AT_SPOT }) do
            at_spot[#at_spot + 1] = thing.name
          end
          at_spot[#at_spot + 1] = "on " .. surface.get_tile(spot).name
        end
      end
      -- what the engine says this hands over to, since a belt the mod does not think is
      -- an end is a disagreement about that and not about spilling
      local feeds = {}
      for _, out in pairs((entity.belt_neighbours or {}).outputs or {}) do
        feeds[#feeds + 1] = out.type
      end
      if kind == "underground-belt" and entity.underground_belt_neighbour then
        feeds[#feeds + 1] = "its own far half"
      end
      examples[#examples + 1] =
        ("%s on %s at %.1f,%.1f dir=%d shape=%s lanes[%s] status=%s feeds[%s] watched=%s "
          .. "spill spot: %s")
          :format(kind, surface.name, entity.position.x, entity.position.y,
            entity.direction, kind == "transport-belt" and entity.belt_shape or "-",
            table.concat(shown, " "), tostring(entity.status),
            table.concat(feeds, ","),
            tostring(is_watched(entity.unit_number)),
            table.concat(at_spot, ", "))
    end
  end)

  say("")
  say("=== " .. round_name .. " ===")
  local kinds = {}
  for kind in pairs(totals) do kinds[#kinds + 1] = kind end
  table.sort(kinds)
  local counted = {}
  for _, kind in pairs(kinds) do
    counted[#counted + 1] = ("%s %d"):format(kind, totals[kind])
  end
  say("belt-like entities: " .. table.concat(counted, ", "))
  say(("items spilled since the sweep %d ticks ago (t=%d..%d): %d")
    :format(game.tick - (storage.swept_at or game.tick),
      storage.swept_at or game.tick, game.tick, count_ground()))
  say(("items thrown over the side of a platform in the same stretch: %d"):format(thrown))
  say(("ends of transport lines: %d, of them full: %d"):format(ends, ends_full))
  local names = {}
  for name in pairs(buckets) do names[#names + 1] = name end
  table.sort(names)
  for _, name in pairs(names) do
    say(("  %-46s %6d"):format(name, buckets[name]))
  end
  say(("full ends that neither moved nor spilled anything: %d"):format(missed))
  for i = 1, math.min(40, #examples) do say("  " .. examples[i]) end
  if #examples > 40 then say(("  ... and %d more"):format(#examples - 40)) end
  return missed
end

---Switch these off rather than take them off the map. Destroying thirty thousand
---inserters in one tick stopped a megabase ticking at all, and an inserter that is not
---running serves here just as well: it moves nothing.
---
---2.1 made LuaEntity.active read only and gave the writing side its own name, so this
---sets disabled_by_script rather than active.
---@param types string[]
---@return integer
local function stop(types)
  local stopped = 0
  for _, surface in pairs(game.surfaces) do
    for _, thing in pairs(surface.find_entities_filtered{ type = types }) do
      if thing.valid and not thing.disabled_by_script then
        thing.disabled_by_script = true
        stopped = stopped + 1
      end
    end
  end
  return stopped
end

---A little factory to audit, for when the save has next to no belts in it. The default
---save is a nearly empty one, and a run against it should still exercise all three rounds
---rather than reporting nothing three times.
local function seed()
  local surface = game.surfaces[1]
  local origin = { x = 200.5, y = 200.5 }
  local function at(dx, dy) return { x = origin.x + dx, y = origin.y + dy } end
  local function place(name, dx, dy, direction, extra)
    local args = { name = name, position = at(dx, dy), direction = direction,
                   force = "player", raise_built = true }
    for key, value in pairs(extra or {}) do args[key] = value end
    return surface.create_entity(args)
  end
  surface.request_to_generate_chunks(origin, 2)
  surface.force_generate_chunk_requests()
  for _, thing in pairs(surface.find_entities_filtered{ position = origin, radius = 40 }) do
    if thing.type ~= "character" then thing.destroy() end
  end

  ---An endless supply of plates.
  local function source(dx, dy)
    local chest = place("infinity-chest", dx, dy, E)
    chest.infinity_container_filters = {
      { index = 1, name = "iron-plate", count = 200, mode = "exactly" },
    }
    return chest
  end

  -- a line fed by a loader, ending in nothing: overflows from the start, and stops being
  -- fed at all once the loaders go
  source(0, 0)
  place("loader", 1.5, 0, E, { type = "output" })
  for n = 3, 8 do place("transport-belt", n, 0, E) end

  -- a line fed by an inserter, ending in nothing: the same, for the round that takes the
  -- inserters away
  source(0, 3)
  place("fast-inserter", 1, 3, defines.direction.west)
  for n = 2, 7 do place("transport-belt", n, 3, E) end

  -- a line whose end is emptied by an inserter, so it only backs up once that goes: this
  -- is the case that makes the first round look better than it is
  source(0, 6)
  place("loader", 1.5, 6, E, { type = "output" })
  for n = 3, 8 do place("transport-belt", n, 6, E) end
  place("fast-inserter", 9, 6, defines.direction.east)
  place("steel-chest", 10, 6, E)

  -- an underground pair with nothing after it, and a splitter with nothing after it
  source(0, 9)
  place("loader", 1.5, 9, E, { type = "output" })
  place("transport-belt", 3, 9, E)
  place("underground-belt", 4, 9, E, { type = "input" })
  place("underground-belt", 8, 9, E, { type = "output" })

  source(0, 12)
  place("loader", 1.5, 12, E, { type = "output" })
  place("transport-belt", 3, 12, E)
  place("splitter", 4, 12.5, E)

  -- and a belt that side loads into a line going somewhere
  source(3, 14)
  place("loader", 4.5, 14, S, { type = "output" })
  place("transport-belt", 4, 16, S)
  for n = 5, 12 do place("transport-belt", n, 17, E) end

  remote.call("belt-overflow", "refreshData")
end

---A game that has been won stops advancing, and a save somebody uploaded after winning
---is exactly that. Told to carry on, it ticks like any other.
local function keep_running()
  if game.finished or game.finished_but_continuing or game.tick_paused then
    game.tick_paused = false
    game.set_game_state{ game_finished = false, can_continue = true }
    return true
  end
  return false
end

script.on_event(defines.events.on_pre_scenario_finished, function()
  log("AUDIT the scenario says it has finished; carrying on regardless")
  game.set_game_state{ game_finished = false, can_continue = true }
end)

script.on_event(defines.events.on_tick, function(event)
  if keep_running() then
    log("AUDIT the game had finished; told it to carry on at tick " .. event.tick)
  end
  if not storage.t0 then
    storage.t0 = event.tick
    local belts = 0
    each_belt(function() belts = belts + 1 end)
    say(("belt-overflow audit, %d belt-like entities on the map"):format(belts))
    if belts < WORTH_AUDITING then
      say("hardly any belts here, so a small factory has been built to audit instead")
      seed()
    end
    return
  end

  local age = event.tick - storage.t0
  if age % 200 == 0 then
    log(("AUDIT tick %d, %d into the run"):format(event.tick, age))
  end
  local per = SETTLE + WINDOW
  for index, round in ipairs(ROUNDS) do
    local starts = (index - 1) * per + 1
    if age == starts then
      if round.stop then
        say(("switched off %d %s"):format(stop(round.stop),
          table.concat(round.stop, " and ")))
      end
    elseif age == starts + SETTLE then
      -- Swept once the factory has backed up rather than while it was still backing up, so
      -- that what is lying on the ground was spilled over the same stretch the movement
      -- check covers, and an item that landed on a belt has not had a whole round to ride
      -- out of sight. A belt that is still full at the reckoning is one something is still
      -- feeding -- the mod empties a dead end that nothing refills -- so it should be
      -- spilling during this stretch and not only during the one before it.
      say(("swept %d items off the ground and cleared what had gone overboard, "
        .. "watching for %d ticks"):format(sweep(), WINDOW))
      clear_ejected()
      storage.swept_at = event.tick
      say(("noted the front item on %d full lanes"):format(note_heads("heads")))
    elseif age == starts + SETTLE + math.floor(WINDOW / 2) then
      -- Again halfway, so that a lane which was empty when the window opened and has been
      -- full since is still judged on the half of the window it spent full. Without this a
      -- belt that filled at any point in the window was excused entirely, which is a wide
      -- enough hole to hide a real miss in.
      note_heads("late")
    elseif age == starts + SETTLE + WINDOW then
      local missed = audit(round.name)
      -- Written by run.sh when it is bisecting. The first round of a good build finds
      -- nothing, so stopping at the first round that finds anything turns a run of three
      -- rounds into a run of one, which on a megabase is the difference between waiting
      -- two and a half minutes for an answer and waiting seven.
      if stop_at_first then
        -- One round is the whole run while bisecting: a good build finds nothing in it,
        -- and on a megabase that is the difference between waiting a couple of minutes for
        -- an answer and waiting seven.
        say(("BISECT %s after one round"):format(missed == 0 and "CLEAN" or
          ("%d misses"):format(missed)))
        say("AUDIT COMPLETE")
        return
      end
      if index == #ROUNDS then say("AUDIT COMPLETE") end
    end
  end
end)
