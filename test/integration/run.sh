#!/usr/bin/env bash
# Window tier: drive a real client and ask the one thing a headless game cannot answer.
#
#   test/integration/run.sh                   # hidden Xvfb display, software GL
#   BO_DISPLAY=:0 test/integration/run.sh     # your own desktop, to watch
#
# Only ever send synthetic input to the Xvfb display. A key aimed at a window on a desktop
# somebody is using can leave a modifier stuck down system wide, so sending to BO_DISPLAY
# takes a second opt-in.
#
# BO_FACTORIO       the game binary, if it is not where Steam puts it here
# BO_XVFB_DISPLAY   which private display number to make, if 122 is taken
# BO_TIMEOUT        how long to wait on any one marker, in seconds
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
here="$root/test/integration"
env_dir="$here/env"
factorio="${BO_FACTORIO:-/home/sparr/Games/Steam/steamapps/common/Factorio/bin/x64/factorio}"
results="$env_dir/write-data/script-output/bo-gui-results.lua"
sentinel="BO-GUI-COMPLETE"
deadline="${BO_TIMEOUT:-180}"
display_number="${BO_XVFB_DISPLAY:-122}"

# xvfb-run -n attaches to a display that already exists rather than failing, so a hardcoded
# number can silently share somebody else's session. Ask whether a server actually answers
# rather than whether a socket file exists: the socket outlives a server that has exited.
require_free_display() {
    [[ -e "/tmp/.X11-unix/X$1" ]] || return 0
    if DISPLAY=":$1" timeout 3 xdpyinfo >/dev/null 2>&1; then
        echo "==> display :$1 is already in use. Set BO_XVFB_DISPLAY to a free number." >&2
        exit 3
    fi
}

# Without a window manager SDL never gives the window mouse focus, so the game ignores
# pointer motion and clicks entirely; keyboard still works, which makes this look like a
# mouse problem rather than a focus problem. A WM also lets the window fill the screen.
window_manager="$(command -v xfwm4 || command -v openbox || command -v marco || true)"

[[ -x "$factorio" ]] || { echo "no factorio binary at $factorio" >&2; exit 2; }

"$here/setup.sh" >/dev/null
rm -f "$results"
[[ -f "$env_dir/run.out" ]] && mv -f "$env_dir/run.out" "$env_dir/run.previous.out"
: > "$env_dir/run.out"

# SteamAppId stops the binary relaunching itself through Steam, which detaches it from our
# display and pops a confirmation dialog on the desktop.
args=(--config "$env_dir/config.ini" --mod-directory "$env_dir/mods"
      --load-scenario bo-gui/bo-gui)

if [[ -n "${BO_DISPLAY:-}" ]]; then
    echo "==> launching on display $BO_DISPLAY (hardware GL)"
    env DISPLAY="$BO_DISPLAY" SDL_AUDIODRIVER=dummy SteamAppId=427520 \
        "$factorio" "${args[@]}" >> "$env_dir/run.out" 2>&1 &
else
    require_free_display "$display_number"
    echo "==> launching on private display :$display_number (software GL)"
    xvfb-run -n "$display_number" -s "-screen 0 1280x800x24" \
        env LIBGL_ALWAYS_SOFTWARE=1 SDL_AUDIODRIVER=dummy SteamAppId=427520 \
            BO_WM="$window_manager" \
        bash -c 'if [[ -n "${BO_WM:-}" ]]; then "$BO_WM" >/dev/null 2>&1 & sleep 1; fi
                 exec "$@"' _ "$factorio" "${args[@]}" >> "$env_dir/run.out" 2>&1 &
fi
launcher=$!

# Kill only the game this run started: it must be named factorio, carry our config path,
# and descend from our launcher, so a session somebody is playing can never match. From a
# trap, because a run cut short otherwise leaves a process holding the write-data lock and
# the next run cannot start at all.
descends_from_launcher() {
    local pid="$1" guard=0
    while [[ -n "$pid" && "$pid" != "1" && "$pid" != "0" ]]; do
        [[ "$pid" == "$launcher" ]] && return 0
        (( ++guard > 64 )) && return 1
        pid="$(awk '{print $4}' "/proc/$pid/stat" 2>/dev/null || true)"
    done
    return 1
}

