import Foundation
import Combine
import AVFoundation

enum SmartLabels {
    static let sources = [String(localized: "Both libraries"), String(localized: "Local"), String(localized: "Streaming")]
    static let modes = [String(localized: "Match all"), String(localized: "Match any")]
    static let orders = [String(localized: "Artist and album"), String(localized: "Title"), String(localized: "Newest added"), String(localized: "Last played"), String(localized: "Most played"), String(localized: "Highest rated"), String(localized: "Random")]
    static let presets = [String(localized: "Recently Added"), String(localized: "Most Played"), String(localized: "Never Played"), String(localized: "Forgotten Favorites"), String(localized: "Recently Played"), String(localized: "Random 100"), String(localized: "High-Resolution Audio"), String(localized: "Surround Sound")]
    static let fields = [String(localized: "Title"), String(localized: "Artist"), String(localized: "Album artist"), String(localized: "Album"), String(localized: "Genre"), String(localized: "Audio format"), String(localized: "Year"), String(localized: "Decade (e.g. 1980)"), String(localized: "Date added (days ago)"), String(localized: "Last played (days ago)"), String(localized: "Play count"), String(localized: "Rating (0–5)"), String(localized: "Duration (seconds)"), String(localized: "Channels"), String(localized: "Sample rate (Hz)"), String(localized: "Bit depth"), String(localized: "Favorite"), String(localized: "Content"), String(localized: "Availability")]
    static let ops = [String(localized: "Is"), String(localized: "Is not"), String(localized: "Contains"), String(localized: "Does not contain"), String(localized: "Starts with"), String(localized: "Does not start with"), String(localized: "Equals"), String(localized: "Does not equal"), String(localized: "Greater than"), String(localized: "Less than"), String(localized: "At least"), String(localized: "At most"), String(localized: "Between"), String(localized: "Exclude at least"), String(localized: "Exclude at most"), String(localized: "Exclude between")]
    static let flags = [String(localized: "No"), String(localized: "Yes"), String(localized: "Music"), String(localized: "Audiobooks"), String(localized: "Downloaded"), String(localized: "Streaming")]
}

struct SmartRule: Codable, Identifiable, Sendable {
    enum Op: String, Codable { case IS, CONTAINS, STARTS, GT, LT, MIN, MAX, RANGE }
    var id = UUID()
    var field: Int
    var op: Op = .IS
    var value = ""
    var upper = ""
    var excluded = false

    static let comparisons: [(Op,Bool)] = [
        (.IS,false),(.IS,true),(.CONTAINS,false),(.CONTAINS,true),(.STARTS,false),(.STARTS,true),
        (.IS,false),(.IS,true),(.GT,false),(.LT,false),(.MIN,false),(.MAX,false),(.RANGE,false),
        (.MIN,true),(.MAX,true),(.RANGE,true)
    ]
    private static func number(_ raw:String) -> Double? {
        Double(raw.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:"."))
    }
    var choices: Range<Int> { field < 6 ? 0..<6 : field < 16 ? 6..<16 : 0..<2 }
    var comparison: Int { choices.first { Self.comparisons[$0] == (op,excluded) } ?? choices.lowerBound }
    var valid: Bool {
        guard (0...18).contains(field), Self.comparisons[comparison] == (op,excluded) else { return false }
        if field < 6 { return !SongKey.normalized(value).isEmpty }
        if field >= 16 { return value == "0" || value == "1" }
        guard let x = Self.number(value), x.isFinite, x >= 0, field != 11 || x <= 5 else { return false }
        if op != .RANGE { return true }
        guard let y = Self.number(upper) else { return false }
        return y.isFinite && y >= x && (field != 11 || y <= 5)
    }
    var description: String {
        let text = field >= 16 ? SmartLabels.flags[(field-16)*2 + (value == "1" ? 1 : 0)] : value
        return [SmartLabels.fields[field],SmartLabels.ops[comparison],text].joined(separator: " ")
            + (op == .RANGE ? " – " + upper : "")
    }

    func matches(_ row: SmartRow, now: Date) -> Bool {
        let t = row.track
        if field < 6 {
            let strings: [String]
            switch field {
            case 0: strings = [t.title]
            case 1: strings = [t.artist]
            case 2: strings = [t.albumArtist]
            case 3: strings = [t.album]
            case 4: strings = row.genres
            default: strings = [row.format]
            }
            let needle = SongKey.normalized(value)
            return strings.contains {
                let s = SongKey.normalized($0)
                guard !s.isEmpty else { return false }
                switch op {
                case .IS: return s == needle
                case .CONTAINS: return s.contains(needle)
                case .STARTS: return s.hasPrefix(needle)
                default: return false
                }
            }
        }
        func age(_ date: Date?) -> Double? { date.map { max(0, floor(now.timeIntervalSince($0)/86400)) } }
        let n: Double?
        switch field {
        case 6: n = t.releaseYear > 0 ? Double(t.releaseYear) : nil
        case 7: n = t.releaseYear > 0 ? Double(t.releaseYear / 10 * 10) : nil
        case 8: n = age(row.added)
        case 9: n = age(row.history.last)
        case 10: n = Double(row.history.count)
        case 11: n = Double(row.history.rating ?? 0)
        case 12: n = t.duration > 0 ? t.duration : nil
        case 13: n = row.audio.channels.map(Double.init)
        case 14: n = row.audio.rate.map(Double.init)
        case 15: n = row.audio.bits.map(Double.init)
        case 16: n = row.favorite ? 1 : 0
        case 17: n = row.book ? 1 : 0
        case 18: n = row.downloaded ? 0 : 1
        default: return false
        }
        guard let n, let x = Self.number(value) else { return false }
        switch op {
        case .IS: return n == x
        case .GT: return n > x
        case .LT: return n < x
        case .MIN: return n >= x
        case .MAX: return n <= x
        case .RANGE: return n >= x && n <= (Self.number(upper) ?? -.infinity)
        default: return false
        }
    }
}

