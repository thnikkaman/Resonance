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

struct RatingTarget {
    let track: Track
    let scope: String
    let anchor: CGRect?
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
    var history: SmartHistory
    let genres: [String]
    let format: String
    let audio: SmartAudio
    var favorite: Bool
    let book: Bool
    let downloaded: Bool
}

struct SmartSnapshot: Sendable {
    let local: [Track]
    var remote: [RemoteTrackItem]
    let scope: String
    let favorites: Set<UUID>
    let recent: [UUID:Date]
    let books: AudiobookAlbumSelection
    let history: [String:SmartHistory]
    let playbackFormats: [UUID:SmartAudio]
    let details: [UUID:SmartAudio]

    func rows(source: Int, mixing: Bool = false) throws -> [SmartRow] {
        var localIDs = [UUID:Int]()
        var index = [SongKey:[(number:Int,row:Int)]]()
        var rows = [SmartRow]()
        func facts(_ track: Track, _ item: RemoteTrackItem?) -> SmartHistory {
            var h = history[SmartPlaylistStore.key(track,scope:scope)] ?? SmartHistory()
            let last = item == nil ? recent[track.id] : item?.lastPlayed
            if let last { h.last = max(last,h.last ?? last) }
            h.count = max(h.count,item?.playCount ?? 0,h.last == nil ? 0 : 1)
            if h.rating == nil { h.rating = item?.userRating }
            return h
        }
        func append(_ track: Track, _ item: RemoteTrackItem?, _ downloaded: Bool) {
            let h = facts(track,item)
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
            if !mixing && source != 1 {
                // Streaming-only rules use the match for availability, never for playback.
                localIDs[t.id] = rows.count
                if let k = SongKey(t) { index[k,default:[]].append((t.trackNumber,rows.count)) }
            }
            if source != 2 { append(t,nil,true) }
        }
        if source != 1 {
            for item in remote where item.streamURL.scheme != "resonance-cache" {
                try Task.checkCancellation()
                // Downloads inherit the server UUID even if embedded tags differ.
                let match = mixing ? nil : localIDs[item.id] ?? SongKey(item).flatMap { key in
                    index[key]?.first { SongKey.compatible($0.number,item.trackNumber) }?.row
                }
                if source == 0, let match {
                    // Keep local playback, artwork and file facts. Preserve remote reasons
                    // for recommending the recording without adding duplicate plays.
                    let remoteHistory = facts(item.asTrack(artworkData:nil),item)
                    var h = rows[match].history
                    if let date = remoteHistory.last { h.last = max(h.last ?? date,date) }
                    h.count = max(h.count,remoteHistory.count)
                    if h.rating == nil { h.rating = remoteHistory.rating }
                    rows[match].history = h
                    if item.isFavorite { rows[match].favorite = true }
                    continue
                }
                var track = item.asTrack(artworkData:nil)
                track.remoteArtworkSource = RemoteArtworkSource(url:item.artworkURL,base64:item.artworkBase64)
                append(track,item,match != nil)
            }
        }
        return rows
    }
}

@MainActor final class SmartPlaylistStore: ObservableObject {
    @Published var mixExpanded: Bool { didSet { defaults.set(mixExpanded, forKey:"mix.expanded") } }
    @Published var ratingTarget: RatingTarget?
    @Published private(set) var ratingRevision = 0
    @Published var ratingNotice: String?
    @Published private(set) var definitions: [UUID:SmartList]
    @Published private(set) var overrides: [UUID:SmartList]
    private(set) var history: [String:SmartHistory]
    private(set) var details: [UUID:SmartAudio]
    @Published var expanded: Bool { didSet { defaults.set(expanded,forKey:"smart.expanded") } }
    private let defaults: UserDefaults
    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mixExpanded = defaults.bool(forKey:"mix.expanded")
        expanded = defaults.bool(forKey:"smart.expanded")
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
        if let url = track.fileURL, ["meikyo-nav","meikyo-plex","meikyo-jellyfin","meikyo-smb","meikyo-dav"].contains(url.scheme) {
            return "server|" + track.id.uuidString
        }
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
        guard (0...5).contains(stars) else { return }
        history[Self.key(track,scope:scope),default:SmartHistory()].rating = stars
        ratingRevision &+= 1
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

struct RadioArtist: Identifiable, Sendable {
    let id: String
    let name: String

