import Foundation

// Supply only the index inputs. Compile the production models, evaluator and persistence unchanged.
@MainActor final class LibraryStore {
    var tracks = [Track]()
    var favoriteTrackIDs = Set<UUID>()
    var recentPlayDates = [UUID:Date]()
}
@MainActor final class RemoteLibraryStore {
    var tracks = [RemoteTrackItem]()
    var smartScope = "demo"
}
@MainActor final class PlayerController { var audiobookSelection = AudiobookAlbumSelection() }

@main struct Fixture {
    @MainActor static func main() throws {
        try checkMixes()
        let suite = "fixture." + UUID().uuidString
        let db = UserDefaults(suiteName:suite)!
        defer { db.removePersistentDomain(forName:suite) }
        let now = Date()
        let library = LibraryStore(), remote = RemoteLibraryStore(), player = PlayerController()
        var store = SmartPlaylistStore(db)
        precondition(!store.mixExpanded && !store.expanded)
        store.mixExpanded = true
        store = SmartPlaylistStore(db)
        precondition(store.mixExpanded && !store.expanded)
        store.expanded = true
        store.mixExpanded = false
        store = SmartPlaylistStore(db)
        precondition(!store.mixExpanded && store.expanded)
        func song(_ title:String,_ genre:String,_ disc:Int = 1) -> Track {
            Track(title:title,artist:"Band",album:"First",trackNumber:1,discNumber:disc,
                  releaseYear:1987,genre:genre,fileURL:URL(fileURLWithPath:"/fixture.flac"),dateAdded:now)
        }
        let a = song("One","Prog rock"), b = song("One","PROG",2), c = song("Three","Jazz")
        library.tracks = [b,a,c]
        library.favoriteTrackIDs = [a.id,b.id,c.id]
        library.recentPlayDates = [a.id:now.addingTimeInterval(-90*86400),b.id:now.addingTimeInterval(-89*86400)]
        let other = RemoteTrackItem(id:UUID(),sourceID:"1",title:"One",artist:"Band",albumArtist:"Band",
            album:"First",trackNumber:1,discNumber:1,releaseYear:1987,genre:nil,genres:nil,duration:1,
            fileSizeBytes:0,fileExtension:"flac",originalFileName:nil,streamURL:URL(string:"https://example.invalid/1")!,
            artworkURL:nil,artworkBase64:nil,coverArtID:nil,starred:nil,dateAdded:nil,lastPlayed:nil,
            playCount:4,userRating:5,technical:.init(channels:6,rate:48000,bits:24))
        remote.tracks = [other]
        func rows(_ source:Int = 0) throws -> [SmartRow] {
            try store.snapshot(library,remote,player).rows(source:source)
        }
        let local = try rows(), stream = try rows(2)
        precondition(local.count == 3 && stream.count == 1 && stream[0].downloaded)
        precondition(SongKey.compatible(0,3) && !SongKey.compatible(1,2))
        let presets = SmartList.templates
        precondition(presets.map { $0.evaluate(local,now:now).count } == [3,2,1,2,2,3,0,0])
        precondition(presets.map { $0.evaluate(stream,now:now).count } == [0,1,0,0,0,1,1,1])
        precondition(presets[5].evaluate(Array(repeating:local[0],count:120)).count == 100)
        precondition(!SmartRule(field:14,op:.GT,value:"48000").matches(stream[0],now:now))
        precondition(!SmartRule(field:15,op:.LT,value:"32").matches(local[0],now:now))
        precondition(SmartRule(field:7,op:.RANGE,value:"1980",upper:"1990").matches(local[0],now:now))
        // A download retains the server UUID, even after local file tags change.
        let downloaded = Track(id:other.id,title:"Edited",artist:"Guest",albumArtist:"Group",
                               album:"Local edition",fileURL:URL(fileURLWithPath:"/edited.flac"))
        library.tracks = [b, downloaded, a]
        let mostPlayed = SmartList.templates[1]
        let byID = try rows()
        precondition(byID.count == 3 && mostPlayed.evaluate(byID,now:now).first == downloaded)
        precondition(byID[1].history.rating == 5 && byID[1].history.count == 4)
        library.tracks = [downloaded]
        let smartQueue = mostPlayed.evaluate(try rows(),now:now)
        precondition(smartQueue == [downloaded] && smartQueue[0].fileURL?.isFileURL == true)
        let mix = PersonalizedMix(kind:.favorites)
        let picks = try mix.select(store.snapshot(library,remote,player),variation:0,now:now)
        precondition(picks == [downloaded] && picks[0].remoteArtworkSource == nil)
        let streaming = try rows(2)
        precondition(streaming[0].track.isRemote && streaming[0].downloaded)
        let localOnly = try rows(1)
        precondition(localOnly[0].history.count == 0 && localOnly[0].history.rating == nil)
        library.tracks = [b]
        let differentDisc = try rows()
        precondition(differentDisc.count == 2 && differentDisc[1].track.isRemote)
        library.tracks = [b,a,c]
        let byTags = mostPlayed.evaluate(try rows(),now:now)
        precondition(byTags.first == a && byTags.first?.fileURL?.isFileURL == true)
        precondition(smartQueue == [downloaded])
        print("PASS local download ID before tags, imported files, separate discs, streaming-only and queue stability")
        let genre = SmartRule(field:4,op:.CONTAINS,value:" Prog ")
        let custom = SmartList(name:"Prog",rules:[genre])
        store.save(custom)
        var edited = presets[5]
        edited.rules = [.init(field:17,value:"1",excluded:true)]
        store.save(edited)
        var copy = edited
        copy.id = UUID()
        copy.name = "Independent"
        precondition(store.definitions[copy.id] == nil)
        store.save(copy)
        store.remove(edited.id)
        store.expanded = false
        store.rate(stream[0].track,stars:5,scope:"demo")
        let rated = try rows(2)
        precondition(rated[0].history.rating == 5 && !rated[0].favorite)
        store.rate(stream[0].track,stars:0,scope:"demo")
        store.rate(a,stars:2,scope:"demo")
        store = SmartPlaylistStore(db)
        precondition(!store.expanded && store.overrides.isEmpty)
        precondition(store.definitions[copy.id]?.rules.first?.excluded == true)
        let saved = try rows(), cleared = try rows(2)
        precondition(cleared[0].history.rating == 0 && saved.first { $0.track.id == a.id }?.history.rating == 2)
        let queue = store.definitions[custom.id]!.evaluate(saved)
        precondition(queue.map(\.id) == [a.id,b.id])
        remote.smartScope = "another"
        let separate = try rows(2)
        precondition(separate[0].history.rating == 5)
        player.audiobookSelection.marked.insert(AudiobookAlbumSelection.key(for:a))
        let marked = try rows()
        precondition(edited.evaluate(marked).isEmpty)
        player.audiobookSelection.marked.removeAll()
        library.tracks = [song("One","Audiobook"),song("Two","Audio Book"),c]
        let tagged = try rows(1)
        precondition(edited.evaluate(tagged).map(\.id) == [c.id])
        edited.any = true
        edited.rules.append(.init(field:1,value:"band"))
        precondition(edited.evaluate(tagged).map(\.id) == [c.id])
        store.remove(custom.id)
        precondition(queue.count == 2 && store.definitions[custom.id] == nil)
        print("PASS Smart Playlists, eight templates, source matching, dates, exclusions, persistence, ratings and queue snapshots")
    }
}

