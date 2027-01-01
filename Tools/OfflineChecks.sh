#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ffmpeg -nostdin -loglevel error -f lavfi -i 'anullsrc=channel_layout=5.1:sample_rate=48000' -t 1 -c:a flac "$work/source.flac"
{
  sed -n '1,/^struct Album:/ { /^struct Album:/!p; }; /^struct AudiobookAlbumSelection:/,/^}/p; /^struct UserPlaylist:/,/^}/p' Resonance/Models/Track.swift
  sed -n '/^struct SongKey:/,/^}/p; /^enum LocalCopies {/,/^    struct Entry:/ { /^    struct Entry:/!p; }' Resonance/Services/LibraryStore.swift
  echo '}'
  sed -n '/^struct RemoteTrackItem:/,/^}/p' Resonance/Services/RemoteLibraryStore.swift
  echo 'extension String { var nonEmpty:String? { isEmpty ? nil : self } }'
  sed -n '/^enum OriginalAudio {/,/^}/p; /^enum RemoteDownloadError:/,/^}/p' Resonance/Services/RemoteDownloadService.swift
  sed -n '/^enum OfflinePin:/,/^@MainActor$/ { /^@MainActor$/!p; }' Resonance/Services/OfflineStore.swift
  sed -n '/^@MainActor final class LibraryStore/,/^@main/ { /^@main/!p; }' Tools/SmartPlaylistFixture.swift
  echo 'enum MetadataReader { static let supportedExtensions:Set<String> = ["flac"] }'
} > "$work/Models.swift"
swiftc -parse-as-library "$work/Models.swift" Resonance/Services/SmartPlaylistStore.swift Tools/OfflineFixture.swift -o "$work/test"
"$work/test" "$work"
