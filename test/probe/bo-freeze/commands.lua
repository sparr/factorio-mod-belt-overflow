-- The console commands of the repro, verbatim, as strings. The mod runs them with load(),
-- so what is verified is the text that gets handed over rather than something close to it.
--
-- Two ways to the same place. `vanilla` needs no expansion and does not touch the player's
-- own surface; `platform` is how this was found, and is shorter to read.
return {
  vanilla = {
[[local s = game.create_surface("drowned") s.request_to_generate_chunks({0,0}, 2) s.force_generate_chunk_requests() for c in s.get_chunks() do local t = {} for x = c.area.left_top.x, c.area.right_bottom.x-1 do for y = c.area.left_top.y, c.area.right_bottom.y-1 do t[#t+1] = {name="deepwater", position={x,y}} end end s.set_tiles(t) end game.print("surface "..s.name..", dry land left: "..#s.find_tiles_filtered{area={{-512,-512},{512,512}}, collision_mask="player", invert=true})]],

[[game.print("bounded call returned, made "..#game.surfaces["drowned"].spill_item_stack{position={0.5,0.5}, stack={name="iron-plate", count=1}, max_radius=8})]],

[[game.print("unbounded call returned, made "..#game.surfaces["drowned"].spill_item_stack{position={0.5,0.5}, stack={name="iron-plate", count=1}})]],
  },
  platform = {
[[local f = game.forces.player f.unlock_space_platforms() local p = f.create_space_platform{name="freeze", planet="nauvis", starter_pack="space-platform-starter-pack"} p.apply_starter_pack() local s = p.surface local void = {} for x = -48, 48 do for y = -48, 48 do void[#void+1] = {name="empty-space", position={x,y}} end end s.set_tiles(void) game.print("platform surface "..s.name..", foundation tiles left: "..#s.find_tiles_filtered{area={{-48,-48},{48,48}}, name="space-platform-foundation"})]],

[[local s for _, p in pairs(game.forces.player.get_space_platforms("nauvis")) do if p.name == "freeze" then s = p.surface end end game.print("bounded call returned, made "..#s.spill_item_stack{position={0.5,0.5}, stack={name="iron-plate", count=1}, max_radius=8})]],

[[local s for _, p in pairs(game.forces.player.get_space_platforms("nauvis")) do if p.name == "freeze" then s = p.surface end end game.print("unbounded call returned, made "..#s.spill_item_stack{position={0.5,0.5}, stack={name="iron-plate", count=1}})]],
  },
}