private func checkMixes() throws {
    let raw = try Data(contentsOf: URL(fileURLWithPath:"Docs/MIXES-418-CASES.json"))
    let fixture = try JSONSerialization.jsonObject(with:raw) as! [String:Any]
    let now = Date(timeIntervalSince1970:(fixture["nowEpochMs"] as! Double)/1000)
    let zone = TimeZone(identifier:fixture["zone"] as! String)!
    let expected = fixture["expectedOrderedIdsByVariation"] as! [String:[String:[String]]]
    var local = [Track](), remote = [RemoteTrackItem](), history = [String:SmartHistory]()
    var favorites = Set<UUID>()
    for row in fixture["rows"] as! [[Any]] {
        let id = row[0] as! String, artist = row[1] as! String, genre = row[2] as! String
        let days = row[3] as! Int, plays = row[4] as! Int, stars = row[5] as! Int, favorite = row[6] as! Bool
        let date = days == 0 ? nil : now.addingTimeInterval(-Double(days)*86400)
        if id == "R" {
            remote.append(RemoteTrackItem(id:UUID(),sourceID:id,title:"A",artist:artist,albumArtist:artist,
                album:"Test",trackNumber:1,discNumber:1,releaseYear:0,genre:genre,genres:nil,duration:1,
                fileSizeBytes:0,fileExtension:nil,originalFileName:nil,streamURL:URL(string:"https://example.invalid/R")!,
                artworkURL:nil,artworkBase64:nil,coverArtID:nil,starred:favorite,dateAdded:nil,lastPlayed:date,
                playCount:plays,userRating:stars))
        } else {
            let t = Track(title:id,artist:artist,album:"Test",trackNumber:1,genre:genre,fileURL:URL(fileURLWithPath:"/"+id))
            local.append(t)
            if favorite { favorites.insert(t.id) }
            history[SmartPlaylistStore.key(t,scope:"demo")] = SmartHistory(count:plays,last:date,rating:stars)
        }
    }
    func snapshot() -> SmartSnapshot {
        SmartSnapshot(local:local,remote:remote,scope:"demo",favorites:favorites,recent:[:],books:.init(),
                      history:history,playbackFormats:[:],details:[:])
    }
    for (kind,key) in zip(MixKind.allCases,["DAILY","REPEAT","REDISCOVER","DEEP","HIDDEN","FAVORITES","RADIO"]) {
        let mix = PersonalizedMix(kind:kind,seedArtist:(fixture["seedArtist"] as! String))
        for v in 0...1 {
            let result = try mix.select(snapshot(),variation:v,now:now,zone:zone)
            guard result.map(\.title) == expected[key]![String(v)]!, result.allSatisfy({ !$0.isRemote }) else {
                fatalError("\(key) \(v) \(result.map(\.title))")
            }
        }
    }
    remote = []
    local = (0..<200).map { Track(title:"\($0)",artist:"Band \($0%10)",album:"Test",fileURL:URL(fileURLWithPath:"/test")) }
    let daily = PersonalizedMix(kind:.daily)
    let first = try daily.select(snapshot(),variation:0,now:now)
    let again = try daily.select(snapshot(),variation:0,now:now)
    precondition(first.count == 30 && first == again && Dictionary(grouping:first,by:\.artist).values.allSatisfy { $0.count <= 4 })
    let radio = try PersonalizedMix(kind:.radio,seedArtist:"Band 0").select(snapshot(),variation:0,now:now)
    precondition(radio.count == 10 && radio.allSatisfy { $0.artist == "Band 0" })
    local = ["Lucía","LUCIA","Queen+","Queen","Peña","Pena","が","か","  ","Book"].map {
        Track(title:"Title",artist:$0,album:"Album",genre:$0 == "Book" ? "My Audio-book" : nil)
    }
    let names = try RadioArtist.index(local:local,remote:[])
    precondition(names.count == 7 && RadioArtist.matches(names,query:"luCia").first?.name == "Lucía")
    precondition(RadioArtist.matches(names,query:"uEE")[1].name == "Queen+")
    precondition(RadioArtist.matches(names,query:"missing").isEmpty && RadioArtist.matches(names,query:"").count == 7)
    print("PASS 14 Android 418 ordered comparisons, local preference, caps, stable reopen and artist search")
}
