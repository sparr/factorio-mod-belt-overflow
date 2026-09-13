#!/usr/bin/env bash
# How is DetailedItemOnLine.unique_id handed out, and can one come round again while a
# lane is being watched?
#
#   test/probe/ids.sh                  # a fresh map, made and then loaded back
#   test/probe/ids.sh ~/saves/mine.zip # any save, for where its counter has got to
#
# With no save named, this creates a map (which runs the probe's init and puts the first
# stacks down), then loads it back and runs the tick steps, so the transcript also says
# whether the id counter survives a save and a load. With a save named, everything happens
# in one session on that save, and the interesting line is where the counter starts.
#
# Writes a transcript rather than a pass or a fail. The findings are recorded in the
# circuit and notice-delay entries of doc/correctness-gaps.md; run this again when a new version
# of the game appears and see whether that entry still holds.
#
# BO_FACTORIO    the game binary, if it is not where Steam puts it here
# BO_STOPPED_DATA    the throwaway data directory the run happens in
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

factorio="${BO_FACTORIO:-/home/sparr/Games/Steam/steamapps/common/Factorio/bin/x64/factorio}"
data="${BO_STOPPED_DATA:-$HOME/.cache/bo-stopped}"

[[ -x "$factorio" ]] || { echo "no factorio binary at $factorio" >&2; exit 2; }

mkdir -p "$data/mods" "$data/script-output"
rm -rf "$data/mods/bo-stopped"
cp -r "$root/test/probe/bo-stopped" "$data/mods/bo-stopped"

cat > "$data/config.ini" <<INI
[path]
read-data=$(dirname "$(dirname "$(dirname "$factorio")")")/data
write-data=$data
[other]
check-updates=false
INI

rm -f "$data/script-output/bo-stopped.txt"

# A Space Age save will not load without the expansion mods; sniff the save the same way
# test/audit does and switch them on when it wants them.
expansion=false
if [[ -n "${1:-}" ]]; then
    save_mods="$(unzip -p "$1" '*/level-init.dat' 2>/dev/null | head -c 4096 |
        strings -n 4 | sed 's/^[^A-Za-z0-9]*//' || true)"
    grep -qx "space-age" <<< "$save_mods" && expansion=true
fi
cat > "$data/mods/mod-list.json" <<JSON
{"mods":[
{"name":"base","enabled":true},
{"name":"elevated-rails","enabled":$expansion},
{"name":"quality","enabled":$expansion},
{"name":"recycler","enabled":$expansion},
{"name":"space-age","enabled":$expansion},
{"name":"bo-stopped","enabled":true}
]}
JSON

if [[ -n "${1:-}" ]]; then
    save="$1"
    [[ -f "$save" ]] || { echo "no save at $save" >&2; exit 2; }
else
    save="$data/made.zip"
    rm -f "$save"
    # --create runs the probe's on_init, which puts the first stacks down, and writes
    # the save with them riding in it.
    nice -n 19 "$factorio" --create "$save" --mod-directory "$data/mods" \
        -c "$data/config.ini" > "$data/create.log" 2>&1 || true
    if [[ ! -s "$data/script-output/bo-stopped.txt" ]]; then
        echo "the create session wrote nothing. The end of $data/create.log:" >&2
        tail -20 "$data/create.log" >&2
        exit 1
    fi
fi

nice -n 19 "$factorio" --benchmark "$save" --benchmark-ticks 450 \
    --mod-directory "$data/mods" -c "$data/config.ini" > "$data/run.log" 2>&1 || true

if ! grep -q DONE "$data/script-output/bo-stopped.txt" 2>/dev/null; then
    echo "the run did not finish. The end of $data/run.log:" >&2
    tail -20 "$data/run.log" >&2
    exit 1
fi
cat "$data/script-output/bo-stopped.txt"
