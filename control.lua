
---@alias BeltLikeEntity LuaEntity.TransportBelt|LuaEntity.UndergroundBelt|LuaEntity.Splitter|LuaEntity.LinkedBelt|LuaEntity.TransportBeltConnectable|LuaEntity.Ghost

---@class TerminalBelt
---@field indicator? uint64 the id of the mark drawn over this belt, if any
---@field edges? { [integer]: MapPosition } the hole in the world this lane last used
---@field heads? { [integer]: number } where the front item on each lane sat at the last look
---@field sources? { [integer]: BeltLikeEntity } which belt each lane is being taken from
---@field reaches? { [integer]: number } how far the last spill on each lane landed
---@field interval? integer how many ticks between looks at this belt
---@field speed? number how far this belt carries an item in a tick
---@field quiet? integer how many readings in a row found nothing to do here
---@field defer? uint the tick before which nothing on this belt can have reached the end
---@field looked? uint the tick this belt was last looked at
---@field expect? { [integer]: uint } the id of the item each lane should find at its front
---@field entity BeltLikeEntity The entity that might be terminal
---@field lines integer[] The indices of the transport lines of this belt that might be terminal

---@class Array2D<T>: { [number]: { [number]: T } }

---For performing arithmetic on directions
---@alias DirectionInteger defines.direction|integer


---What the mod keeps in the save.
---
---Described rather than assigned. 2.0 renamed the save table from global to storage and
---stopped it existing while control.lua is being read, so the old trick of naming the
---fields at file scope to please the language server now fails outright: there is nothing
---to index yet. A class does the same job without running anything.
---@class BeltOverflowStorage
---@field terminal_belts { [uint]: TerminalBelt } every belt that might be the start of an overflow, by unit number
---
---Nothing is assigned here on purpose. Writing to storage while control.lua is being read
---would either do nothing or replace the engine's own table with whatever it happens to
---be at that moment, which is nothing at all.

--- How often to look at a belt of each kind, remembered by name and worked out on demand.
local poll_intervals = {}

---Work out how often to look at the belts, from the setting.
---
---Read again whenever the setting changes rather than only while control.lua is being
---loaded, or a player who moves the slider sees nothing happen until they restart.
--- How far from the spot it is aimed at an overflowing item may come to rest, or nil for
--- as far as it takes. Unlimited is what a factory wants: spilling that gives up leaves
--- the belt jammed, and a belt jammed by this mod is the mod failing at its one job.
--- Limiting it is for tests, which need spilling to be able to fail somewhere small.
local spill_reach

--- Whether what comes off a belt gathers into one pile of a full stack, or lies on the
--- ground an item at a time. Gathering is the default: a factory overflowing in earnest
--- makes a great many item entities otherwise, and they are all in the same place anyway.
--- Some players would rather see what the game does with anything else dropped on the
--- ground, so it is a setting rather than a rule.
local spill_stacks

local function refreshSpilling()
  spill_stacks = settings.global['belt_overflow_spill_stacks'].value--[[@as boolean]]
end
refreshSpilling()

local function refreshPolling()
  local reach = settings.global['belt_overflow_spill_reach'].value--[[@as integer]]
  spill_reach = reach > 0 and reach or nil
  -- worked out from the new rate the next time each kind of belt is asked about
  poll_intervals = {}
  -- and anything already being watched works its own out again
  if storage and storage.terminal_belts then
    for _, record in pairs(storage.terminal_belts) do record.interval = nil end
  end
end
refreshPolling()



--- What a belt says about itself when a circuit is holding it still.
local SWITCHED_OFF = defines.entity_status.disabled_by_control_behavior

local defines_direction = defines.direction
local N, E, S, W = defines_direction.north, defines_direction.east, defines_direction.south, defines_direction.west

--- The tile in front of something facing each way. Written out rather than rotated,
--- because rotating builds four tables to answer a question with two numbers in it, and
--- this is asked once for every belt on the map.
local AHEAD = {[N]={0,-1},[E]={1,0},[S]={0,1},[W]={-1,0}}

--- How fast each kind of belt runs, remembered by name. A prototype lookup is not free and
--- there are only ever a handful of answers.
local belt_speeds = {}
---@param entity LuaEntity
---@return number
local function belt_speed_of(entity)
  local speed = belt_speeds[entity.name]
  if speed == nil then
    speed = entity.prototype.belt_speed
    belt_speeds[entity.name] = speed
  end
  return speed
end

--- No lines, which is the answer for nearly every belt on a map: they feed the next belt
--- along and that is that. Shared, because building a fresh empty table for each of three
--- hundred thousand belts is three hundred thousand tables for nothing. Nothing keeps it:
--- an empty answer is only ever counted, never stored.
local NO_LINES = {}

--- The kinds of thing this mod has an opinion about.
local BELT_TYPES = {["transport-belt"]=true, ["underground-belt"]=true,
                    ["linked-belt"]=true, ["splitter"]=true}
--- and the same, in the shape find_entities_filtered wants
local BELT_TYPE_LIST = {"transport-belt", "underground-belt", "linked-belt", "splitter"}

--- The two kinds of loader. A loader is not a belt: it moves what its chest will take and
--- no more, so a lane handing over to one has nowhere to go the moment that chest is full.
local LOADER_TYPES = {["loader"]=true, ["loader-1x1"]=true}

---Whether what this hands over to will take what is on it.
---
---Only ever asked about a join the engine says exists, and belt_neighbours is the engine's
---own answer to that: a belt nose to nose with another, one pointed at the side of a
---splitter or at the back of an underground exit, one with a loader facing it, all have
---nothing in their outputs at all. None of that needs recognising here any more. What is
---left are the joins that exist and still do not flow.
---@param entity BeltLikeEntity
---@param target LuaEntity whatever this hands over to
---@param entity_to_ignore BeltLikeEntity?
---@return boolean
local function output_refuses(entity, target, entity_to_ignore)
  local target_type = target.type
  -- a ghost is a drawing of a belt and carries nothing
  if target_type == "entity-ghost" then return true end
  -- nor does a belt that is not running. A circuit switching a belt off makes a dead end of
  -- whatever feeds it. Asked of status rather than of active: a belt is never active, since
  -- belts are moved by the belt system and not by the list of entities the game updates,
  -- and reading active gets false for every belt on the map.
  if target.status == SWITCHED_OFF then return true end
  -- And a belt that can be switched off counts too, whether or not it is off at this
  -- moment. Nothing tells the mod when a circuit changes its mind -- there is no event for
  -- it -- so a belt wired to obey one has to be treated as a dead end from the day it is
  -- wired. It costs a poll that finds nothing whenever the belt is in fact running, and
  -- what that poll looks at is whether anything has moved, which it has.
  local behaviour = target.get_control_behavior()
  if behaviour and behaviour.object_name == "LuaTransportBeltControlBehavior"
      and behaviour.circuit_enable_disable then
    return true
  end
  if LOADER_TYPES[target_type] then return true end
  -- a fast belt handing over to a slow one backs up however well the two are joined
  if belt_speed_of(entity) > belt_speed_of(target) then return true end
  if target.direction == entity.direction then return false end

  -- Only a belt can turn to meet something. Anything else taking this at an angle is
  -- being side loaded, and squeezing in beside what is already on it means waiting for a
  -- gap that may never come.
  if target_type ~= "transport-belt" then return true end

  -- Arriving at an angle is either a corner, which flows, or a side load, which has to
  -- wait for a gap and so can stay stuck for good. A belt turns to meet whatever feeds it
  -- when that is the only thing feeding it, so the question is whether anything else does.
  -- Asking the engine who feeds it beats working it out from the tiles behind it, and it
  -- stays right while a belt is being taken away, which is when what is standing there and
  -- what is about to be standing there differ.
  for _, feeder in pairs((target.belt_neighbours or {}).inputs or {}) do
    if feeder ~= entity and feeder ~= entity_to_ignore and feeder.type ~= "entity-ghost" then
      return true
    end
  end
  return false
end

---Identify which transport lines on a BeltLikeEntity are potentially terminal
---
---Every join but one is in belt_neighbours, which is the engine's own account of what
---hands over to what. The exception is a pair -- an underground entrance and its exit, a
---linked belt and its partner -- which is not a matter of which tiles touch and has a
---property of its own.
---Also says whether anything lies downstream at all, which is a different question from
---whether this belt is a dead end. A belt handing over to a slower one, to a loader, or to
---a belt a circuit may stop is a dead end with somebody waiting at the end of it; a belt
---with nothing ahead of it whatever has nobody to wait for. What the front item of a lane
---is for depends on which of those it is, so the answer travels with the lines.
---@param args check_and_update_entity_param
---@return integer[] lines Indices of the terminal belt lines
---@return boolean alone Whether nothing whatever lies downstream
local function terminal_belt_lines(args)
  local entity = args.entity
  local entity_to_ignore = args.entity_to_ignore
  if entity == entity_to_ignore then return NO_LINES end
  local entity_type = entity.type

  if entity_type == "underground-belt" and entity.belt_to_ground_type == "input" then
    local partner = entity.underground_belt_neighbour
    if partner and partner ~= entity_to_ignore and partner.type ~= "entity-ghost" then
      return NO_LINES
    end
    -- an entrance with nowhere to surface is a dead end, buried lanes and all
    return {1, 2, 3, 4}, true
  end
  if entity_type == "linked-belt" and entity.linked_belt_type == "input" then
    local partner = entity.linked_belt_neighbour
    if partner and partner ~= entity_to_ignore and partner.type ~= "entity-ghost" then
      return NO_LINES
    end
    return {1, 2}, true
  end

  local outputs = (entity.belt_neighbours or {}).outputs or {}
  local ways_out = 0
  for i = 1, #outputs do
    local target = outputs[i]
    if target ~= entity_to_ignore and not output_refuses(entity, target, entity_to_ignore) then
      ways_out = ways_out + 1
    end
  end

  if entity_type == "splitter" then
    -- A splitter's outputs hold one entry per half, the same entity twice over if both
    -- halves feed it, so two of them means both halves have somewhere to go. It is all or
    -- nothing because a splitter balances: whatever backs up on one side is shortly
    -- backing up on both.
    if ways_out < 2 then return {5, 6, 7, 8}, #outputs == 0 end
    return NO_LINES
  end
  if ways_out == 0 then return {1, 2}, #outputs == 0 end
  return NO_LINES
end

