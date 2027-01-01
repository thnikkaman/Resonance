#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ffmpeg -nostdin -loglevel error -f lavfi -i 'anullsrc=channel_layout=5.1:sample_rate=48000' -t 1 -c:a flac "$work/source.flac"
services=Resonance/Services
{
  echo 'import Foundation
import CryptoKit'
  sed -n '/^struct SongKey:/,/^extension LibraryStore {/ { /^extension LibraryStore {/!p; }' "$services/LibraryStore.swift"
  sed -n '/^enum OriginalAudio {/,/^}/p; /^enum RemoteDownloadError:/,/^}/p' "$services/RemoteDownloadService.swift"
  sed -n '/^private func remoteOriginalFileName/,/^}/p' "$services/RemoteLibraryStore.swift" | sed 's/private func/func/'
  echo 'enum Planner {'
  sed -n '/^    struct Plan:/,/^    func requestDownload(/ { /^    func requestDownload(/!p; }
    /^    private nonisolated static func destinationURL(/,/^    }/p
    /^    private nonisolated static func safeComponent(/,/^    }/p' "$services/RemoteDownloadService.swift"
  echo '}'
} >"$work/Service.swift"
swiftc -parse-as-library "$services/ExternalFileCoordinator.swift" "$services/LibraryBrowseGrouping.swift" "$work/Service.swift" Tools/OriginalAudioFixture.swift -o "$work/test"
"$work/test" "$work"
cmp "$work/source.flac" "$work/03 – 夜.FLAC"
test "$(ffprobe -v error -select_streams a -show_entries stream=channels -of csv=p=0 "$work/03 – 夜.FLAC")" = 6
shasum -a 256 "$work/source.flac" "$work/03 – 夜.FLAC"
