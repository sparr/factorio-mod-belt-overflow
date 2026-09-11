local util = require("util")

---@alias BeltLikeEntity LuaEntity.TransportBelt|LuaEntity.UndergroundBelt|LuaEntity.Splitter|LuaEntity.LinkedBelt|LuaEntity.TransportBeltConnectable|LuaEntity.Ghost

---@class TerminalBelt
---@field indicator? LuaEntity UI indicator rendered on top of a belt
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

-- poll_frequency is checks per second, polling_cycles is ticks per check
local polling_cycles
-- use of math.random() during game loading was broken due to desyncs somewhere around 0.15.25
-- local polling_remainder = math.random(polling_cycles)-1
local polling_remainder

---Work out how often to look at the belts, from the setting.
---
---Read again whenever the setting changes rather than only while control.lua is being
---loaded, or a player who moves the slider sees nothing happen until they restart.
--- How far from the spot it is aimed at an overflowing item may come to rest, or nil for
--- as far as it takes. Unlimited is what a factory wants: spilling that gives up leaves
--- the belt jammed, and a belt jammed by this mod is the mod failing at its one job.
--- Limiting it is for tests, which need spilling to be able to fail somewhere small.
local spill_reach

local function refreshPolling()
  polling_cycles = math.floor(60 / settings.global['belt_overflow_poll_frequency'].value)
  polling_remainder = 23 % polling_cycles
  local reach = settings.global['belt_overflow_spill_reach'].value--[[@as integer]]
  spill_reach = reach > 0 and reach or nil
end
refreshPolling()

---@param entity LuaEntity.UndergroundBelt
---@return boolean
local function has_real_underground_neighbours(entity)
  return entity and entity.valid and (entity.underground_belt_neighbour ~= nil) and entity.underground_belt_neighbour.type ~= 'entity-ghost'
end

---@param entity LuaEntity.LinkedBelt
---@return boolean
local function has_real_linked_neighbours(entity)
  return entity and entity.valid and (entity.linked_belt_neighbour ~= nil) and entity.linked_belt_neighbour.type ~= 'entity-ghost'
end

---North=0, East=90 degrees clockwi se, South=180, West=270
---@alias Rotation DirectionInteger

---@class (exact) POSD
---@field pos Vector
---@field d DirectionInteger

local defines_direction = defines.direction
local N, E, S, W = defines_direction.north, defines_direction.east, defines_direction.south, defines_direction.west

--- How many directions there are. Eight until 2.0, sixteen since, which turns every piece
--- of arithmetic on a direction into a version question. Saying it in terms of the named
--- directions rather than in numbers answers it once: turning something to face east is
--- adding E whether E is two or four, and the thing opposite a direction is S away from it
--- whether that is four or eight.
local DIRECTIONS = table_size(defines_direction)

---Rotates a POSD around the origin by the given amount
---@param posd POSD
---@param rotation Rotation
---@return POSD
local function rotate_posd(posd,rotation)
  local x,y,d = posd.pos[1],posd.pos[2],posd.d
  if     rotation == S then
    d = (d + S) % DIRECTIONS
    x, y = -x, -y
  elseif rotation == E then
    d = (d + E) % DIRECTIONS
    ---I don't know why the `y` here intermittently produces a no-unknown violation
    ---@diagnostic disable-next-line: no-unknown
    x, y = -y, x
  elseif rotation == W then
    d = (d + W) % DIRECTIONS
    x, y = y, -x
  end
  return {pos={x, y}, d=d}
end

---Rotates a position around the origin by the given amount
---@param pos Vector
---@param rotation Rotation
---@return POSD
local function rotate_pos(pos, rotation)
  return rotate_posd( {pos=pos, d=N}, rotation)
end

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

---Takes non-ghost filter params and finds equivalent ghosts
---@param surface LuaSurface
---@param param LuaSurface.find_entities_filtered_param
local function find_ghost_entities_filtered(surface, param)
  new_param = util.table.deepcopy(param)
  new_param.ghost_name = new_param.name
  new_param.ghost_type = new_param.type
  new_param.name = "entity-ghost"
  new_param.type = "entity-ghost"
  -- TODO support collision_mask filter by looking up the prototype for the ghost_name  
  return surface.find_entities_filtered(new_param)
end