    static func key(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in:.whitespacesAndNewlines)
        var result = String.UnicodeScalarView()
        var vowel = false
        for scalar in trimmed.decomposedStringWithCanonicalMapping.unicodeScalars {
            if scalar.properties.canonicalCombiningClass == .notReordered {
                vowel = "AEIOUYaeiouy".unicodeScalars.contains(scalar)
            } else if vowel && [0x300,0x301,0x302,0x308].contains(scalar.value) {
                continue
            }
            result.append(scalar)
        }
        return String(result).precomposedStringWithCanonicalMapping.lowercased()
    }

    static func isBook(_ genre: String) -> Bool {
        genre.lowercased().filter { $0 != " " && $0 != "-" }.contains("audiobook")
    }

    static func index(local: [Track], remote: [RemoteTrackItem]) throws -> [Self] {
        var names = [String:String]()
        func add(_ name: String, genre: String?) throws {
            try Task.checkCancellation()
            guard !isBook(genre ?? "") else { return }
            let id = key(name)
            if !id.isEmpty && names[id] == nil { names[id] = name.trimmingCharacters(in:.whitespacesAndNewlines) }
        }
        for t in local { try add(t.artist, genre:t.genre) }
        for t in remote where t.genres?.contains(where:isBook) != true { try add(t.artist, genre:t.genre) }
        return names.map { Self(id:$0.key,name:$0.value) }.sorted { $0.id.utf16.lexicographicallyPrecedes($1.id.utf16) }
    }

    static func matches(_ artists: [Self], query:String) -> [Self] {
        let needle = key(query)
        return needle.isEmpty ? artists : artists.filter { $0.id.contains(needle) }
    }
}

enum RadioLevel: Int, Codable, Sendable { case excluded, included, preferred }

struct RadioChoice: Codable, Identifiable, Equatable, Sendable {
    let name: String
    var level: RadioLevel
    var id: String { RadioArtist.key(name) }
}

struct RadioStation: Codable, Sendable {
    var choices: [RadioChoice]
    static func key(_ name:String) -> String { "radio_station_v1." + RadioArtist.key(name) }
    static func saved(_ seed:String, defaults:UserDefaults = .standard) -> Self? {
        guard let data = defaults.data(forKey:key(seed)) else { return nil }
        return try? JSONDecoder().decode(Self.self,from:data)
    }
    func save(_ seed:String, defaults:UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data,forKey:Self.key(seed)) }
    }
    static var discovery:Int { UserDefaults.standard.object(forKey:"radio_discovery") as? Int ?? 1 }
    mutating func put(_ name:String, level:RadioLevel? = nil) {
        let id = RadioArtist.key(name)
        if let i = choices.firstIndex(where:{ $0.id == id }) {
            choices[i].level = level ?? (choices[i].level == .preferred ? .preferred : .included)
        } else { choices.append(RadioChoice(name:name,level:level ?? .included)) }
    }

    static func recommendations(_ seed:String, snapshot:SmartSnapshot) throws -> [RadioChoice] {
        let key = RadioArtist.key(seed)
        var names = [String:String](), counts = [String:[String:Int]](), genres = [String:Int]()
        var reach = [String:Int]()
        for row in try snapshot.rows(source:0,mixing:true) {
            try Task.checkCancellation()
            guard !row.book, !row.genres.contains(where:RadioArtist.isBook) else { continue }
            let artist = RadioArtist.key(row.track.artist)
            let matches = artist == key || RadioArtist.key(row.track.albumArtist) == key
            for genre in Set(row.genres.map(SongKey.normalized)) where !genre.isEmpty && genre != "unknown" {
                if matches { genres[genre,default:0] += 1 }
                guard !artist.isEmpty else { continue }
                if counts[artist]?[genre] == nil { reach[genre,default:0] += 1 }
                counts[artist,default:[:]][genre,default:0] += 1
                if names[artist] == nil { names[artist] = row.track.artist }
            }
        }
        var scores = [(String,Double)]()
        for (artist,tags) in counts where artist != key {
            try Task.checkCancellation()
            let total = Double(tags.values.reduce(0,+)+2)
            var score = 0.0
            for tag in tags.keys.sorted() {
                if let amount = genres[tag] {
                    score += sqrt(Double(amount)*Double(tags[tag] ?? 0)/total)/log1p(Double(reach[tag] ?? 1))
                }
            }
            if score > 0 { scores.append((artist,score)) }
        }
        scores.sort { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
        return [RadioChoice(name:seed,level:.preferred)] + scores.map { RadioChoice(name:names[$0.0] ?? $0.0,level:.included) }
    }
}

