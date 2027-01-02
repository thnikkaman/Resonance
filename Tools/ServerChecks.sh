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
  sed '/^@main struct Fixture/,$d' Tools/SmartPlaylistFixture.swift
  echo 'extension RemoteLibraryStore {'
  sed -n '/^    nonisolated static func stableUUID(/,/^    }/p' Resonance/Services/RemoteLibraryStore.swift
  echo '}'
  echo 'import CryptoKit'
  echo 'enum RemoteLibraryError:Error { case invalidServerAddress, insecureServerAddress }'
  echo 'struct SubsonicClient { let apiBaseURL:URL; let username:String; let password:String'
  sed -n '/^    func endpointURL(/,/^    }/p' Resonance/Services/RemoteLibraryStore.swift
  echo '}'
  echo 'extension MusicServer {'
  sed -n '/^    func navRequest(/,/^    }/p' Resonance/Services/RemoteLibraryStore.swift
  echo '}'
  cat Resonance/Services/RemoteURLSupport.swift
  cat Tools/ServerFixture.swift
} > "$work/Test.swift"
smb="${SMBCLIENT_PATH:-$work/SMBClient}"
if [[ ! -d "$smb" ]]; then
  git clone --quiet https://github.com/kishikawakatsumi/SMBClient.git "$smb"
  git -C "$smb" checkout -q 66eafaa6d17e034e8036dee4b3ebc1b52cb53919
fi
[[ "$(git -C "$smb" rev-parse HEAD)" == 66eafaa6d17e034e8036dee4b3ebc1b52cb53919 ]]
swift build --package-path "$smb" -c release
lib=$(swift build --package-path "$smb" -c release --show-bin-path)
swiftc -I "$lib" -L "$lib" -lSMBClient -parse-as-library "$work/Models.swift" Resonance/Services/{SmartPlaylistStore,ServerConnections,NetworkFolders}.swift "$work/Test.swift" -o "$work/test"
"$work/test"
