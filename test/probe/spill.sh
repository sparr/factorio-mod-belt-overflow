#!/usr/bin/env bash
# Where does a spill go when the belt it came off has a gap in it?
#
#   test/probe/spill.sh
#
# The mod takes an item off a jammed belt and then looks for somewhere to put it, so the
# gap it has just made is the nearest free room in the world at the moment the spill
# searches. This asks the engine what it does with that gap, whether a lane with no gap can
# be spilled onto at all, and what tl[n] and remove_item mean afterwards. What the answers
# decide is written up beside them in doc/correctness-gaps.md.
#
# Writes a transcript rather than a pass or a fail. Run it again when a new version of the
# game appears and see whether it still says the same thing.
#
# BO_FACTORIO     the game binary, if it is not where Steam puts it here
# BO_SPILL_DATA   the throwaway data directory the run happens in
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

factorio="${BO_FACTORIO:-/home/sparr/Games/Steam/steamapps/common/Factorio/bin/x64/factorio}"
data="${BO_SPILL_DATA:-$HOME/.cache/bo-spill}"

[[ -x "$factorio" ]] || { echo "no factorio binary at $factorio" >&2; exit 2; }

mkdir -p "$data/mods" "$data/script-output"
rm -rf "$data/mods/bo-spill"
cp -r "$root/test/probe/bo-spill" "$data/mods/bo-spill"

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
{"name":"elevated-rails","enabled":false},
{"name":"quality","enabled":false},
{"name":"recycler","enabled":false},
{"name":"space-age","enabled":false},
{"name":"bo-spill","enabled":true}
]}
JSON

rm -f "$data/script-output/bo-spill.txt"

# --create runs on_init, which builds the belts and digs row C's lake, and writes the save
# with them standing in it. The experiments want a lane that has filled the way a real one
# does, so they happen over ticks in the run that follows.
save="$data/made.zip"
rm -f "$save"
nice -n 19 "$factorio" --create "$save" --mod-directory "$data/mods" \
    -c "$data/config.ini" > "$data/create.log" 2>&1 || true
if [[ ! -s "$data/script-output/bo-spill.txt" ]]; then
    echo "the create session wrote nothing. The end of $data/create.log:" >&2
    tail -20 "$data/create.log" >&2
    exit 1
fi

nice -n 19 "$factorio" --benchmark "$save" --benchmark-ticks 150 \
    --mod-directory "$data/mods" -c "$data/config.ini" > "$data/run.log" 2>&1 || true

if ! grep -q DONE "$data/script-output/bo-spill.txt" 2>/dev/null; then
    echo "the run did not finish. The end of $data/run.log:" >&2
    tail -20 "$data/run.log" >&2
    exit 1
fi
cat "$data/script-output/bo-spill.txt"
