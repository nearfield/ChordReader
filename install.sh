#!/bin/zsh
# Installs the built component for this user only.
set -eu
cd "$(dirname "$0")"
dest="$HOME/Library/Audio/Plug-Ins/Components/Chord Reader.component"
mkdir -p "${dest:h}"
ditto "build/Chord Reader.component" "$dest.new"
[[ -e "$dest" ]] && rm -rf "$dest"
mv "$dest.new" "$dest"
codesign --verify --strict "$dest"
echo "Installed $dest"
