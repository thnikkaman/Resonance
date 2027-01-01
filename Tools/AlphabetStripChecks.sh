#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
{
  echo 'import CoreGraphics'
  sed -n '/^struct AlphabetStripLayout {/,/^}/p' Resonance/Views/LibraryView.swift
  cat <<'SWIFT'
var checks = 0
for h: CGFloat in [375, 568, 667, 756, 812, 932] {
    for navigation: CGFloat in [0, 44, 62] {
        let frame = CGRect(x: 0, y: navigation, width: 32, height: h - navigation - 4)
        for player: CGFloat in [66, 94] {
            for bounds: ClosedRange<CGFloat>? in [nil, 0...(h - 29 - player), (150 + player)...h] {
                for count in [2, 26, 28, 42, 64] {
                    let layout = AlphabetStripLayout(frame: frame, bounds: bounds, count: count)
                    let start = frame.minY + layout.origin
                    let end = start + layout.height
                    precondition(start >= navigation + 84 && end <= frame.maxY)
                    if let bounds { precondition(bounds.contains(start) && bounds.contains(end)) }
                    let first = start + layout.topInset
                    let last = first + layout.rowHeight * CGFloat(count)
                    precondition(layout.rowHeight > 0 && first >= start + 7.99 && last <= end - 7.99)
                    for row in 0..<count {
                        let y = layout.topInset + (CGFloat(row) + 0.5) * layout.rowHeight
                        precondition(Int((y - layout.topInset) / layout.rowHeight) == row)
                    }
                    checks += 1
                }
            }
        }
    }
}
print("PASS \(checks) alphabet layouts with header, dock and row bounds")
SWIFT
} > "$work/main.swift"
swift "$work/main.swift"
