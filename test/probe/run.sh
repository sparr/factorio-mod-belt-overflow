#!/usr/bin/env bash
# Probe tier: ask the engine what it will tell a mod about a belt it did not build.
#
#   test/probe/run.sh                  # the small save the test runner ships with
#   test/probe/run.sh ~/saves/mine.zip # any save you like
#
# Writes a transcript rather than a pass or a fail. What it found is written up in
# doc/hearing-without-being-told.md; run this again when a new version of the game appears
# and see whether that document still holds.
#
# The mod under test is not involved. The probe carries its own prototypes and its own
# control script, and belt-overflow is deliberately left switched off, so that what the
# transcript shows is the engine's behavior and not this mod's.
#
# BO_FACTORIO     the game binary, if it is not where Steam puts it here
# BO_PROBE_DATA   the throwaway data directory the run happens in
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

factorio="${BO_FACTORIO:-/home/sparr/Games/Steam/steamapps/common/Factorio/bin/x64/factorio}"
data="${BO_PROBE_DATA:-$HOME/.cache/bo-probe}"
save="${1:-node_modules/factorio-test-cli/headless-save.zip}"

[[ -x "$factorio" ]] || { echo "no factorio binary at $factorio" >&2; exit 2; }
if [[ ! -f "$save" ]]; then
    echo "no save at $save" >&2
    [[ -n "${1:-}" ]] || echo "run npm install, or name a save of your own" >&2
    exit 2
fi

mkdir -p "$data/mods" "$data/script-output"
cat > "$data/config.ini" <<INI
[path]
read-data=$(dirname "$(dirname "$(dirname "$factorio")")")/data
write-data=$data
[other]
check-updates=false
INI

for mod in bo-probe bo-listener; do
    rm -rf "$data/mods/$mod"
    cp -r "$root/test/probe/$mod" "$data/mods/$mod"
done
cat > "$data/mods/mod-list.json" <<'JSON'
{"mods":[
{"name":"base","enabled":true},
{"name":"bo-probe","enabled":true},
{"name":"bo-listener","enabled":true}
]}
JSON

# --benchmark, which cannot write to the save it loads, so this is safe to point at a save
# somebody cares about. The same reasoning as test/audit/run.sh, and the same warning: do
# not switch it to --start-server, because a hosted game writes the map back over the file
# it loaded.
rm -f "$data/script-output/bo-probe.txt" "$data/script-output/bo-listener.txt"
nice -n 19 "$factorio" --benchmark "$save" --benchmark-ticks 400 \
    --mod-directory "$data/mods" -c "$data/config.ini" > "$data/run.log" 2>&1 || true

if [[ ! -s "$data/script-output/bo-probe.txt" ]]; then
    echo "the probe wrote nothing. The end of $data/run.log:" >&2
    tail -20 "$data/run.log" >&2
    exit 1
fi

cat "$data/script-output/bo-probe.txt"
if [[ -s "$data/script-output/bo-listener.txt" ]]; then
    echo
    echo "--- and what a second mod, which knows only the event's name, heard ---"
    cat "$data/script-output/bo-listener.txt"
fi
grep -q "PROBE COMPLETE" "$data/script-output/bo-probe.txt" || {
    echo "the run ended before the last step" >&2
    exit 1
}
