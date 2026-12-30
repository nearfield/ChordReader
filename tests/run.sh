#!/bin/zsh
# Runs every test against the current sources and the built bundle, side by side.
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/tests
[[ -d "build/Chord Reader.component" ]] || ./build.sh
one() { # name, then compiler arguments
	local name=$1; shift
	{ clang++ -O1 -Wall "$@" -o build/tests/$name && build/tests/$name "$PWD/build/Chord Reader.component"; } > build/tests/$name.log 2>&1
}
pids=()
one chord -std=c++20 -Wextra tests/chord_test.cpp &
pids+=($!)
one settle -std=c++20 -Wextra tests/settle_test.cpp &
pids+=($!)
one host -std=c++23 -fobjc-arc tests/host_test.mm -framework Cocoa -framework AudioToolbox -framework CoreMIDI &
pids+=($!)
failed=0
for pid in $pids; do wait $pid || failed=1; done
cat build/tests/{chord,settle,host}.log
exit $failed
