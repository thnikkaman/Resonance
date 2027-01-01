#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
{ echo 'import Foundation'; sed -n '/^struct Flip7Report {/,$p' Resonance/Services/HeadphoneBatteryMonitor.swift; } > "$work/Flip.swift"
swiftc -parse-as-library "$work/Flip.swift" Resonance/Services/PlaybackEqualizer.swift Tools/Android415Fixture.swift -o "$work/check"
"$work/check" "$@"