stop_game() {
    for pid in $(pgrep -f -- "--config $env_dir/config.ini" 2>/dev/null || true); do
        [[ "$(cat "/proc/$pid/comm" 2>/dev/null || true)" == "factorio" ]] || continue
        descends_from_launcher "$pid" || continue
        [[ "$pid" == "$$" ]] && continue
        kill -TERM "$pid" 2>/dev/null || true
    done
}
trap stop_game EXIT INT TERM

# Block on a marker rather than polling, so a fast run finishes fast. Each call resumes
# after the previous match, so a second marker of the same shape is not answered by
# rereading the first. The result comes back in a global rather than through $(...), which
# would run this in a subshell and throw the new offset away.
watch_offset=1
WAIT_MATCH=""
wait_for() {
    local hit
    hit="$(timeout "$deadline" grep -n -m1 -E "$1" \
        < <(tail -n "+$watch_offset" -F "$env_dir/run.out") || true)"
    if [[ -z "$hit" ]]; then WAIT_MATCH=""; return 1; fi
    watch_offset=$(( watch_offset + ${hit%%:*} ))
    WAIT_MATCH="${hit#*:}"
    return 0
}

target_display() {
    if [[ -n "${BO_DISPLAY:-}" ]]; then
        if [[ -z "${BO_ALLOW_INPUT_ON_DISPLAY:-}" ]]; then
            echo "==> refusing to send input to $BO_DISPLAY;" \
                 "set BO_ALLOW_INPUT_ON_DISPLAY=1 to override" >&2
            return 1
        fi
        echo "$BO_DISPLAY"
    else
        echo ":$display_number"
    fi
}

# xdotool's key and button events are XTEST, which follow the X input focus rather than a
# window id, so --window would use XSendEvent and SDL ignores it. Focus has to be set
# explicitly, and the pointer parked inside the window, because under PointerRoot focus the
# server delivers events to whatever is under the cursor.
aim_at_window() {
    local target="$1" window
    window="$(DISPLAY="$target" xdotool search --name "Factorio" 2>/dev/null | tail -1 || true)"
    [[ -n "$window" ]] || { echo "==> no Factorio window on $target" >&2; return 1; }
    DISPLAY="$target" xdotool windowmap "$window" 2>/dev/null || true
    DISPLAY="$target" xdotool windowraise "$window" 2>/dev/null || true
    DISPLAY="$target" xdotool windowactivate "$window" 2>/dev/null \
        || DISPLAY="$target" xdotool windowfocus "$window" 2>/dev/null || true
    echo "$window"
}

send_keys() {
    local keys="$1" target window
    target="$(target_display)" || return 1
    window="$(aim_at_window "$target")" || return 1
    DISPLAY="$target" xdotool mousemove --window "$window" 640 400 2>/dev/null || true
    DISPLAY="$target" xdotool key --clearmodifiers --delay 120 "$keys"
    echo "==> sent $keys"
}

# The belt is one tile south of the player, and the camera is centred on the player, so the
# belt sits just below the middle of the window. Pixels to the tile is the zoom, which is
# 32 at the default the game starts at.
open_the_belt() {
    local target window
    target="$(target_display)" || return 1
    window="$(aim_at_window "$target")" || return 1
    DISPLAY="$target" xdotool mousemove --window "$window" 640 432 2>/dev/null || true
    sleep 0.3
    DISPLAY="$target" xdotool key --clearmodifiers --delay 120 e
    echo "==> moved the pointer onto the belt and pressed e"
}

for _ in $(seq 1 8); do
    if ! wait_for "BO-GUI-AWAIT-[A-Z]+|$sentinel|Error .*control\\.lua"; then break; fi
    case "$WAIT_MATCH" in
        *BO-GUI-AWAIT-OPEN*)  open_the_belt || true ;;
        *BO-GUI-AWAIT-CLOSE*) send_keys "Escape" || true ;;
        *) break ;;
    esac
done

if [[ -s "$results" ]]; then
    echo
    sed -n 's/.*name = "\(.*\)", ok = \(.*\), detail = "\(.*\)".*/\2  \1  \3/p' "$results"
    if grep -q "passed = true" "$results"; then
        echo "==> the window test passed"
    else
        echo "==> the window test failed" >&2
        exit 1
    fi
else
    echo "==> the scenario wrote nothing. The end of $env_dir/run.out:" >&2
    tail -25 "$env_dir/run.out" >&2
    exit 1
fi
