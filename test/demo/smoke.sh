#!/usr/bin/env bash
# A headless check that every bay of the showroom is doing something.
#
#   test/demo/smoke.sh
#
# Builds the showroom, runs it for 900 ticks and prints what each bay has managed to put on
# the ground and what is riding its belts. It asserts nothing: the figures are there to be
# read, and test/demo/README.md says what each one should look like. Worth running before
# spending a session in there, since a bay that has quietly stopped feeding itself looks
# exactly like a bay the mod is ignoring.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

factorio="${BO_FACTORIO:-/home/sparr/Games/Steam/steamapps/common/Factorio/bin/x64/factorio}"
data="${BO_DEMO_SMOKE_DATA:-$HOME/.cache/bo-demo-smoke}"

[[ -x "$factorio" ]] || { echo "no factorio binary at $factorio" >&2; exit 2; }

mkdir -p "$data/mods" "$data/script-output"
cat > "$data/config.ini" <<INI
[path]
read-data=$(dirname "$(dirname "$(dirname "$factorio")")")/data
write-data=$data
[other]
check-updates=false
INI

# Including the settings file, so a run shows what the mod ships with rather than what
# some earlier run left behind. Factorio keeps it in the mods directory and merges it
# forward, so a default changed in settings.lua is invisible here until it is deleted --
# which is how a stale copy went on reporting the showroom gathering overflow into heaps
# for a whole session after the shipped default stopped doing that.
rm -rf "$data/mods/belt-overflow" "$data/mods/bo-demo" "$data/mods/mod-settings.dat"
ln -sfn "$root" "$data/mods/belt-overflow"
cp -r "$root/test/demo/bo-demo" "$data/mods/bo-demo"
# Its presence is what turns the reporting tick handler on; an ordinary session has no
# such file and no such handler.
echo 'return true' > "$data/mods/bo-demo/smoke.lua"

expansion=false
[[ "${BO_SPACE_AGE:-0}" == "1" ]] && expansion=true
cat > "$data/mods/mod-list.json" <<JSON
{"mods":[
{"name":"base","enabled":true},
{"name":"elevated-rails","enabled":$expansion},
{"name":"quality","enabled":$expansion},
{"name":"recycler","enabled":$expansion},
{"name":"space-age","enabled":$expansion},
{"name":"belt-overflow","enabled":true},
{"name":"bo-demo","enabled":true}
]}
JSON

rm -f "$data/made.zip"
nice -n 19 "$factorio" --create "$data/made.zip" --mod-directory "$data/mods" \
    -c "$data/config.ini" > "$data/create.log" 2>&1
[[ -s "$data/made.zip" ]] || { echo "no save made; see $data/create.log" >&2; exit 1; }

missing=$(grep -c 'could not place' "$data/create.log" || true)
if [[ "$missing" -gt 0 ]]; then
    echo "$missing things could not be placed -- a bay has outgrown its own geometry:" >&2
    grep 'could not place' "$data/create.log" >&2
fi

nice -n 19 "$factorio" --benchmark "$data/made.zip" --benchmark-ticks 950 \
    --mod-directory "$data/mods" -c "$data/config.ini" 2>&1 |
    grep 'bo-demo|' | sed 's/.*bo-demo| //'