struct RadioPlan: Sendable {
    let tracks: [Track]
    var pool: [Track]
    mutating func refill(_ recent:[Track],excluding blocked:Set<UUID> = []) throws -> [Track] {
        var last = [UUID:Int]()
        for (i,t) in recent.suffix(80).enumerated() { last[t.id] = i }
        var result = [Track](), used = blocked
        var prior = recent.last
        while result.count < 20 {
            try Task.checkCancellation()
            var best:Int?, rank = Int.max
            let artist = prior.map { RadioArtist.key($0.artist) }
            for (i,t) in pool.enumerated() where !used.contains(t.id) && t.id != prior?.id {
                let order = (last[t.id] ?? -1) + 1
                if order * 2 >= rank { continue }
                let score = order * 2 + (RadioArtist.key(t.artist) == artist ? 1 : 0)
                if score < rank { rank = score; best = i }
                if score == 0 { break }
            }
            guard let best else { break }
            let next = pool[best]
            result.append(next)
            used.insert(next.id)
            prior = next
        }
        used.subtract(blocked)
        pool.removeAll { used.contains($0.id) }
        pool.append(contentsOf:result)
        return result
    }
}

enum MixKind: Int, CaseIterable, Codable, Sendable {
    case daily, onRepeat, rediscover, deep, hidden, favorites, radio
}

struct PersonalizedMix: Hashable, Codable, Sendable {
    let kind: MixKind
    var seedArtist = ""

    // Java Random's 48-bit sequence keeps identical snapshots in sync across platforms.
    private struct Draws {
        static let mask: Int64 = (1 << 48) - 1
        var state: Int64
        init(seed: Int64) { state = (seed ^ 0x5DEECE66D) & Self.mask }
        mutating func bits(_ n: Int) -> Int64 {
            state = (state &* 0x5DEECE66D &+ 11) & Self.mask
            return state >> (48 - n)
        }
        mutating func next() -> Double {
            let high = bits(26) << 27
            return Double(high + bits(27)) / 9007199254740992
        }
    }
    private struct Song {
        let track: Track
        let artist: String
        let genre: String
        var favorite = false
        var plays = 0
        var stars = 0
        var last: Int64 = 0
        var preference: Double {
            let bonus = (favorite ? 5 : 0) + max(0,stars - 3) * 2
            return Double(bonus) + min(4,log1p(Double(plays)))
        }
        mutating func merge(_ row: SmartRow) {
            favorite = favorite || row.favorite
            plays = max(plays,row.history.count)
            stars = max(stars,row.history.rating ?? 0)
            if let date = row.history.last, date > Date(timeIntervalSince1970:0) {
                last = max(last,Int64((date.timeIntervalSince1970 * 1000).rounded()))
            }
        }
    }

    func select(_ snapshot: SmartSnapshot, variation: Int, now: Date, zone: TimeZone = .current) throws -> [Track] {
        let saved = kind == .radio ? RadioStation.saved(seedArtist) : nil
        return try plan(snapshot,variation:variation,now:now,zone:zone,station:saved).tracks
    }

