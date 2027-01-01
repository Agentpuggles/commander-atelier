#!/usr/bin/env bash
# Build the self-contained x86_64 AppImage. Supply Forge Desktop 2.0.16
# via FORGE_HOME or Forge/. --download fetches the verified build tools.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"; here="$root/game/pack"; build="$root/build"; get="$build/downloads"; work="$build/pack-work"
threads="${THREADS:-4}"; say() { echo "== $*"; }
mkdir -p "$get"

# Pinned, so that a changed or damaged file is noticed. "continuous" files are replaced by their makers now and then: look, then change the number.
parts=(
  "0b0ac5eab6db6abaec68c9913bcddb31321e5da411c45073d520d9c125e6f7b4 https://github.com/adoptium/temurin17-binaries/releases/download/jdk-17.0.21.1%2B2/OpenJDK17U-jdk_x64_linux_hotspot_17.0.21.1_2.tar.gz"
  "df6cc1aa1dab73ae61bfe9607a4cbcd8e9d8312f1c2792bc7234c2c3bb3b8893 https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_linux.x86_64.zip"
  "e8c1169c4af66c3184d7ee110713d4be04befe671fa358e2c1591ee840553b03 https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"
  "1a91044063c2735208e347ff19a35e5a2d1650e4a2f2a7b63fbd4a4218bd6ece https://github.com/VHSgunzo/uruntime/releases/download/v0.8.5/uruntime-appimage-squashfs-x86_64"
)
for part in "${parts[@]}"; do
  read -r sum url <<< "$part"; file="$get/${url##*/}"
  if [ "${1:-}" = --download ] && [ ! -e "$file" ]; then
    say "Getting $url"; curl -fL --retry 3 -o "$file.part" "$url"
    echo "$sum  $file.part" | sha256sum -c --quiet || { rm -f "$file.part"; echo "Not the expected file: $url"; exit 1; }
    mv "$file.part" "$file"
  elif [ -e "$file" ]; then echo "$sum  $file" | sha256sum -c --quiet || { echo "Damaged or changed: $file"; exit 1; }
  fi
done

rm -rf "$work"; mkdir -p "$work"
app="$work/AppDir/app"; mkdir -p "$app" "$work/AppDir/licences"

# ---- Java ----
if [ -z "${JDK:-}" ]; then
  JDK=/usr/lib/jvm/java-17-openjdk
  if compgen -G "$get/OpenJDK17U-jdk_*.tar.gz" > /dev/null; then mkdir "$work/jdk"; tar -C "$work/jdk" --strip-components=1 -xzf "$get"/OpenJDK17U-jdk_*.tar.gz; JDK="$work/jdk"; fi
fi
say "Java from $JDK"
# jdeps finds these, without jdk.sctp (an old kind of network). jdk.crypto.ec it cannot see: card pictures come over https.
modules=java.base,java.compiler,java.desktop,java.management,java.naming,java.net.http,java.rmi,java.scripting,java.security.jgss,java.sql,jdk.httpserver,jdk.unsupported,jdk.crypto.ec,jdk.zipfs
# Not compressed in here: the whole package is, and twice makes it larger.
"$JDK/bin/jlink" --module-path "$JDK/jmods" --add-modules "$modules" --compress=0 --strip-debug --no-header-files --no-man-pages --output "$app/java"

# ---- Our program, Forge ----
FORGE="${FORGE_HOME:-$root/Forge}"
[[ -f "$FORGE/forge-gui-desktop-2.0.16-jar-with-dependencies.jar" && -d "$FORGE/res" ]] || { echo 'Set FORGE_HOME to Forge Desktop 2.0.16'; exit 1; }
jar="$FORGE/forge-gui-desktop-2.0.16-jar-with-dependencies.jar"
say "Forge from $FORGE"
mkdir -p "$app/forge" "$app/classes"
if [ -n "${CLASSES:-}" ]; then cp -r "$CLASSES/." "$app/classes/"
else "$JDK/bin/javac" --release 17 -nowarn -XDsuppressNotes -d "$app/classes" -cp "$jar" "$root"/bridge/src/vc/*.java; fi
cp "$jar" "$FORGE/LICENSE.txt" "$app/forge/"
# Not read by this game, and more than half of the size: Forge's adventure game, its music, its own window's pictures, and card names in other languages.
tar -C "$FORGE" --exclude=res/adventure --exclude=res/music --exclude=res/skins --exclude='res/languages/cardnames-*' -cf - res | tar -C "$app/forge" -xf -
cp "$root/game/forge.sh" "$app/"

# ---- The game itself ----
if [ -z "${GODOT:-}" ]; then
  GODOT=$(command -v godot || :)
  if compgen -G "$get/Godot_v*_linux.x86_64.zip" > /dev/null; then
    mkdir "$work/godot"; bsdtar -C "$work/godot" -xf "$get"/Godot_v*_linux.x86_64.zip; GODOT="$(ls "$work"/godot/Godot_v*)"
  fi
fi
say "Godot from $GODOT"
install -m 755 "$GODOT" "$app/godot"
mkdir -p "$work/game" "$work/home"
git -C "$root/game" ls-files -z . | tar -C "$root/game" -cf - --null -T - | tar -C "$work/game" -xf -
# Its own home, so that this never touches the settings of the Godot on this PC. Packs only open in the same or a newer Godot, so the one inside makes it.
quiet() { env HOME="$work/home" XDG_DATA_HOME= XDG_CONFIG_HOME= XDG_CACHE_HOME= "$app/godot" --headless --audio-driver Dummy "$@" > "$work/godot.log" 2>&1; }
quiet --path "$work/game" --import || { tail -20 "$work/godot.log"; exit 1; }
quiet --path "$work/game" --export-pack Linux "$app/game.pck" || true
if grep -E 'SCRIPT ERROR|Parse Error|Export.*fail' "$work/godot.log" || [ ! -s "$app/game.pck" ]; then tail -20 "$work/godot.log"; echo "The game could not be packed."; exit 1; fi
quiet --script "$here/licences.gd" -- "$work/AppDir/licences/Godot.txt"
sed -n 's/^config\/version="\(.*\)"/\1/p' "$root/game/project.godot" > "$app/VERSION"

# ---- Licences and source code ----
lic="$work/AppDir/licences"
cp "$root/LICENSE" "$lic/Commander-Atelier-GPL-3.txt"; cp "$FORGE/LICENSE.txt" "$lic/Forge-GPL-3.txt"
cp "$app/java/legal/java.base/LICENSE" "$lic/Java-GPL-2-with-classpath-exception.txt"
cp "$root/game/assets/fonts/OFL.txt" "$lic/Noto-fonts-OFL.txt"
git -C "$root" ls-files -z -- LICENSE README.md Play.sh scripts game bridge/src | tar -C "$root" --owner=0 --group=0 -czf "$lic/commander-atelier-source.tar.gz" --null -T -
forge="$(basename "$jar" | sed 's/forge-gui-desktop-\(.*\)-jar-with.*/\1/')"
. "$JDK/release"
cat > "$lic/README.txt" <<TEXT
Commander Atelier $(cat "$app/VERSION") is free software: GNU GPL version 3. You may use, change and pass it on under that licence.
There is no warranty. Its source code is in this folder (commander-atelier-source.tar.gz).