---Draw a mark over a belt that might overflow, if the setting is on.
---
---A drawing rather than an entity. It is not on the map at all: nothing can walk into it,
---no other mod's search of the map will turn it up, no deconstruction planner will find it,
---and the game need not think about it while it is off screen. Better still, the engine
---ties it to the belt and takes it away when the belt goes, so there is no longer any such
---thing as a mark left behind -- which is what the old ones needed a second walk of the
---whole map to tidy up.
---@param entity BeltLikeEntity The entity to draw a mark over
---@return uint64? The id of what was drawn, or nil if marks are switched off
local function create_indicator(entity)
  if not settings.global['belt_overflow_draw_indicators'].value then return nil end
  local sprite, orientation = "belt-overflow-indicator", 0
  if entity.type == "splitter" then
    -- a splitter is two tiles across the way it faces, and a drawing can be turned where
    -- an entity could not, so one wide mark serves both ways round
    sprite = "belt-overflow-indicator-wide"
    if (entity.direction % S) ~= 0 then orientation = 0.25 end
  end
  return rendering.draw_sprite{
    sprite = sprite,
    orientation = orientation,
    target = entity,
    surface = entity.surface,
    render_layer = "wires",
  }.id
end

---Take away a mark, if it is still there.
---
---It may well not be: the engine destroys a mark along with the belt it was drawn over,
---which is the common way for one to end.
---@param id uint64?
local function destroy_indicator(id)
  if id then
    local object = rendering.get_object_by_id(id)
    if object then object.destroy() end
  end
end

---Everything this mod has drawn, whether or not it is still remembered.
---
---The engine takes a mark away with the belt it was drawn over, so a mark cannot outlive
---its belt. It can outlive the mod's memory of its belt, which is a different thing: the
---registry is thrown away and built again whenever what is stored cannot be trusted, and a
---version that changes the shape of what it stores leaves the marks of the version before
---it drawn with nothing pointing at them. This is how those are found.
---@return LuaRenderObject[]
local function all_indicators()
  return rendering.get_all_objects("belt-overflow")
end

--- How many lanes each kind of belt-like thing has.
local LANES = {["transport-belt"]=2, ["underground-belt"]=4, ["linked-belt"]=2,
               ["splitter"]=8}


---Everything riding on the one lane a spill from this reading could come straight back onto.
---
---Two belts, not one, once the hand has moved back up the line: the dead end the item is
---aimed past, and the belt the item was just taken from. Spilling looks outward for
---somewhere with room, and the room it finds first can be the very gap this reading has
---this moment made on the belt behind -- so one belt takes the item off and puts it back,
---round and round, while the dead end in front is never emptied at all.
---
---One lane of each, and not the whole belt. The sibling lane of a dead end is a dead end
---in its own right, with its own room and its own reading, so an item landing there has
---not come back to the jam at all -- it has been handed to the lane next door, which will
---shed it in its own time. Counting both lanes called every one of those a return and
---walked the hand back up the line for it, and since the ground beside a busy dead end
---fills up in seconds, that is a line whose hand is forever marching backwards. It shows
---as a stutter every few seconds on an express belt fed at full rate.
---
---Measured on a megabase: an underground entrance on Aquilo with both lanes full, the hand
---parked one belt back, and 148 spills in a row landing on that same belt a tile away.
---Counting the dead end alone saw none of them, so every one was called a success and the
---belt sat there full for the whole run.
---
---Two is enough even when the hand is several belts back. The belts between the two are
---packed -- that is why the hand moved past them -- and the slot this reading has just
---cleared on the source is emptied before the spill goes looking, in the same tick, so it
---is the nearest room on any belt of this line. A gap on a jammed line fills from behind,
---not from ahead, so it cannot have drifted onto a belt in between by the time the spill
---searches.
---@param entity BeltLikeEntity the belt the item is aimed past
---@param source BeltLikeEntity? the belt it was taken from, when that is another belt
---@return integer
local function items_on_either(entity, entity_line, source, source_line)
  local total = entity.get_transport_line(entity_line).get_item_count()
  if source and source ~= entity and source.valid then
    total = total + source.get_transport_line(source_line).get_item_count()
  end
  return total
end

---The belt feeding this one, if there is exactly one worth following back to.
---
---Used when a dead end has buried itself: what comes off it has to come from somewhere, and
---the belt behind is holding the same jam. A side load has more than one feeder and there
---is no one belt behind, so those are left alone.
---@param entity BeltLikeEntity
---@return BeltLikeEntity?
local function belt_behind(entity)
  local feeders = (entity.belt_neighbours or {}).inputs or {}
  local only
  for i = 1, #feeders do
    local feeder = feeders[i]
    if BELT_TYPES[feeder.type] then
      if only then return nil end
      only = feeder
    end
  end
  if entity.type == "underground-belt" and entity.belt_to_ground_type == "output" then
    -- the buried run is what feeds an exit, and its far half is the belt behind
    only = entity.underground_belt_neighbour or only
  end
  return only
end

---How far apart two spots are.
---@param a MapPosition|Vector
---@param b MapPosition|Vector
---@return number
local function apart(a, b)
  local ax, ay = a.x or a[1], a.y or a[2]
  local bx, by = b.x or b[1], b.y or b[2]
  local dx, dy = ax - bx, ay - by
  return math.sqrt((dx * dx) + (dy * dy))
end

---Forget a terminal belt.
---
---Keyed by surface as well as position: every planet and every space platform has its own
---tile at 0,0, and a belt on one of them is nothing to do with the belt on another.
---@param surface_index uint
---@param x number
---@param y number
---Forget a terminal belt.
---
---Kept by unit number rather than by where it stands. Positions are a poor key: every
---planet and every space platform has its own tile at any given coordinates, so belts on
---different surfaces collided and quietly erased one another, and reading a position off
---an entity builds a table, which on a rescan of a large map is hundreds of thousands of
---tables built to say nothing. A unit number is a number, and it is already unique.
---@param unit_number uint
local function cleartermbelt(unit_number)
  local record = storage.terminal_belts[unit_number]
  if record then
    destroy_indicator(record.indicator)
    storage.terminal_belts[unit_number] = nil
    if storage.active_belts then storage.active_belts[unit_number] = nil end
  end
end

--- Where a belt stands, packed into a single number.
---
--- One number per belt rather than a table per belt, because there is one of these for every
--- belt on the map and a Lua table apiece would be the expensive way to say two integers.
--- Kept per surface so that the surface index does not have to be squeezed in beside the
--- coordinates: a tile x or y needs 21 bits to reach the corner of the largest map there is,
--- and a double holds 53 exactly, which leaves no room to be careless with.
---@param position MapPosition
---@return number
local function packed_position(position)
  return (math.floor(position.x) + 1048576) * 2097152 + (math.floor(position.y) + 1048576)
end

---@param packed number
---@return MapPosition
local function unpacked_position(packed)
  local x = math.floor(packed / 2097152)
  return { x = x - 1048576 + 0.5, y = packed - x * 2097152 - 1048576 + 0.5 }
end

---Remember where this belt stands, and ask to be told when it goes.
---
---Both halves are for the same purpose and neither works without the other.
---register_on_object_destroyed is the only way to hear a belt destroyed by a script that
---raises nothing, and it cannot be refused -- but what it reports is a number and nothing
---else, and the entity is invalid by the time it arrives. Re-reading the belts around where
---it stood is the whole point, so where it stood has to have been written down in advance.
---
---Measured in test/probe/size.sh: about 4.6 bytes of save for the registration and 3.8 for
---the position, so some 550KiB on the 66,981 belt-likes of a real Space Age save, against a
---file already 47MB.
---@param entity LuaEntity
local function remember(entity)
  local unit_number = entity.unit_number
  if unit_number == nil then return end
  local all = storage.belt_positions
  if all == nil then all = {} storage.belt_positions = all end
  local surface_index = entity.surface.index
  local here = all[surface_index]
  if here == nil then here = {} all[surface_index] = here end
  -- Registering a second time is harmless and returns the same number, but it is a call into
  -- the engine for every belt the mod looks at, which is a great many. The lookup is cheaper.
  if here[unit_number] ~= nil then return end
  script.register_on_object_destroyed(entity)
  here[unit_number] = packed_position(entity.position)
end

---Stop expecting to hear about this belt, because we have just heard about it another way.
---
---Every ordinary way of removing a belt -- mined, died, destroyed with raise_destroy -- is
---reported while the entity is still there to be looked at, and is dealt with then.
---on_object_destroyed arrives for the same belt a tick later regardless, since the
---registration cannot be cancelled. Dropping the entry here is what keeps that second
---telling from doing the same work twice.
---@param unit_number uint?
local function forget(unit_number)
  if unit_number == nil or storage.belt_positions == nil then return end
  for _, here in pairs(storage.belt_positions) do
    if here[unit_number] ~= nil then here[unit_number] = nil return end
  end
end

--- How far apart items sit on a belt when it is packed, which is what a lane advances by
--- each time it lets one more thing on.
local ITEM_SPACING = 0.25

--- How often to look at a belt of each kind, remembered by name.
---
--- About as often as the belt can move an item forward, and no more: a yellow belt passes
--- one item length every eight ticks, so looking at it three times in that while is two
--- looks that cannot have anything new to say. Never less often than the player asked for.
--- This is for the cost of looking and nothing else; whether a lane is stuck is settled by
--- how far apart the looks are, since that is also the window a lane is judged over.
---@param entity BeltLikeEntity
---@return integer
local function poll_interval_of(entity)
  local interval = poll_intervals[entity.name]
  if interval == nil then
    local speed = belt_speed_of(entity)
    -- Rounded up, not down. The window is how long a belt with nothing in its way would
    -- have taken to see the front item off, and a window shorter than that calls an item
    -- held up before its turn has even come round -- which means taking it before whatever
    -- is at the end of the line has had its chance at it.
    interval = math.ceil(ITEM_SPACING / speed)
    interval = math.max(interval, 1)
    poll_intervals[entity.name] = interval
  end
  return interval
end

