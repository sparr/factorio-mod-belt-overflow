#!/usr/bin/env bash
# spill_item_stack never returns when nothing anywhere will take the item and no max_radius
# is given.
#
#   test/probe/freeze.sh
#
# Runs the console commands in bo-freeze/commands.lua verbatim, one per tick, and
# reports which of them came back. The last is expected not to, so this script kills the game
# after a while and calls that the expected result: a run where every command returns is the
# interesting one, and means the engine has been fixed.
#
# Two scenarios, both of which hang. `vanilla` drowns every generated chunk of a surface of
# its own and needs no expansion; `platform` takes the floor off a space platform, which is
# how this was found. Named on the command line, or both if neither is.
#
#   test/probe/freeze.sh              # both
#   test/probe/freeze.sh vanilla      # just the one
#
# Nothing of this mod is involved. The probe carries its own control script and
# belt-overflow is left switched off, so what the transcript shows is the engine.
#
# BO_FACTORIO      the game binary, if it is not where Steam puts it here
# BO_FREEZE_DATA   the throwaway data directory the run happens in
# BO_FREEZE_WAIT   how long to give the hanging command before calling it hung
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

factorio="${BO_FACTORIO:-/home/sparr/Games/Steam/steamapps/common/Factorio/bin/x64/factorio}"
data="${BO_FREEZE_DATA:-$HOME/.cache/bo-freeze}"
wait_for="${BO_FREEZE_WAIT:-45}"

[[ -x "$factorio" ]] || { echo "no factorio binary at $factorio" >&2; exit 2; }

mkdir -p "$data/mods" "$data/script-output"
rm -rf "$data/mods/bo-freeze"
cp -r "$root/test/probe/bo-freeze" "$data/mods/bo-freeze"

cat > "$data/config.ini" <<INI
[path]
read-data=$(dirname "$(dirname "$(dirname "$factorio")")")/data
write-data=$data
[other]
check-updates=false
INI

# Space Age, because the repro wants a space platform: a platform is the one surface in the
# game that can be made to have nowhere at all that will hold an item.
cat > "$data/mods/mod-list.json" <<'JSON'
{"mods":[
{"name":"base","enabled":true},
{"name":"elevated-rails","enabled":true},
{"name":"quality","enabled":true},
{"name":"recycler","enabled":true},
{"name":"space-age","enabled":true},
{"name":"bo-freeze","enabled":true}
]}
JSON

scenarios=("$@")
[[ ${#scenarios[@]} -gt 0 ]] || scenarios=(vanilla platform)
# The hanging run has to be killed, and Factorio holds an exclusive lock on its data
# directory until it is really gone -- which is a moment after timeout has given up on it.
# Starting the next scenario before then fails with "is another instance already running".
wait_for_the_lock() {
    for _ in $(seq 1 30); do
        flock -n "$data/.lock" true 2>/dev/null && return 0
        sleep 1
    done
    echo "the last run is still holding $data/.lock" >&2
    return 1
}

for scenario in "${scenarios[@]}"; do
    wait_for_the_lock
    printf 'return "%s"\n' "$scenario" > "$data/mods/bo-freeze/scenario.lua"
    rm -f "$data/script-output/bo-freeze.txt" "$data/made.zip"
    nice -n 19 "$factorio" --create "$data/made.zip" --mod-directory "$data/mods" \
        -c "$data/config.ini" > "$data/create.log" 2>&1 || true
    [[ -s "$data/made.zip" ]] || { echo "no save made; see $data/create.log" >&2; exit 1; }

    timeout -k 5 "$wait_for" nice -n 19 "$factorio" --benchmark "$data/made.zip" \
        --benchmark-ticks 60 --mod-directory "$data/mods" -c "$data/config.ini" \
        > "$data/run.log" 2>&1 || true

    transcript="$data/script-output/bo-freeze.txt"
    [[ -s "$transcript" ]] || { echo "the run wrote nothing; see $data/run.log" >&2; exit 1; }
    echo "===== $scenario ====="
    cat "$transcript"
    returned=$(grep -c '^AFTER' "$transcript" || true)
    total=$(grep -c '^BEFORE' "$transcript" || true)
    if [[ "$returned" -eq "$total" && "$total" -gt 0 ]]; then
        echo "every command returned: the engine no longer hangs here. Check the version"
        echo "and the SPILL_CEILING workaround in control.lua can go."
    else
        echo "$returned of $total commands returned, and the game was killed after ${wait_for}s."
        echo "That is the bug: the last command never comes back."
    fi
    echo
done
