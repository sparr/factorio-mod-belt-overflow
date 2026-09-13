data:extend(
  {
    {
      -- How far an overflowing item may be carried to find somewhere it will fit. Zero is
      -- no limit, which is what a factory wants: an item that cannot be put down beside
      -- the belt should keep looking rather than jam the belt behind it.
      type = "int-setting",
      name = "belt_overflow_spill_reach",
      setting_type = "runtime-global",
      default_value = 0,
      minimum_value = 0,
      maximum_value = 64
    },
    {
      type = "bool-setting",
      name = "belt_overflow_draw_indicators",
      setting_type = "runtime-global",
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
