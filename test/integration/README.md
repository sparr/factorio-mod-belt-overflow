# Driving a real client

One question lives here, because it is the only one about this mod that a game with no
client can neither ask nor answer.

Nothing in the game reports a wire being connected or a circuit condition being set. What
the mod listens for instead is the moment a player closes the window they set the condition
in, and it then looks again at whatever feeds that belt. Two things were taken on trust:
that closing a belt's window raises `on_gui_closed` at all, and that the event names the
belt. Headless, `player.opened = belt` sets nothing, because there is no GUI to open; and
`on_gui_closed` is one of the events a script is not allowed to raise, so the headless suite
cannot reach it from the other end either.

```
test/integration/run.sh                  # hidden Xvfb display, software GL
BO_DISPLAY=:0 test/integration/run.sh    # your own desktop, to watch
```

The scenario builds a line of belts, wires one of them to a combinator that never satisfies
its condition, opens that belt's window, and prints a marker. The shell answers the marker
with a real Escape through xdotool. What comes back:

- `player.opened` does take with a client attached, so the headless limitation is the
  missing GUI and nothing else
- closing the window raises `on_gui_closed`
- the event names an entity, that entity is the belt, and `gui_type` is
  `defines.gui_type.entity`

Only ever send synthetic input to the Xvfb display. A key aimed at a window on a desktop
somebody is using can leave a modifier stuck down system wide, which is why `BO_DISPLAY`
needs `BO_ALLOW_INPUT_ON_DISPLAY=1` as well before anything is sent to it.
