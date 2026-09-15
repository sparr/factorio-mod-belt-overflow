-- Where does a spill go, and what does a lane do while one is landing on it?
--
-- This mod takes an item off a jammed belt and then asks spill_item_stack to put it
-- somewhere. Taking it off first opens a one-item gap on the belt, a fraction of a tile
-- from where the spill then starts looking, and three separate failures have been traced
-- to the spill choosing that gap and handing the belt its own item straight back. The
-- proposed fix is to place first and take afterwards, on the grounds that a jammed lane
-- is a full lane and a full lane is one a spill cannot land on.
--
-- That reasoning has never been measured. Five rows, one question each:
--
--   A. a full lane with one slot cleared, open ground all round -- does the gap win?
--   B. a full lane with no gap at all -- can a spill get onto it anyway?
--   C. a full lane on an island, with the reach turned down so there is nowhere else at
--      all -- does use_start_position_on_failure force the item onto the full belt?
--   D. a lane holding one stack of two with room to spare -- does a spill join that stack
--      or start its own, and does a joined stack keep its unique_id?
--   E. what tl[n] means after something is inserted ahead of it: the same stack it named
--      before, or whatever now sits at that index. And what remove_item takes, and
--      whether it will span two stacks to make up a count.
--   F. the failure as it was actually reported: a full lane with the ground near it
--      covered, so the gap is the nearest free room but not the only one. Does the gap win?
--   G. the same again with no gap, which is what the fix would leave. Does the item reach
--      the ground further out, or get squashed onto the full belt anyway?
--
-- F and G are the pair the fix rests on: the change is worth making only if F lands on the
-- belt and G does not. A and B are the same pair with open ground, which is the case the
-- failure reports say does not go wrong. C is the corner where there is nowhere at all.
-- D and E decide how the taking has to be written.
--
-- A transcript, not a test. Nothing is asserted; the findings go to doc/correctness-gaps.md.

local OUT = "bo-spill.txt"
local function say(line)
  helpers.write_file(OUT, line .. "\n", true)
  log("bo-spill| " .. line)
end

local X, Y = 100, 100
local E = defines.direction.east
--- a little further than the reach row C is given, so its island is really an island
local LAKE = 4
--- rows are this far apart, so no row's spill can reach another's ground
local GAP = 8

local function lane(e, n) return e.get_transport_line(n or 1) end

---Both lanes of a belt, as a printable pair.
local function both(e)
  return ("lane1=%d lane2=%d"):format(
    lane(e, 1).get_item_count(), lane(e, 2).get_item_count())
end

---Everything on a lane, with the two things a stack can be told apart by.
local function shape(tl)
  local out = {}
  for _, d in ipairs(tl.get_detailed_contents()) do
    out[#out + 1] = ("%s x%d @%.3f #%d"):format(
      d.stack.name, d.stack.count, d.position, d.unique_id)
  end
  if #out == 0 then return "empty" end
  return table.concat(out, " | ")
end

---Where this mod aims a spill: just past the end of the lane, along the belt.
---Every row faces east, so ahead is +x.
local function aim(e, n)
  local at = lane(e, n).get_line_item_position(0)
  return { at.x + 0.55, at.y }
end

