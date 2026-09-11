#!/usr/bin/env bash
# Audit tier: load a real save, back the factory up, and check that every full end of a
# transport line is overflowing.
#
#   test/audit/run.sh                      # the small save the test runner ships with
#   test/audit/run.sh ~/saves/megabase.zip # any save you like
#
# Space Age is switched on or off to match whatever the save was made with. Anything else
# the save needs has to be put in BO_AUDIT_DATA/mods yourself; Factorio names what is
# missing if it cannot find it.
#
# BO_FACTORIO      the game binary, if it is not where Steam puts it here
# BO_AUDIT_DATA    the throwaway data directory the run happens in
# BO_AUDIT_MEMMAX  memory ceiling for the run, since a megabase is not small
# BO_AUDIT_SPACE_AGE  yes or no, to override what the save looks like it wants
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

factorio="${BO_FACTORIO:-/home/sparr/Games/Steam/steamapps/common/Factorio/bin/x64/factorio}"
data="${BO_AUDIT_DATA:-$HOME/.cache/bo-audit}"
memmax="${BO_AUDIT_MEMMAX:-24G}"
save="${1:-node_modules/factorio-test-cli/headless-save.zip}"

[[ -x "$factorio" ]] || { echo "no factorio binary at $factorio" >&2; exit 2; }
if [[ ! -f "$save" ]]; then
    echo "no save at $save" >&2
    [[ -n "${1:-}" ]] || echo "run npm install, or name a save of your own" >&2
    exit 2
fi

# Long enough for all three rounds: each one changes the map, lets it settle, sweeps the
# ground and watches. Read from the mod so the two cannot drift apart.
audit="$root/test/audit/bo-audit/control.lua"
settle=$(sed -n 's/^local SETTLE = \([0-9]*\).*/\1/p' "$audit")
window=$(sed -n 's/^local WINDOW = \([0-9]*\).*/\1/p' "$audit")
rounds=$(grep -c '^  { name = ' "$audit")
ticks=$(( rounds * (settle + window) + 60 ))

mkdir -p "$data/mods" "$data/script-output"
cat > "$data/config.ini" <<INI
[path]
read-data=$(dirname "$(dirname "$(dirname "$factorio")")")/data
write-data=$data
[other]
check-updates=false
INI

# Which of the mods that ship with the game a save wants. The names sit near the front of
# level-init.dat as plain strings, so they can be read without opening the save properly.
# Anything else the save needs has to be dropped into the mods directory by hand; Factorio
# will say so by name if it is missing.
# Which of the mods that ship with the game a save wants. The names sit near the front of
# level-init.dat as plain strings, so they can be read without opening the save properly.
#
# Read into a variable first rather than piped into grep: with pipefail set, grep -q
# finishing early kills everything upstream of it with SIGPIPE, and the whole check then
# reports failure however many names it found. That is worth knowing, because a Space Age
# save quietly loading without Space Age looks like a save with one planet and no
# platforms rather than like an error.
#
# The name is stored with its length in front of it, and a length that happens to be a tab
# or a space comes out of `strings` stuck to the front of the name, so the front of each
# line is trimmed before it is compared. "space-age" is nine characters, which is a tab.
save_mods="$(unzip -p "$save" '*/level-init.dat' 2>/dev/null | head -c 4096 |
    strings -n 4 | sed 's/^[^A-Za-z0-9]*//' || true)"

wants() { grep -qx "$1" <<< "$save_mods"; }

for mod in space-age quality elevated-rails; do
    if wants "$mod"; then space_age=yes; fi
done

# The mod under test goes in as a copy rather than a symlink, so that the test directory
# and node_modules do not travel with it.
rm -rf "$data/mods/belt-overflow"
mkdir -p "$data/mods/belt-overflow"
tar -c --exclude=test --exclude=node_modules --exclude=.git --exclude='*.zip' \
    -C "$root" . | tar -x -C "$data/mods/belt-overflow"
rm -rf "$data/mods/bo-audit"
cp -r "$root/test/audit/bo-audit" "$data/mods/bo-audit"

expansion="${BO_AUDIT_SPACE_AGE:-${space_age:-no}}"
if [[ "$expansion" == yes ]]; then echo "this save wants Space Age, so it is switched on"; fi
on() { if [[ "$expansion" == yes ]]; then echo true; else echo false; fi; }
cat > "$data/mods/mod-list.json" <<JSON
{"mods":[
{"name":"base","enabled":true},
{"name":"elevated-rails","enabled":$(on)},
{"name":"quality","enabled":$(on)},
{"name":"recycler","enabled":$(on)},
{"name":"space-age","enabled":$(on)},
{"name":"belt-overflow","enabled":true},
{"name":"bo-audit","enabled":true}
]}
JSON

rm -f "$data/script-output/bo-audit.txt"
echo "auditing $save for $ticks ticks"

run=(nice -n 19 "$factorio" --benchmark "$save" --benchmark-ticks "$ticks" \
     --mod-directory "$data/mods" -c "$data/config.ini")
if command -v systemd-run >/dev/null 2>&1; then
    run=(systemd-run --user --scope -q -p "MemoryMax=$memmax" "${run[@]}")
fi

set +e
"${run[@]}" > "$data/run.log" 2>&1
status=$?
set -e

if [[ ! -s "$data/script-output/bo-audit.txt" ]]; then
    echo "the audit wrote nothing. The end of $data/run.log:" >&2
    tail -20 "$data/run.log" >&2
    exit "${status:-1}"
fi

cat "$data/script-output/bo-audit.txt"
grep -q "AUDIT COMPLETE" "$data/script-output/bo-audit.txt" || {
    echo "the run ended before the last round" >&2
    exit 1
}
