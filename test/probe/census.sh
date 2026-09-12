#!/usr/bin/env bash
# Count the chunks and the belts on a save, which says how long the background reading takes
# to come round on it and how many belts a destruction notice would have to be registered
# for. The numbers quoted in doc/hearing-without-being-told.md came from this.
#
#   test/probe/census.sh ~/saves/mine.zip
#
# Space Age is switched on or off to match whatever the save was made with, the same way
# test/audit/run.sh does it. Anything else the save needs has to be put in
# BO_CENSUS_DATA/mods yourself.
#
# BO_FACTORIO        the game binary, if it is not where Steam puts it here
# BO_CENSUS_DATA     the throwaway data directory the run happens in
# BO_CENSUS_MEMMAX   memory ceiling for the run, since a megabase is not small
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

factorio="${BO_FACTORIO:-/home/sparr/Games/Steam/steamapps/common/Factorio/bin/x64/factorio}"
data="${BO_CENSUS_DATA:-$HOME/.cache/bo-census}"
memmax="${BO_CENSUS_MEMMAX:-24G}"
save="${1:-node_modules/factorio-test-cli/headless-save.zip}"

[[ -x "$factorio" ]] || { echo "no factorio binary at $factorio" >&2; exit 2; }
[[ -f "$save" ]] || { echo "no save at $save" >&2; exit 2; }

mkdir -p "$data/mods" "$data/script-output"
cat > "$data/config.ini" <<INI
[path]
read-data=$(dirname "$(dirname "$(dirname "$factorio")")")/data
write-data=$data
[other]
check-updates=false
INI

rm -rf "$data/mods/bo-count"
cp -r "$root/test/probe/bo-count" "$data/mods/bo-count"

# Which of the mods that ship with the game the save wants, read off the front of
# level-init.dat. The reasoning, and the warning about grep and pipefail, is in
# test/audit/run.sh.
save_mods="$(unzip -p "$save" '*/level-init.dat' 2>/dev/null | head -c 4096 |
    strings -n 4 | sed 's/^[^A-Za-z0-9]*//' || true)"
space_age=no
for mod in space-age quality elevated-rails; do
    if grep -qx "$mod" <<< "$save_mods"; then space_age=yes; fi
done
[[ "$space_age" == yes ]] && echo "this save wants Space Age, so it is switched on"
on() { if [[ "$space_age" == yes ]]; then echo true; else echo false; fi; }

cat > "$data/mods/mod-list.json" <<JSON
{"mods":[
{"name":"base","enabled":true},
{"name":"elevated-rails","enabled":$(on)},
{"name":"quality","enabled":$(on)},
{"name":"space-age","enabled":$(on)},
{"name":"bo-count","enabled":true}
]}
JSON

# --benchmark, which cannot write to the save it loads, so this is safe to point at a save
# somebody cares about.
rm -f "$data/script-output/bo-count.txt"
run=(nice -n 19 "$factorio" --benchmark "$save" --benchmark-ticks 120 \
     --mod-directory "$data/mods" -c "$data/config.ini")
if command -v systemd-run >/dev/null 2>&1; then
    run=(systemd-run --user --scope -q -p "MemoryMax=$memmax" "${run[@]}")
fi
"${run[@]}" > "$data/run.log" 2>&1 || true

if [[ ! -s "$data/script-output/bo-count.txt" ]]; then
    echo "the census wrote nothing. The end of $data/run.log:" >&2
    tail -20 "$data/run.log" >&2
    exit 1
fi
cat "$data/script-output/bo-count.txt"
