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
{
  sed '/^@MainActor final class PlayerController/,$d' Tools/SmartPlaylistFixture.swift
  cat Tools/ArtistRadioFixture.swift
  echo 'extension PlayerController {'
  sed -n '/^  func endRadio()/,/^  func playUpcoming(/ { /^  func playUpcoming(/!p; }; /^  func playNext(/,/^  }/p; /^  func addToQueue(/,/^  }/p; /^  func removeUpcoming(/,/^  }/p; /^  func moveUpcoming(/,/^  }/p; /^  func clearUpcoming(/,/^  }/p' Resonance/Services/PlayerController.swift
  echo '}'
} > "$work/Radio.swift"
swiftc -parse-as-library "$work/Models.swift" Resonance/Services/SmartPlaylistStore.swift "$work/Radio.swift" -o "$work/test"
"$work/test"
