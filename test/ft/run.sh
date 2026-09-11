#!/usr/bin/env bash
# Integration tier: build belts in a real game and see what falls off them.
#
#   test/ft/run.sh                       # headless, no display, whole suite
#   test/ft/run.sh -v                    # with the game's own log lines
#   test/ft/run.sh "splitter"            # only tests matching a Lua pattern
#   test/ft/run.sh -g --no-auto-start    # open a window and pick tests by hand
#
# BO_FACTORIO   the game binary, if it is not where Steam puts it here
# BO_FT_DATA    the throwaway data directory the run happens in
# BO_SPACE_AGE  set to 1 to run with Space Age on, which the space platform tests need
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

factorio="${BO_FACTORIO:-/home/sparr/Games/Steam/steamapps/common/Factorio/bin/x64/factorio}"
# Deliberately outside the repo: the CLI symlinks the mod under test into this
# directory's mods folder, and a data directory inside the repo would therefore make the
# repo contain itself.
data="${BO_FT_DATA:-$HOME/.cache/bo-factorio-test}"

if [[ ! -x node_modules/.bin/factorio-test ]]; then
    echo "the test runner is not installed. Run:" >&2
    echo "  npm install" >&2
    exit 2
fi
[[ -x "$factorio" ]] || { echo "no factorio binary at $factorio" >&2; exit 2; }

# A local function used before it was defined reads as a call to a global that is nil.
# Nothing catches it until that line is finally reached, which in a mod can be minutes into
# a run on somebody's factory, so it is worth the second luacheck takes here.
if command -v luacheck >/dev/null 2>&1; then
    luacheck --quiet control.lua settings.lua data.lua prototypes test/ || {
        echo "luacheck is unhappy; fix that before running the suite" >&2
        exit 2
    }
fi

# bo-tests carries no prototypes; it is the gate that keeps the fixtures from registering
# on a player's machine. It is not on the mod portal, so the CLI cannot fetch it: put it
# where the CLI looks and it will leave it alone.
mkdir -p "$data/mods"
ln -sfn "$root/test/ft/bo-tests" "$data/mods/bo-tests"

# The tests that build a space platform cannot run without Space Age, and the rest of the
# suite is happier without it: a vanilla game is the smaller world and the one most players
# are in. Switched on by asking rather than by default, and the platform tests stand aside
# when it is off.
sa_args=()
if [[ "${BO_SPACE_AGE:-0}" == "1" ]]; then
    # --mods takes a list, and a list has to be closed with -- before any test filter
    # bo-tests is named again because --mods replaces the list in factorio-test.json
    # rather than adding to it, and without it nothing registers any tests at all
    sa_args=(--mods bo-tests space-age quality elevated-rails recycler --)
fi

exec node_modules/.bin/factorio-test run \
    --factorio-path "$factorio" \
    --data-directory "$data" \
    --output-file "$data/results.json" \
    ${sa_args[@]+"${sa_args[@]}"} \
    "$@"