struct SmartList: Codable, Identifiable, Sendable {
    var id = UUID()
    var name = ""
    var source = 0
    var any = false
    var order = 0
    var limit = 0
    var rules: [SmartRule] = []
    var valid: Bool {
        !SongKey.normalized(name).isEmpty && (0...2).contains(source) && (0...6).contains(order)
            && limit >= 0 && rules.allSatisfy(\.valid)
    }
    static var templates: [Self] {
        SmartLabels.presets.enumerated().map { i, name in
            var list = Self(id: UUID(uuidString:"41700000-0000-4000-8000-00000000000\(i)")!,name:name)
            switch i {
            case 0: list.order = 2; list.limit = 100; list.rules = [.init(field:8,op:.MIN,value:"0")]
            case 1: list.order = 4; list.limit = 100; list.rules = [.init(field:10,op:.GT,value:"0")]
            case 2: list.rules = [.init(field:10,value:"0")]
            case 3: list.rules = [.init(field:16,value:"1"),.init(field:9,op:.MAX,value:"89",excluded:true)]
            case 4: list.order = 3; list.limit = 100; list.rules = [.init(field:9,op:.MIN,value:"0")]
            case 5: list.order = 6; list.limit = 100
            case 6: list.any = true; list.rules = [.init(field:14,op:.GT,value:"48000"),.init(field:15,op:.GT,value:"16")]
            default: list.rules = [.init(field:13,op:.MIN,value:"6")]
            }
            return list
        }
    }
    func evaluate(_ input: [SmartRow], now: Date = Date()) -> [Track] {
        let include = rules.filter { !$0.excluded }, veto = rules.filter(\.excluded)
        var matches = input.filter { item in
            guard !veto.contains(where: { $0.matches(item, now:now) }) else { return false }
            return include.isEmpty || (any ? include.contains { $0.matches(item,now:now) } : include.allSatisfy { $0.matches(item,now:now) })
        }
        if order == 6 { matches.shuffle() }
        else {
            matches.sort { a,b in
                let x = a.track, y = b.track
                switch order {
                case 1 where x.title != y.title: return x.title.localizedStandardCompare(y.title) == .orderedAscending
                case 2 where a.added != b.added: return (a.added ?? .distantPast) > (b.added ?? .distantPast)
                case 3 where a.history.last != b.history.last: return (a.history.last ?? .distantPast) > (b.history.last ?? .distantPast)
                case 4 where a.history.count != b.history.count: return a.history.count > b.history.count
                case 5 where (a.history.rating ?? 0) != (b.history.rating ?? 0): return (a.history.rating ?? 0) > (b.history.rating ?? 0)
                default: return (x.albumArtist,x.album,x.discNumber,x.trackNumber,x.title) < (y.albumArtist,y.album,y.discNumber,y.trackNumber,y.title)
                }
            }
        }
        return matches.prefix(limit > 0 ? limit : matches.count).map(\.track)
    }
}

