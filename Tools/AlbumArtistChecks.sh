#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
remote=Resonance/Services/RemoteLibraryStore.swift
localStore=Resonance/Services/LibraryStore.swift
{
  sed -n '1,/^struct Album:/ { /^struct Album:/!p; }; /^struct TrackMetadataOverride:/,/^}/p' Resonance/Models/Track.swift
  sed -n '/^private struct SubsonicAlbumSummary:/,/^}/p; /^private struct SubsonicAlbumEnvelope:/,/^}/p; /^private struct SubsonicItemGenre:/,/^}/p; /^private struct SubsonicSong:/,/^}/p; /^private struct SubsonicErrorInfo:/,/^}/p; /^private extension String {/,/^}/p' "$remote"
  sed -n '/^nonisolated func resonanceNormalizedRemoteKey(/,/^}/p' "$remote"
  echo 'enum MetadataReader { static func renderableArtworkData(from data: Data) -> Data? { data } }'
  echo 'struct Fixture { var metadataOverrides = [UUID: TrackMetadataOverride]()'
  sed -n '/^    private func preservingIdentity(/,/^    }/p; /^    private func applyMetadataOverride(/,/^    }/p' "$localStore"
  cat <<'SWIFT'
    mutating func run() throws {
        let groups = Dictionary(grouping: ["Queen", " QUEEN ", "Queen+", "queen＋"], by: resonanceNormalizedRemoteKey)
        precondition(groups["queen"]?.count == 2 && groups["queen+"]?.count == 2)
        precondition(resonanceNormalizedRemoteKey("A+B") != resonanceNormalizedRemoteKey("A B"))
        let decoder = JSONDecoder()
        let summary = try decoder.decode(SubsonicAlbumSummary.self, from: Data(#"{"id":"1","name":"Album","albumArtist":"Band","artist":"Solo"}"#.utf8))
        let detail = try decoder.decode(SubsonicAlbumEnvelope.Album.self, from: Data(#"{"id":"1","name":"Album","artist":"Other","song":[{"id":"a","title":"A","artist":"Solo","albumArtist":"Solo"},{"id":"b","title":"B","artist":"Guest","albumArtist":"Unknown Artist"}]}"#.utf8))
        let albumOwner = summary.resolvedOwner(detail: detail)
        for song in detail.song! {
            let artist = song.artist!
SWIFT
  sed -n '/let albumArtist = albumOwner ??/p' "$remote"
  cat <<'SWIFT'
            precondition(albumArtist == "Band")
        }
        let legacy = try decoder.decode(SubsonicAlbumSummary.self, from: Data(#"{"id":"1","name":"Album","artist":"Group","albumArtist":" UNKNOWN ARTIST "}"#.utf8))
        precondition(legacy.resolvedOwner(detail: detail) == "Group")
        let catalogTrack = Track(title:"Server", artist:"Server", albumArtist:"Band", album:"Album")
        var file = Track(title:"File", artist:"Solo", albumArtist:" unknown ARTIST ", album:"Album")
        precondition(file.albumArtist == "Solo")
        precondition(Track.resolvedAlbumArtist("Unknown Artist Project", artist:"Solo") == "Unknown Artist Project")
        file.albumArtist = "Unknown Artist"
        let cached = try decoder.decode(Track.self, from: JSONEncoder().encode(file))
        precondition(applyMetadataOverride(cached).albumArtist == "Solo")
        file.albumArtist = "Local Band"
        let refresh = (parsedTrack: Optional(file), catalogTrack: Optional(catalogTrack))
        let existing: Track? = nil
        let parsed: Track
SWIFT
  sed -n '/parsed = refresh.parsedTrack ?? catalogTrack/p; /let refreshed = applyMetadataOverride(preservingIdentity/p' "$localStore"
  cat <<'SWIFT'
        precondition(refreshed.id == catalogTrack.id && refreshed.title == "File" && refreshed.albumArtist == "Local Band")
        metadataOverrides[refreshed.id] = TrackMetadataOverride(albumArtist:"Manual")
        let replaced = applyMetadataOverride(preservingIdentity(of:file, existing:refreshed))
        precondition(replaced.id == refreshed.id && replaced.albumArtist == "Manual")
        print("PASS Album credits, guest tracks, placeholders, cached tags, download identity and edits")
    }
}
var fixture = Fixture()
try fixture.run()
SWIFT
} > "$work/main.swift"
swiftc "$work/main.swift" -o "$work/test"
"$work/test"
