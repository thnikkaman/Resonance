import Foundation
import AVFoundation

private actor Counter {
    var value = 0
    func increment() { value += 1 }
}
@main struct OfflineFixture {
    static func main() async throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1]).resolvingSymlinksInPath()
        let disk = OfflineFiles(base:root,scope:String(repeating:"a",count:64))
        let other = OfflineFiles(base:root,scope:String(repeating:"b",count:64))
        let path = root.appendingPathComponent("source.flac")
        let data = try Data(contentsOf:path)
        let bytes = Int64(data.count)
        var options = OfflineChoices()
        precondition(!options.enabled && options.wifi && !options.charging && options.prune && options.limit == 5)
        precondition(!options.allows(connected:true,onWifi:true,powered:true))
        options.enabled = true
        precondition(!options.allows(connected:true,onWifi:false,powered:true))
        precondition(options.allows(connected:true,onWifi:true,powered:false))
        options.charging = true
        precondition(!options.allows(connected:true,onWifi:true,powered:false))
        precondition(options.allows(connected:true,onWifi:true,powered:true))
        options.charging = false
        try OfflineBudget.check(written:5,total:-1,expected:0,limit:5)
        do { try OfflineBudget.check(written:6,total:-1,expected:0,limit:5); fatalError() }
        catch OfflineFailure.full {}
        do { try OfflineBudget.check(written:1,total:3,expected:4,limit:5); fatalError() }
        catch OfflineFailure.incomplete {}
        options.pins = [.favorites:"fav",.server("S"):"server",.album("A"):"album"]
        let restored = try JSONDecoder().decode(OfflineChoices.self,from:JSONEncoder().encode(options))
        precondition(restored == options)
        func item(_ title:String) -> RemoteTrackItem {
            RemoteTrackItem(id:UUID(),sourceID:title,title:title,artist:"Band",albumArtist:"Band",album:"Album",
                trackNumber:1,discNumber:1,releaseYear:2020,genre:"Rock",genres:nil,duration:1,fileSizeBytes:bytes,
                fileExtension:"flac",originalFileName:"01 – 夜.flac",streamURL:URL(string:"https://example.invalid/song?token=secret")!,
                artworkURL:nil,artworkBase64:nil,coverArtID:nil,starred:true,dateAdded:nil,lastPlayed:nil,serverAlbumID:"A")
        }
        let a = item("A"), b = item("B")
        let provider = OfflineProvider(subsonic:true,artist:{ _,_,_ in [a] },fetch:{ pin in
            if pin == .server("missing") { throw OfflineFailure.incomplete }
            return [a]
        },original:{ $0.streamURL })
        let snapshot = SmartSnapshot(local:[],remote:[a,b],scope:disk.scope,favorites:[],recent:[:],books:.init(),history:[:],playbackFormats:[:],details:[:])
        let smart = SmartList(name:"one",rules:[SmartRule(field:0,value:"B")])
        let membership = OfflineMembership(snapshot:snapshot,definitions:[smart.id:smart],playlists:[],provider:provider)
        let seed = "fixture-" + UUID().uuidString
        defer { UserDefaults.standard.removeObject(forKey:RadioStation.key(seed)) }
        let radio = PersonalizedMix(kind:.radio,seedArtist:seed)
        RadioStation(choices:[RadioChoice(name:"Band",level:.included)]).save(seed)
        let pinned = try await membership.resolve([.mix(radio)],now:Date())
        precondition(Set(pinned.map(\.id)) == [a.id,b.id])
        let union = try await membership.resolve(Set(options.pins.keys),now:Date())
        precondition(union.count == 1 && union[0].id == a.id)
        let calls = Counter()
        let transfer: OfflineFiles.Transfer = { _,url,limit in
            guard limit >= bytes else { throw OfflineFailure.full }
            await calls.increment()
            try data.write(to:url)
        }
        func run(_ songs:[RemoteTrackItem],_ choices:OfflineChoices,local:[Track]=[]) async throws -> OfflineCatalog {
            try await disk.reconcile(songs,local:local,options:choices,transfer:transfer)
        }
        let first = try await run(union,options)
        let url = first.urls[a.id]!
        let raw = try Data(contentsOf:url)
        precondition(raw == data && first.used == bytes && url.lastPathComponent == a.originalFileName)
        let saved = try String(contentsOf:disk.root.appendingPathComponent("index.json"),encoding:.utf8)
        precondition(!saved.contains("secret"))
        let cold = try disk.load(local:[])
        let audio = try AVAudioFile(forReading:cold.urls[a.id]!)
        let pcm = AVAudioPCMBuffer(pcmFormat:audio.processingFormat,frameCapacity:2048)!
        try audio.read(into:pcm)
        precondition(pcm.frameLength == 2048 && pcm.format.channelCount == 6 && cold.songs[0].isRemote && cold.songs[0].replayGainSourceID == "A")
        let isolated = try other.load(local:[])
        precondition(isolated.records.isEmpty)
        _ = try await run(union,options)
        let shared = try await membership.resolve([.server("S")],now:Date())
        _ = try await run(shared,options)
        let n = await calls.value
        precondition(n == 1)
        do { _ = try await membership.resolve([.server("missing")],now:Date()); fatalError() }
        catch OfflineFailure.incomplete {}
        let changed = try await membership.resolve([.smart(smart.id),.server("S")],now:Date())
        let two = try await run(changed,options)
        precondition(two.used == bytes*2 && two.urls[b.id] != url)
        try Data([1]).write(to:url)
        let fixed = try await run(changed,options)
        let recovered = try Data(contentsOf:fixed.urls[a.id]!)
        precondition(recovered == data)
        options.prune = false
        let kept = try await run([],options)
        precondition(kept.used == 2*bytes)
        options.prune = true
        let pruned = try await run([],options)
        precondition(pruned.used == 0 && !FileManager.default.fileExists(atPath:fixed.urls[a.id]!.path))
        let local = Track(title:"A",artist:"Band",album:"Album",trackNumber:1,fileURL:path)
        let borrowed = try await run([a],options,local:[local])
        precondition(borrowed.used == 0 && borrowed.urls[a.id] == path)
        _ = try await run([],options)
        let untouched = try Data(contentsOf:path)
        precondition(untouched == data)
        for fail in 0...2 {
            do {
                _ = try await disk.reconcile([a],local:[],options:options) { _,dest,_ in
                    try Data([1]).write(to:dest)
                    if fail == 1 { throw CancellationError() }
                    if fail == 2 { throw OfflineFailure.full }
                }
                fatalError()
            } catch {}
            let after = try disk.load(local:[])
            precondition(after.records.isEmpty)
        }
        let last = try await run([a],options)
        try FileManager.default.removeItem(at:last.urls[a.id]!)
        try FileManager.default.createSymbolicLink(at:last.urls[a.id]!,withDestinationURL:path)
        _ = try await run([],options)
        let protected = try Data(contentsOf:path)
        precondition(protected == data)
        print("PASS six-channel local decode, bytes, filename, union, scoped restart, sharing, smart changes, repair, pruning, borrowing, cancellation, truncation and symlink protection")
    }
}
