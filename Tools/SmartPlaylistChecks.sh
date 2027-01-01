#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
{
  sed -n '1,/^struct Album:/ { /^struct Album:/!p; }; /^struct AudiobookAlbumSelection:/,/^}/p' Resonance/Models/Track.swift
  sed -n '/^struct SongKey:/,/^}/p' Resonance/Services/LibraryStore.swift
  sed -n '/^struct RemoteTrackItem:/,/^}/p' Resonance/Services/RemoteLibraryStore.swift
  echo 'extension String { var nonEmpty:String? { isEmpty ? nil : self } }'
} > "$work/Models.swift"
swiftc -parse-as-library "$work/Models.swift" Resonance/Services/SmartPlaylistStore.swift Tools/SmartPlaylistFixture.swift -o "$work/test"
"$work/test"