struct SmartHistory: Codable, Sendable {
    var count = 0
    var last: Date?
    var rating: Int?
}
struct SmartAudio: Codable, Hashable, Sendable {
    var channels: Int?
    var rate: Int?
    var bits: Int?
    var size: Int64?
    static func read(_ track: Track) -> Self? {
        guard let url = track.fileURL, url.isFileURL else { return nil }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let file = try? AVAudioFile(forReading:url) else { return nil }
        let f = file.fileFormat
        let bits = Int(f.streamDescription.pointee.mBitsPerChannel)
        return Self(channels:Int(f.channelCount),rate:Int(f.sampleRate),
                    bits: bits > 0 ? bits : (f.settings[AVEncoderBitDepthHintKey] as? Int),size:track.sourceByteSize)
    }
}
struct SmartRow: Sendable {
    let track: Track
    let added: Date?
    let history: SmartHistory
    let genres: [String]
    let format: String
    let audio: SmartAudio
    let favorite: Bool
    let book: Bool
    let downloaded: Bool
}

struct SmartSnapshot: Sendable {
    let local: [Track]
    let remote: [RemoteTrackItem]
    let scope: String
    let favorites: Set<UUID>
    let recent: [UUID:Date]
    let books: AudiobookAlbumSelection
    let history: [String:SmartHistory]
    let playbackFormats: [UUID:SmartAudio]
    let details: [UUID:SmartAudio]

    func rows(source: Int) throws -> [SmartRow] {
        var index = [SongKey:[Int]]()
        var rows = [SmartRow]()
        func append(_ track: Track, _ item: RemoteTrackItem?, _ downloaded: Bool) {
            var h = history[SmartPlaylistStore.key(track,scope:scope)] ?? SmartHistory()
            let last = item == nil ? recent[track.id] : item?.lastPlayed
            if let last { h.last = max(last,h.last ?? last) }
            h.count = max(h.count,item?.playCount ?? 0,h.last == nil ? 0 : 1)
            if h.rating == nil { h.rating = item?.userRating }
            let tags = (item?.genres ?? []) + [track.genre ?? ""]
            let ext = item?.fileExtension ?? (item == nil ? track.fileURL?.pathExtension : nil) ?? ""
            let key = AudiobookAlbumSelection.key(albumArtist:track.albumArtist,album:track.album)
            let excluded = (item == nil ? books.excluded : books.remoteExcluded).contains(key)
            let tagged = tags.contains { ["audiobook","audio book","audiobooks","audio books","audio-book","audio-books"].contains(SongKey.normalized($0)) }
            let book = books.contains(key,local:item == nil) || (!excluded && (tagged || ext.lowercased() == "m4b"))
            let cached = details[track.id]?.size == track.sourceByteSize ? details[track.id] : playbackFormats[track.id]
            let info = item?.technical ?? (cached?.size == track.sourceByteSize ? cached : nil) ?? SmartAudio()
            rows.append(.init(track:track,added:item == nil ? track.dateAdded : item?.dateAdded,history:h,
                              genres:tags,format:ext,audio:info,favorite:item?.isFavorite ?? favorites.contains(track.id),
                              book:book,downloaded:downloaded))
        }
        for t in local where t.fileURL?.isFileURL == true {
            try Task.checkCancellation()
            if let k = SongKey(t) { index[k,default:[]].append(t.trackNumber) }
            if source != 2 { append(t,nil,true) }
        }
        if source != 1 {
            for item in remote where item.streamURL.scheme != "resonance-cache" {
                try Task.checkCancellation()
                let present = SongKey(item).flatMap { index[$0] }?.contains { SongKey.compatible($0,item.trackNumber) } == true
                if source == 0 && present { continue }
                var track = item.asTrack(artworkData:nil)
                track.remoteArtworkSource = RemoteArtworkSource(url:item.artworkURL,base64:item.artworkBase64)
                append(track,item,present)
            }
        }
        return rows
    }
}

