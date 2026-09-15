--- Vanilla loaders, turned back on, and an inserter that needs no power.
---
--- The same two things test/ft/bo-tests does and for the same reasons: the game ships
--- loaders complete and then hides them, and a demonstration world has no electricity in
--- it. The inserter is named differently so that the two mods can be loaded together
--- without one prototype quarrelling with the other.
for _, name in pairs({ "loader", "fast-loader", "express-loader", "turbo-loader" }) do
  local recipe = data.raw.recipe[name]
  if recipe then
    recipe.enabled = true
    recipe.hidden = false
  end
  local item = data.raw.item[name]
  if item then item.hidden = false end
  for _, kind in pairs({ "loader", "loader-1x1" }) do
    local entity = data.raw[kind] and data.raw[kind][name]
    if entity then entity.hidden = false end
  end
end

local powered = table.deepcopy(data.raw.inserter["fast-inserter"])
powered.name = "bo-demo-inserter"
powered.energy_source = { type = "void" }
powered.minable = nil
powered.next_upgrade = nil
powered.fast_replaceable_group = nil
powered.hidden = true
data:extend({ powered })
