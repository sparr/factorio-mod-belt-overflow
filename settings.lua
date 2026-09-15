data:extend(
  {
    {
      -- How far an overflowing item may be carried to find somewhere it will fit. Zero
      -- leaves it to the mod, which looks thirty-two tiles: far enough that a factory
      -- never notices a limit -- nine hundred spills into open ground reached seven tiles
      -- and a belt with its surroundings covered reached three and a half -- and near
      -- enough that a belt with nowhere at all to put anything gives up rather than
      -- searching a whole surface for ground that is not there.
      type = "int-setting",
      name = "belt_overflow_spill_reach",
      setting_type = "runtime-global",
      default_value = 0,
      minimum_value = 0,
      maximum_value = 64
    },
    {
      -- Whether to draw a mark over every belt this mod is watching.
      --
      -- Per player rather than per map, which it could not have been while the mark was an
      -- entity: an entity stands in the world for everybody. A mark is a rendering now, and
      -- a rendering can be shown to some players and not others, so one player may study
      -- what the mod thinks while the rest of the server plays on undisturbed.
      type = "bool-setting",
      name = "belt_overflow_draw_indicators",
      setting_type = "runtime-per-user",
      default_value = false
    },
    {
      -- Whether what comes off a belt gathers into one pile of a full stack, or lies on
      -- the ground an item at a time the way anything else dropped there does.
      --
      -- Lying about is the default, because it is what the game does with everything else
      -- dropped on the ground and it is what the mod is for: a heap is one thing on one
      -- spot, so it covers a hundredth of the ground the same items would have covered and
      -- reaches a belt beside it only while it is touching one. Gathering is there for a
      -- factory that overflows in earnest, where the item entities run to thousands a
      -- minute and they are all in the same place anyway.
      type = "bool-setting",
      name = "belt_overflow_spill_stacks",
      setting_type = "runtime-global",
      default_value = false
    }
  }
)
