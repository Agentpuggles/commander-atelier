#!/bin/sh
# Starts Forge for the game. forge.sh <data folder> <port> <process id of the game>
# VC_FORGE: folder with Forge's jar and res. VC_CLASSES: our compiled program. VC_JAVA: the java to use.
set -eu
data="$1"; work="$data/forge-work"
mkdir -p "$work/user" "$work/cache" "$data/decks" "$data/.runtime"
# Made anew at every start: an AppImage is at a different place each time.
rm -f "$work/res"; ln -s "$VC_FORGE/res" "$work/res"
# Seen from the work folder, because Forge misreads letters such as ö in a full path.
printf 'userDir=user\ncacheDir=cache\ncardPicsDir=cache/pics\n' > "$work/forge.profile.properties"
jar="$(ls "$VC_FORGE"/forge-gui-desktop-*-jar-with-dependencies.jar | head -1)"
unset JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_JAVA_OPTIONS CLASSPATH
cd "$work"
echo $$ > pid # java takes over this process, so it is java's number: pack/AppRun looks whether it has ended
exec "${VC_JAVA:-java}" -Xmx3g -XX:-UsePerfData -Djava.awt.headless=true -Dfile.encoding=UTF-8 -Duser.language=en -Duser.country=US -Dvc.home="$data" -Dvc.settings="$data/settings.json" -Dvc.save="$data/save.json" -Dvc.port="$2" -Dvc.parent="$3" \
  --add-opens java.base/java.util=ALL-UNNAMED --add-opens java.base/java.lang=ALL-UNNAMED \
  --add-opens java.base/java.lang.reflect=ALL-UNNAMED --add-opens java.desktop/java.awt.font=ALL-UNNAMED \
  -cp "$VC_CLASSES:$jar" vc.Main > "$data/forge.log" 2>&1