@MainActor final class SmartPlaylistStore: ObservableObject {
    @Published var ratingNotice: String?
    @Published private(set) var definitions: [UUID:SmartList]
    @Published private(set) var overrides: [UUID:SmartList]
    private(set) var history: [String:SmartHistory]
    private(set) var details: [UUID:SmartAudio]
    @Published var expanded: Bool { didSet { defaults.set(expanded,forKey:"smart.expanded") } }
    private let defaults: UserDefaults
    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        expanded = defaults.object(forKey:"smart.expanded") as? Bool ?? true
        func load<T:Decodable>(_ key:String, _ fallback:T) -> T {
            defaults.data(forKey:key).flatMap { try? JSONDecoder().decode(T.self,from:$0) } ?? fallback
        }
        definitions = load("smart.v1.custom",[UUID:SmartList]()).filter { $0.value.valid }
        overrides = load("smart.v1.overrides",[UUID:SmartList]()).filter { $0.value.valid }
        history = load("smart.v1.history",[:])
        details = load("smart.v1.audio",[:])
    }
    private func persist<T:Encodable>(_ value:T,_ key:String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data,forKey:"smart.v1."+key) }
    }
    func save(_ list:SmartList) {
        guard list.valid else { return }
        if SmartList.templates.contains(where: { $0.id == list.id }) {
            overrides[list.id] = list
            persist(overrides,"overrides")
        } else { definitions[list.id] = list; persist(definitions,"custom") }
    }
    func remove(_ id: UUID) {
        if definitions.removeValue(forKey:id) != nil { persist(definitions,"custom") }
        else { overrides[id] = nil; persist(overrides,"overrides") }
    }
    nonisolated static func key(_ track:Track, scope:String) -> String {
        if track.isRemote || track.replayGainSourceID != nil && track.fileURL?.isFileURL != true {
            return "remote|" + scope + "|" + (track.replayGainSourceID ?? track.id.uuidString)
        }
        return "local|" + track.id.uuidString
    }
    // Decoder facts supplement, but never suppress, explicit header reads.
    private var playbackFormats = [UUID:SmartAudio]()
    func rememberFormat(_ track: Track, channels: Int, rate: Double? = nil) {
        guard track.fileURL?.isFileURL == true, channels > 0 else { return }
        var data = playbackFormats[track.id] ?? SmartAudio()
        if data.size != track.sourceByteSize { data = SmartAudio(size:track.sourceByteSize) }
        data.channels = channels
        if let rate, rate.isFinite, rate > 0 { data.rate = Int(rate) }
        playbackFormats[track.id] = data
    }
    func started(_ track:Track, remote:RemoteLibraryStore, recent:Date?) {
        let k = Self.key(track,scope:remote.smartScope)
        var h = history[k] ?? SmartHistory()
        let previous = track.isRemote ? remote.tracks.first { $0.id == track.id } : nil
        h.count = max(h.count,previous?.playCount ?? 0,(track.isRemote ? previous?.lastPlayed : recent) == nil ? 0 : 1) + 1
        h.last = Date()
        history[k] = h
        persist(history,"history")
    }
    func rate(_ track:Track, stars:Int, scope:String) {
        history[Self.key(track,scope:scope),default:SmartHistory()].rating = stars
        persist(history,"history")
    }
    func snapshot(_ library:LibraryStore,_ remote:RemoteLibraryStore,_ player:PlayerController) -> SmartSnapshot {
        SmartSnapshot(local:library.tracks,remote:remote.tracks,scope:remote.smartScope,
                      favorites:library.favoriteTrackIDs,recent:library.recentPlayDates,books:player.audiobookSelection,
                      history:history,playbackFormats:playbackFormats,details:details)
    }
    func readHeaders(_ tracks:[Track], progress:(Int,Int,Int)->Void) async {
        let todo = tracks.filter { $0.fileURL?.isFileURL == true && details[$0.id]?.size != $0.sourceByteSize }
        var failed = 0
        defer { persist(details,"audio") }
        for (i,t) in todo.enumerated() {
            if Task.isCancelled { break }
            if let data = await Task.detached(priority:.utility,operation:{ SmartAudio.read(t) }).value { details[t.id] = data }
            else { failed += 1 }
            if i % 20 == 0 || i+1 == todo.count { progress(i+1,todo.count,failed) }
        }
        if todo.isEmpty { progress(0,0,0) }
    }
}