--- How long to leave a belt that keeps having nothing to say, at most. A belt found busy is
--- looked at on its own beat; one found quiet is looked at half as often each time, up to
--- this.
---
--- This is the dial to turn when the mod is too slow or too slow to notice, and it is worth
--- knowing which way it trades before turning it.
---
--- What it buys is the whole cost of an empty belt. Most of the belts on a map are empty
--- most of the time, and at the cap each one costs one lane count a second instead of one
--- every few ticks.
---
--- What it costs is how long a belt that has just filled up sits there first. "A belt that
--- jams while nobody is looking is still jammed when somebody does" was the argument for
--- it, and it is true of the jam and false of the waiting: a belt that was empty has been
--- backed off to a full second, and the rolling look then adds its own cycle on top before
--- it comes round, so the two waits add up. That is measured, not supposed. On a megabase,
--- one round of the audit found:
---
---   cap 60, rolling look 60 ticks    26 full dead ends sitting untouched
---   cap 60, rolling look 15 ticks     4
---   no backoff, rolling look 15 ticks 1
---
--- So the cap is worth roughly three of those four remaining, and dropping it means reading
--- every empty belt on the map on its own beat for ever. On a mod already costing some 67ms
--- a tick on that save, that is not obviously the better trade, which is why it is still 60.
--- A Space Age audit shows the same thing from the other end: belts reported with quiet at
--- the cap, a stale reading, and nothing recorded from it, which is a belt that filled up
--- while it was being left alone.
local QUIET_CAP = 60

--- How far a front item may drift between one look and the next and still count as standing
--- still. The looks are a tick apart and the slowest belt moves an item a thirty-second of
--- a tile in that time, so anything under this is the same item in the same place.
local NOT_MOVED = 0.001

--- How long after something else took the front of a lane this mod still leaves the front
--- alone.
---
--- The front item of a lane is the one whatever waits at the end is about to be handed, so
--- taking it costs that end the whole length the next one has to slide up. Where there is
--- nothing at the end at all that costs nobody anything, and holding it means a dead end
--- keeps one stack for ever. Telling those apart takes both a look at the map and a look at
--- what has happened: nothing downstream in belt_neighbours, and nothing having taken the
--- front of this lane within this window. An inserter or a mining drill unloading the end
--- of a line is invisible to the first test and plain to the second, and this is long
--- enough to cover the slowest of them between swings.
local HANDED_WINDOW = 600

