#!/bin/bash
# Render the fidelity corpus with one checkout's code (#542, DEC-259):
#   fidelity-render.sh CHECKOUT DERIVED_DATA OUT CORPUS
# Runs only HTMLFidelityTests, which writes the PNG snapshots to OUT
# (replaced). Called by `make fidelity` and `make fidelity-compare`.
set -euo pipefail
[ $# -eq 4 ] || { echo "usage: $0 CHECKOUT DERIVED_DATA OUT CORPUS" >&2; exit 2; }
checkout=$1 dd=$2 out=$3 corpus=$4
rm -rf "$out"
cd "$checkout"
# xcodebuild hands TEST_RUNNER_-prefixed variables to the test process.
TEST_RUNNER_DREAMAIL_FIDELITY_OUT="$out" TEST_RUNNER_DREAMAIL_FIDELITY_CORPUS="$corpus" \
	xcodebuild test -project DreaMail.xcodeproj -scheme DreaMailTests \
	-destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$dd" -quiet \
	-only-testing:DreaMailTests/HTMLFidelityTests/testRenderCorpus
count=$(find "$out" -name '*.png' | wc -l | tr -d ' ')
[ "$count" -gt 0 ] || { echo "no snapshot written to $out" >&2; exit 1; }
echo "Rendered $count snapshots into $out"
