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
    }
  }
)
