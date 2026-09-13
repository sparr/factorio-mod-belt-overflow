#!/usr/bin/env bash
# Launch the game with this mod and Editor Extensions, and nothing else.
#
#   test/play.sh
#
# The game runs out of its own data directory, so nothing here touches your real mods,
# saves or settings. The repo is symlinked in, so whatever is in the working tree is what
# loads -- script changes are picked up by restarting, prototype changes too. Editor
# Extensions and flib (its one dependency) come from the newest zips in ~/.factorio/mods.
#
# BO_FACTORIO    the game binary, if it is not where Steam puts it here
# BO_PLAY_DATA   the data directory the game runs out of (default ~/.cache/bo-play)
# BO_SPACE_AGE   set to 1 to load the expansion as well
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
factorio="${BO_FACTORIO:-/home/sparr/Games/Steam/steamapps/common/Factorio/bin/x64/factorio}"
data="${BO_PLAY_DATA:-$HOME/.cache/bo-play}"
source_mods="$HOME/.factorio/mods"

[[ -x "$factorio" ]] || { echo "no factorio binary at $factorio" >&2; exit 2; }

mkdir -p "$data/mods"

# Start from the player's own config, so the session has their keybindings, graphics and
# audio rather than the defaults, and then override only what has to differ. A config with
# nothing in it but a path makes the game log "Resetting config" and play with stock
# settings, which is a poor way to spend an evening. The real file is read and never
# written.
real_config="$HOME/.factorio/config/config.ini"
if [[ -f "$real_config" ]]; then
    cp "$real_config" "$data/config.ini"
else
    printf '[path]\nread-data=__PATH__system-read-data__\nwrite-data=__PATH__system-write-data__\n\n[other]\n' \
        > "$data/config.ini"
fi

# Everything the game writes goes to the throwaway directory. read-data is left as the
# game wrote it, since it resolves against the binary and so already points at the
# installation this is launching.
if grep -q '^write-data=' "$data/config.ini"; then
    sed -i -e "s|^write-data=.*|write-data=$data|" "$data/config.ini"
else
    sed -i -e "/^\[path\]/a write-data=$data" "$data/config.ini"
fi

# The two that have to be said out loud. A throwaway session must not push its blueprint
# library into the player's Steam Cloud: with the sync left on, the game pulls the real
# library in on the way up and writes whatever the session did with it back out again, so
# an evening of testing can edit the blueprints of a game nobody was testing.
grep -q '^\[other\]' "$data/config.ini" || printf '\n[other]\n' >> "$data/config.ini"
sed -i \
    -e 's|^check-updates=|; check-updates=|' \
    -e 's|^enable-blueprint-storage-cloud-sync=|; enable-blueprint-storage-cloud-sync=|' \
    "$data/config.ini"
sed -i -e '/^\[other\]/a check-updates=false\nenable-blueprint-storage-cloud-sync=false' \
    "$data/config.ini"

ln -sfn "$root" "$data/mods/belt-overflow"

# The newest zip of a portal mod, symlinked in; old versions are cleared first so an
# update in ~/.factorio/mods does not leave two copies competing.
link_newest() {
    local name="$1"
    local newest
    newest="$(ls -1 "$source_mods/${name}_"*.zip 2>/dev/null | sort -V | tail -1)"
    [[ -n "$newest" ]] || { echo "no ${name} zip in $source_mods" >&2; exit 2; }
    rm -f "$data/mods/${name}_"*.zip
    ln -sfn "$newest" "$data/mods/$(basename "$newest")"
}
link_newest EditorExtensions
link_newest flib

# The expansion mods ship inside the installation and are enabled unless a mod-list says
# otherwise -- leaving them out of the list is not the same as switching them off, and the
# first version of this script found that out by loading the whole of Space Age into a
# session that had asked for two mods. Name every one of them, every time.
# BO_SPACE_AGE=1 turns them back on, the same knob test/ft/run.sh uses.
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
{"name":"EditorExtensions","enabled":true},
{"name":"flib","enabled":true}
]}
JSON

# SteamAppId keeps the Steam client from taking over the launch.
exec env SteamAppId=427520 "$factorio" -c "$data/config.ini" --mod-directory "$data/mods"
