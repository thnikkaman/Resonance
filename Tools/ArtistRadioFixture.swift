// The fixture compiles the production queue mutations with a silent transport.
@MainActor final class PlayerController {
    var audiobookSelection = AudiobookAlbumSelection()
    var queue = [Track](), sourceQueue = [Track]()
    var currentQueueIndex = 0 {
        didSet { if radioSeed != nil && oldValue != currentQueueIndex { scheduleRadio() } }
    }
    var currentTrack: Track? { queue.indices.contains(currentQueueIndex) ? queue[currentQueueIndex] : nil }
    var upcomingTracks:[Track] { Array(queue.dropFirst(currentQueueIndex+1)) }
    var shuffleEnabled = false
    var radioSeed:String?, radioSession = UUID()
    var rotation = RadioPlan(tracks:[],pool:[])
    var generated = [Bool](), radioWork:Task<Void,Never>?, radioToken = UUID()
    var overlapIndex:Int?, stagedIndex:Int?, overlapPromoted = false
    enum Backend { case remote, gapless }
    let activeBackend = Backend.gapless
    var preloadedTrackID:UUID?, preloadedTrackTitle:String?
    var starts = 0, playing = true, elapsed = 15
    func play(_ t:Track,in tracks:[Track]) {
        endRadio()
        starts += 1
        queue = tracks
        currentQueueIndex = tracks.firstIndex(of:t)!
        sourceQueue = tracks
    }
    func uniqueTracks(_ t:[Track])->[Track] { t }
    func updateNowPlaying() {}
    func canFade(to:Track)->Bool { false }
    func stageFade(_ t:Track,url:URL,index:Int)->Bool { false }
    func playbackURL(for t:Track)->URL? { t.fileURL }
    func refreshPreloadedTrackAfterQueueChange() {}
    func refreshRemotePreloadAfterQueueChange() {}
}

@main struct RadioFixture {
    @MainActor static func main() async throws {
        let suite = "radio.test." + UUID().uuidString
        let db = UserDefaults(suiteName:suite)!
        defer { db.removePersistentDomain(forName:suite) }
        let seed = "Lúcia"
        let mix = PersonalizedMix(kind:.radio,seedArtist:seed)
        let names = [seed,"Peer","Other","Guest","New"]
        let local = (0..<115).map { i in
            Track(title:"Song \(i)",artist:names[i%5],album:"Album",trackNumber:i+1,
                  genre:i%5 == 2 ? "Jazz" : "Rock",fileURL:URL(fileURLWithPath:"/test/\(i).flac"))
        }
        let snapshot = SmartSnapshot(local:local,remote:[],scope:"test",favorites:[],recent:[:],books:.init(),history:[:],playbackFormats:[:],details:[:])
        let matches = try RadioStation.recommendations(seed,snapshot:snapshot)
        precondition(matches.first?.level == .preferred && !matches.contains { $0.name == "Other" })
        var station = RadioStation(choices:matches)
        station.put("Peer",level:.excluded)
        station.put("New",level:.excluded)
        station.put("Other")
        station.put("lucia")
        precondition(station.choices.first?.level == .preferred)
        station.save(seed,defaults:db)
        precondition(RadioStation.saved("LUCIA",defaults:db)?.choices == station.choices)
        precondition(RadioStation.saved("Peer",defaults:db) == nil)
        let now = Date()
        let plan = try mix.plan(snapshot,variation:0,now:now,station:station)
        precondition(plan.tracks.count == 30 && plan.tracks.first?.artist == seed)
        precondition(!plan.pool.contains { ["Peer","New"].contains($0.artist) })
        precondition(plan.pool.contains { $0.artist == "Other" })
        let empty = try mix.plan(snapshot,variation:1,now:now,station:RadioStation(choices:[]))
        precondition(empty.tracks.isEmpty)
        var tiny = RadioPlan(tracks:[local[0]],pool:[local[0]])
        let none = try tiny.refill(tiny.tracks)
        precondition(none.isEmpty)
        let player = PlayerController()
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey:"radio_continuous")
        defer { defaults.set(previous,forKey:"radio_continuous") }
        defaults.set(false,forKey:"radio_continuous")
        player.startRadio(seed,plan:plan,at:plan.tracks.last!)
        await player.radioWork?.value
        precondition(player.queue.count == 30)
        player.endRadio()
        player.starts = 0
        defaults.set(true,forKey:"radio_continuous")
        player.startRadio(seed,plan:plan,at:plan.tracks[0])
        for _ in 0..<6 {
            let size = player.queue.count
            player.currentQueueIndex = size-6
            await player.radioWork?.value
            await player.radioWork?.value
            precondition(player.currentQueueIndex <= 80 && player.upcomingTracks.count == 25)
            precondition(Set(player.queue.suffix(20).map(\.id)).count == 20)
            precondition(player.generated.count == player.queue.count)
        }
        let current = player.currentTrack!
        let duplicate = player.upcomingTracks[0]
        player.addToQueue([duplicate])
        player.playNext([local[1]])
        player.moveUpcoming(fromOffsets:IndexSet(integer:player.upcomingTracks.count-1),toOffset:0)
        player.playing = false
        let old = player.radioSession
        player.scheduleRadio()
        precondition(player.updateRadio(plan,session:old))
        await player.radioWork?.value
        precondition(!player.updateRadio(plan,session:old))
        precondition(player.currentTrack == current && player.starts == 1 && !player.playing && player.elapsed == 15)
        precondition(Array(player.upcomingTracks.prefix(2)) == [duplicate,local[1]])
        precondition(player.upcomingTracks.filter { $0.id == duplicate.id }.count == 1)
        player.currentQueueIndex = player.queue.count-2
        let before = player.queue
        player.endRadio()
        await Task.yield()
        precondition(player.queue == before && player.radioSeed == nil)
        player.startRadio(seed,plan:plan,at:plan.tracks[0])
        player.clearUpcoming()
        precondition(player.radioSeed == nil && player.upcomingTracks.isEmpty)
        print("PASS station storage, exclusions, genre override, 6 refills, history bound, manual duplicate, move, paused edit, stale session, end and clear")
    }
}
