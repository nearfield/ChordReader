#!/bin/zsh
# Builds build/Chord Reader.component with the Command Line Tools alone.
set -eu
cd "$(dirname "$0")"
version=1.0.0
IFS=. read -r a b c <<< "$version"
packed=$(( a << 16 | b << 8 | c ))
flags=(-std=c++23 -Os -arch arm64 -mmacosx-version-min=14.0 -fvisibility=hidden -Wall -Wextra -Ivendor/AudioUnitSDK/include)
mkdir -p build/obj
if [[ ! -f build/obj/ready || -n "$(find vendor build.sh -type f -newer build/obj/ready -print -quit)" ]]; then
	for f in vendor/AudioUnitSDK/src/AudioUnitSDK/*.cpp; do clang++ $flags -w -c "$f" -o "build/obj/${f:t:r}.o"; done
	touch build/obj/ready
fi
bundle="build/Chord Reader.component"
rm -rf "$bundle"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp assets/Sage-Street-CI.svg "$bundle/Contents/Resources/"
cp vendor/AudioUnitSDK/LICENSE.txt "$bundle/Contents/Resources/Apple-AudioUnitSDK.txt"
sed -e "s/@VERSION@/$version/" -e "s/@PACKED@/$packed/" Info.plist.in > "$bundle/Contents/Info.plist"
plutil -lint -s "$bundle/Contents/Info.plist"
clang++ $flags -fobjc-arc -bundle -Wl,-dead_strip src/ChordReader.mm src/ChordView.mm build/obj/*.o \
	-framework Cocoa -framework QuartzCore -framework CoreText -framework AudioToolbox -framework CoreAudio -framework CoreMIDI \
	-o "$bundle/Contents/MacOS/Chord Reader"
strip -x "$bundle/Contents/MacOS/Chord Reader"
codesign --force -s - "$bundle"
codesign --verify --strict "$bundle"
echo "Built $bundle ($version)"