---@param surface LuaSurface
---@param pos Vector
---@param ghosts boolean
---@return BeltLikeEntity?
---The belt-like thing standing at a position, if there is one.
---
---Asked in two questions rather than eight. Everything but a splitter is found by a point
---search, and a splitter needs a different one because its box covers two tiles and its
---position sits on the line between them, so those are the two. Only one belt-like thing
---can stand anywhere, so which of them answers first does not matter; real things are
---still asked about before ghosts, which is the one ordering that does.
---@param surface LuaSurface
---@param pos Vector
---@param ghosts boolean
---@return BeltLikeEntity?
local function find_belt_at(surface,pos,ghosts)
  ---@type LuaSurface.find_entities_filtered_param
  local param = {position=pos, radius=0, limit=1,
    type={"transport-belt","underground-belt","linked-belt"}}
  local targets = surface.find_entities_filtered(param)
  if targets[1] then return targets[1]--[[@as BeltLikeEntity]] end

  ---@type LuaSurface.find_entities_filtered_param
  local splitters = {position=pos, limit=1, type="splitter"}
  targets = surface.find_entities_filtered(splitters)
  if targets[1] then return targets[1]--[[@as BeltLikeEntity]] end

  if ghosts then
    targets = find_ghost_entities_filtered(surface, param)
    if targets[1] then return targets[1]--[[@as BeltLikeEntity]] end
    targets = find_ghost_entities_filtered(surface, splitters)
    if targets[1] then return targets[1]--[[@as BeltLikeEntity]] end
  end
  return nil
end

--- No lines, which is the answer for nearly every belt on a map: they feed the next belt
--- along and that is that. Shared, because building a fresh empty table for each of three
--- hundred thousand belts is three hundred thousand tables for nothing. Nothing keeps it:
--- an empty answer is only ever counted, never stored.
local NO_LINES = {}

---Whether what a belt feeds will refuse what it is carrying, which is what makes the belt
---the end of its line.
---@param entity BeltLikeEntity
---@param entity_direction DirectionInteger
---@param target BeltLikeEntity
---@param entity_to_ignore BeltLikeEntity?
---@return boolean
local function target_refuses(entity, entity_direction, target, entity_to_ignore)
  local target_direction = target.direction
  -- fast belts can overflow onto slow belts
  if belt_speed_of(entity) > belt_speed_of(target) then return true end
  -- nothing accepts connections from the front
  if math.abs(target_direction - entity_direction)==S then return true end
  local target_type = target.type
  -- outputs don't accept connections from behind
  if ((target_type=="underground-belt" and target.belt_to_ground_type=="output")
    or (target_type=="linked-belt" and target.linked_belt_type=="output"))
    and target_direction==entity_direction then
    return true
  end
  -- splitters don't accept connections from the side or front
  if target_type=="splitter" and target_direction~=entity_direction then return true end
  -- anything taking this head on takes it
  if target_direction==entity_direction then return false end

  -- insertion from the side can be terminal. Belts can be curves; anything else must be
  -- side loaded and so is a dead end for whatever is trying to get on.
  if target_type~="transport-belt" then return true end

  -- Arriving at an angle is either a corner, which flows, or a side load, which has to
  -- wait for a gap and so can stay stuck for good. The engine has already decided which
  -- and drawn it: a belt renders as a curve exactly when one belt meets it from the side
  -- and nothing comes from behind. Asking it is one property read where working it out
  -- meant searching two tiles for something pointing the right way, and it is the more
  -- truthful answer, since it accounts for whatever else the engine weighs up.
  if entity_to_ignore == nil then
    return target.belt_shape == "straight"
  end

  -- Except while something is on its way out. The belt being removed is still standing
  -- when this is asked, so the engine is still drawing the join as it is rather than as it
  -- is about to be, and a target that is about to lose what feeds it from behind is about
  -- to become a curve. That is worth a look around, and only ever for the one belt being
  -- taken away rather than for all of them.
  ---Is there a belt feeding into the start or other side of the target belt?
  local belt_behind_target = false
  local entity_position = entity.position
  local rotated = rotate_pos({0,1},target_direction)
  local tpxd,tpyd = rotated.pos[1], rotated.pos[2]
  rotated = rotate_pos({0,-2},entity_direction)
  local pxd,pyd = rotated.pos[1], rotated.pos[2]
  local bpd = {
    {pos={target.position.x+tpxd,target.position.y+tpyd},dir=target_direction},
    {pos={entity_position.x+pxd,entity_position.y+pyd},dir=(entity_direction+S)%DIRECTIONS}
  }
  for _,bpos in pairs(bpd) do
    local candidate = find_belt_at(entity.surface, bpos.pos, true)
    if candidate ~= nil and candidate ~= entity_to_ignore then
      -- inputs don't cause T junctions when pointed at transport belts
      if not (
        ((candidate.type == "underground-belt" or (candidate.type == "entity-ghost" and candidate.ghost_type == "underground-belt")) and candidate.belt_to_ground_type == "input") or
        ((candidate.type == "linked-belt"      or (candidate.type == "entity-ghost" and candidate.ghost_type == "linked-belt"     )) and candidate.linked_belt_type    == "input")
      ) then
        if candidate.direction == bpos.dir then
          belt_behind_target = true
        end
        break
      end
    end
    if belt_behind_target then break end
  end
  -- a target with nothing feeding it from behind curves to meet this belt, rather than
  -- being side loaded, and a belt that curves is not a dead end
  return belt_behind_target