---Look at one watched belt, if it is time to, and shed a stack if it is stuck.
---
---Being time to is decided here rather than by the caller, because it is the same answer
---whichever list the belt came off: no belt is read again until it could have carried one
---more item length along, however often it is offered up.
---@param unit_number uint
---@param terminal_belt table
---@param tick uint
---@return boolean busy whether this reading found something to shed
local function check_terminal_belt(unit_number, terminal_belt, tick)
  local found = false
  -- Whether this belt is due is worked out before anything is asked of the game.
  -- There are thousands of these and most are not due on most ticks; asking each one
  -- its name and its status first, only to find that out, cost more than everything
  -- else the mod does put together.
  local interval = terminal_belt.interval
  if interval and terminal_belt.quiet then
    -- twice as long for every reading that found nothing, up to the cap
    interval = math.min(QUIET_CAP, interval * (2 ^ terminal_belt.quiet))
    interval = math.floor(interval)
  end
  if interval == nil and terminal_belt.entity and terminal_belt.entity.valid then
    interval = poll_interval_of(terminal_belt.entity)
    terminal_belt.interval = interval
    -- and how fast it carries things, which is what the reading is measured against.
    -- Kept here rather than looked up each time: the lookup is by name, and asking a
    -- belt its name is a trip into the game for something that cannot change.
    terminal_belt.speed = belt_speed_of(terminal_belt.entity)
  end
  -- Due when the belt could have carried one more item length along since it was last
  -- read, whichever list offered it up and however long ago that was. A belt is offered
  -- far more often than it is read, so this has to be the cheap answer, and it has to be
  -- the same answer either way round: a belt on the short list and a belt the rolling
  -- look happens to reach are the same belt, and must not be read twice as often for it.
  local looked = terminal_belt.looked
  -- Put off, too, while the front item still has ground to cover: a belt cannot carry it
  -- faster than it carries it, so until it could have reached the end there is nothing to
  -- find. What was written down is kept, since the item is the same item and the window it
  -- is judged over simply grows, so the reading that does happen can act on it rather than
  -- having to start again.
  local due = interval ~= nil and (looked == nil or (tick - looked) >= interval)
    and not (terminal_belt.defer and tick < terminal_belt.defer)
  if interval == nil then
    cleartermbelt(unit_number)
  elseif due and not terminal_belt.entity.valid then
    cleartermbelt(unit_number)
  elseif due and terminal_belt.entity.status ~= SWITCHED_OFF then
    -- A belt that is not running is not a belt with a problem: it is doing what it
    -- was told. Its items may sit there as long as the circuit says so, and what
    -- backs up behind it is the business of the belts behind it, which are dead ends
    -- in their own right for as long as this one is off.
    local entity = terminal_belt.entity
    local pos = entity.position
    terminal_belt.heads = terminal_belt.heads or {}
    -- A reading is two looks a tick apart. The first only writes down where the front
    -- of each lane is; the second compares. A tick is the one gap no belt can cross
    -- in a whole number of item lengths -- the four of them move a thirty-second, a
    -- sixteenth, three thirty-seconds and three sixteenths of a tile -- so a belt
    -- running flat out can never read as standing still, whatever the gap between
    -- readings is set to.
    --- whether this reading found anything worth doing
    local busy = false
    --- whether any watched lane had anything on it at all
    local carrying_anything = false
    for i=1,#terminal_belt.lines do
      local line = terminal_belt.lines[i]
      -- Where this lane's items are being taken from. Usually this belt, but a belt
      -- that has buried itself in its own overflow reaches a point where the only
      -- room left is the belt itself, and handing it its own item back changes
      -- nothing. So the taking moves back up the line a belt at a time while the
      -- putting down stays at the end of it, and the pile keeps growing outward from
      -- where it always was.
      terminal_belt.sources = terminal_belt.sources or {}
      local source = terminal_belt.sources[line]
      if source == nil or not source.valid then source = entity end
      local source_line = line
      if source ~= entity then
        source_line = math.min(line, LANES[source.type] or 2)
      end
      local tl = source.get_transport_line(source_line)

      -- Coming home when the line behind has run dry.
      --
      -- Taking from further back is for a belt buried in its own overflow, and it comes
      -- home again when a spill lands nearer than the last one, which says the ground
      -- beside the belt has opened up. That is the only way home, and it cannot be
      -- reached from here: a hand held over an empty belt takes nothing, nothing is
      -- spilled, no landing is measured, and so nothing ever says to come back. The belt
      -- sits full for good while the mod looks at the wrong belt and finds it quiet.
      --
      -- Found on a megabase, where four dead ends were still being read every few ticks,
      -- with both lanes on the watch list and four stacks apiece standing on them, and
      -- the count that decides whether a belt is carrying anything was being taken from
      -- a belt further up the line that had long since emptied.
      if source ~= entity and tl.get_item_count() == 0 then
        terminal_belt.sources[line] = nil
        if terminal_belt.reaches then terminal_belt.reaches[line] = nil end
        source, source_line = entity, line
        tl = source.get_transport_line(source_line)
      end

      local item_name --[[@type string]]
      ---@type ItemStackDefinition
      local itemstack

      -- What a lane is asked, once for every time the belt could have brought one
      -- item length along: did anything leave, and if not, did the thing at the
      -- front get as far as the belt could have carried it.
      --
      -- Every item on a belt carries an id of its own while it is there, and that id
      -- does not change as it travels -- measured over a six belt run, one item kept
      -- the same id from one belt to the next -- so it says plainly whether the thing
      -- at the front is the thing that was there last time. That is what makes one
      -- look enough. Two looks a tick apart were needed while this was a matter of
      -- positions alone, because a position can repeat by coincidence when the gap
      -- between looks is a whole number of item lengths, and a belt running flat out
      -- then reads as one standing still. An id cannot do that.
      --
      -- Held up rather than full, still. Waiting for a lane to fill meant a belt held
      -- four things before shedding anything, and meant knowing how much each shape
      -- holds -- five round the outside of a corner, two round the inside, four times
      -- either once belt stacking is researched. None of that needs knowing to see
      -- that something is not getting on.
      local carrying = tl.get_item_count()
      if carrying > 0 then carrying_anything = true end
      -- A lane holding nothing but what this mod put on it.
      --
      -- Once the ground beside a dead end fills up, spilling finds the nearest room on the
      -- belt itself, and on a belt carrying one thing that is the empty lane beside it.
      -- That lane is a dead end too, so the reading would shed it straight back onto the
      -- ground, which is a lane handing the same stacks round in a circle. It is allowed to
      -- fill instead: what is held here is a high water mark of what this mod put there, and
      -- the lane is left alone until it holds more than that.
      --
      -- Which is also the honest picture of what has happened out there. Overflow on the
      -- lane alongside means the heap has grown across the belt, and a belt with a heap of
      -- plates lying over it does not carry on underneath: whatever was using that lane is
      -- buried, and the line behind it waits. It waits until the heap is cleared rather
      -- than until the mod feels like shedding again, and the clearing is something the
      -- spilling already watches for -- a landing nearer than the last one is a heap picked
      -- up, mined or built over. That same moment lifts this hold.
      local seeded = source == entity and terminal_belt.seeded
        and terminal_belt.seeded[line] or nil
      if seeded then
        local held_name = terminal_belt.seeded_name and terminal_belt.seeded_name[line]
        local wanted = carrying > seeded
        if not wanted and held_name then
          -- Anything on the lane that is not what was put there came from the factory,
          -- which is the plainest statement there is that the lane is wanted again. It
          -- catches what the count cannot on a lane with room left in it.
          wanted = carrying > tl.get_item_count(held_name)
        end
        if wanted then
          terminal_belt.seeded[line] = nil
          if terminal_belt.seeded_name then terminal_belt.seeded_name[line] = nil end
          seeded = nil
        elseif carrying < seeded then
          terminal_belt.seeded[line] = carrying
          seeded = carrying
        end
      end
      local detailed = carrying > 0 and tl.get_detailed_contents() or nil
      local front = detailed and detailed[1]
      local was = terminal_belt.heads[line]
      terminal_belt.expect = terminal_belt.expect or {}
      local expected = terminal_belt.expect[line]
      -- When something other than this mod last took the front of this lane. An inserter,
      -- a mining drill or a player emptying the end of a line shows here and nowhere else:
      -- the front item is gone and what has taken its place is further from the end than it
      -- was, which is the same reading that says the belt is working. Started at the first
      -- sighting rather than left empty, so a lane nobody has watched yet is treated as one
      -- somebody may still be waiting at.
      terminal_belt.handed = terminal_belt.handed or {}
      if terminal_belt.handed[line] == nil then terminal_belt.handed[line] = tick end
      if front and was and expected and front.unique_id ~= expected
          and front.position >= was - NOT_MOVED then
        terminal_belt.handed[line] = tick
      end
      local speed = terminal_belt.speed
      if source ~= entity then speed = belt_speed_of(source) end
      -- How long it actually is since this belt was last looked at, rather than how
      -- long it was meant to be. A reading put off because nothing could have reached
      -- the end yet, or one delayed because the belt had been quiet, covers a longer
      -- stretch than the beat says, and the front item had that long to get away.
      local since = tick - (terminal_belt.looked or (tick - interval))

      -- What the front of a lane says, once for every time the belt could have
      -- brought one item length along.
      --
      -- Every item carries an id of its own while it is on a belt, and that id does
      -- not change as it travels, so it tells you whether the thing at the front is
      -- the thing that was there last time. If it is, nothing departed; and a belt
      -- with nothing in its way sees its front item off within the time between
      -- looks, so if that item was near enough the end to have gone and is still
      -- here, something is holding it.
      --
      -- When the id has changed, the position says which way. An item that left
      -- leaves the next one further back, so the front is further from the end than
      -- it was. An item dropped in by an inserter lands nearer the end than the one
      -- that was there. The first is the belt working; the second says nothing at
      -- all, and must not be read as the belt working, or a dead end an inserter is
      -- filling would never be found.
      -- What a lane looks like is two things: how far apart its items are, and how fast
      -- the run of them is creeping forward. A belt backed up behind a slower one does not
      -- move in stops and starts, which is what this used to assume. Its items sit exactly
      -- one length apart and slide forward continuously at the slower belt's speed --
      -- measured on an express belt handing over to a yellow one, moving on 105 of 105
      -- ticks sampled, at a third of the express belt's own speed. So:
      --
      --   spread out, or creeping at the belt's own speed   running freely
      --   packed, creeping slower than the belt could go    a join taking that much
      --   packed, not creeping at all                       stuck
      --
      -- The old reading asked only where the front item was sitting, against how far this
      -- belt could have carried it. On a belt handing over to a slower one the front creeps
      -- along at around a fifth of a tile from the end while that sum allows a quarter, so
      -- it read as held up on every single reading and took the items the slow belt was
      -- about to be given. Not now and then, by ill luck of timing: every time.
      local second = detailed and detailed[2]
      --- how far the front item got since the last look, when it is the same item
      local crept
      if front and was and expected and front.unique_id == expected then
        crept = was - front.position
      end
      -- Items one length apart at the front means the belt behind is still pressing on
      -- this lane, so taking one off makes room for exactly one more and no more. That is
      -- what keeps the taking down to the surplus without having to work the surplus out:
      -- take too much and the queue thins, the gap at the front opens, and the taking
      -- stops until the line behind has caught up.
      local packed = front and second
        and (second.position - front.position) <= ITEM_SPACING + NOT_MOVED
      -- A lane with nothing creeping at all is stuck whether or not anything is queued
      -- behind it, or a dead end holding one last item would keep it for ever.
      local stopped = crept ~= nil and crept <= NOT_MOVED
      local slowed = crept ~= nil and crept < (since * speed) - NOT_MOVED
      -- A front item that is gone is a front item that got away, which is the one answer
      -- that says plainly that this join is passing things, so nothing is taken for it.
      local held_up = (stopped or (slowed and packed)) and not seeded

      --- what will be at the front once this reading has done whatever it does
      local next_front = front
      if held_up then
        busy = true
        -- Taken from behind the front, not from the front itself.
        --
        -- The item at the front is the one whatever is at the end of the line is about
        -- to be handed, and taking it costs that end more than the one item: the next
        -- one along has a whole length to slide up before it can be handed over, and it
        -- slides at this belt's speed while the end waits at its own. Taking the one
        -- behind instead leaves the front where it is, so the end is never kept waiting,
        -- and the room that opens up is where the room should be -- behind, for the line
        -- that is pressing on this lane. It is worth nine tenths against nineteen
        -- twentieths of what the end would have taken with this mod switched off.
        --
        -- A lane with only one thing on it has no behind, and that one thing is going
        -- nowhere, so it goes.
        -- Whether the front of the lane goes too, or is left for whoever is waiting.
        --
        -- A lane with only one thing on it has no behind, and that one thing is going
        -- nowhere, so it goes whatever else is true. Beyond that it is a question of what
        -- lies ahead. A belt handing over to a slower one, to a loader, or to a belt a
        -- circuit has stopped has somebody at the end who will take the front item, and
        -- taking it first costs them the whole length the next one has to slide up. A belt
        -- with nothing ahead of it at all has nobody, and holding the front there means a
        -- dead end fed for ever keeps one stack for ever while the one behind it is shed
        -- over and over -- which is what a player sees as a stack welded to the end of the
        -- belt. The map says whether anything is ahead; the readings say whether anything
        -- the map cannot see, an inserter or a drill, has taken from this lane lately.
        local take_front = second == nil
        if not take_front and terminal_belt.alone then
          local handed = terminal_belt.handed[line]
          take_front = handed == nil or (tick - handed) > HANDED_WINDOW
        end
        local index = take_front and 1 or 2
        next_front = take_front and second or front
        -- The whole stack comes off, not one item out of it. A belt with stacking
        -- researched carries several items in one stack, and it is the stack that is
        -- riding the belt; dropping it whole also leaves fewer things lying about for
        -- the game to keep track of. Quality travels with it, or an overflowing belt of
        -- good plates would quietly turn them into ordinary ones.
        local taking = tl[index]
        item_name = taking.name
        itemstack = { name = item_name, count = taking.count,
          quality = taking.quality and taking.quality.name or nil }
        do
          -- debug("overflow "..e.type.." "..line.." "..tl.get_item_count())
          -- overflow!
          -- Where the item goes.
          --
          -- Position 0 on a transport line is the point an item reaches just
          -- before it leaves it, and get_line_item_position turns that into
          -- somewhere on the map. It is right for every shape without being
          -- told anything about any of them: the two unequal lanes of a corner,
          -- a splitter's four, an underground's buried pair a tile further on,
          -- and a linked belt output, which faces backwards. Working it out here
          -- instead took a table of offsets per kind of entity, a test on
          -- whether the line number was odd to decide which side of the belt it
          -- ran down, and a rotation to turn the answer to face the right way.
          local dir = entity.direction
          local ahead = AHEAD[dir]
          -- Where this belt's own lane ends, not where the lane being taken from ends.
          -- When the hand has moved back up the line the two are different belts, and the
          -- putting down is meant to stay at the end of the line while the taking moves:
          -- that is the whole point of moving it, since the pile has been growing from
          -- that spot and the ground beside it is what filled up. Reading the position off
          -- the lane in hand instead walked the pile backwards with the hand, a tile at a
          -- time, which nothing wanted and which left the ground at the end of the line
          -- untouched.
          local aimed = source == entity and tl or entity.get_transport_line(line)
          local lane_front = aimed.get_line_item_position(0)
          local spill_pos
          if (entity.type=="underground-belt" and entity.belt_to_ground_type=="input") or
            ( entity.type=="linked-belt"      and entity.linked_belt_type   =="input")
            then
            -- Beside the way in rather than past it: what lies ahead of an
            -- entrance is the tile it dives under, which is usually the belt
            -- that fed it. Which side to step out to is the side the lane runs
            -- down, and that is the sideways part of where its front sits.
            local sx = ahead[1]==0 and (lane_front.x > pos.x and 0.65 or -0.65) or 0
            local sy = ahead[2]==0 and (lane_front.y > pos.y and 0.65 or -0.65) or 0
            spill_pos = {pos.x + sx - ahead[1]*0.25, pos.y + sy - ahead[2]*0.25}
          else
            -- just past the end of the lane
            spill_pos = {lane_front.x + ahead[1]*0.55, lane_front.y + ahead[2]*0.55}
          end
          -- if e.surface.find_entity("item-on-ground", spill_pos) then
            -- 2.0 replaced the positional arguments with one table. allow_belts is
            -- named rather than left to its default because it is the whole point:
            -- an overflow landing on the belt beside it is the havoc this mod is
            -- for, not an accident to be tidied away.
            -- Taken off the belt first, and by where it sits rather than by what it
            -- is: remove_item is given a name and a count and takes the first one it
            -- finds, which is the front one, and the front one is the one being left
            -- alone. Clearing the slot takes that slot and leaves the rest where they
            -- are. Off first and placed after, because placing first and then failing
            -- to take would hand out an item the belt never gave up, and a mod that
            -- quietly mints items is worse than one that quietly eats them.
            local taken = itemstack.count
            taking.clear()
            if taken > 0 then
              itemstack.count = taken
              local placed = false
              --- where a spill that landed ended up, for telling whether the ground
              --- near the belt is opening up again
              local landed_at

              -- Aimed over the side of a space platform? Then it goes over the side.
              -- Spilling would not: it looks outward for somewhere it can put the
              -- item and drops it back on the floor a few tiles in, which is not
              -- what happens to anything else that goes over an edge. eject_item is
              -- what the inserters themselves use, and the item drifts away and is
              -- gone. Asked of the tile rather than by name, so anything that is a
              -- hole in the world counts, whatever a mod calls it.
              --
              -- Only a platform can throw something clear, though. A hole anywhere
              -- else is not somewhere to put an item, it is somewhere an item would
              -- cease to exist, so this leaves it alone and lets spilling look for
              -- ground further out instead. Nothing in the game puts that tile on a
              -- planet, but a mod may, and the mod that eats your iron plates should
              -- not be this one.
              local aimed_at = entity.surface.get_tile(spill_pos[1], spill_pos[2])
              if aimed_at.valid and aimed_at.collides_with("empty_space") then
                local platform = entity.surface.platform
                if platform then
                  platform.eject_item(itemstack, spill_pos, {ahead[1], ahead[2]})
                  placed = true
                end
              end

              -- Adding to the pile this belt made last time, rather than starting a
              -- new one, is what keeps the ground from filling up with single items.
              -- No searching: each terminal belt remembers the one pile it made, per
              -- line, and tops it up until it will hold no more. When it is gone, or
              -- full, or holding something else, the next spill starts a new one.
              -- That is a validity check and two comparisons, not a hunt for the
              -- nearest pile that still has room.
              terminal_belt.piles = terminal_belt.piles or {}
              local pile = not placed and spill_stacks and terminal_belt.piles[line]
              if pile and pile.valid then
                local heap = pile.stack
                if heap.valid_for_read and heap.name == itemstack.name
                    and heap.quality.name == (itemstack.quality or "normal")
                    and heap.count + itemstack.count <= heap.prototype.stack_size then
                  heap.count = heap.count + itemstack.count
                  landed_at = pile.position
                  placed = true
                end
              end

              -- Spilling makes an entity when the item lands on the ground and
              -- nothing when it lands on a belt, so an empty answer does not mean it
              -- went nowhere. What it can also mean is that the only room anywhere
              -- near was on this very belt, which is not somewhere to put it: the
              -- belt is exactly as stuck as it was, and counting that as a success
              -- is how a belt on a crowded space platform went round this loop for
              -- ever without ever losing an item.
              local returned = false
              local before_anywhere = items_on_either(entity, line, source, source_line)
              -- What the other lanes of this belt were carrying before the spill, so that
              -- one of them catching the item can be told from the ground taking it. Only
              -- this belt's own lanes: the belts further back are not watched, so nothing
              -- would ever read what landed on them.
              local siblings
              for _, other in ipairs(terminal_belt.lines) do
                if other ~= line then
                  siblings = siblings or {}
                  siblings[other] = entity.get_transport_line(other).get_item_count()
                end
              end
              if not placed then
                local before = before_anywhere
                local made = entity.surface.spill_item_stack{
                  position = spill_pos,
                  stack = itemstack,
                  enable_looted = false,
                  -- Landing on a belt is the point of this while overflow gathers into
                  -- piles: the pile is topped up in place so spilling is rare, and an
                  -- overflow a passing belt carries off is havoc worth having. Dropping
                  -- items one at a time is another matter. Every stack that comes off has
                  -- to be spilled, single items fill the ground beside the belt within
                  -- seconds, and the nearest room left is then the gap this very reading
                  -- has just made on the belt -- so the item comes straight back, the hand
                  -- walks away up the line, and the belt runs in a visible stutter at a
                  -- fraction of its rate. Measured on an express dead end fed at full rate:
                  -- 0.36 items a tick against 1.30 with piles, and 1.30 again once the belt
                  -- is no longer somewhere an item may be put. So while items are dropped
                  -- separately they go on the ground and nowhere else, which costs nothing
                  -- measurable: a lake fixture with the reach turned down to two tiles ran
                  -- 2,500 ticks without losing an item.
                  allow_belts = spill_stacks,
                  drop_full_stack = spill_stacks,
                  max_radius = spill_reach,
                }
                if made[1] then
                  -- Only worth remembering while piles are being gathered; with the
                  -- setting off there is nothing to top up, and a pile remembered would
                  -- only be one more thing to check the validity of.
                  if spill_stacks then terminal_belt.piles[line] = made[1] end
                  landed_at = made[1].position
                end
                returned = items_on_either(entity, line, source, source_line) > before
                if siblings then
                  for other, had in pairs(siblings) do
                    local holds = entity.get_transport_line(other).get_item_count()
                    if holds > had then
                      terminal_belt.seeded = terminal_belt.seeded or {}
                      terminal_belt.seeded[other] = holds
                      terminal_belt.seeded_name = terminal_belt.seeded_name or {}
                      terminal_belt.seeded_name[other] = item_name
                    end
                  end
                end
                -- An empty answer is taken to mean a belt is carrying it away.
                --
                -- Spilling makes an entity for what lands on the ground and nothing at
                -- all for what lands on a belt, so an empty answer means either that a
                -- belt has taken the item or that nowhere would have it. The two want
                -- opposite treatment, and there is nothing to ask: guessing "nowhere"
                -- and putting the item back, when a belt in fact has it, makes an item
                -- that never existed, which is worse than losing one.
                --
                -- Which is likelier can be said, though. Spilling takes the nearest
                -- free slot and keeps looking outward, and the ground takes a great
                -- deal: nine hundred spills into open ground never once failed and
                -- reached only seven tiles, and that was one item at a time, without
                -- this mod's own habit of topping a heap up to a full stack before
                -- starting another, which is fifty to two hundred items to a heap.
                -- Buildings do not stop it either -- a chest on every tile of a
                -- thirteen by thirteen yard and every spill still landed. "Nowhere at
                -- all" wants the reach setting turned down by hand and then water or a
                -- hole in every direction within it, which is a corner of the game
                -- rather than a factory anybody has.
                --
                -- A second return value naming what went onto belts is asked for at
                -- https://forums.factorio.com/viewtopic.php?t=136097. When that lands
                -- this becomes `local made, on_belts = ...`, the guess goes away, and
                -- so do the tests switched off in nowhere.lua and platforms.lua.
                --
                -- Only when the item came back to this very belt is the answer known,
                -- and then it is not placed: that is what moves the taking further up
                -- the line for a belt buried in its own overflow.
                placed = #made > 0 or not returned
              end

              -- A platform whose floor will take no more used to look for the nearest
              -- edge and throw the item over it, and a belt anywhere else used to put
              -- the item back where it came from. Both hung on knowing that nothing had
              -- taken it, which the guess above no longer claims to know, and both did
              -- the wrong thing when a belt had: one threw a second copy into space and
              -- the other put a second copy on the belt. A platform is where that was
              -- likeliest, its floor being small, finite and mostly belt. They come back
              -- with the return value asked for above, and the search for the nearest
              -- edge is in the history beside them.

              -- Whether to keep taking from here, or from further back.
              --
              -- An item put down on the belt this is aimed past is no use: that belt
              -- is the jam. Taking from the belt behind instead keeps the pile
              -- growing from the same spot while the line behind it drains, and the
              -- hand moves back again each time the same thing happens.
              --
              -- Coming back is the other half of it. Every spill that lands is
              -- measured from where it was aimed, and the pile only ever grows
              -- outward, so a landing nearer than the last one means ground has
              -- opened up close to the belt again -- something was picked up, or
              -- built over, or the pile was mined. Then the hand goes back to the end
              -- of the line where it belongs.
              terminal_belt.reaches = terminal_belt.reaches or {}
              if returned and not placed then
                -- Only onto a belt with something on it. What sends the hand back is the
                -- spill coming straight back here, which says the ground is full; it says
                -- nothing about the line behind, and belt_behind picks its answer by how
                -- the belts are laid out rather than by what is riding on them. Stepping
                -- onto an empty belt gains nothing -- there is nothing there to take --
                -- and it puts the hand somewhere it can only be recovered from, since the
                -- way home wants a spill and a hand over an empty belt spills nothing.
                local back = belt_behind(source)
                if back then
                  local back_line = math.min(line, LANES[back.type] or 2)
                  if back.get_transport_line(back_line).get_item_count() == 0 then
                    back = nil
                  end
                end
                terminal_belt.sources[line] = back or source
              elseif landed_at then
                local reach = apart(landed_at, spill_pos)
                local before_reach = terminal_belt.reaches[line]
                if before_reach and reach < before_reach - NOT_MOVED then
                  terminal_belt.sources[line] = nil
                  terminal_belt.reaches[line] = nil
                  -- and whatever this belt's overflow had buried is uncovered with it: the
                  -- heap lying across the lane alongside is the same heap that has just
                  -- shrunk back
                  terminal_belt.seeded = nil
                  terminal_belt.seeded_name = nil
                else
                  terminal_belt.reaches[line] = reach
                end
              end
            end

        end
      end

      -- what to look for next time: whatever will be at the front once this reading
      -- has done what it is going to do
      terminal_belt.heads[line] = next_front and next_front.position or nil
      terminal_belt.expect[line] = next_front and next_front.unique_id or nil
    end
    do
      found = busy
      terminal_belt.looked = tick
      if busy or carrying_anything then
        -- Only a belt with nothing on it at all is left longer between looks. A belt
        -- that is carrying something may need spilling from at any moment, and one
        -- being metered needs it on some readings and not others, so backing off
        -- from a belt merely because this reading found nothing leaves the surplus
        -- on it and the line behind it backing up further than it should.
        terminal_belt.quiet = nil
        terminal_belt.defer = nil
      else
        terminal_belt.quiet = math.min(6, (terminal_belt.quiet or 0) + 1)
        -- Nothing was held up, so the soonest anything can be is when the nearest
        -- front item reaches the end of its lane. An item length of margin, since
        -- where a lane stops its items depends on what is stopping them, and never
        -- longer than a belt is left alone anyway.
        local soonest
        for j = 1, #terminal_belt.lines do
          local at = terminal_belt.heads and terminal_belt.heads[terminal_belt.lines[j]]
          if at == nil then soonest = nil break end
          local ticks = (at - ITEM_SPACING) / (terminal_belt.speed or 1)
          if soonest == nil or ticks < soonest then soonest = ticks end
        end
        if soonest and soonest > 1 then
          terminal_belt.defer = tick + math.min(QUIET_CAP, math.floor(soonest))
        else
          terminal_belt.defer = nil
        end
      end
    end
  end
  return found
