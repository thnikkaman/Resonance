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
        let suite = "fixture." + UUID().uuidString
        let db = UserDefaults(suiteName:suite)!
        defer { db.removePersistentDomain(forName:suite) }
        let now = Date()
        let library = LibraryStore(), remote = RemoteLibraryStore(), player = PlayerController()
        var store = SmartPlaylistStore(db)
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