Inside are programs by others:
- Forge $forge, GNU GPL version 3, by its contributors. The program is unchanged. Four parts of its data that this game does not use were
  left out: res/adventure, res/music, res/skins and res/languages/cardnames-*.
  Source code: https://github.com/Card-Forge/forge/tree/forge-$forge
  Licences of what it contains: res/licenses in app/forge, and META-INF in its jar.
- Java (OpenJDK $JAVA_VERSION, ${IMPLEMENTOR:-OpenJDK}), GNU GPL version 2 with the classpath exception. Reduced to the modules needed, with jlink.
  Source code: https://github.com/openjdk/jdk17u   All licences: app/java/legal
- Godot Engine, MIT licence, and the parts in it: Godot.txt. Source code: https://github.com/godotengine/godot
- The fonts Noto Serif Display and Noto Sans, SIL Open Font License 1.1: Noto-fonts-OFL.txt

This is an unofficial, free fan project, not approved, endorsed or sponsored by Wizards of the Coast or the Forge team.
Magic: The Gathering, its card names and card pictures belong to Wizards of the Coast. Card pictures are fetched while you play and are not included.
TEXT

# ---- The folder ----
install -m 755 "$here/AppRun" "$work/AppDir/Commander-Atelier"; ln -s Commander-Atelier "$work/AppDir/AppRun"
cp "$here/commander-atelier.desktop" "$work/AppDir/"
cp "$root/game/assets/icon.svg" "$work/AppDir/commander-atelier.svg"
rsvg-convert -w 256 -h 256 "$root/game/assets/icon.svg" -o "$work/AppDir/commander-atelier.png"
cp "$here/uruntime-LICENSE.txt" "$lic/"
chmod -R u+rwX,go+rX,go-w "$work/AppDir"

say "Size of each part (MB unpacked)"; (cd "$work/AppDir" && du -sm app/* licences | sort -rn)
say "What it needs from a system"
find "$app" -type f \( -name '*.so' -o -path '*/bin/*' -o -name godot \) -print0 | while IFS= read -r -d '' f; do
  v="$(readelf -V "$f" 2> /dev/null | grep -oE 'GLIBC_[0-9.]+' | sort -Vu | tail -1 || true)"; if [ -n "$v" ]; then echo "$v ${f#"$app"/}"; fi
done | sort -Vr | awk 'NR <= 3'
if readelf -n "$app/java/lib/server/libjvm.so" 2> /dev/null | grep 'x86-64-v[34]' > /dev/null; then echo "Java here was built for newer processors (x86-64-v3 or later): NOT for giving away."; fi

if [ -e "$get/appimagetool-x86_64.AppImage" ] && [ -e "$get/uruntime-appimage-squashfs-x86_64" ]; then
  out="$build/Commander-Atelier-x86_64.AppImage"; rm -f "$out"
  chmod +x "$get/appimagetool-x86_64.AppImage"
  ARCH=x86_64 "$get/appimagetool-x86_64.AppImage" --appimage-extract-and-run --no-appstream --runtime-file "$get/uruntime-appimage-squashfs-x86_64" \
    --comp zstd --mksquashfs-opt -Xcompression-level --mksquashfs-opt 12 --mksquashfs-opt -processors --mksquashfs-opt "$threads" "$work/AppDir" "$out"
  chmod +x "$out"
  "$out" --appimage-addenvs 'APPIMAGE_EXTRACT_AND_RUN=1'
  "$out" --version
else echo "No AppImage made: appimagetool and its runtime are not in $get (build.sh --download)."; exit 1; fi
(cd "$build"; sha256sum "${out##*/}" > "${out##*/}.sha256")
(cd "$build"; tar --owner=0 --group=0 -cf Commander-Atelier-Linux.tar "${out##*/}")
ls -l "$build"/Commander-Atelier*.* | awk '{print int($5/1000000) " MB", $NF}'