end

--- How long the whole watch list may take to get through.
---
--- A quarter of a second rather than a whole one, because the two waits add up. A belt that
--- has had nothing to say is left longer between readings, up to QUIET_CAP, and the rolling
--- look then takes its own time to come round to it, so a cycle as long as that cap means a
--- jam can go unnoticed for both together. A megabase audit put a number on it: at a cycle
--- of sixty ticks, 26 full dead ends sat there untouched through the audit's whole window
--- where the version before any of this had 3. At fifteen it is 4. The cost is in readings
--- rather than in glances, and a belt is not read again until its own beat comes round
--- however often it is looked at, so coming round four times as often costs very little
--- more.
local SWEEP_CYCLE = 15

--- The fewest belts the rolling look gets through in a tick, so that a small map is walked
--- every tick rather than being dribbled through a slice at a time for no saving.
local SWEEP_FLOOR = 16

--- How long a belt stays on the short list after the last thing it shed. A belt whose far
--- end is metering it has readings with nothing to do in between the ones that do, and
--- dropping it back into the rolling look on the first of those would leave its surplus
--- sitting there until the look came round again.
local ACTIVE_GRACE = 60

--- Filled in further down, once there is something to look a belt up with. Named here
--- because onTick calls it, and a local named after it is used reads as a global that is
--- nil, which nothing complains about until the line is finally reached.
local rescan_slice

