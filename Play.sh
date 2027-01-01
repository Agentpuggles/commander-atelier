#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
for cmd in java javac godot flock; do
  command -v "$cmd" >/dev/null || { echo "Missing $cmd. See README.md for requirements." >&2; exit 1; }
done
export VC_FORGE="$(realpath -m "${FORGE_HOME:-$PWD/Forge}")"
jars=("$VC_FORGE"/forge-gui-desktop-*-jar-with-dependencies.jar)
if [[ ! -d "$VC_FORGE/res" || ! -f "${jars[0]}" || ${#jars[@]} != 1 ]]; then
  echo "Set FORGE_HOME to a Forge Desktop directory containing res/ and one desktop jar. See README.md." >&2
  exit 1
fi
export VC_CLASSES="$PWD/build/game-classes" VC_START="$PWD/game/forge.sh"
export VC_DATA="${ATELIER_DATA:-${XDG_DATA_HOME:-$HOME/.local/share}/commander-atelier}"
mkdir -p "$VC_CLASSES" "$VC_DATA/decks"
exec 8>"$VC_DATA/session.lock"
flock -n 8 || { echo 'Atelier is already running.'; exit 1; }
if [[ ! -f "$VC_DATA/.seeded" ]] && compgen -G "decks/*.dck" >/dev/null; then
  for deck in decks/*.dck; do
    [[ -e "$VC_DATA/$deck" ]] || cp "$deck" "$VC_DATA/decks/"
  done
  touch "$VC_DATA/.seeded"
fi
if [[ ! -f "$VC_CLASSES/vc/Main.class" || "${jars[0]}" -nt "$VC_CLASSES/vc/Main.class" ]] || [[ -n "$(find bridge/src -name '*.java' -newer "$VC_CLASSES/vc/Main.class" -print -quit)" ]]; then
  javac -nowarn -XDsuppressNotes -d "$VC_CLASSES" -cp "${jars[0]}" bridge/src/vc/*.java
fi
# Godot has to take in new pictures, fonts and scripts before a game can use them, also after an update of this folder.
seen=game/.godot/atelier-imported
if [[ ! -f game/.godot/global_script_class_cache.cfg || ! -f "$seen" ]] || [[ -n "$(find game/src game/assets game/project.godot -newer "$seen" -print -quit)" ]]; then
  godot --headless --path game --import
  touch "$seen"
fi
godot --path game "$@" 8>&-
