#!/usr/bin/env bash
# Publish committed changes from main. Never stage user edits or personal game data.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
repo=Agentpuggles/commander-atelier
if [[ ${1:-} == --desktop ]]; then
  mkdir -p build
  notify-send "Commander Atelier" "Checking and building your next release…" 2>/dev/null || :
  set +e
  "$0" 2>&1 | tee build/publisher.log
  result=${PIPESTATUS[0]}
  if ((result)); then
    message="Release stopped. See $PWD/build/publisher.log"
  else
    message=$(tail -1 build/publisher.log)
  fi
  kdialog --title "Commander Atelier" --msgbox "$message" 2>/dev/null || zenity --info --no-markup --text="$message" 2>/dev/null || :
  exit "$result"
fi
mkdir -p build
exec 8>build/publish.lock
flock -n 8 || { echo 'Another release is in progress.'; exit 1; }
die() { echo "$*" >&2; exit 1; }
[[ $(git branch --show-current) == main ]] || die 'Switch to main first.'
[[ -z $(git status --porcelain) ]] || die 'Commit and review your changes first. No files were published.'
[[ $(git remote get-url origin) == "https://github.com/$repo.git" ]] || die 'Check the origin URL.'
key="$(git rev-parse --git-dir)/atelier-release.pem"
[[ -f $key ]] || die 'This machine does not have the original release signing key.'
export FORGE_HOME="${FORGE_HOME:-$(realpath -m ../Commander-Atelier/Forge)}"
[[ -d $FORGE_HOME/res ]] || export FORGE_HOME="$PWD/Forge"
git fetch origin main --tags
git merge-base --is-ancestor origin/main HEAD || die 'Sync with origin/main before publishing.'
latest=$(gh api "repos/$repo/releases/latest" --jq .tag_name)
[[ $latest =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die 'Unexpected latest release.'
git merge-base --is-ancestor "$latest" HEAD || die 'Latest release is outside this branch.'
if [[ $(git rev-parse HEAD) == "$(git rev-parse "$latest^{commit}")" ]]; then
  echo 'No new commits to publish.'
  exit 0
fi
version=$(sed -n 's/^config\/version="\(.*\)"/\1/p' game/project.godot)
if [[ v$version == "$latest" ]]; then
  version="${version%.*}.$((${version##*.}+1))"
  sed -i "s/^config\\/version=.*/config\\/version=\"$version\"/" game/project.godot
  git commit -m "Release v$version" -- game/project.godot
fi
tag="v$version"
[[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ && $tag != "$latest" && $(printf '%s\n' "$latest" "$tag" | sort -V | tail -1) == "$tag" ]] || die 'Expected a newer release number.'
commit=$(git rev-parse HEAD)
echo "Preparing $tag from $commit"
git diff --check "$latest" HEAD
for file in Play.sh scripts/*.sh game/pack/AppRun game/pack/build.sh; do bash -n "$file"; done
sh -n game/forge.sh
if git ls-files | grep -Ei '(^|/)(Forge|decks|playtests|\.godot|forge-work|pictures)/|\.(pem|key|jar|dck|log)$|/(save|settings)\.json$'; then die 'Private files found in Git.'; fi
if [[ -s docs/releases/$tag.md ]]; then
  cp "docs/releases/$tag.md" build/notes.md
else
  git log --no-merges -n 8 --format='- %s' "$latest..HEAD" | grep -v '^- Release v' >build/notes.md || :
  [[ -s build/notes.md ]] || echo "Commander Atelier $tag" >build/notes.md
fi
{
  cat build/notes.md
  printf '\n## Install or update\n\n'
  echo "Already on v0.1.1 or newer? Open the game and choose **Update & Restart**."
  echo
  echo "For a first install or v0.1.0, [download the Linux archive](https://github.com/$repo/releases/download/$tag/Commander-Atelier-Linux.tar), extract it and double-click the AppImage. Launch from the application menu next time. Use the same release for every multiplayer seat."
} >build/release.md
game/pack/build.sh --download
image=Commander-Atelier-x86_64.AppImage
archive=Commander-Atelier-Linux.tar
tar -xOf "build/$archive" | cmp - "build/$image"
(cd build && sha256sum "$archive" "$image" >SHA256SUMS.txt)
python3 scripts/sign-release.py "$key" "build/$image" "$version" build/notes.md build/atelier.json
ATELIER_TEST_MANIFEST="$PWD/build/atelier.json" ATELIER_TEST_IMAGE="$PWD/build/$image" scripts/test.sh
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
echo "Starting a packaged game with isolated data..."
XDG_DATA_HOME="$scratch/data" XDG_CONFIG_HOME="$scratch/config" XDG_CACHE_HOME="$scratch/cache" ATELIER_DATA="$scratch/save" VC_TEST=5,610 VC_PACE=60 ATELIER_MATCH=1 timeout 100 "build/$image" --headless --max-fps 60 >build/smoke.log 2>&1
grep -q '^TEST DONE' build/smoke.log && grep -q '^MATCH [1-9]' build/smoke.log || die 'Game did not start. Check build/smoke.log.'
if sed '/^TEST DONE/q' build/smoke.log | grep -E '^ERROR:|SCRIPT ERROR|PROBLEM|Parse Error'; then die 'Smoke test failed.'; fi
desktop-file-validate "$scratch/data/applications/commander-atelier.desktop"
cmp "build/$image" "$scratch/data/commander-atelier/bin/Commander-Atelier.AppImage"
[[ $(git rev-parse HEAD) == "$commit" && -z $(git status --porcelain) ]] || die 'Source changed while building. Review and retry.'
[[ $(gh api "repos/$repo/releases/latest" --jq .tag_name) == "$latest" ]] || die 'A newer release exists. Please retry.'
git push origin "$commit:refs/heads/main"
ghr() { gh release "$@" -R "$repo"; }
if ghr view "$tag" --json isDraft,targetCommitish >build/draft.json 2>/dev/null; then
  python3 -c 'import json,sys; d=json.load(open("build/draft.json")); sys.exit(not (d["isDraft"] and d["targetCommitish"]==sys.argv[1]))' "$commit" || die 'Tag already in use.'
else
  ghr create "$tag" --draft --target "$commit" --title "Commander Atelier $tag — Linux" --notes-file build/release.md
fi
ghr upload "$tag" --clobber "build/$archive" "build/$image" build/SHA256SUMS.txt build/atelier.json
ghr view "$tag" --json assets >build/assets.json
python3 - "$archive" "$image" SHA256SUMS.txt atelier.json <<'PY'
import hashlib, json, sys
from pathlib import Path
assets = {a['name']:a for a in json.load(open("build/assets.json"))["assets"]}
for name in sys.argv[1:]:
    digest = hashlib.sha256((Path('build')/name).read_bytes()).hexdigest()
    if assets[name].get('digest') != 'sha256:' + digest:
        sys.exit('Upload integrity check failed for '+name)
PY
ghr edit "$tag" --draft=false --latest
echo "Published $tag. Share https://github.com/$repo/releases/latest/download/$archive"