---What a spill answered, and where it put what it made.
local function made_says(made)
  if #made == 0 then return "made nothing" end
  local out = {}
  for _, thing in ipairs(made) do
    out[#out + 1] = ("%s x%d at %.2f,%.2f"):format(
      thing.stack.name, thing.stack.count, thing.position.x, thing.position.y)
  end
  return ("made %d: %s"):format(#made, table.concat(out, ", "))
end

script.on_init(function()
  helpers.write_file(OUT, ("bo-spill on %s\n"):format(helpers.game_version))
  local surface = game.surfaces[1]
  surface.request_to_generate_chunks({X, Y + 52}, 6)
  surface.force_generate_chunk_requests()
  for _, thing in pairs(surface.find_entities_filtered{
      area = {{X - 8, Y - 8}, {X + 10, Y + 116}} }) do
    if thing.valid and thing.type ~= "character" then thing.destroy() end
  end

  -- Five lone east-facing belts, each a dead end in its own right, far enough apart that
  -- one row's spill cannot reach the ground another row has covered.
  storage.rows = {}
  for i, key in ipairs({ "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N" }) do
    storage.rows[key] = surface.create_entity{
      name = "transport-belt", position = {X + 0.5, Y + (i - 1) * GAP + 0.5},
      force = "player", direction = E }
  end

  -- Row C stands on one tile of land in the middle of a lake, so that with the reach
  -- turned down there is nowhere on the ground for its overflow to go.
  local water = {}
  for _, cy in ipairs({ Y + 2 * GAP, Y + 13 * GAP }) do
    for dx = -LAKE, LAKE do
      for dy = -LAKE, LAKE do
        if not (dx == 0 and dy == 0) then
          water[#water + 1] = { name = "deepwater", position = {X + dx, cy + dy} }
        end
      end
    end
  end
  surface.set_tiles(water)

  -- Row M's belt is fed from the side by one belt and nothing else, which is what makes
  -- the engine curve it. A corner's two lanes are unequal, so it is the shape that says
  -- whether a linear position can be found by sampling.
  surface.create_entity{ name = "transport-belt",
    position = {X + 0.5, Y + 12 * GAP - 0.5}, force = "player",
    direction = defines.direction.south }
  say("built the dead ends, row C on an island and row M curved")
end)

---Put as much on a lane as it will take this tick. A lane only takes one at its back at a
---time and refuses until that one has moved along, so this fills over ticks the way a
---real line does rather than by forcing anything in.
local function feed(e)
  for n = 1, 2 do
    for _ = 1, 8 do
      if not lane(e, n).insert_at_back{ name = "iron-plate", count = 1 } then break end
    end
  end
end

local function row(key) return storage.rows[key] end

---Fill the ground near a belt the way a gathering dead end fills it, and by the engine's
---own standard of what counts as room: keep spilling onto the ground alone until it will
---take no more. Copper, so that the cover can be told from the iron plate asked about
---afterwards, and allow_belts off, so the filling can never touch the belt itself.
---@return integer how many it took, and 0 if the ground was full to begin with
local function saturate(e, radius)
  local at = aim(e, 1)
  local n = 0
  for _ = 1, 400 do
    local made = e.surface.spill_item_stack{
      position = at, stack = { name = "copper-plate", count = 1 },
      enable_looted = false, allow_belts = false, max_radius = radius,
      use_start_position_on_failure = false }
    if #made == 0 then break end
    n = n + #made
  end
  return n
end

local function experiment_A()
  local e = row("A")
  local tl = lane(e, 1)
  say("A. a full lane with one slot cleared, open ground all round")
  say("   before the gap:  " .. both(e))
  say("   lane 1:          " .. shape(tl))
  local was = tl[2]
  say(("   clearing slot 2: %s x%d"):format(was.name, was.count))
  was.clear()
  say("   with the gap:    " .. both(e))
  say("   lane 1:          " .. shape(tl))
  local made = e.surface.spill_item_stack{
    position = aim(e, 1), stack = { name = "iron-plate", count = 1 },
    enable_looted = false, allow_belts = true }
  say("   spilled:         " .. made_says(made))
  say("   after the spill: " .. both(e))
  say("   lane 1:          " .. shape(tl))
end

local function experiment_B()
  local e = row("B")
  local tl = lane(e, 1)
  say("B. a full lane with no gap in it, open ground all round")
  say("   before:          " .. both(e))
  say("   lane 1:          " .. shape(tl))
  say(("   can_insert_at_back=%s can_insert_at(0)=%s"):format(
    tostring(tl.can_insert_at_back()), tostring(tl.can_insert_at(0))))
  local made = e.surface.spill_item_stack{
    position = aim(e, 1), stack = { name = "iron-plate", count = 1 },
    enable_looted = false, allow_belts = true }
  say("   spilled:         " .. made_says(made))
  say("   after the spill: " .. both(e))
  say("   lane 1:          " .. shape(tl))
end

local function experiment_C()
  local e = row("C")
  local tl = lane(e, 1)
  say("C. a full lane on an island, reach 1.5, so there is nowhere else at all")
  say("   before:          " .. both(e))
  say("   lane 1:          " .. shape(tl))
  local made = e.surface.spill_item_stack{
    position = aim(e, 1), stack = { name = "iron-plate", count = 1 },
    enable_looted = false, allow_belts = true, max_radius = 1.5 }
  say("   spilled:         " .. made_says(made))
  say("   after the spill: " .. both(e))
  say("   lane 1:          " .. shape(tl))
  -- and the same again with the failure fallback switched off, which is the only lever
  -- the call has for "put it nowhere rather than anywhere"
  local strict = e.surface.spill_item_stack{
    position = aim(e, 1), stack = { name = "iron-plate", count = 1 },
    enable_looted = false, allow_belts = true, max_radius = 1.5,
    use_start_position_on_failure = false }
  say("   again, use_start_position_on_failure=false: " .. made_says(strict))
  say("   after that:      " .. both(e))
  say("   lane 1:          " .. shape(tl))
end

local function experiment_D()
  local e = row("D")
  local tl = lane(e, 1)
  tl.clear()
  lane(e, 2).clear()
  -- one stack of two, with room in the stack and room on the lane either side of it
  tl.insert_at_back({ name = "iron-plate", count = 2 }, 4)
  local detailed = tl.get_detailed_contents()
  say("D. a lane holding one stack of two, with room to spare")
  if #detailed == 0 then say("   the lane would not take a stack of two; nothing to ask")
    return end
  say("   before:          " .. shape(tl))
  local at = tl.get_line_item_position(detailed[1].position)
  say(("   the stack sits at %.2f,%.2f; spilling one item there"):format(at.x, at.y))
  local made = e.surface.spill_item_stack{
    position = { at.x, at.y }, stack = { name = "iron-plate", count = 1 },
    enable_looted = false, allow_belts = true }
  say("   spilled:         " .. made_says(made))
  say("   after:           " .. shape(tl))
  say("   (a count of 3 at the same id means a spill joins a belt stack and keeps its id)")
end

local function experiment_E()
  local e = row("E")
  local tl = lane(e, 1)
  say("E. what tl[n] names, and what remove_item takes")
  say(("   line_length=%s total_segment_length=%s"):format(
    tostring(tl.line_length), tostring(tl.total_segment_length)))
  -- the positions a full lane of this belt actually uses, read rather than assumed
  local spots = {}
  for _, d in ipairs(tl.get_detailed_contents()) do spots[#spots + 1] = d.position end
  say(("   a full lane sits at [%s]"):format(table.concat(
    (function() local s = {} for i, p in ipairs(spots) do s[i] = ("%.3f"):format(p) end
      return s end)(), " ")))
  if #spots < 3 then say("   too few spots to ask the rest") return end

  -- two items at the back half, leaving the front of the lane free
  tl.clear()
  tl.insert_at(spots[#spots - 1], { name = "copper-plate", count = 1 })
  tl.insert_at(spots[#spots], { name = "steel-plate", count = 1 })
  say("   set up:          " .. shape(tl))
  local held = tl[2]
  say(("   held = tl[2], which reads %s"):format(held.valid_for_read and held.name or "-"))
  local put = tl.insert_at(spots[1], { name = "iron-plate", count = 1 })
  say(("   inserted an iron plate ahead of both (%s): %s"):format(
    tostring(put), shape(tl)))
  say(("   held now reads %s -- copper-plate means tl[n] is live by index, "
    .. "steel-plate means it was bound to the stack"):format(
    held.valid_for_read and held.name or "not valid_for_read"))
  say(("   tl[2] now reads %s, tl[3] reads %s"):format(
    tl[2].valid_for_read and tl[2].name or "-",
    tl[3] and tl[3].valid_for_read and tl[3].name or "-"))

  -- and what remove_item does with a count that no one stack can satisfy
  tl.clear()
  for i = 2, 4 do
    if spots[i] then tl.insert_at(spots[i], { name = "iron-plate", count = 2 }, 4) end
  end
  say("   stacks of two:   " .. shape(tl))
  local gone = tl.remove_item{ name = "iron-plate", count = 3 }
  say(("   remove_item asked for 3, took %d"):format(gone))
  say("   left:            " .. shape(tl))
end

---The failure as reported, and the fix as proposed: the same belt, the same covered
---ground, the same spill, differing only in whether the mod has opened a slot first.
---@param key string
---@param gap boolean whether to clear a slot before spilling
local function covered(key, gap)
  local e = row(key)
  local tl = lane(e, 1)
  say(("%s. a full lane with the ground within 2 tiles covered, %s"):format(
    key, gap and "and one slot cleared" or "and no gap at all"))
  local laid = saturate(e, 2)
  say(("   covered the ground with %d items; another ground-only spill now makes %d"):format(
    laid, #e.surface.spill_item_stack{
      position = aim(e, 1), stack = { name = "copper-plate", count = 1 },
      enable_looted = false, allow_belts = false, max_radius = 2,
      use_start_position_on_failure = false }))
  say("   before:          " .. both(e))
  if gap then
    tl[2].clear()
    say("   with the gap:    " .. both(e))
  end
  say("   lane 1:          " .. shape(tl))
  -- no max_radius, which is the reach the mod ships with: there is always ground
  -- somewhere, it is merely further away than the gap
  local made = e.surface.spill_item_stack{
    position = aim(e, 1), stack = { name = "iron-plate", count = 1 },
    enable_looted = false, allow_belts = true }
  say("   spilled:         " .. made_says(made))
  say("   after the spill: " .. both(e))
  say("   lane 1:          " .. shape(tl))
  if #made > 0 then
    local at = aim(e, 1)
    say(("   that ground is %.2f tiles from where the spill was aimed"):format(
      math.sqrt((made[1].position.x - at[1]) ^ 2 + (made[1].position.y - at[2]) ^ 2)))
  end
end

---How far will the engine go on squashing a belt that is already full? G put one item onto
---a lane that had no room for it; this asks whether that has a floor or goes on for ever.
local function experiment_H()
  local e = row("H")
  say("H. a full belt with the ground covered: where do twenty spills in a row go?")
  say(("   covered the ground with %d items"):format(saturate(e, 2)))
  say("   before:          " .. both(e))
  for i = 1, 20 do
    local made = e.surface.spill_item_stack{
      position = aim(e, 1), stack = { name = "iron-plate", count = 1 },
      enable_looted = false, allow_belts = true }
    say(("   %2d: %-34s %s"):format(i, made_says(made), both(e)))
  end
  say("   lane 1:          " .. shape(lane(e, 1)))
  say("   lane 2:          " .. shape(lane(e, 2)))
end

---The same covered ground, with belts ruled out. If this reaches ground beyond the covered
---disc then the outward search does go that far, and what stopped it in F and G was the
---belt being preferred to it rather than the search giving up.
local function experiment_I()
  local e = row("I")
  say("I. the same covered ground, with allow_belts off and no reach limit")
  say(("   covered the ground with %d items"):format(saturate(e, 2)))
  say("   before:          " .. both(e))
  local at = aim(e, 1)
  for i = 1, 3 do
    local made = e.surface.spill_item_stack{
      position = at, stack = { name = "iron-plate", count = 1 },
      enable_looted = false, allow_belts = false }
    local how_far = #made > 0 and ("%.2f tiles out"):format(math.sqrt(
      (made[1].position.x - at[1]) ^ 2 + (made[1].position.y - at[2]) ^ 2)) or "-"
    say(("   %2d: %-34s %s  %s"):format(i, made_says(made), both(e), how_far))
  end
end

---The other lever: leave the openings alone and move the search away from them. The ground
---beside the belt is covered out to two tiles, so this aims past that, where the mod would
---aim if it followed the pile outward rather than always aiming at the end of the lane.
local function experiment_J()
  local e = row("J")
  say("J. a full belt with the ground covered, spilling aimed 2.5 tiles further out")
  say(("   covered the ground with %d items"):format(saturate(e, 2)))
  say("   before:          " .. both(e))
  local at = aim(e, 1)
  local out = { at[1] + 2.5, at[2] }
  for i = 1, 3 do
    local made = e.surface.spill_item_stack{
      position = out, stack = { name = "iron-plate", count = 1 },
      enable_looted = false, allow_belts = true }
    say(("   %2d: %-34s %s"):format(i, made_says(made), both(e)))
  end
  say("   lane 1:          " .. shape(lane(e, 1)))
  say("   lane 2:          " .. shape(lane(e, 2)))
end

---Can a belt be asked whether it has room, and will insert_at honour the answer? This is
---what "a belt with room" would have to rest on if the placing were done deliberately
---instead of being left to the spill.
local function experiment_K()
  local e = row("K")
  local tl = lane(e, 1)
  local spots = { 0, 0.25, 0.5, 0.75, 1.0 }
  local function room()
    local out = {}
    for _, p in ipairs(spots) do
      out[#out + 1] = ("%.2f=%s"):format(p, tostring(tl.can_insert_at(p)))
    end
    return table.concat(out, " ")
  end
  say("K. what can_insert_at says, and whether insert_at agrees with it")
  say("   full lane:       " .. shape(tl))
  say("   can_insert_at:   " .. room())
  say(("   insert_at(0.25) on the full lane: %s"):format(
    tostring(tl.insert_at(0.25, { name = "copper-plate", count = 1 }))))
  tl[2].clear()
  say("   one slot cleared:" .. shape(tl))
  say("   can_insert_at:   " .. room())
  say(("   insert_at(0.25) into the gap: %s"):format(
    tostring(tl.insert_at(0.25, { name = "copper-plate", count = 1 }))))
  say("   after:           " .. shape(tl))
  -- and the squashed state a spill can leave behind, which is a lane past its own capacity
  tl.force_insert_at(0.85, { name = "steel-plate", count = 1 })
  say("   force_insert_at a sixth: " .. shape(tl))
  say("   can_insert_at:   " .. room())
  say(("   insert_at(0.25) on the squashed lane: %s"):format(
    tostring(tl.insert_at(0.25, { name = "copper-plate", count = 1 }))))
end

---Is the ground answer reliable? If a ground-only spill can be relied on to land, then an
---empty answer from one means "nowhere at all" and nothing has to be guessed.
local function experiment_L()
  local e = row("L")
  say("L. how far a ground-only spill will go when the ground near it is covered")
  say(("   covered the ground within 5 tiles with %d items"):format(saturate(e, 5)))
  local at = aim(e, 1)
  local empties = 0
  for i = 1, 6 do
    local made = e.surface.spill_item_stack{
      position = at, stack = { name = "iron-plate", count = 1 },
      enable_looted = false, allow_belts = false }
    if #made == 0 then empties = empties + 1 end
    say(("   %2d: %-34s %s"):format(i, made_says(made), #made > 0
      and ("%.2f tiles out"):format(math.sqrt(
        (made[1].position.x - at[1]) ^ 2 + (made[1].position.y - at[2]) ^ 2)) or "-"))
  end
  say(("   empty answers: %d of 6"):format(empties))
end

---A map position has to become a linear one to place anything deliberately, and the engine
---only maps the other way. Sampling would do it if the mapping is monotone along the lane;
---a corner is where it would stop being, its two lanes being unequal.
local function experiment_M()
  local e = row("M")
  say("M. mapping a linear position to the map, on a belt the engine has curved")
  say(("   belt_shape=%s"):format(tostring(e.belt_shape)))
  for n = 1, 2 do
    local tl = lane(e, n)
    local out = {}
    for _, p in ipairs({ 0, 0.25, 0.5, 0.75, 1.0 }) do
      local at = tl.get_line_item_position(p)
      out[#out + 1] = ("%.2f->%.2f,%.2f"):format(p, at.x, at.y)
    end
    say(("   lane %d length=%s: %s"):format(n, tostring(tl.line_length),
      table.concat(out, "  ")))
  end
end

---The one thing left that a ground-only spill has to answer honestly: when there is nowhere
---at all, does it say so, or does use_start_position_on_failure quietly put the item down
---anyway -- possibly on the belt's own tile, where the belt would take it back.
local function experiment_N()
  local e = row("N")
  say("N. a ground-only spill with nowhere at all: does it admit it?")
  say("   before:          " .. both(e))
  for _, fallback in ipairs({ true, false }) do
    local made = e.surface.spill_item_stack{
      position = aim(e, 1), stack = { name = "iron-plate", count = 1 },
      enable_looted = false, allow_belts = false, max_radius = 1.5,
      use_start_position_on_failure = fallback }
    say(("   use_start_position_on_failure=%-5s %-34s %s"):format(
      tostring(fallback), made_says(made), both(e)))
  end
  say("   lane 1:          " .. shape(lane(e, 1)))
  say("   lane 2:          " .. shape(lane(e, 2)))
  say("   loose on the island: " .. tostring(#e.surface.find_entities_filtered{
    area = {{X - 1, e.position.y - 1}, {X + 2, e.position.y + 1}},
    name = "item-on-ground" }))
end

script.on_event(defines.events.on_tick, function(event)
  if game.tick_paused then game.tick_paused = false end
  if not storage.t0 then storage.t0 = event.tick return end
  local age = event.tick - storage.t0
  if storage.rows == nil then return end

  -- Fill A, B, C and E the way a line fills them. D wants an empty lane and is set up
  -- when its turn comes.
  if age <= 90 then
    for _, key in ipairs({ "A", "B", "C", "E", "F", "G", "H", "I", "J", "K", "M", "N" }) do feed(row(key)) end
    return
  end

  if age == 91 then
    for _, key in ipairs({ "A", "B", "C", "E", "F", "G", "H", "I", "J", "K", "M", "N" }) do
      say(("full? %s %s can_insert_at_back=%s"):format(
        key, both(row(key)), tostring(lane(row(key), 1).can_insert_at_back())))
    end
    say("")
    experiment_A() say("")
    experiment_B() say("")
    experiment_C() say("")
    experiment_D() say("")
    experiment_E() say("")
    covered("F", true) say("")
    covered("G", false) say("")
    experiment_H() say("")
    experiment_I() say("")
    experiment_J() say("")
    experiment_K() say("")
    experiment_L() say("")
    experiment_M() say("")
    experiment_N()
    say("DONE")
  end
end)
