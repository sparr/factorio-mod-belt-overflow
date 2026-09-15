#!/usr/bin/env bash
# Which water can an item lie on?
#
#   test/probe/water.sh
#
# The mod destroys an overflow that lands against water. It asks the tile whether it
# collides with the water layer, and a great deal more than a lake answers yes: Gleba
# wetlands, Fulgora oil oceans, Vulcanus lava, Aquilo ammoniacal ocean, and even Nauvis
# shallow water and mud. Some of those hold an item perfectly well. This asks the engine
# which ones, two ways, rather than reading it off the prototype definitions.
#
# Needs Space Age for most of the interesting tiles.
#
# Writes a transcript rather than a pass or a fail. Run it again when a new version of the
# game appears and see whether it still says the same thing.
#
# BO_FACTORIO     the game binary, if it is not where Steam puts it here
# BO_WATER_DATA   the throwaway data directory the run happens in
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

factorio="${BO_FACTORIO:-/home/sparr/Games/Steam/steamapps/common/Factorio/bin/x64/factorio}"
data="${BO_WATER_DATA:-$HOME/.cache/bo-water}"

[[ -x "$factorio" ]] || { echo "no factorio binary at $factorio" >&2; exit 2; }

mkdir -p "$data/mods" "$data/script-output"
rm -rf "$data/mods/bo-water"
cp -r "$root/test/probe/bo-water" "$data/mods/bo-water"

cat > "$data/config.ini" <<INI
[path]
read-data=$(dirname "$(dirname "$(dirname "$factorio")")")/data
write-data=$data
[other]
check-updates=false
INI

cat > "$data/mods/mod-list.json" <<'JSON'
{"mods":[
{"name":"base","enabled":true},
{"name":"elevated-rails","enabled":true},
{"name":"quality","enabled":true},
{"name":"recycler","enabled":true},
{"name":"space-age","enabled":true},
{"name":"bo-water","enabled":true}
]}
JSON

rm -f "$data/script-output/bo-water.txt"

# Everything happens in on_init: the tiles are laid down, asked, and asked again. No ticks
# are needed, so the save the create session writes is thrown away.
save="$data/made.zip"
rm -f "$save"
nice -n 19 "$factorio" --create "$save" --mod-directory "$data/mods" \
    -c "$data/config.ini" > "$data/create.log" 2>&1 || true
if [[ ! -s "$data/script-output/bo-water.txt" ]]; then
    echo "the create session wrote nothing. The end of $data/create.log:" >&2
    tail -20 "$data/create.log" >&2
    exit 1
fi

if ! grep -q DONE "$data/script-output/bo-water.txt" 2>/dev/null; then
    echo "the run did not finish. The end of $data/create.log:" >&2
    tail -20 "$data/create.log" >&2
    exit 1
fi
cat "$data/script-output/bo-water.txt"