    func plan(_ snapshot:SmartSnapshot, variation:Int, now:Date, zone:TimeZone = .current,
              station:RadioStation?, discovery:Int = RadioStation.discovery) throws -> RadioPlan {
        let levels = Dictionary((station?.choices ?? []).map { ($0.id,$0.level) },uniquingKeysWith:{ _,b in b })
        // Keep both sources until their preference signals have been combined.
        var seen = Set<String>(), copies = [SongKey:[Int]](), songs = [Song]()
        var localIDs = [UUID:Int]()
        for row in try snapshot.rows(source:0, mixing:true) {
            try Task.checkCancellation()
            let t = row.track
            guard seen.insert(SmartPlaylistStore.key(t,scope:snapshot.scope)).inserted,
                  !row.book, !row.genres.contains(where:RadioArtist.isBook) else { continue }
            let local = t.fileURL?.isFileURL == true
            if !local, let i = localIDs[t.id] {
                songs[i].merge(row)
                continue
            }
            if let k = SongKey(t) {
                if let i = copies[k]?.first(where:{ SongKey.compatible(songs[$0].track.trackNumber,t.trackNumber) }) {
                    if local { localIDs[t.id] = i }
                    songs[i].merge(row)
                    continue
                }
                copies[k,default:[]].append(songs.count)
            }
            if local { localIDs[t.id] = songs.count }
            var song = Song(track:t,artist:RadioArtist.key(t.artist),genre:SongKey.normalized(t.genre ?? ""))
            song.merge(row)
            songs.append(song)
        }
        let seed = RadioArtist.key(seedArtist)
        var related = Set<String>(), artists = [String:Double](), genres = [String:Double]()
        for s in songs {
            try Task.checkCancellation()
            if s.artist == seed && !s.genre.isEmpty { related.insert(s.genre) }
            let p = s.preference
            if p > 0 {
                artists[s.artist,default:0] += p
                if !s.genre.isEmpty { genres[s.genre,default:0] += p }
            }
        }
        let ms = Int64((now.timeIntervalSince1970 * 1000).rounded())
        let day = Int64(floor(Double(ms + Int64(zone.secondsFromGMT(for:now)) * 1000) / 86400000))
        let hash = seed.utf16.reduce(Int32(0)) { $0 &* 31 &+ Int32($1) }
        let base = day &* 1000003 &+ Int64(variation) &* 9973
        var draws = Draws(seed:base &+ Int64(kind.rawValue * 331) &+ Int64(hash))
        var ranked = [(index:Int,score:Double)]()
        for (i,s) in songs.enumerated() {
            try Task.checkCancellation()
            if (1...2).contains(s.stars) && !s.favorite { continue }
            let age = s.last > 0 ? max(0,(ms - s.last) / 86400000) : Int64.max
            let artist = artists[s.artist,default:0]
            let affinity = 1 + log1p(artist) + 0.5 * log1p(genres[s.genre,default:0])
            let weight: Double
            switch kind {
            case .onRepeat:
                guard age < 30 && s.plays >= 2 else { continue }
                weight = log1p(Double(s.plays)) * 10 / Double(3 + age)
            case .rediscover:
                guard s.last > 0 && age >= 90 else { continue }
                weight = 1 + s.preference
            case .deep:
                guard artist >= 1, s.plays <= 1, !s.favorite, s.stars < 4 else { continue }
                weight = affinity
            case .hidden:
                guard s.plays == 0, !s.favorite, s.stars == 0 else { continue }
                weight = affinity
            case .favorites:
                guard s.favorite || s.stars >= 4 else { continue }
                weight = 1 + s.preference
            case .radio:
                if station != nil {
                    let fallback = RadioArtist.key(s.track.albumArtist) == seed ? levels[seed] : nil
                    guard let level = levels[s.artist] ?? fallback, level != .excluded else { continue }
                    var value = (level == .preferred ? 3.0 : 1.0) * (1 + s.preference / 4)
                    if discovery == 0 { value *= 1 + s.preference + (s.plays > 0 ? 3 : 0) }
                    if discovery == 2 { value *= s.plays == 0 && s.stars == 0 && !s.favorite ? 5 : 0.5 }
                    weight = value * (age < 1 ? 0.5 : 1)
                } else {
                    guard s.artist == seed || related.contains(s.genre) else { continue }
                    weight = s.artist == seed ? 5 : 1 + s.preference / 4
                }
            case .daily:
                weight = (affinity + (s.plays == 0 ? 2 : s.preference)) * (age < 1 ? 0.5 : 1)
            }
            ranked.append((i,-log(1 - draws.next()) / weight))
        }
        ranked.sort { $0.score < $1.score }
        let cap = kind == .radio ? 10 : 4
        var result = [Track](), counts = [String:Int]()
        var previous: String?
        while result.count < 30 && !ranked.isEmpty {
            try Task.checkCancellation()
            var next: Int?
            for i in ranked.indices {
                let artist = songs[ranked[i].index].artist
                if counts[artist,default:0] >= cap { continue }
                if next == nil { next = i }
                if previous != artist && (previous != nil || kind != .radio || artist == seed) {
                    next = i
                    break
                }
            }
            guard let next else { break }
            let pick = songs[ranked.remove(at:next).index]
            previous = pick.artist
            counts[pick.artist,default:0] += 1
            result.append(pick.track)
        }
        let pool = station == nil ? [] : ranked.map { songs[$0.index].track } + result
        return RadioPlan(tracks:result,pool:pool)
    }
}