end

---What this belt feeds, as far as the mod is concerned.
---
---The engine has kept the answer all along, and anything but a splitter feeds one thing at
---most. Ghosts are among the neighbours and are not belts: they have no belt speed and
---nothing rides them. Loaders are among them too, and leaving them out is what keeps a
---belt feeding a loader a dead end, which it is whenever that loader's chest is full.
---@param entity BeltLikeEntity
---@return BeltLikeEntity?
local function what_it_feeds(entity)
  for _,out in pairs(((entity.belt_neighbours or {}).outputs or {})) do
    local kind = out.type
    if kind == "transport-belt" or kind == "underground-belt"
        or kind == "linked-belt" or kind == "splitter" then
      return out--[[@as BeltLikeEntity]]
    end
  end
  return nil
end

---Identify which transport lines on a BeltLikeEntity are potentially terminal
---@param args check_and_update_entity_param
---@return integer[] lines Indices of the terminal belt lines
local function terminal_belt_lines(args)
  local entity = args.entity
  local entity_to_ignore = args.entity_to_ignore
  local entity_type = entity.type
  if entity == entity_to_ignore then return NO_LINES end
  if entity_type == "underground-belt" and
    entity.belt_to_ground_type == "input" then
    if has_real_underground_neighbours(entity--[[@as LuaEntity.UndergroundBelt]]) and entity.underground_belt_neighbour ~= entity_to_ignore then
      -- underground input can't be terminal if the output exists and isn't being removed
      return NO_LINES
    else
      -- and is always terminal if it has no output
      return {1, 2, 3, 4}
    end
  end
  if entity_type == "linked-belt" and
    entity.linked_belt_type == "input" then
    if has_real_linked_neighbours(entity--[[@as LuaEntity.LinkedBelt]]) and entity.linked_belt_neighbour ~= entity_to_ignore then
      -- linked input can't be terminal if the output exists and isn't being removed
      return NO_LINES
    else
      -- and is always terminal if it has no output
      return {1, 2}
    end
  end
  ---@type DirectionInteger
  local entity_direction = entity.direction

  if entity_type ~= "splitter" then
    -- The way nearly every belt goes, so nothing is built along it unless the answer is
    -- yes: no list of places to look, no list to gather the answer in, and the belt's own
    -- position is not even read unless something side loads into it.
    local fed = what_it_feeds(entity)
    if fed == nil or fed == entity_to_ignore
        or target_refuses(entity, entity_direction, fed, entity_to_ignore) then
      return {1, 2}
    end
    return NO_LINES
  end

  -- A splitter feeds two things and which is which depends on the side, so its two halves
  -- are looked up by position. Its centre is half a tile off from the centre of either.
  local entity_position = entity.position
  local rotated = rotate_pos({-0.5,0},entity_direction)
  local dx,dy = rotated.pos[1], rotated.pos[2]
  local ahead = AHEAD[entity_direction]
  local halves = {
    {pos={entity_position.x+dx,entity_position.y+dy},lines={5,6}},
    {pos={entity_position.x-dx,entity_position.y-dy},lines={7,8}},
  }
  ---@type integer[]
  local result_lines = {}
  for _,half in pairs(halves) do
    local target = find_belt_at(entity.surface,
      {half.pos[1]+ahead[1],half.pos[2]+ahead[2]}, false)
    if target == nil or target == entity_to_ignore
        or target_refuses(entity, entity_direction, target, entity_to_ignore) then
      for _,line in pairs(half.lines) do result_lines[#result_lines+1] = line end
    end
  end
  -- splitters can't be just half-terminal
  if #result_lines>0 then return {5,6,7,8} end
  return NO_LINES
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
    if record.indicator and record.indicator.valid then record.indicator.destroy() end
    storage.terminal_belts[unit_number] = nil
  end
end

---@alias LineCaps (integer?)[]
---@type { [string]: LineCaps }
local line_caps = {curve_right={5,2},curve_left={2,5},straight={4,4},underground={2,2,4,4},linked={2,2},splitter={nil,nil,nil,nil,2,2,2,2}}

---@param event EventData.on_tick
local function onTick(event)
  if event.tick%polling_cycles == polling_remainder then

    for unit_number,terminal_belt in pairs(storage.terminal_belts) do
        if not terminal_belt.entity or not terminal_belt.entity.valid then
          cleartermbelt(unit_number)
        else
          local entity = terminal_belt.entity
          local pos = entity.position
          local caps --[[@type LineCaps]]
          if entity.type=="transport-belt" then
            -- the engine knows whether a belt is drawn as a corner, and a corner holds
            -- fewer items on the inside of the turn than a straight belt holds
            local shape = entity.belt_shape
            if shape=="right" then
              caps=line_caps.curve_right
            elseif shape=="left" then
              caps=line_caps.curve_left
            else
              caps=line_caps.straight
            end
          elseif entity.type=="underground-belt" then
            caps=line_caps.underground
          elseif entity.type=="linked-belt" then
            caps=line_caps.linked
          elseif entity.type=="splitter" then
            caps=line_caps.splitter
          end
          ---
          ---@type boolean[]
          local ground_prefill = {}
          for i=1,#terminal_belt.lines do
            local line = terminal_belt.lines[i]
            -- debug(pos2s(pos)..' line '..line..':')
            local tl = entity.get_transport_line(line)
            local item_name --[[@type string]]
            ---@type ItemStackDefinition
            local itemstack
            if tl.get_item_count()>=caps[line] then
              -- The whole of the front stack comes off, not one item out of it. A belt
              -- with stacking researched carries several items in one stack, and it is the
              -- stack that is riding the belt; dropping it whole also leaves fewer things
              -- lying about for the game to keep track of. Quality travels with it, or an
              -- overflowing belt of good plates would quietly turn them into ordinary ones.
              local first = tl[1]
              item_name = first.name
              itemstack = { name = item_name, count = first.count,
                quality = first.quality and first.quality.name or nil }
              if entity.type=="underground-belt" and
                entity.belt_to_ground_type=="input" and
                has_real_underground_neighbours(entity--[[@as LuaEntity.UndergroundBelt]]) and
                line<3 then
                -- track this for future reference, but don't overflow here
                ground_prefill[line]=true
              elseif entity.type=="underground-belt" and
                entity.belt_to_ground_type=="input" and
                has_real_underground_neighbours(entity--[[@as LuaEntity.UndergroundBelt]]) and
                line>2 and not ground_prefill[line-2] then
                -- do nothing, this won't overflow until the prior line overflows
              else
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
                local front = tl.get_line_item_position(0)
                local spill_pos
                if (entity.type=="underground-belt" and entity.belt_to_ground_type=="input") or
                  ( entity.type=="linked-belt"      and entity.linked_belt_type   =="input")
                  then
                  -- Beside the way in rather than past it: what lies ahead of an
                  -- entrance is the tile it dives under, which is usually the belt
                  -- that fed it. Which side to step out to is the side the lane runs
                  -- down, and that is the sideways part of where its front sits.
                  local sx = ahead[1]==0 and (front.x > pos.x and 0.65 or -0.65) or 0
                  local sy = ahead[2]==0 and (front.y > pos.y and 0.65 or -0.65) or 0
                  spill_pos = {pos.x + sx - ahead[1]*0.25, pos.y + sy - ahead[2]*0.25}
                else
                  -- just past the end of the lane
                  spill_pos = {front.x + ahead[1]*0.55, front.y + ahead[2]*0.55}
                end
                -- if e.surface.find_entity("item-on-ground", spill_pos) then
                  -- 2.0 replaced the positional arguments with one table. allow_belts is
                  -- named rather than left to its default because it is the whole point:
                  -- an overflow landing on the belt beside it is the havoc this mod is
                  -- for, not an accident to be tidied away.
                  -- Taken off the belt first, and put back if nothing will have it.
                  -- The other way round -- place it, then take it off -- can hand out an
                  -- item the belt never gave up, if the taking fails after the placing
                  -- succeeded, and an overflowing belt that quietly mints items is worse
                  -- than one that quietly eats them.
                  local taken = tl.remove_item(itemstack)
                  if taken > 0 then
                    itemstack.count = taken
                    local placed = false

                    -- Aimed over the side of a space platform? Then it goes over the side.
                    -- Spilling would not: it looks outward for somewhere it can put the
                    -- item and drops it back on the floor a few tiles in, which is not
                    -- what happens to anything else that goes over an edge. eject_item is
                    -- what the inserters themselves use, and the item drifts away and is
                    -- gone. Asked of the tile rather than by name, so anything that is a
                    -- hole in the world counts; a hole that is not on a platform simply
                    -- takes the item, there being nothing to eject it with.
                    local aimed_at = entity.surface.get_tile(spill_pos[1], spill_pos[2])
                    if aimed_at.valid and aimed_at.collides_with("empty_space") then
                      local platform = entity.surface.platform
                      if platform then
                        platform.eject_item(itemstack, spill_pos, {ahead[1], ahead[2]})
                      end
                      placed = true
                    end

                    -- Adding to the pile this belt made last time, rather than starting a
                    -- new one, is what keeps the ground from filling up with single items.
                    -- No searching: each terminal belt remembers the one pile it made, per
                    -- line, and tops it up until it will hold no more. When it is gone, or
                    -- full, or holding something else, the next spill starts a new one.
                    -- That is a validity check and two comparisons, not a hunt for the
                    -- nearest pile that still has room.
                    terminal_belt.piles = terminal_belt.piles or {}
                    local pile = not placed and terminal_belt.piles[line]
                    if pile and pile.valid then
                      local heap = pile.stack
                      if heap.valid_for_read and heap.name == itemstack.name
                          and heap.quality.name == (itemstack.quality or "normal")
                          and heap.count + itemstack.count <= heap.prototype.stack_size then
                        heap.count = heap.count + itemstack.count
                        placed = true
                      end
                    end

                    if not placed then
                      local before = tl.get_item_count()
                      local made = entity.surface.spill_item_stack{
                        position = spill_pos,
                        stack = itemstack,
                        enable_looted = false,
                        allow_belts = true,
                        drop_full_stack = true,
                        max_radius = spill_reach,
                      }
                      if made[1] then terminal_belt.piles[line] = made[1] end
                      -- spilling makes an entity when the item lands on the ground and
                      -- nothing when it lands on a belt, so an empty answer means either a
                      -- belt took it or nothing did: ask whether this line grew because
                      -- the item went back onto it, and whether a belt stands where it was
                      -- aimed
                      placed = #made > 0
                        or tl.get_item_count() > before
                        or entity.surface.find_entities_filtered{
                          position = spill_pos, radius = 0.4, limit = 1,
                          type = {"transport-belt","underground-belt","splitter",
                                  "linked-belt"},
                        }[1] ~= nil
                    end

                    if not placed then
                      -- nothing would take it, so it goes back where it came from
                      tl.insert_at_back(itemstack)
                    end
                  end

              end
            end
          end
        end
      end
  end
end

---Create an indicator entity to render above a given entity, if the indicator option is enabled
---@param entity BeltLikeEntity The entity to create an indicator above
---@return LuaEntity|nil The created indicator entity, or nil if none was created
local function create_indicator(entity)
  if settings.global['belt_overflow_draw_indicators'].value then
    local indicator_entity_name = "belt-overflow-indicator"
    if entity.type == "splitter" then
      -- north or south, so the splitter lies across the east-west axis
      if (entity.direction%S)==0 then
        indicator_entity_name = indicator_entity_name .. "-wide"
      else
        indicator_entity_name = indicator_entity_name .. "-tall"
      end
    end
    return entity.surface.create_entity{
              name = indicator_entity_name,
              position = entity.position
            }
  end
  return nil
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
    local t = terminal_belt_lines{entity=entity,entity_to_ignore=entity_to_ignore}
    local unit_number = entity.unit_number--[[@as uint]]
    if #t>0 then
      local record = storage.terminal_belts[unit_number]
      if record then
        record.entity = entity
        record.lines = t
        if not record.indicator then record.indicator = create_indicator(entity) end
      else
        storage.terminal_belts[unit_number] = {
          entity = entity,
          lines = t,
          indicator = create_indicator(entity),
        }
      end
    else
      -- the common answer by a long way, and it costs one lookup on a number
      if storage.terminal_belts[unit_number] then cleartermbelt(unit_number) end
    end
  end
end

---Evaluate a belt-like entity at a given POSD and cache or un-cache it as terminal as appropriate
---@param posd POSD
---@param surface LuaSurface
---@param entity_to_ignore BeltLikeEntity?
local function check_and_update_posd(posd,surface,entity_to_ignore)
  local x, y = posd.pos[1], posd.pos[2]
  local box = {{x-0.5,y-0.5},{x+0.5,y+0.5}}
  local candidates = surface.find_entities(box)
  for _,candidate in pairs(candidates) do
    if candidate.valid then
      if candidate.type == "transport-belt" or
        candidate.type == "underground-belt" or
        candidate.type == "linked-belt" or
        candidate.type == "splitter" then
        if candidate.direction == posd.d then
          if candidate ~= entity_to_ignore then
            check_and_update_entity{entity=candidate--[[@as BeltLikeEntity]],entity_to_ignore=entity_to_ignore}
          end
        end
      end
    end
  end
end


---@class params_entity_removal
---@field entity BeltLikeEntity The entity to check the neighbors of
---@field removal boolean Is the entity being checked because it's being removed?

---@alias Neighborhood POSD[]

---Relative location and direction of neighbors that could be affected by a change to an entity
---Relative direction assumes the origin entity is pointing north
---@type { [string]: Neighborhood }
local neighborhoods = {
  belt = {
    {pos={0,0},d=N}, -- check this entity itself
    {pos={-1,0},d=E},{pos={1,0},d=W}, -- left and right sides can change if they point at this belt
    {pos={0,1},d=N}, -- ditto behind
    {pos={-1,-1},d=E},{pos={1,-1},d=W}, -- ahead and left/right can change if they point at the same belt as this does
    {pos={0,-2},d=S} -- and so can two-ahead
  },
  input = {
    {pos={0,0},d=N}, -- check this entity itself
    {pos={0,1},d=N}  -- and the entity behind it
  },
  output = {
    {pos={0,0},d=N}, -- check this entity itself
    {pos={-1,-1},d=E},{pos={1,-1},d=W}, -- ahead and left/right can change if they point at the same belt as this does
    {pos={0,-2},d=S} -- and so can two-ahead
  },
  splitter = {
    {pos={0,0},d=N}, -- check this entity itself
    {pos={-0.5,1},d=N},{pos={0.5,1},d=N}, -- behinds can change if they point at this splitter
    {pos={-1.5,-1},d=E},{pos={1.5,-1},d=W}, -- aheads and left/right can change if they point at the same belt as this does
    {pos={-0.5,-2},d=S},{pos={0.5,-2},d=S} -- and so can two-aheads
  }
}

---Evaluate a neighborhood of belt-like entities and cache or un-cache them as terminal as appropriate
---@param args params_entity_removal
local function check_and_update_neighborhood(args)
  local entity = args.entity
  local removal = args.removal
  ---@type Neighborhood
  local neighborhood
  if entity.type == "transport-belt" then
    neighborhood = neighborhoods.belt
  elseif entity.type == "underground-belt" then
    if entity.belt_to_ground_type == "input" then
      neighborhood = neighborhoods.input
    else
      neighborhood = neighborhoods.output
    end
    if has_real_underground_neighbours(entity--[[@as LuaEntity.UndergroundBelt]]) then
      check_and_update_entity{entity=entity.underground_belt_neighbour--[[@as LuaEntity.UndergroundBelt]],entity_to_ignore=removal and entity or nil}
    end
  elseif entity.type == "linked-belt" then
    if entity.linked_belt_type == "input" then
      neighborhood = neighborhoods.input
    else
      neighborhood = neighborhoods.output
    end
    if has_real_linked_neighbours(entity--[[@as LuaEntity.LinkedBelt]]) then
      check_and_update_entity{entity=entity.linked_belt_neighbour--[[@as LuaEntity.LinkedBelt]],entity_to_ignore=removal and entity or nil}
    end
  elseif entity.type == "splitter" then
    neighborhood = neighborhoods.splitter
  end
  for _,posd in pairs(neighborhood) do
    posd = rotate_posd(posd,entity.direction)
    if removal and posd[1]==0 and posd[2]==0 then
      -- skip checking the to-be-removed element itself
    else
      check_and_update_posd({pos={entity.position.x+posd.pos[1],entity.position.y+posd.pos[2]},d=posd.d},entity.surface,removal and entity or nil)
    end
  end
  if removal then cleartermbelt(entity.unit_number--[[@as uint]]) end
end

---@param args params_entity_removal
local function onModifyEntity(args)
  local entity=args.entity
  if entity.type=="transport-belt" or
    entity.type=="underground-belt" or
    entity.type=="linked-belt" or
    entity.type=="splitter" then
    check_and_update_neighborhood(args)
  end
end

local function onPlaceEntity(event)
  onModifyEntity{entity=event.created_entity and event.created_entity or event.entity, removal=false}
end

local function onRemoveEntity(event)
  onModifyEntity{entity=event.entity, removal=true}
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
  -- destroy any indicator left over from before, all three kinds in one walk
  for _,e in pairs(find_all_entities{name={"belt-overflow-indicator",
      "belt-overflow-indicator-wide","belt-overflow-indicator-tall"}}) do
    e.destroy()
  end
  storage.terminal_belts={}
  -- and find every belt, again in one walk rather than one per kind
  for _,e in pairs((find_all_entities{type={"transport-belt","underground-belt",
      "linked-belt","splitter"}})--[=[@as BeltLikeEntity[]]=]) do
    check_and_update_entity{entity=e}
  end
end

local function updateIndicators()
  if storage.terminal_belts then
    if settings.global['belt_overflow_draw_indicators'].value then
      -- add indicators to existing storage.terminal_belts without them
      for _,belt in pairs(storage.terminal_belts) do
        if (belt.indicator and not belt.indicator.valid) or not belt.indicator then
          belt.indicator = create_indicator(belt.entity)
        end
      end
    else
      -- remove existing indicators
      for _,belt in pairs(storage.terminal_belts) do
        if belt.indicator and belt.indicator.valid then belt.indicator.destroy() end
        belt.indicator = nil
      end
    end
  end
end

local function onInit()
  if storage.terminal_belts == nil then
    refreshData()
  end
end

local function onConfigurationChanged()
  -- read the world again rather than trusting what was stored, since an update may have
  -- changed the shape of what is stored: this is where a save built by a version that
  -- kept one belt per position, whatever surface it was on, is put right
  refreshData()
  updateIndicators()
end

local function onRuntimeModSettingChanged(args)
  if args.setting == "belt_overflow_draw_indicators" then
    updateIndicators()
  elseif args.setting == "belt_overflow_poll_frequency"
      or args.setting == "belt_overflow_spill_reach" then
    refreshPolling()
  end
end

script.on_init(onInit)
script.on_configuration_changed(onConfigurationChanged)

script.on_event(defines.events.on_runtime_mod_setting_changed, onRuntimeModSettingChanged)

script.on_event(defines.events.on_built_entity, onPlaceEntity)
script.on_event(defines.events.on_robot_built_entity, onPlaceEntity)

-- a belt another mod put down, revived from a ghost or took away is as real as one a
-- player built, and these are how a script says it has done so. There is no matching
-- handler for script_raised_teleported because the engine will not teleport a belt, an
-- underground, a splitter or a linked belt at all: a mod that wants one somewhere else
-- has to destroy it and build it again, which these already hear.
script.on_event(defines.events.script_raised_built, onPlaceEntity)
script.on_event(defines.events.script_raised_revive, onPlaceEntity)
script.on_event(defines.events.script_raised_destroy, onRemoveEntity)

script.on_event(defines.events.on_player_rotated_entity, onPlaceEntity)

script.on_event(defines.events.on_pre_player_mined_item, onRemoveEntity)
script.on_event(defines.events.on_robot_pre_mined, onRemoveEntity)
script.on_event(defines.events.on_entity_died, onRemoveEntity)

script.on_event(defines.events.on_tick, onTick)

remote.add_interface("belt-overflow",
                      {refreshData = refreshData}
                    )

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
    "test.ft.surfaces",
    "test.ft.nowhere",
    "test.ft.piles",
  }, {
    load_luassert = true,
    game_speed = 100,
  })
end
