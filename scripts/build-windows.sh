#!/usr/bin/env bash
# Build the Windows x86_64 folder and zip on Linux. Needs Forge Desktop 2.0.16 via FORGE_HOME or Forge/,
# Godot on the PATH to pack the game, and the two pinned Windows downloads in build/downloads.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"; build="$root/build"; get="$build/downloads"; work="$build/win-work"
java_zip="$get/OpenJDK17U-jre_x64_windows_hotspot_17.0.21.1_2.zip"; godot_zip="$get/Godot_v4.8-stable_win64.exe.zip"
sha256sum -c --quiet <<SUMS
739d8f2fd286dc2736d55cc8c9260980baefd275ad48cda242335bb0f08e0795  $java_zip
a7e86c1dcbf8a1846f5f26c3d35a2bdd222459b5fc74c52f13f4422941e38001  $godot_zip
SUMS
FORGE="${FORGE_HOME:-$root/Forge}"; jar="$FORGE/forge-gui-desktop-2.0.16-jar-with-dependencies.jar"
[[ -f $jar && -d $FORGE/res ]] || { echo 'Set FORGE_HOME to Forge Desktop 2.0.16'; exit 1; }
rm -rf "$work"; out="$work/Commander-Atelier"; mkdir -p "$out/forge" "$out/classes" "$out/licences" "$work/unpack" "$work/game" "$work/home"

bsdtar -C "$work/unpack" -xf "$java_zip"; mv "$work"/unpack/jdk-*-jre "$out/java"
bsdtar -C "$work/unpack" -xf "$godot_zip"; mv "$work/unpack/Godot_v4.8-stable_win64.exe" "$out/Commander-Atelier.exe"
javac --release 17 -nowarn -XDsuppressNotes -d "$out/classes" -cp "$jar" "$root"/bridge/src/vc/*.java
cp "$jar" "$FORGE/LICENSE.txt" "$out/forge/"
tar -C "$FORGE" --exclude=res/adventure --exclude=res/music --exclude=res/skins --exclude='res/languages/cardnames-*' -cf - res | tar -C "$out/forge" -xf -
cp "$root/game/forge.cmd" "$out/"

# Godot loads the pack that has the same name as the program.
git -C "$root/game" ls-files -z --cached --others --exclude-standard . | tar -C "$root/game" -cf - --null -T - | tar -C "$work/game" -xf -
quiet() { env HOME="$work/home" XDG_DATA_HOME= XDG_CONFIG_HOME= XDG_CACHE_HOME= godot --headless --audio-driver Dummy "$@" >"$work/godot.log" 2>&1; }
quiet --path "$work/game" --import || { tail -20 "$work/godot.log"; exit 1; }
quiet --path "$work/game" --export-pack Linux "$out/Commander-Atelier.pck" || true
if grep -E 'SCRIPT ERROR|Parse Error|Export.*fail' "$work/godot.log" || [[ ! -s $out/Commander-Atelier.pck ]]; then echo 'The game could not be packed.'; exit 1; fi
quiet --script "$root/game/pack/licences.gd" -- "$out/licences/Godot.txt"

cp "$root/LICENSE" "$out/licences/Commander-Atelier-GPL-3.txt"; cp "$FORGE/LICENSE.txt" "$out/licences/Forge-GPL-3.txt"
cp "$root/game/assets/fonts/OFL.txt" "$out/licences/Noto-fonts-OFL.txt"
git -C "$root" ls-files -z --cached --others --exclude-standard -- LICENSE README.md Play.sh scripts game bridge/src | tar -C "$root" --owner=0 --group=0 -czf "$out/licences/commander-atelier-source.tar.gz" --null -T -
cat >"$out/licences/README.txt" <<'TEXT'
Commander Atelier is free software under the GNU GPL version 3, without warranty. Source: commander-atelier-source.tar.gz.
Also inside: Forge 2.0.16 (GPL 3, https://github.com/Card-Forge/forge), OpenJDK 17 (GPL 2 with classpath exception, see java/legal),
Godot (MIT, Godot.txt) and the Noto fonts (OFL 1.1).
An unofficial, free fan project, not approved or endorsed by Wizards of the Coast or the Forge team.
TEXT
(cd "$work" && rm -f ../Commander-Atelier-Windows.zip && bsdtar -a -cf ../Commander-Atelier-Windows.zip Commander-Atelier)
ls -l "$build/Commander-Atelier-Windows.zip"