--- Likewise: the belts another mod built this tick, looked at now that it has finished
--- building them.
local drain_new_belts

---@param event EventData.on_tick
local function onTick(event)
  local tick = event.tick
  local belts = storage.terminal_belts
  local active = storage.active_belts
  if active == nil then active = {} storage.active_belts = active end

  -- Before anything is read, so that a belt that became a dead end while another mod was
  -- building is watched from this tick rather than the next one.
  drain_new_belts()

  -- The short list: belts that have shed something lately, and so are the ones with a
  -- surplus still arriving. These are read on their own beat every tick, which is what
  -- keeps a jammed belt losing that surplus as fast as the line behind it brings it.
  for unit_number, until_tick in pairs(active) do
    local terminal_belt = belts[unit_number]
    if terminal_belt == nil then
      active[unit_number] = nil
    elseif check_terminal_belt(unit_number, terminal_belt, tick) then
      active[unit_number] = tick + ACTIVE_GRACE
    elseif tick > until_tick then
      active[unit_number] = nil
    end
  end

  -- And a slice of all the rest, a different slice each tick. What this costs is set by
  -- how long the list may take to walk rather than by how long the list is, so a map with
  -- ten thousand quietly working dead ends on it costs what a map with ten does. A belt
  -- found stuck by the rolling look moves to the short list, so the only thing spreading
  -- the looks out delays is noticing, never the rate anything is shed at afterwards.
  local list = storage.sweep_list
  local index = storage.sweep_index or 1
  local budget = SWEEP_FLOOR
  if list then budget = math.max(budget, math.ceil(#list / SWEEP_CYCLE)) end
  local rebuilt = false
  while budget > 0 do
    if list == nil or index > #list then
      -- Round again, from a list made fresh: belts come and go, and walking a hash table
      -- across ticks means holding a key that may have been taken out of it in between,
      -- which is the one thing next() will not forgive. One pass per tick, or a map with
      -- three belts on it would be walked over and over until the budget ran out.
      if rebuilt then break end
      rebuilt = true
      list = {}
      for unit_number in pairs(belts) do list[#list + 1] = unit_number end
      storage.sweep_list = list
      index = 1
      if #list == 0 then break end
    end
    local unit_number = list[index]
    index = index + 1
    budget = budget - 1
    local terminal_belt = belts[unit_number]
    -- ones on the short list are being read there already
    if terminal_belt and active[unit_number] == nil
        and check_terminal_belt(unit_number, terminal_belt, tick) then
      active[unit_number] = tick + ACTIVE_GRACE
    end
  end
  storage.sweep_index = index

  rescan_slice()
end

---@class EntityToIgnore
---@field entity_to_ignore? BeltLikeEntity An entity that should be ignored while checking, probably because it's being deleted

---@class check_and_update_entity_param:EntityToIgnore
---@field entity BeltLikeEntity

---Evaluate a belt-like entity and cache or un-cache it as terminal as appropriate
---@param args check_and_update_entity_param
local function check_and_update_entity(args)
  local entity = args.entity
  local entity_to_ignore = args.entity_to_ignore
  if entity then
    -- Every belt the mod ever looks at, which is how the ones that were already standing
    -- when it arrived get remembered: refreshData walks all of them, and so in time does the
    -- background reading.
    remember(entity)
    local t, alone = terminal_belt_lines{entity=entity,entity_to_ignore=entity_to_ignore}
    local unit_number = entity.unit_number--[[@as uint]]
    if #t>0 then
      local record = storage.terminal_belts[unit_number]
      if record then
        record.entity = entity
        record.lines = t
        record.alone = alone or nil
        if not record.indicator then record.indicator = create_indicator(entity) end
      else
        storage.terminal_belts[unit_number] = {
          entity = entity,
          lines = t,
          alone = alone or nil,
          indicator = create_indicator(entity),
        }
        -- Onto the short list at once. The rolling look only reaches it when the list is
        -- next rebuilt, and a belt that has this moment become a dead end may already have
        -- a line backed up behind it.
        storage.active_belts = storage.active_belts or {}
        storage.active_belts[unit_number] = game.tick + ACTIVE_GRACE
      end
    else
      -- the common answer by a long way, and it costs one lookup on a number
      if storage.terminal_belts[unit_number] then cleartermbelt(unit_number) end
    end
  end
end

--- How many belts are looked over again in a tick. One each, since that is all the reading
--- does now: the ground is not searched for them any more, so there is nothing else to count.
---
--- A fixed amount of work a tick means the cost does not depend on the map at all. What
--- varies instead is how long the reading takes to come round -- about a minute on a large
--- map, moments on a small one -- and that is the thing that can afford to vary.
local RESCAN_BUDGET = 64


---The surface to read after the one the state names.
---@param state table
---@return LuaSurface? surface
---@return boolean wrapped whether that was the last of them and this is the first again
local function next_surface(state)
  local found, first
  local past = false
  for _, candidate in pairs(game.surfaces) do
    if first == nil then first = candidate end
    if past and found == nil then found = candidate end
    if candidate.index == state.surface then past = true end
  end
  if found then return found, false end
  return first, true
end

---Read a slice of the world again, a different slice each tick.
---
---Everything else this mod knows it was told: a belt built, destroyed, rotated. Some of what
---changes the answer is never announced at all. Nothing whatsoever is raised when a wire is
---connected or a circuit condition set, and a script may turn a belt or join a linked pair in
---silence, so a picture assembled purely from what is announced drifts out of date and stays
---there. This goes back over the belts in the background and puts it right.
---
---Over the belts, and no longer over the map. Every belt the mod has met is written down
---already, because hearing that one has been destroyed needs its position remembered in
---advance, so there is nothing to be gained by searching the ground for them again.
---
---It follows that a belt the mod has never met is one it never will. That is not a hole in
---normal play -- refreshData walks every chunk when the mod is added or the mod set changes,
---and the trigger on the prototypes reports every belt built after that -- but it is a hole
---if another mod assigns over that trigger rather than adding to it. Belts of such a
---prototype are reported by nothing and written down by nothing, and this will not find them.
---complain_if_deaf says so in the log at startup, and that is deliberately all it does.
---
---Not quite nothing finds such a belt, though. Judging one means looking at the belts around
---it, and look() writes down everything it looks at, so an unheard belt that feeds a belt
---somebody builds -- or that shares a target with one, or is an underground or linked partner
---of one -- is picked up on the way past. What is never picked up that way is a belt other
---belts merely feed into, since building into something does not change that something's own
---answer. refreshPosition reaches those, because it judges everything within a tile and a
---half instead of following the joins. Four tests in test/ft/created.lua measure which is
---which.
function rescan_slice()
  local state = storage.rescan
  if state == nil then state = {} storage.rescan = state end

  -- Every belt the mod has ever seen is written down already, because hearing that one has
  -- been destroyed needs its position remembered in advance. So the reading walks that
  -- rather than the map: 66,981 belts on the save test/probe/census.sh measures, against
  -- 38,903 chunks and a find over every one of them to turn up the same belts. A unit
  -- number is all it takes to get the belt back, and looking one up is a great deal less
  -- work than searching a thirty-two tile square for whatever happens to be standing there.
  --
  -- A list of unit numbers, walked by index, and not the hash table itself: belts come and
  -- go, and holding a key across ticks that may have been taken out of the table in between
  -- is the one thing next() will not forgive. The rolling look over watched belts is built
  -- the same way and for the same reason.
  --
  -- The list is in storage, which the chunk walk this replaced deliberately avoided -- it
  -- kept a count and made its iterator again. That cannot be done here. Chunks hardly ever
  -- appear; belts appear constantly, so a client that rebuilt the list on joining would
  -- build it from a table that had changed since, and walk different belts on different
  -- ticks from everybody else. One surface at a time keeps what is stored down to the
  -- largest surface's worth rather than the whole map's.
  local list = state.list
  local budget = RESCAN_BUDGET
  local wraps = 0

  while budget > 0 do
    if list == nil or (state.at or 0) >= #list then
      local surface, wrapped = next_surface(state)
      if surface == nil then break end
      if wrapped then
        wraps = wraps + 1
        -- Round again and nothing found: there are no belts anywhere, and going on would
        -- only establish that once a tick for ever.
        if wraps > 1 then break end
      end
      state.surface = surface.index
      state.at = 0
      list = {}
      for unit_number in pairs((storage.belt_positions or {})[surface.index] or {}) do
        list[#list + 1] = unit_number
      end
      state.list = list
    else
      local at = state.at + 1
      state.at = at
      budget = budget - 1
      local entity = game.get_entity_by_unit_number(list[at])
      -- Gone since the list was made, which the destruction notice will have dealt with.
      if entity and entity.valid then
        check_and_update_entity{ entity = entity --[[@as BeltLikeEntity]] }
      end
    end
  end
end

---@class params_entity_removal
---@field entity BeltLikeEntity The entity to check the neighbors of
---@field removal boolean Is the entity being checked because it's being removed?

---Look again at everything whose answer could have changed because this entity did.
---
---Asked of the engine rather than read off a table of relative positions. Three things can
---change when a belt appears or goes away: the belt itself; whatever feeds it, which has
---just gained somewhere to put things or lost it; and whatever else feeds the same thing it
---feeds, because a belt turns to meet a single feeder and stands straight for two, and that
---is the difference between a corner, which flows, and a side load, which can stick. A
---pair's far half is the fourth, and the only one the engine will not join up by position.
---@param args params_entity_removal
local function check_and_update_neighborhood(args)
  local entity = args.entity
  local removal = args.removal
  local entity_to_ignore = removal and entity or nil

  ---@param other LuaEntity?
  local function look(other)
    if other and other.valid and other ~= entity and BELT_TYPES[other.type] then
      check_and_update_entity{entity=other--[[@as BeltLikeEntity]],
        entity_to_ignore=entity_to_ignore}
    end
  end

  local neighbours = entity.belt_neighbours or {}
  for _, feeder in pairs(neighbours.inputs or {}) do look(feeder) end
  for _, target in pairs(neighbours.outputs or {}) do
    for _, sibling in pairs((target.belt_neighbours or {}).inputs or {}) do look(sibling) end
  end
  if entity.type == "underground-belt" then look(entity.underground_belt_neighbour) end
  if entity.type == "linked-belt" then look(entity.linked_belt_neighbour) end

  if removal then
    cleartermbelt(entity.unit_number--[[@as uint]])
    forget(entity.unit_number)
  elseif BELT_TYPES[entity.type] then
    check_and_update_entity{entity=entity}
  end
  -- A loader reaches here too, because one appearing in front of a belt makes a dead end of
  -- that belt and one going away unmakes it. Its neighbours are worth looking at for that
  -- reason; the loader itself is not, since the mod never watches one. Asking would be
  -- worse than pointless: terminal_belt_lines would call it a dead end with two lanes, and
  -- LANES has no entry for a loader to say otherwise.
end

---@param args params_entity_removal
local function onModifyEntity(args)
  local entity=args.entity
  -- Loaders as well as belts. A belt handing over to a loader is a dead end, so a loader
  -- built in front of one changes that belt's answer and a loader taken away changes it
  -- back. Until this let them through, no event about a loader reached anything at all --
  -- a player building one by hand went unheard just as a script did -- and only the
  -- background reading of the map ever put it right.
  if BELT_TYPES[entity.type] or LOADER_TYPES[entity.type] then
    check_and_update_neighborhood(args)
  end
end

local function onPlaceEntity(event)
  onModifyEntity{entity=event.created_entity and event.created_entity or event.entity, removal=false}
end

local function onRemoveEntity(event)
  onModifyEntity{entity=event.entity, removal=true}
end

---A belt has just been built, by whoever, and is waiting to be looked at.
---
---This runs inside the create_entity that made it, before the engine has joined it to
---anything: measured in test/probe, belt_neighbours is empty here in every case, including a
---belt put down beside one that has stood there for ticks. Judging a belt needs to know what
---it hands over to, so nothing can be decided here.
---
---Nor should it be. A mod that builds a belt often configures it straight afterwards -- the
---probe caught one created facing east and turned south by the script that built it -- so an
---answer worked out now would be an answer about a belt that no longer exists in that form.
---
---So this writes the belt down and stops. The top of the next tick looks at it, by which
---time create_entity has returned and whatever else that mod was doing is done.
---@param event EventData.on_script_trigger_effect
local function onBeltCreated(event)
  local entity = event.source_entity
  if entity == nil or not entity.valid then return end
  local pending = storage.pending_builds
  if pending == nil or pending.n == nil then
    -- nil, or left in some older shape by a build that queued them differently. Belts in a
    -- queue thrown away here are found by the background reading, so this costs a delay and
    -- never an answer.
    pending = { n = 0, at = 0, queue = {}, seen = {} }
    storage.pending_builds = pending
  end
  -- A list, in the order the belts arrived, and separately a set to keep a belt built and
  -- rebuilt in the same tick from being looked at twice.
  --
  -- A list rather than one table keyed by unit number, because the drain takes only so many
  -- a tick and which ones it takes must not depend on the order pairs() happens to give. A
  -- multiplayer client that has just joined built its Lua state by deserializing the save
  -- while everybody else's was built by running, and if those two iterated a table
  -- differently they would judge different belts on the same tick and the game would come
  -- apart. Measured on 2.1.17, they do not: four table shapes, including one whose layout
  -- was reached by churn and whose keys are scattered, all came back from a save in exactly
  -- the order they went in. But nothing documents that, and an integer index needs no such
  -- promise.
  --
  -- The entity is kept rather than its position, because storage holds a LuaEntity across a
  -- save and a load perfectly well -- measured, it comes back valid -- and the drain checks.
  local unit_number = entity.unit_number--[[@as uint]]
  if pending.seen[unit_number] then return end
  pending.seen[unit_number] = true
  pending.n = pending.n + 1
  pending.queue[pending.n] = entity
end

--- How many newly built belts are looked at in a tick.
---
--- Generous, because the usual answer is one and the point of all this is to act on the tick
--- after the belt appears. It is here for the mod that clones a factory: ten thousand belts
--- arriving at once would otherwise all be judged in a single tick, and a spike is the one
--- thing the rest of this file is arranged to avoid. Whatever is left over waits a tick.
local DRAIN_BUDGET = 256

---Look at the belts built since the last tick, in the order they were built.
function drain_new_belts()
  local pending = storage.pending_builds
  if pending == nil then return end
  if pending.n == nil then storage.pending_builds = nil return end
  if pending.at >= pending.n then return end

  local last = pending.n
  if last > pending.at + DRAIN_BUDGET then last = pending.at + DRAIN_BUDGET end
  for i = pending.at + 1, last do
    local entity = pending.queue[i]
    pending.queue[i] = nil
    -- Built and taken away again before this came round, which the ordinary removal
    -- handlers will have dealt with.
    if entity and entity.valid then
      -- Here as well as in check_and_update_entity, because that one judges belts and a
      -- loader is never judged -- and a loader going away changes the answer for whatever
      -- feeds the belt it fed.
      remember(entity)
      onModifyEntity{entity = entity--[[@as BeltLikeEntity]], removal = false}
    end
  end
  pending.at = last

  -- Caught up. Start again from nothing rather than letting the list and the set grow for
  -- as long as the game lasts.
  if pending.at >= pending.n then storage.pending_builds = nil end
end



---Use find_entities_filtered across all chunks in all surfaces
---Thanks to KeyboardHack on irc.freenode.net #factorio for this function
---@param args LuaSurface.find_entities_filtered_param
---@return LuaEntity[] entites
---Everything on every surface matching the filter, a chunk at a time.
---
---Walking the chunks is most of what this costs -- fifty thousand of them on a large map,
---and the filter barely matters next to that -- so ask for everything wanted in one walk
---rather than one walk per kind of thing. find_entities_filtered takes a list for `type`
---and for `name`, which is what makes that possible.
---@param args LuaSurface.find_entities_filtered_param
---@return LuaEntity[]
local function find_all_entities(args)
  ---@type LuaEntity[]
  local entities = {}
  for _,surface in pairs(game.surfaces) do
    for chunk in surface.get_chunks() do
        local left, top = chunk.x * 32, chunk.y * 32
        args.area={{left, top}, {left + 32, top + 32}}
        for _, ent in pairs(surface.find_entities_filtered(args)) do
            entities[#entities+1] = ent
        end
    end
  end
  return entities
end

local function refreshData()
  -- forget all previously found terminal belts
  if storage.terminal_belts then
    for unit_number,_ in pairs(storage.terminal_belts) do
      cleartermbelt(unit_number)
    end
  end
  -- Those were the marks this mod still remembered. Any left are ones it does not, which
  -- is the case this is here for: whatever was stored has just been declared untrustworthy,
  -- and a version that stored it differently drew marks all the same. Asked of the engine
  -- rather than found by walking every chunk of every surface, which is what a mark being
  -- an entity used to cost.
  for _,object in pairs(all_indicators()) do object.destroy() end
  storage.terminal_belts={}
  storage.active_belts={}
  -- Thrown away and built again as the walk goes, for the same reason as the rest: whatever
  -- was stored has just been declared untrustworthy. The registrations themselves survive,
  -- since the engine keeps those and will not be told otherwise, but registering a belt a
  -- second time is harmless and hands back the number it gave the first time.
  storage.belt_positions=nil
  storage.sweep_list=nil
  storage.sweep_index=nil
  -- and the background reading starts again, since what it was walking has just been
  -- declared untrustworthy along with everything else
  storage.rescan=nil
  -- and find every belt, again in one walk rather than one per kind
  for _,e in pairs((find_all_entities{type=BELT_TYPE_LIST})--[=[@as BeltLikeEntity[]]=]) do
    check_and_update_entity{entity=e}
  end
end

local function updateIndicators()
  if storage.terminal_belts then
    if settings.global['belt_overflow_draw_indicators'].value then
      -- add marks to existing storage.terminal_belts without them
      for _,belt in pairs(storage.terminal_belts) do
        if belt.indicator == nil or rendering.get_object_by_id(belt.indicator) == nil then
          belt.indicator = create_indicator(belt.entity)
        end
      end
    else
      -- Every mark, not merely every remembered one, so that switching the setting off is
      -- a way back to none of them however the mod got into the state it is in.
      for _,object in pairs(all_indicators()) do object.destroy() end
      for _,belt in pairs(storage.terminal_belts) do belt.indicator = nil end
    end
  end
end

---Is the trigger this mod relies on still on the prototypes?
---
---data-final-fixes appends to whatever created_effect a prototype already has, so two mods
---doing this get along. Nothing protects against a mod that *assigns* one instead, and the
---failure is silent: belts another mod builds go back to waiting for the background reading,
---which is a delay rather than a wrong answer and so shows up as nothing at all. Worth one
---walk of a few prototypes at startup to say so in the log.
---
---The trigger is read rather than trusted because there is no other way to tell. A deep
---search for the effect id, rather than a walk of the documented shape, because the shape is
---nested three deep and this only has to find a string.
local function created_effect_intact()
  local function mentions(thing, depth)
    if type(thing) ~= "table" or depth > 6 then return false end
    if thing.effect_id == "belt-overflow-built" then return true end
    for _, inner in pairs(thing) do
      if mentions(inner, depth + 1) then return true end
    end
    return false
  end
  local missing = {}
  for name, proto in pairs(prototypes.entity) do
    if (BELT_TYPES[proto.type] or LOADER_TYPES[proto.type])
        and not mentions(proto.created_effect, 0) then
      missing[#missing + 1] = name
    end
  end
  return missing
end

---Say so in the log if it is not, and carry on regardless. The background reading is still
---there and still finds these belts, so this is worth a complaint and not worth refusing to
---run over.
local function complain_if_deaf()
  local missing = created_effect_intact()
  if #missing == 0 then return end
  log("belt-overflow: another mod has replaced the created_effect on "
    .. #missing .. " belt or loader prototypes rather than adding to it ("
    .. table.concat(missing, ", ", 1, math.min(#missing, 8))
    .. (#missing > 8 and ", ..." or "")
    .. "). Belts those prototypes make will not be noticed until the mod next reads that "
    .. "part of the map.")
end

local function onInit()
  complain_if_deaf()
  if storage.terminal_belts == nil then
    refreshData()
  end
end

local function onConfigurationChanged()
  complain_if_deaf()
  -- read the world again rather than trusting what was stored, since an update may have
  -- changed the shape of what is stored: this is where a save built by a version that
  -- kept one belt per position, whatever surface it was on, is put right
  refreshData()
  updateIndicators()
end

local function onRuntimeModSettingChanged(args)
  if args.setting == "belt_overflow_draw_indicators" then
    updateIndicators()
  elseif args.setting == "belt_overflow_spill_reach" then
    refreshPolling()
  elseif args.setting == "belt_overflow_spill_stacks" then
    refreshSpilling()
  end
end

script.on_init(onInit)
script.on_configuration_changed(onConfigurationChanged)

script.on_event(defines.events.on_runtime_mod_setting_changed, onRuntimeModSettingChanged)

-- Nothing is listened to here for a belt appearing, because there is nothing left worth
-- listening to. The created_effect on the belt and loader prototypes raises
-- belt-overflow-built whoever built the belt and whether or not they raised anything, so
-- every build event the mod used to register was telling it a second time what it already
-- knew, and each cost a second neighbourhood check per belt built.
--
-- Six of them went, and not one on an assumption. Each was measured being covered by the
-- trigger instead:
--
--   on_built_entity                 a player building out of the cursor
--   script_raised_built             a script with raise_built
--   script_raised_revive            a ghost revived, with or without raise_revive
--   on_entity_cloned                clone_entities, clone_area and clone_brush alike
--   on_robot_built_entity           a construction robot finishing a ghost
--   on_space_platform_built_entity  a platform building a ghost from its hub
--
-- The last two are tested in test/ft/created.lua and test/ft/platforms.lua, and both are
-- counted in ticks rather than waited out. That matters more than it sounds: this arena is
-- small enough that the background reading of the map finds a new belt within about five
-- ticks by itself, so a test that gives the mod six hundred ticks to notice passes with all
-- of this ripped out. What those two measure is the gap between the tick the belt first
-- exists and the tick it is first watched, which the trigger closes to one and the reading
-- does not.

-- Taking a belt away is another matter: a created_effect says nothing about it. The engine is
-- asked to report it instead, through register_on_object_destroyed further down, but these
-- stay all the same and are not redundant -- they report a belt while it is still standing,
-- which is when its neighbourhood can be read without having remembered anything. There is no handler for script_raised_teleported because the engine will not
-- teleport a belt, an underground, a splitter or a linked belt at all: a mod that wants one
-- somewhere else has to destroy it and build it again, which these already hear.
script.on_event(defines.events.script_raised_destroy, onRemoveEntity)

-- Turning a belt creates nothing, so no trigger fires and these stay. A script turning one
-- is heard by nothing at all, which is a gap rather than a handler.
script.on_event(defines.events.on_player_rotated_entity, onPlaceEntity)
-- flipping a belt turns a corner the other way, which changes what feeds what
script.on_event(defines.events.on_player_flipped_entity, onPlaceEntity)

---Something about a belt may have changed that nothing tells the mod about directly.
---
---There is no event for a wire being connected, nor for a circuit condition being set, and
---yet a belt that has been told it may be stopped makes a dead end of everything feeding
---it. What there is is the moment a player closes the window they set the condition in, and
---the two ways settings arrive by copying. A belt wired up by a script with none of these
---raised is still missed, and waits for something near it to change.
---@param event EventData.on_gui_closed|EventData.on_entity_settings_pasted
local function onSettingsMayHaveChanged(event)
  local entity = event.entity or event.destination
  if entity and entity.valid then
    onModifyEntity{entity = entity--[[@as BeltLikeEntity]], removal = false}
  end
end

script.on_event(defines.events.on_gui_closed, onSettingsMayHaveChanged)
script.on_event(defines.events.on_entity_settings_pasted, onSettingsMayHaveChanged)
script.on_event(defines.events.on_blueprint_settings_pasted, onSettingsMayHaveChanged)

script.on_event(defines.events.on_pre_player_mined_item, onRemoveEntity)
script.on_event(defines.events.on_robot_pre_mined, onRemoveEntity)
script.on_event(defines.events.on_space_platform_pre_mined, onRemoveEntity)
script.on_event(defines.events.on_entity_died, onRemoveEntity)

script.on_event(defines.events.on_tick, onTick)

---Whichever surface the caller meant.
---
---An index or a name is looked up; a LuaSurface is taken as it is. Asked by object_name
---rather than by type(), which is what this used to do and got wrong: a LuaSurface is not a
---table as far as type() is concerned, so a mod handing one of these the surface it already
---had -- which the signature invites -- fell through to indexing game.surfaces with it and
---brought the game down. Anything else, including a table that is not a surface at all,
---answers nil rather than raising.
---@param which LuaSurface|uint|string|nil
---@return LuaSurface?
local function surface_named(which)
  if which == nil then return game.surfaces[1] end
  local kind = type(which)
  if kind == "number" or kind == "string" then return game.surfaces[which] end
  if kind ~= "table" and kind ~= "userdata" then return nil end
  local ok, name = pcall(function() return which.object_name end)
  if not ok or name ~= "LuaSurface" then return nil end
  return which.valid and which or nil
end

---Look again at one spot, for a mod that has just changed something there.
---
---A belt on the tile, or standing beside it, may have a different answer now: the ones that
---feed it, and the ones that feed what it feeds. Everything else on the map is left alone.
---This is the one to call after building or destroying a single belt without raising an
---event, which is the one thing the mod cannot otherwise find out about.
---@param position MapPosition
---@param which LuaSurface|uint|string|nil the surface, or nil for the first one
---@return boolean whether the spot was looked at
local function refreshPosition(position, which)
  local surface = surface_named(which)
  if surface == nil or type(position) ~= "table" then return false end
  for _, entity in pairs(surface.find_entities_filtered{
      position = position, radius = 1.5, type = BELT_TYPE_LIST }) do
    if entity.valid then
      onModifyEntity{entity = entity--[[@as BeltLikeEntity]], removal = false}
    end
  end
  return true
end

---Look again at one chunk, for a mod that has just changed a great deal of it.
---
---Two tiles of margin round the outside, because a belt just beyond a chunk's edge can have
---its answer changed by one just inside: it may be feeding the same belt, which decides
---whether that belt curves to meet it or is being side loaded.
---@param chunk ChunkPosition
---@param which LuaSurface|uint|string|nil the surface, or nil for the first one
---@return boolean whether the chunk was looked at
local function refreshChunk(chunk, which)
  local surface = surface_named(which)
  if surface == nil or type(chunk) ~= "table" then return false end
  local left, top = (chunk.x or chunk[1]) * 32, (chunk.y or chunk[2]) * 32
  for _, entity in pairs(surface.find_entities_filtered{
      area = { { left - 2, top - 2 }, { left + 34, top + 34 } },
      type = BELT_TYPE_LIST }) do
    if entity.valid then
      check_and_update_entity{entity = entity--[[@as BeltLikeEntity]]}
    end
  end
  return true
end

---Whether this mod takes that belt for a dead end and is watching it.
---
---For tools rather than for playing: what a mod wants to know about a belt it is
---interested in is usually whether this one thinks anything can leave it, and there is no
---other way to ask. A belt this answers false for is one nothing will ever be taken off.
---@param unit_number uint
---@return boolean
local function watching(unit_number)
  return storage.terminal_belts ~= nil and storage.terminal_belts[unit_number] ~= nil
end

remote.add_interface("belt-overflow", {
  refreshData = refreshData,
  refreshPosition = refreshPosition,
  refreshChunk = refreshChunk,
  watching = watching,
})

---Another mod says it has changed something that nothing else would report.
---
---The counterpart to the trigger on the prototypes, and the only route there is for the
---things the engine never mentions at all: a circuit condition set by script, a belt turned
---by script, a linked pair joined. It does the same work as the remote calls beside it and
---exists because an event is the easier half of a handshake -- the name is a constant a mod
---can write into its own source, and more than one mod may listen.
---@param event table
local function onToldOfChange(event)
  if type(event) ~= "table" then return end
  local which = event.surface or event.surface_index
  if event.chunk ~= nil then
    refreshChunk(event.chunk, which)
  elseif event.position ~= nil then
    refreshPosition(event.position, which)
  end
end

---A belt that was there a moment ago has gone, and nobody said so.
---
---The other half of hearing about a belt without being told. A created_effect reports a belt
---appearing and says nothing whatever about one going away, and a mod calling destroy()
---without raise_destroy tells nobody at all -- which used to leave the belt behind it
---believing it still had somewhere to go, backing up in silence until the background reading
---of the map came round, about half a minute on a real save.
---
---What arrives here is a number. The entity is already invalid, so the position comes from
---what was written down when the belt was first seen. Every ordinary removal has already
---dropped its entry by now, so anything still in the table went without a word.
---@param event EventData.on_object_destroyed
local function onObjectDestroyed(event)
  if event.type ~= defines.target_type.entity then return end
  local all = storage.belt_positions
  if all == nil then return end
  local unit_number = event.useful_id
  if unit_number == 0 then return end
  for surface_index, here in pairs(all) do
    local packed = here[unit_number]
    if packed ~= nil then
      here[unit_number] = nil
      cleartermbelt(unit_number)
      -- The same look the remote interface offers for exactly this case: the tile it stood
      -- on and the belts beside it, which are the ones whose answer its going away changes.
      -- Named by index rather than handed the surface itself, which is what surface_named
      -- takes and what the interface has always been given.
      refreshPosition(unpacked_position(packed), surface_index)
      return
    end
  end
end

script.on_event(defines.events.on_object_destroyed, onObjectDestroyed)

-- The engine raises this one itself, from the created_effect that data-final-fixes puts on
-- every belt and loader prototype, whatever built the belt and whether or not that thing
-- raised anything of its own.
script.on_event("belt-overflow-built", onBeltCreated)
-- and this one is raised by other mods
script.on_event("belt-overflow-changed", onToldOfChange)

-- bo-tests is never published, so this can never fire on a player's machine -- which
-- matters, because the fixtures build belts and drop items on the ground.
if script.active_mods["factorio-test"] and script.active_mods["bo-tests"] then
  require("__factorio-test__/init")({
    "test.ft.belts",
    "test.ft.undergrounds",
    "test.ft.splitters",
    "test.ft.linked",
    "test.ft.loaders",
    "test.ft.mixed",
    "test.ft.ghosts",
    "test.ft.settings",
    "test.ft.junctions",
    "test.ft.circuits",
    "test.ft.lifecycle",
    "test.ft.created",
    "test.ft.surfaces",
    "test.ft.nowhere",
    "test.ft.piles",
    "test.ft.interface",
    "test.ft.stacking",
    "test.ft.lanes",
    "test.ft.wrapped",
    "test.ft.platforms",
    "test.ft.rolling",
  }, {
    load_luassert = true,
    game_speed = 100,
  })
end
