-- The mark drawn over a belt that might overflow.
--
-- Sprites rather than entities. Nothing about a mark wants to be an entity: it is not in
-- the way, nothing may walk into it or take it apart, and it has no business turning up in
-- another mod's search of the map. What made it one was that this mod predates being able
-- to draw anything without one.
--
-- There were three of these, because a splitter lies across the way it faces and an entity
-- cannot be turned. A drawing can, so the wide one is used on its side for a splitter
-- facing east or west and the tall one is gone.
data:extend(
    {
        {
            type = "sprite",
            name = "belt-overflow-indicator",
            filename = "__belt-overflow__/graphics/indicator.png",
            width = 32,
            height = 32,
        },
        {
            type = "sprite",
            name = "belt-overflow-indicator-wide",
            filename = "__belt-overflow__/graphics/indicator-wide.png",
            width = 64,
            height = 32,
        },
    } --[=[@as data.SpritePrototype[]]=]
)
