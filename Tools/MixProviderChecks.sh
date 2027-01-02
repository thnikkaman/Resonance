#!/bin/bash
cd "$(dirname "$0")/.." || exit 1
# Isolate provider calls and defaults. Run production sync methods with a synthetic offline client.
set -eu
f=Resonance/Services/RemoteLibraryStore.swift
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
{
cat <<'SWIFT'
import Foundation
let suite = "tests."+UUID().uuidString
let db = UserDefaults(suiteName:suite)!
enum Backend { case subsonic }
struct AppSettings { let streamBackend = Backend.subsonic }
enum RemoteLibraryError:Error { case invalidServerAddress }
let id = UUID()
struct Track { let id = idForTest(); let replayGainSourceID:String?="song"; let isRemote=true; let fileURL:URL?=nil }
func idForTest()->UUID { id }
extension URL { var extraServer:Bool { scheme == "meikyo-nav" || scheme == "meikyo-plex" } }
struct StubSong { var track:RemoteTrackItem }
struct StubSnapshot { var songs:[StubSong] }
struct RemoteTrackItem {
    var streamURL=URL(string:"https://example.invalid/song")!
    let id = idForTest()
    let sourceID:String?="song"
    var isFavorite=false
    func settingStarred(_ value:Bool)->Self {Self(isFavorite:value)}
}
struct RemotePlaylist { let id:UUID;let name:String;let owner:String?;let tracks:[RemoteTrackItem] }
@MainActor final class TestProvider {
    let apiBaseURL=URL(string:"https://example.invalid")!
    var stars=[Int]()
    func setStarred(songID:String,starred:Bool) async throws { throw URLError(.notConnectedToInternet) }
    func rate(_ source:String,stars:Int) async throws {
        if stars==5 {try await Task.sleep(for:.milliseconds(80))}
        self.stars.append(stars)
    }
}
@MainActor final class Fixture {
    var smartScope="demo",activeServerIdentity="demo", connectionStatus=""
    var tracks=[RemoteTrackItem()], playlists=[RemotePlaylist]()
    var primaryTracks:[RemoteTrackItem] { get { tracks } set { tracks = newValue } }
    var snapshots=[String:StubSnapshot]()
    func publishServers() { tracks = snapshots.values.flatMap { $0.songs.map(\.track) } }
    let client=TestProvider()
    func serverIdentity(using:AppSettings)->String {"demo"}
    func makeSubsonicClient(using:AppSettings)throws->TestProvider {client}
    static func stableUUID(for:String)->UUID {id}
    func restore() {tracks=applyingFavorites([RemoteTrackItem()])}
SWIFT
sed -n '/private var favoriteChanges =/,/^    func markPlayed/{ /func markPlayed/!p; }; /^    private func updateRemoteTrack(/,/^    }/p; /private var ratingWrites:/,/^    }/p' "$f"|sed 's/UserDefaults.standard/db/g'
cat <<'SWIFT'
}
defer {db.removePersistentDomain(forName:suite)}
let store=Fixture(),config=AppSettings()
let ok=await store.toggleFavorite(RemoteTrackItem(),using:config)
precondition(!ok && store.playerItem(Track())!.isFavorite)
let restored=Fixture()
restored.restore()
precondition(restored.playerItem(Track())!.isFavorite)
restored.smartScope="another"
restored.restore()
precondition(!restored.playerItem(Track())!.isFavorite)
let write=Task { try await store.syncRating(Track(),stars:5,using:config) }
try await Task.sleep(for:.milliseconds(10))
try await store.syncRating(Track(),stars:0,using:config)
try await write.value
precondition(store.client.stars==[5,0])
print("PASS offline favorites, restart, account separation and ordered rating writes")
SWIFT
} > "$d/main.swift"
swift "$d/main.swift"
