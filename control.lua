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
---@field terminal_belts { [uint]: Array2D<TerminalBelt> } every belt that might be the start of an overflow, by surface index then position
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

---Identify which transport lines on a BeltLikeEntity are potentially terminal
---@param args check_and_update_entity_param
---@return integer[] lines Indices of the terminal belt lines
local function terminal_belt_lines(args)
  local entity = args.entity
  local entity_to_ignore = args.entity_to_ignore
  local entity_type = entity.type
  if entity == entity_to_ignore then return {} end
  if entity_type == "underground-belt" and
    entity.belt_to_ground_type == "input" then
    if has_real_underground_neighbours(entity--[[@as LuaEntity.UndergroundBelt]]) and entity.underground_belt_neighbour ~= entity_to_ignore then
      -- underground input can't be terminal if the output exists and isn't being removed
      return {}
    else
      -- and is always terminal if it has no output
      return {1, 2, 3, 4}
    end
  end
  if entity_type == "linked-belt" and
    entity.linked_belt_type == "input" then
    if has_real_linked_neighbours(entity--[[@as LuaEntity.LinkedBelt]]) and entity.linked_belt_neighbour ~= entity_to_ignore then
      -- linked input can't be terminal if the output exists and isn't being removed
      return {}
    else
      -- and is always terminal if it has no output
      return {1, 2}
    end
  end
  ---@type DirectionInteger
  local entity_direction = entity.direction
  ---@type Vector
  local entity_position = entity.position
  local entity_position_x, entity_position_y = entity_position.x, entity_position.y
  -- debug(dir)
  -- debug(pos)
  entity_position[1] = entity_position_x
  entity_position[2] = entity_position_y
  ---The position(s) and line indices to check for terminal-ness on this entity
  ---@type { pos: Vector, lines: integer[] }[]
  local to_check = {}
  if entity_type=="splitter" then
    -- the center of a splitter is half a tile off from the center of either of its two tiles we might be checking
    local rotated = rotate_pos({-0.5,0},entity_direction)
    local dx,dy = rotated.pos[1], rotated.pos[2]
    to_check = {
      {pos={entity_position_x+dx,entity_position_y+dy},lines={5,6}},
      {pos={entity_position_x-dx,entity_position_y-dy},lines={7,8}}
    }
  elseif entity_type=="underground-belt" and
    entity.belt_to_ground_type=="input" then
    -- TODO this might be redundant with early returns above, and might be wrong. investigate.
    to_check = {{pos=entity_position,lines={3,4}}}
  else
    to_check = {{pos=entity_position,lines={1,2}}}
  end
  if #to_check>0 then
    ---The line indices identified as terminal
    ---@type integer[]
    local result_lines = {}
    ---Add line indices to `result_lines`
    ---@param lines integer[]
    local function result(lines)
      for _,line in pairs(lines) do
        result_lines[#result_lines+1] = line
      end
    end
    -- following code originally copied from https://github.com/sparr/factorio-mod-belt-combinators
    -- What this belt feeds, according to the engine, which has kept the answer all along.
    -- Anything but a splitter feeds one thing at most: a belt hands over to whatever is in
    -- front of it, and belt_neighbours leaves out the far end of an underground, which is
    -- dealt with above. A splitter feeds two, and which is which depends on the side, so
    -- that one is still looked up by position.
    --
    -- Something that will not take what this belt is carrying -- a belt nose to nose with
    -- it, the closed end of an underground, the side of a splitter -- is not among them,
    -- and reads here as nothing ahead, which is the same answer the old way arrived at
    -- after finding it and working out that it would not do.
    local fed = nil
    if entity_type ~= "splitter" then
      -- Only the kinds the mod knows, which is what the old lookup went looking for.
      -- Ghosts are among the neighbours and are not belts: they have no belt speed and
      -- nothing rides them. Loaders are among them too, and leaving them out is what
      -- keeps a belt feeding a loader a dead end, which it is whenever the loader's chest
      -- is full -- the mod has never watched loaders, and this is not the place to start.
      for _,out in pairs(((entity.belt_neighbours or {}).outputs or {})) do
        local kind = out.type
        if kind == "transport-belt" or kind == "underground-belt"
            or kind == "linked-belt" or kind == "splitter" then
          fed = out
          break
        end
      end
    end

    for _,check in pairs(to_check) do
      -- debug("checking "..pos2s(check.pos))
      local target = fed
      if entity_type == "splitter" then
        -- a splitter feeds two things and which is which depends on the side, so this one
        -- is still asked of the map, and is the only one that needs the tile worked out
        local ahead = AHEAD[entity_direction]
        target = find_belt_at(entity.surface,
          {check.pos[1]+ahead[1],check.pos[2]+ahead[2]}, false)
      end
      -- debug("target "..serpent.line(target))
      if target ~= nil and target ~= entity_to_ignore then
        -- debug("target found " .. target.type)
        local check_lines = check.lines
        local target_direction = target.direction
        -- fast belts can overflow onto slow belts
        if belt_speed_of(entity) > belt_speed_of(target) then
          result(check_lines)
        -- nothing accepts connections from the front
        elseif math.abs(target_direction - entity_direction)==S then
          result(check_lines)
        -- outputs don't accept connections from behind
        elseif ((target.type=="underground-belt" and target.belt_to_ground_type=="output")
          or (target.type=="linked-belt" and target.linked_belt_type=="output"))
          and target_direction==entity_direction then
          result(check_lines)
        -- splitters don't accept connections from the side or front
        elseif target.type=="splitter" and target_direction~=entity_direction then
          result(check_lines)
        else
          -- insertion from the side can be terminal
          if target_direction~=entity_direction then
            local turn = false
            -- belts can be curves, anything else must side load and thus is terminal
            -- TODO use new LuaEntity.belt_shape https://lua-api.factorio.com/latest/classes/LuaEntity.html#belt_shape
            if target.type=='transport-belt' then
              ---Is there a belt feeding into the start or other side of the target belt?
              local belt_behind_target = false
              rotated = rotate_pos({0,1},target_direction)
              local tpxd,tpyd=rotated.pos[1], rotated.pos[2]
              rotated = rotate_pos({0,-2},entity_direction)
              local pxd, pyd =rotated.pos[1], rotated.pos[2]
              local bpd = {
                {pos={target.position.x+tpxd,target.position.y+tpyd},dir=target_direction},
                {pos={entity_position_x+pxd,entity_position_y+pyd},dir=(entity_direction+S)%DIRECTIONS}
              }
              for _,bpos in pairs(bpd) do
                -- debug("checking for belt-behind at "..pos2s(bpos.pos).." dir="..bpos.dir)
                local candidate = find_belt_at(entity.surface, bpos.pos, true)
                if candidate ~= nil and candidate ~= entity_to_ignore then
                  -- inputs don't cause T junctions when pointed at transport belts
                  if not (
                    ((candidate.type == "underground-belt" or (candidate.type == "entity-ghost" and candidate.ghost_type == "underground-belt")) and candidate.belt_to_ground_type == "input") or
                    ((candidate.type == "linked-belt"      or (candidate.type == "entity-ghost" and candidate.ghost_type == "linked-belt"     )) and candidate.linked_belt_type    == "input")
                  ) then
                    -- debug("candidate "..candidate.type.." ".."dir="..candidate.direction)
                    if candidate.direction == bpos.dir then
                      -- debug("yep")
                      belt_behind_target = true
                    end
                    break
                  end
                end
                if belt_behind_target then break end
              end
              -- a target with nothing feeding it from behind curves to meet this belt,
              -- rather than being side loaded, and a belt that curves is not a dead end
              turn = not belt_behind_target
            end
            if not turn then
              result(check.lines)
            end
          end
        end
      else
        result(check.lines)
      end
    end
    -- splitters can't be just half-terminal
    if entity_type=="splitter" and #result_lines>0 then return {5,6,7,8} end
    return result_lines
  end
  return {}
end

---Forget a terminal belt.
---
---Keyed by surface as well as position: every planet and every space platform has its own
---tile at 0,0, and a belt on one of them is nothing to do with the belt on another.
---@param surface_index uint
---@param x number
---@param y number
local function cleartermbelt(surface_index,x,y)
  -- debug("clearing "..x..","..y)
  local belts = storage.terminal_belts[surface_index]
  if belts and belts[y] and belts[y][x] then
    if belts[y][x].indicator then
      -- debug("and your little dog, too")
      belts[y][x].indicator.destroy()
    end
    belts[y][x] = nil
    if next(belts[y]) == nil then
      belts[y] = nil
      if next(belts) == nil then
        storage.terminal_belts[surface_index] = nil
      end
    end
  end
end

---@alias LineCaps (integer?)[]
---@type { [string]: LineCaps }
local line_caps = {curve_right={5,2},curve_left={2,5},straight={4,4},underground={2,2,4,4},linked={2,2},splitter={nil,nil,nil,nil,2,2,2,2}}

---@param event EventData.on_tick
local function onTick(event)
  if event.tick%polling_cycles == polling_remainder then

    for surface_index,belts in pairs(storage.terminal_belts) do
    for y,row in pairs(belts) do
      for x,terminal_belt in pairs(row) do
        -- -- debug(x..','..y)
        if not terminal_belt.entity or not terminal_belt.entity.valid then
          cleartermbelt(surface_index,x,y)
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
                -- figure out where the overflow spot is
                local x,y = pos.x,pos.y
                local dir = entity.direction
                local dx,dy = 0,0
                if (entity.type=="underground-belt" and entity.belt_to_ground_type=="input") or
                  ( entity.type=="linked-belt"      and entity.linked_belt_type   =="input")
                  then
                  -- spill beside the input
                  dy = dy + 0.25
                  if (line%2)==0 then
                    dx = dx + 0.65
                  else
                    dx = dx - 0.65
                  end
                else
                  -- spill past the end of the belt
                  dy = dy - 1.05
                  if entity.type=="splitter" then
                    if line==5 or line==6 then dx = dx-0.5 else dx = dx+0.5 end
                  end
                  if (line%2)==0 then dx = dx + 0.23 else dx = dx - 0.23 end
                end
                -- rotate the coordinate deltas
                local rotated = rotate_pos({dx,dy},dir)
                local rpx,rpy = rotated.pos[1], rotated.pos[2]
                local spill_pos = {x + rpx, y + rpy}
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
                        local away = rotate_pos({0,-1},dir)
                        platform.eject_item(itemstack, spill_pos,
                          {away.pos[1], away.pos[2]})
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
    end -- for each surface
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
    local pos = entity.position
    t = terminal_belt_lines{entity=entity,entity_to_ignore=entity_to_ignore}
    if #t>0 then
      local surface_index = entity.surface.index
      if not storage.terminal_belts[surface_index] then storage.terminal_belts[surface_index] = {} end
      local belts = storage.terminal_belts[surface_index]
      if not belts[pos.y] then belts[pos.y] = {} end
      if not belts[pos.y][pos.x] then
        belts[pos.y][pos.x] = {
          entity = entity,
          lines = t,
          indicator = create_indicator(entity),
        }
      else
        belts[pos.y][pos.x].entity = entity
        belts[pos.y][pos.x].lines = t
        if not belts[pos.y][pos.x].indicator then
          belts[pos.y][pos.x].indicator = create_indicator(entity)
        end
      end
      -- debug(pos2s(pos)..' terminal '..entity.type..' '..lines2s(belts[pos.y][pos.x].lines))
    else
      cleartermbelt(entity.surface.index,pos.x,pos.y)
      -- debug(pos2s(pos)..' non-terminal '..entity.type)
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
  if removal then cleartermbelt(entity.surface.index,entity.position.x,entity.position.y) end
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
    for surface_index,belts in pairs(storage.terminal_belts) do
      for y,row in pairs(belts) do
        for x,_ in pairs(row) do
          cleartermbelt(surface_index,x,y)
        end
      end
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
      for _,belts in pairs(storage.terminal_belts) do
        for _,row in pairs(belts) do
          for _,belt in pairs(row) do
            if (belt.indicator and not belt.indicator.valid) or not belt.indicator then
              belt.indicator = create_indicator(belt.entity)
            end
          end
        end
      end
    else
      -- remove existing indicators
      for _,belts in pairs(storage.terminal_belts) do
        for _,row in pairs(belts) do
          for _,belt in pairs(row) do
            if belt.indicator and belt.indicator.valid then belt.indicator.destroy() end
            belt.indicator = nil
          end
        end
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
