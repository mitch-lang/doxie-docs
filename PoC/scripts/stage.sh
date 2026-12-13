#!/bin/bash
# Assembles <dest> = shared production package + one option's overlay, as its own git repo.
# usage: scripts/stage.sh <option-directory-name> <dest>
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
option="$1"; dest="$2"
mkdir -p "$dest"
# Keep .build so that repeated runs are incremental; everything else is replaced.
rsync -a --delete --exclude .build --exclude .git "$root/AcmeKit/" "$dest/"
if [ -d "$root/Options/$option/overlay" ]; then rsync -a "$root/Options/$option/overlay/" "$dest/"; fi
# Git does not store these links: here they point at nothing, and GitHub Actions cannot set up an action whose
# repository contains such a link. In the staged package they point at its sources.
if [ -f "$root/Options/$option/links" ]; then
  while read -r link _ target; do
    mkdir -p "$dest/$(dirname "$link")"; ln -sfn "$target" "$dest/$link"
  done < "$root/Options/$option/links"
fi
printf '.build\n.docs-build\n.swiftpm/xcode/package.xcworkspace\nxcuserdata\nsnippets.symbols.json\n' > "$dest/.gitignore"
cd "$dest"
if [ ! -d .git ]; then
  git init -q -b main
  git remote add origin https://github.com/example/AcmeKit.git
fi
git add -A
git -c user.name=Fixture -c user.email=fixture@example.com commit -q --allow-empty \
  -m "Fixture snapshot" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
