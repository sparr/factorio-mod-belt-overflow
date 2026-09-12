#!/usr/bin/env bash
# Does a table in storage come back from a save in the same order it went in, and does a
# LuaEntity kept in storage come back valid?
#
#   test/probe/order.sh
#
# Both questions are about a multiplayer client that joins a game in progress. It builds its
# Lua state by deserializing the save while everybody else's was built by running, so
# anything whose effect on the game depends on iteration order can differ between them, and
# that is a desync rather than a visible bug. The answers are written up in the "A player
# joining a game already in progress" section of doc/hearing-without-being-told.md.
#
# This makes a save with the table in it, then loads that save twice and prints the order
# each time. The first block is the client that has been running all along; the two after it
# are clients that have just joined.
#
# It also asks whether a sticker will attach to a belt, which is the last thing in the
# prototype API with a periodic trigger that might have reached one.
#
# BO_FACTORIO      the game binary, if it is not where Steam puts it here
# BO_ORDER_DATA    the throwaway data directory the run happens in
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

factorio="${BO_FACTORIO:-/home/sparr/Games/Steam/steamapps/common/Factorio/bin/x64/factorio}"
data="${BO_ORDER_DATA:-$HOME/.cache/bo-order}"

[[ -x "$factorio" ]] || { echo "no factorio binary at $factorio" >&2; exit 2; }

mkdir -p "$data/mods" "$data/script-output"
rm -rf "$data/mods/bo-order"
cp -r "$root/test/probe/bo-order" "$data/mods/bo-order"

cat > "$data/config.ini" <<INI
[path]
read-data=$(dirname "$(dirname "$(dirname "$factorio")")")/data
write-data=$data
[other]
check-updates=false
INI

cat > "$data/mods/mod-list.json" <<'JSON'
{"mods":[{"name":"base","enabled":true},{"name":"bo-order","enabled":true}]}
JSON

rm -f "$data/script-output/bo-order.txt" "$data/made.zip"

# --create runs on_init and writes the save, which is the only part that needs a fresh map.
echo "=== the session that builds the table ==="
nice -n 19 "$factorio" --create "$data/made.zip" --mod-directory "$data/mods" \
    -c "$data/config.ini" > "$data/create.log" 2>&1 || true
if [[ ! -s "$data/script-output/bo-order.txt" ]]; then
    echo "nothing was written. The end of $data/create.log:" >&2
    tail -20 "$data/create.log" >&2
    exit 1
fi
cat "$data/script-output/bo-order.txt"

# Twice, so that a difference between the two loads is told from a difference between
# building and loading.
echo
echo "=== and sessions that load it back ==="
for run in 1 2; do
    rm -f "$data/script-output/bo-order.txt"
    nice -n 19 "$factorio" --benchmark "$data/made.zip" --benchmark-ticks 10 \
        --mod-directory "$data/mods" -c "$data/config.ini" > "$data/load$run.log" 2>&1 || true
    echo "-- load $run --"
    cat "$data/script-output/bo-order.txt"
done

echo
echo "Compare the AT INIT lines with the ON TICK lines. They should match exactly; if they"
echo "do not, any mod whose behaviour depends on pairs() order can desync on a join."
