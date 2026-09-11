--- Vanilla loaders, turned back on.
---
--- The game ships loaders as complete, working entities and then hides them: the recipes
--- exist but are disabled and hidden, and so are the items. Everything below unhides what
--- is already there. Nothing here is a new prototype pretending to be a loader, which
--- matters, because a loader made out of an inserter does not behave like one to a mod
--- that is looking at transport lines.
---
--- loader-1x1 is the exception: the entity exists but has never had an item or a recipe,
--- so it gets one, built from the ordinary loader.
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

local small = data.raw["loader-1x1"] and data.raw["loader-1x1"]["loader-1x1"]
if small and not data.raw.item["loader-1x1"] then
  small.hidden = false
  small.minable = { mining_time = 0.1, result = "loader-1x1" }
  data:extend({
    {
      type = "item",
      name = "loader-1x1",
      icon = small.icon,
      subgroup = "belt",
      order = "d[loader]-z[loader-1x1]",
      place_result = "loader-1x1",
      stack_size = 50,
    },
    {
      type = "recipe",
      name = "loader-1x1",
      enabled = true,
      energy_required = 1,
      ingredients = { { type = "item", name = "loader", amount = 1 } },
      results = { { type = "item", name = "loader-1x1", amount = 1 } },
    },
  })
end

--- An inserter that needs no power.
---
--- A test world has no electricity in it, and a burner inserter has to be fuelled and then
--- spends its time thinking about fuel rather than about items. This is an ordinary fast
--- inserter with a void energy source, which takes its power from nowhere and works from
--- the moment it is put down.
local powered = table.deepcopy(data.raw.inserter["fast-inserter"])
powered.name = "bo-test-inserter"
powered.energy_source = { type = "void" }
powered.minable = nil
-- and with nothing to mine it cannot be upgraded into anything either
powered.next_upgrade = nil
powered.fast_replaceable_group = nil
powered.hidden = true
data:extend({ powered })
