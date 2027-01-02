import Foundation
import CryptoKit

private func remoteOriginalFileName(fromPath path: String?) -> String? {
    guard let path, let part = path.replacingOccurrences(of: "\\", with: "/")
        .split(separator: "/", omittingEmptySubsequences: false).last else { return nil }
    return OriginalAudio.leaf(String(part).removingPercentEncoding ?? String(part))
}

struct RemoteLibraryManifest: Decodable, Sendable {
    let version: Int?
    let name: String?
    let tracks: [RemoteTrackRecord]
}

struct RemoteTrackRecord: Decodable, Sendable {
    let id: String?
    let title: String
    let artist: String
    let albumArtist: String?
    let album: String
    let trackNumber: Int?
    let discNumber: Int?
    let releaseYear: Int?
    let genre: String?
    let genres: [String]?
    let duration: Double?
    let fileSize: Int64?
    let fileName: String?
    let path: String
    let artwork: String?
    let artworkBase64: String?
}

struct RemoteTrackItem: Identifiable, Hashable, Codable, Sendable {
    var id: UUID
    var sourceID: String?
    let title: String
    let artist: String
    let albumArtist: String
    let album: String
    let trackNumber: Int
    let discNumber: Int
    let releaseYear: Int
    let genre: String?
    let genres: [String]?
    let duration: Double
    let fileSizeBytes: Int64
    let fileExtension: String?
    let originalFileName: String?
    var streamURL: URL
    var artworkURL: URL?
    let artworkBase64: String?
    let coverArtID: String?
    let starred: Bool?
    let dateAdded: Date?
    let lastPlayed: Date?
    var replayGain: ReplayGainTags? = nil
    var serverAlbumID: String? = nil
    var playCount: Int? = nil
    var userRating: Int? = nil
    var technical: SmartAudio? = nil
    var container:String? = nil
    var codec:String? = nil

    var isFavorite: Bool { starred == true }
    var albumKey: String {
        if let id = serverAlbumID?.nonEmpty { return "album|" + id }
        let owner = albumArtist.nonEmpty ?? artist
        return [SongKey.normalized(album), SongKey.normalized(owner), String(releaseYear)].joined(separator: "|")
    }

    func asTrack(artworkData: Data?) -> Track {
        var result = Track(
            id: id,
            title: title,
            artist: artist,
            albumArtist: albumArtist,
            album: album,
            trackNumber: trackNumber,
            discNumber: discNumber,
            releaseYear: releaseYear,
            genre: genre,
            duration: duration,
            fileURL: streamURL,
            artworkData: artworkData,
            artworkIsEmbedded: artworkData != nil,
            dateAdded: dateAdded ?? .distantPast,
            sourceByteSize: fileSizeBytes,
            replayGain: replayGain, replayGainSourceID: sourceID
        )
        result.serverFLAC = serverFLAC
        return result
    }

    var serverFLAC:Bool {
        fileExtension?.lowercased() == "flac" || originalFileName?.lowercased().hasSuffix(".flac") == true ||
        streamURL.pathExtension.lowercased() == "flac"
    }

    func asDownloadedTrack(at fileURL: URL, artworkData: Data? = nil) -> Track {
        Track(
            id: id,
            title: title,
            artist: artist,
            albumArtist: albumArtist,
            album: album,
            trackNumber: trackNumber,
            discNumber: discNumber,
            releaseYear: releaseYear,
            genre: genre,
            duration: duration,
            fileURL: fileURL,
            artworkData: artworkData,
            artworkIsEmbedded: artworkData != nil,
            dateAdded: dateAdded ?? .distantPast,
            sourceByteSize: fileSizeBytes
        )
    }

    func settingStarred(_ value: Bool) -> RemoteTrackItem {
        RemoteTrackItem(
            id: id,
            sourceID: sourceID,
            title: title,
            artist: artist,
            albumArtist: albumArtist,
            album: album,
            trackNumber: trackNumber,
            discNumber: discNumber,
            releaseYear: releaseYear,
            genre: genre,
            genres: genres,
            duration: duration,
            fileSizeBytes: fileSizeBytes,
            fileExtension: fileExtension,
            originalFileName: originalFileName,
            streamURL: streamURL,
            artworkURL: artworkURL,
            artworkBase64: artworkBase64,
            coverArtID: coverArtID,
            starred: value,
            dateAdded: dateAdded,
            lastPlayed: lastPlayed,
            replayGain: replayGain, serverAlbumID: serverAlbumID,
            playCount: playCount, userRating: userRating, technical: technical, container: container, codec: codec
        )
    }

    func settingLastPlayed(_ date: Date) -> RemoteTrackItem {
        RemoteTrackItem(
            id: id,
            sourceID: sourceID,
            title: title,
            artist: artist,
            albumArtist: albumArtist,
            album: album,
            trackNumber: trackNumber,
            discNumber: discNumber,
            releaseYear: releaseYear,
            genre: genre,
            genres: genres,
            duration: duration,
            fileSizeBytes: fileSizeBytes,
            fileExtension: fileExtension,
            originalFileName: originalFileName,
            streamURL: streamURL,
            artworkURL: artworkURL,
            artworkBase64: artworkBase64,
            coverArtID: coverArtID,
            starred: starred,
            dateAdded: dateAdded,
            lastPlayed: date,
            replayGain: replayGain, serverAlbumID: serverAlbumID,
            playCount: playCount, userRating: userRating, technical: technical, container: container, codec: codec
        )
    }

    func settingAlbumArtist(_ value: String) -> RemoteTrackItem {
        RemoteTrackItem(
            id: id,
            sourceID: sourceID,
            title: title,
            artist: artist,
            albumArtist: value,
            album: album,
            trackNumber: trackNumber,
            discNumber: discNumber,
            releaseYear: releaseYear,
            genre: genre,
            genres: genres,
            duration: duration,
            fileSizeBytes: fileSizeBytes,
            fileExtension: fileExtension,
            originalFileName: originalFileName,
            streamURL: streamURL,
            artworkURL: artworkURL,
            artworkBase64: artworkBase64,
            coverArtID: coverArtID,
            starred: starred,
            dateAdded: dateAdded,
            lastPlayed: lastPlayed,
            replayGain: replayGain, serverAlbumID: serverAlbumID,
            playCount: playCount, userRating: userRating, technical: technical, container: container, codec: codec
        )
    }
}

struct RemoteAlbum: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artist: String
    let tracks: [RemoteTrackItem]

    var artworkURL: URL? { tracks.compactMap(\.artworkURL).first }
    var artworkBase64: String? { tracks.compactMap(\.artworkBase64).first }
    var releaseYear: Int { tracks.map(\.releaseYear).filter { $0 > 0 }.min() ?? 0 }
}

extension RemoteTrackItem: LibrarySortItem {
    var browseGenre: LibraryGenre? {
        LibraryGenre(genre) ?? genres?.lazy.compactMap { LibraryGenre($0) }.first
    }
    var browseGenres: [LibraryGenre] {
        (genres ?? []).compactMap { LibraryGenre($0) } + [LibraryGenre(genre)].compactMap { $0 }
    }
    var browseDateAdded: Date? { dateAdded }
    var audiobookKey: String { AudiobookAlbumSelection.key(albumArtist: albumArtist, album: album) }
}

extension RemoteAlbum: LibrarySortItem {
    var browseGenre: LibraryGenre? { tracks.lazy.compactMap(\.browseGenre).first }
    var browseDateAdded: Date? { tracks.compactMap(\.dateAdded).min() }
}

struct RemoteArtist: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let albums: [RemoteAlbum]
    let genreSummary: String?

    var artworkURL: URL? { albums.compactMap(\.artworkURL).first }
    var artworkBase64: String? { albums.compactMap(\.artworkBase64).first }
    var tracks: [RemoteTrackItem] { albums.flatMap(\.tracks) }
}

struct RemotePlaylist: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let owner: String?
    let tracks: [RemoteTrackItem]

    var artworkURL: URL? { tracks.compactMap(\.artworkURL).first }
    var artworkBase64: String? { tracks.compactMap(\.artworkBase64).first }
    var duration: Double { tracks.reduce(0) { $0 + max(0, $1.duration) } }
}

private struct CachedRemoteTrack: Codable, Sendable {
    let id: UUID
    let sourceID: String
    let title: String
    let artist: String
    let albumArtist: String
    let album: String
    let trackNumber: Int
    let discNumber: Int
    let releaseYear: Int
    let genre: String?
    let genres: [String]?
    let duration: Double
    let fileSizeBytes: Int64
    let fileExtension: String?
    let originalFileName: String?
    let coverArtID: String?
    let starred: Bool?
    let dateAdded: Date?
    let lastPlayed: Date?
    var replayGain: ReplayGainTags? = nil
    var serverAlbumID: String? = nil
    var playCount: Int? = nil
    var userRating: Int? = nil
    var technical: SmartAudio? = nil

    init?(_ track: RemoteTrackItem) {
        guard let sourceID = track.sourceID?.nonEmpty else { return nil }
        self.id = track.id
        self.sourceID = sourceID
        self.title = track.title
        self.artist = track.artist
        self.albumArtist = track.albumArtist
        self.album = track.album
        self.trackNumber = track.trackNumber
        self.discNumber = track.discNumber
        self.releaseYear = track.releaseYear
        self.genre = track.genre
        self.genres = track.genres
        self.duration = track.duration
        self.fileSizeBytes = track.fileSizeBytes
        self.fileExtension = track.fileExtension
        self.originalFileName = track.originalFileName
        self.coverArtID = track.coverArtID
        self.starred = track.starred
        self.dateAdded = track.dateAdded
        self.lastPlayed = track.lastPlayed
        self.replayGain = track.replayGain
        self.serverAlbumID = track.serverAlbumID
        self.playCount = track.playCount
        self.userRating = track.userRating
        self.technical = track.technical
    }
}

private struct CachedRemoteCatalog: Codable, Sendable {
    let serverIdentity: String
    let serverName: String
    let savedAt: Date
    let albumFingerprint: String
    let tracks: [CachedRemoteTrack]

    private enum CodingKeys: String, CodingKey {
        case serverIdentity, serverName, savedAt, albumFingerprint, tracks
    }

    init(
        serverIdentity: String,
        serverName: String,
        savedAt: Date,
        albumFingerprint: String,
        tracks: [CachedRemoteTrack]
    ) {
        self.serverIdentity = serverIdentity
        self.serverName = serverName
        self.savedAt = savedAt
        self.albumFingerprint = albumFingerprint
        self.tracks = tracks
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        serverIdentity = try container.decodeIfPresent(String.self, forKey: .serverIdentity) ?? ""
        serverName = try container.decode(String.self, forKey: .serverName)
        savedAt = try container.decode(Date.self, forKey: .savedAt)
        albumFingerprint = try container.decode(String.self, forKey: .albumFingerprint)
        tracks = try container.decode([CachedRemoteTrack].self, forKey: .tracks)
    }
}

private struct CachedRemoteDisplaySnapshot: Codable, Sendable {
    let serverIdentity: String
    let serverName: String
    let savedAt: Date
    let tracks: [CachedRemoteTrack]

    private enum CodingKeys: String, CodingKey {
        case serverIdentity, serverName, savedAt, tracks
    }

    init(serverIdentity: String, serverName: String, savedAt: Date, tracks: [CachedRemoteTrack]) {
        self.serverIdentity = serverIdentity
        self.serverName = serverName
        self.savedAt = savedAt
        self.tracks = tracks
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        serverIdentity = try container.decodeIfPresent(String.self, forKey: .serverIdentity) ?? ""
        serverName = try container.decode(String.self, forKey: .serverName)
        savedAt = try container.decode(Date.self, forKey: .savedAt)
        tracks = try container.decode([CachedRemoteTrack].self, forKey: .tracks)
    }
}

private struct CachedManifestCatalog: Codable, Sendable {
    let serverIdentity: String
    let tracks: [RemoteTrackItem]
}

enum RemoteBrowseGrouping: String, CaseIterable, Identifiable {
    case artists = "Artists"
    case albumArtists = "Album Artists"
    case albums = "Albums"
    case songs = "Songs"
    case favorites = "Favorites"
    case recentlyAdded = "Recently Added"
    case recentlyPlayed = "Recently Played"
    var id: String { rawValue }
}

@MainActor
final class RemoteLibraryStore: ObservableObject {
    @Published private(set) var servers:[MusicServer] = []
    @Published private(set) var rebuilding = Set<String>()
    private var snapshots = [String:ServerSnapshot]()
    private var generations = [String:UUID]()
    private var folderWorkers = [String:Task<(ServerSnapshot,Data),Error>]()
    private var extrasRestored = false
    private(set) var primaryTracks:[RemoteTrackItem] = [] { didSet { publishServers() } }
    @Published private(set) var tracks: [RemoteTrackItem] = [] {
        didSet {
            trackRevision &+= 1
            // @Published sends its notification before didSet runs. Publish
            // the incremented revision separately so StreamingLibraryView's
            // browse snapshot task observes the new catalog instead of
            // retaining the previous server's artist/album projections.
            updateGenreIndex()
            invalidateBrowseSelection()
        }
    }
    @Published private(set) var serverName = "Remote Library"
    @Published private(set) var connectionStatus = "Not connected"
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var isLoading = false
    @Published private(set) var playlists: [RemotePlaylist] = []
    @Published private(set) var catalogSyncStatus = "No cached remote catalog"
    @Published private(set) var lastCatalogCheck: Date?
    @Published private(set) var browseRevisionForViews = 0
    @Published var playlistSearchText = ""
    @Published var grouping: RemoteBrowseGrouping = .artists {
        didSet { UserDefaults.standard.set(grouping.rawValue, forKey: Self.groupingPersistenceKey) }
    }
    @Published var sortDirection: SortDirection = .ascending {
        didSet { UserDefaults.standard.set(sortDirection.rawValue, forKey: "resonance.remoteLibrary.direction"); invalidateBrowseSelection() }
    }
    @Published var content: LibraryContent = .all {
        didSet { UserDefaults.standard.set(content.rawValue, forKey: "resonance.remoteLibrary.content"); invalidateBrowseSelection() }
    }
    @Published var genreID: String? {
        didSet { UserDefaults.standard.set(genreID, forKey: "resonance.remoteLibrary.genreID"); invalidateBrowseSelection() }
    }
    @Published var sort: LibrarySort? { didSet { UserDefaults.standard.set(sort?.rawValue, forKey: "resonance.remoteLibrary.sort"); invalidateBrowseSelection() } }
    @Published private(set) var genres: [LibraryGenre] = []
    @Published private(set) var taggedAudiobookAlbumKeys: Set<String> = []

    var hasConnectionIssue: Bool {
        guard !isLoading else { return false }
        let combined = "\(connectionStatus) \(catalogSyncStatus)".lowercased()
        return ["not connected", "failed", "error", "offline", "could not", "unable", "invalid", "denied", "no cached"]
            .contains { combined.contains($0) }
    }

    private var pendingSubsonicCache: CachedRemoteCatalog?
    private var cachedManifestIdentity: String?
    private var isDisplaySnapshotActive = false
    private var activeServerIdentity: String?
    private var lastAutomaticCatalogCheck: Date?
    private var playbackPreparationGeneration = 0
    private nonisolated static let cachedTracksURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("remote-library-cache.json")
    }()
    private nonisolated static let cachedSubsonicCatalogURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("remote-subsonic-catalog.json")
    }()
    private nonisolated static let cachedDisplaySnapshotURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("remote-library-display-cache.json")
    }()

    private struct BrowseCacheKey: Equatable, Sendable {
        let trackRevision: Int
        let sortDirection: String
        let groupCompilationArtists: Bool
        let filter: BrowseFilter?
        let sort: LibrarySort?
    }

    private struct BrowseFilter: Equatable, Sendable {
        let content: LibraryContent
        let genreID: String?
        let audiobookKeys: Set<String>

        func matchesGenre(_ track: RemoteTrackItem) -> Bool {
            guard let genreID else { return true }
            let genres = track.browseGenres
            return genreID.isEmpty ? genres.isEmpty : genres.contains { $0.id == genreID }
        }

        func isAudiobook(_ track: RemoteTrackItem) -> Bool {
            audiobookKeys.contains(track.audiobookKey)
        }
    }

    private enum BrowseNeed: Equatable, Sendable {
        case filtered
        case albums
        case artists
        case albumArtists

        var label: String {
            switch self {
            case .filtered: "filtered"
            case .albums: "albums"
            case .artists: "artists"
            case .albumArtists: "albumArtists"
            }
        }
    }

    private struct BrowseCache: Sendable {
        let key: BrowseCacheKey
        let filteredTracks: [RemoteTrackItem]
        var albums: [RemoteAlbum]?
        var artists: [RemoteArtist]?
        var albumArtists: [RemoteArtist]?

        func contains(_ need: BrowseNeed) -> Bool {
            switch need {
            case .filtered: true
            case .albums: albums != nil
            case .artists: artists != nil
            case .albumArtists: albumArtists != nil
            }
        }
    }

    private var audiobookKeys: Set<String> = []
    private var trackRevision = 0
    private var browseCache: BrowseCache?
    private var browsePrewarmTask: Task<BrowseCache, Never>?
    private var browsePrewarmTaskKey: BrowseCacheKey?
    private var browsePrewarmTaskNeed: BrowseNeed?
    private var didLoadCachedStartupState = false

    private struct CachedStartupState: Sendable {
        let subsonicCatalog: CachedRemoteCatalog?
        let subsonicDisplaySnapshot: CachedRemoteDisplaySnapshot?
        let manifestCatalog: CachedManifestCatalog?
        let legacyTracks: [RemoteTrackItem]?
    }

    private nonisolated static let groupingPersistenceKey = "resonance.remoteLibrary.grouping"

    init() {
        servers = Self.savedServers()
        sort = UserDefaults.standard.string(forKey: "resonance.remoteLibrary.sort").flatMap(LibrarySort.init(rawValue:))
        sortDirection = UserDefaults.standard.string(forKey: "resonance.remoteLibrary.direction").flatMap(SortDirection.init(rawValue:)) ?? .ascending
        content = UserDefaults.standard.string(forKey: "resonance.remoteLibrary.content").flatMap(LibraryContent.init(rawValue:)) ?? .all
        genreID = UserDefaults.standard.string(forKey: "resonance.remoteLibrary.genreID")
        grouping = UserDefaults.standard.string(forKey: Self.groupingPersistenceKey)
            .flatMap(RemoteBrowseGrouping.init(rawValue:)) ?? .artists
    }

    private nonisolated static func loadCachedStartupState() -> CachedStartupState {
        if let data = try? Data(contentsOf: Self.cachedSubsonicCatalogURL),
           let cached = try? JSONDecoder().decode(CachedRemoteCatalog.self, from: data) {
            let display: CachedRemoteDisplaySnapshot?
            if let displayData = try? Data(contentsOf: Self.cachedDisplaySnapshotURL) {
                display = try? JSONDecoder().decode(CachedRemoteDisplaySnapshot.self, from: displayData)
            } else {
                display = nil
            }
            return CachedStartupState(
                subsonicCatalog: cached,
                subsonicDisplaySnapshot: display,
                manifestCatalog: nil,
                legacyTracks: nil
            )
        } else if let data = try? Data(contentsOf: Self.cachedTracksURL),
                  let cached = try? JSONDecoder().decode(CachedManifestCatalog.self, from: data) {
            return CachedStartupState(
                subsonicCatalog: nil,
                subsonicDisplaySnapshot: nil,
                manifestCatalog: cached,
                legacyTracks: nil
            )
        } else if let data = try? Data(contentsOf: Self.cachedTracksURL),
                  let cached = try? JSONDecoder().decode([RemoteTrackItem].self, from: data) {
            return CachedStartupState(
                subsonicCatalog: nil,
                subsonicDisplaySnapshot: nil,
                manifestCatalog: nil,
                legacyTracks: cached
            )
        }
        return CachedStartupState(
            subsonicCatalog: nil,
            subsonicDisplaySnapshot: nil,
            manifestCatalog: nil,
            legacyTracks: nil
        )
    }

    private func loadCachedStartupStateIfNeeded() async {
        await restoreServers()
        guard !didLoadCachedStartupState else { return }
        didLoadCachedStartupState = true
        let state = await Task.detached(priority: .utility) {
            Self.loadCachedStartupState()
        }.value

        if let cached = state.subsonicCatalog {
            pendingSubsonicCache = cached
            if let display = state.subsonicDisplaySnapshot {
                primaryTracks = applyingFavorites(display.tracks.map(Self.displayTrack(from:)))
                isDisplaySnapshotActive = true
            }
            serverName = cached.serverName
            lastRefresh = cached.savedAt
            connectionStatus = tracks.isEmpty ? "Cached Navidrome catalog ready" : "Cached Navidrome library ready"
            catalogSyncStatus = "Cached catalog: \(cached.tracks.count) tracks"
        } else if let cached = state.manifestCatalog {
            cachedManifestIdentity = cached.serverIdentity
            primaryTracks = applyingFavorites(cached.tracks.compactMap(Self.secureManifestTrack))
            connectionStatus = tracks.isEmpty ? "Not connected" : "Cached manifest library available"
            catalogSyncStatus = tracks.isEmpty ? "No cached remote catalog" : "Cached manifest: \(tracks.count) tracks"
        } else if let cached = state.legacyTracks {
            // Legacy manifest caches have no server identity and must be
            // discarded the first time the active server is verified.
            tracks = cached.compactMap(Self.secureManifestTrack)
            connectionStatus = cached.isEmpty ? "Not connected" : "Legacy cached manifest library"
            catalogSyncStatus = tracks.isEmpty ? "No cached remote catalog" : "Legacy cached catalog pending verification"
        }
    }

    var filteredTracks: [RemoteTrackItem] { browseData(need: .filtered).filteredTracks }
    var browseAlbums: [RemoteAlbum] { browseData(need: .albums).albums ?? [] }
    var albums: [RemoteAlbum] { browseData(need: .albums, applyFilters: false).albums ?? [] }
    var catalogAlbumArtists: [RemoteArtist] { browseData(need: .albumArtists, applyFilters: false).albumArtists ?? [] }
    var artists: [RemoteArtist] { browseData(need: .artists, applyFilters: false).artists ?? [] }

    func artists(groupCompilationArtists: Bool) -> [RemoteArtist] {
        browseData(groupCompilationArtists: groupCompilationArtists, need: .artists).artists ?? []
    }

    func albumArtists(groupCompilationArtists: Bool) -> [RemoteArtist] {
        browseData(groupCompilationArtists: groupCompilationArtists, need: .albumArtists).albumArtists ?? []
    }

    func updateAudiobookSelection(_ selection: AudiobookAlbumSelection) {
        let updatedKeys = selection.marked.union(selection.remoteTagged.subtracting(selection.remoteExcluded))
        guard audiobookKeys != updatedKeys else { return }
        audiobookKeys = updatedKeys
        if content != .all { invalidateBrowseSelection() }
    }

    private func invalidateBrowseSelection() {
        browseCache = nil
        browseRevisionForViews &+= 1
    }

    private func updateGenreIndex() {
        var genresByID: [String: LibraryGenre] = [:]
        var taggedAlbums: Set<String> = []
        for track in tracks {
            for genre in track.browseGenres {
                if genresByID[genre.id].map({ genre.name < $0.name }) ?? true {
                    genresByID[genre.id] = genre
                }
                if genre.isAudiobook { taggedAlbums.insert(track.audiobookKey) }
            }
        }
        let sortedGenres = genresByID.values.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        if genres != sortedGenres { genres = sortedGenres }
        if taggedAudiobookAlbumKeys != taggedAlbums { taggedAudiobookAlbumKeys = taggedAlbums }
    }

    private func browseCacheKey(groupCompilationArtists: Bool, applyFilters: Bool) -> BrowseCacheKey {
        let filter = applyFilters && (content != .all || genreID != nil) ? BrowseFilter(
            content: content,
            genreID: genreID,
            audiobookKeys: content == .all ? [] : audiobookKeys
        ) : nil
        return BrowseCacheKey(
            trackRevision: trackRevision,
            sortDirection: sortDirection.rawValue,
            groupCompilationArtists: groupCompilationArtists,
            filter: filter,
            sort: applyFilters ? sort : nil
        )
    }

    func prewarmBrowseCache(
        groupCompilationArtists: Bool,
        grouping: RemoteBrowseGrouping
    ) async {
        let groupCompilations = (grouping == .artists || grouping == .albumArtists) && groupCompilationArtists
        let key = browseCacheKey(groupCompilationArtists: groupCompilations, applyFilters: true)
        let input = tracks
        guard !input.isEmpty else { return }
        let need: BrowseNeed
        switch grouping {
        case .artists: need = .artists
        case .albumArtists: need = .albumArtists
        case .albums: need = .albums
        default: need = .filtered
        }
        if let browseCache, browseCache.key == key, browseCache.contains(need) { return }

        if let browsePrewarmTask, browsePrewarmTaskKey == key, browsePrewarmTaskNeed == need {
            let cache = await browsePrewarmTask.value
            guard key == browseCacheKey(groupCompilationArtists: groupCompilations, applyFilters: true) else { return }
            browseCache = cache
            return
        }

        let startedAt = Date()
        let task = Task.detached(priority: .utility) {
            Self.makeBrowseCache(tracks: input, key: key, need: need)
        }
        browsePrewarmTask = task
        browsePrewarmTaskKey = key
        browsePrewarmTaskNeed = need
        let cache = await task.value

        guard key == browseCacheKey(groupCompilationArtists: groupCompilations, applyFilters: true) else { return }
        browseCache = cache
        ResonanceDiagnostics.shared.recordDeferred(
            "remote.browse.prewarm",
            details: [
                "durationMs": String(Int((Date().timeIntervalSince(startedAt) * 1000).rounded())),
                "trackCount": String(input.count),
                "projection": need.label
            ]
        )
    }

    private func browseData(
        groupCompilationArtists: Bool = false,
        need: BrowseNeed,
        applyFilters: Bool = true
    ) -> BrowseCache {
        let key = browseCacheKey(groupCompilationArtists: groupCompilationArtists, applyFilters: applyFilters)
        if var browseCache, browseCache.key == key {
            guard !browseCache.contains(need) else { return browseCache }
            Self.populate(&browseCache, tracks: tracks, need: need)
            self.browseCache = browseCache
            return browseCache
        }

        let cache = Self.makeBrowseCache(tracks: tracks, key: key, need: need)
        browseCache = cache
        return cache
    }

    private nonisolated static func makeBrowseCache(
        tracks: [RemoteTrackItem], key: BrowseCacheKey, need: BrowseNeed
    ) -> BrowseCache {
        let source = key.filter.map { filter in
            tracks.filter { filter.content.includes(isAudiobook: filter.isAudiobook($0)) && filter.matchesGenre($0) }
        } ?? tracks
        let direction = SortDirection(rawValue: key.sortDirection) ?? .ascending
        let ordered: [RemoteTrackItem]
        if let sort = key.sort {
            ordered = sort.ordered(source, direction: direction)
        } else {
            let sorted = source.sorted {
                ($0.artist, $0.album, $0.discNumber, $0.trackNumber, $0.title) <
                ($1.artist, $1.album, $1.discNumber, $1.trackNumber, $1.title)
            }
            ordered = direction == .ascending ? sorted : Array(sorted.reversed())
        }
        var cache = BrowseCache(key: key, filteredTracks: ordered)
        populate(&cache, tracks: tracks, need: need)
        return cache
    }

    private nonisolated static func populate(_ cache: inout BrowseCache, tracks: [RemoteTrackItem], need: BrowseNeed) {
        guard !cache.contains(need) else { return }
        let mixedArtistAlbumKeys = Self.compilationAlbumKeys(in: tracks)
        switch need {
        case .filtered:
            break
        case .albums:
            let source = albumTracks(tracks, filter: cache.key.filter, variousAlbumKeys: mixedArtistAlbumKeys)
            let albums = makeAlbums(
                from: source,
                variousAlbumKeys: mixedArtistAlbumKeys,
                sortDirectionRawValue: cache.key.sortDirection
            )
            let direction = SortDirection(rawValue: cache.key.sortDirection) ?? .ascending
            cache.albums = cache.key.sort?.ordered(albums, direction: direction) ?? albums
        case .artists, .albumArtists:
            let variousAlbumKeys = cache.key.groupCompilationArtists ? mixedArtistAlbumKeys : []
            let source = albumTracks(tracks, filter: cache.key.filter, variousAlbumKeys: variousAlbumKeys)
            let artists = remoteArtists(
                usingAlbumArtist: need == .albumArtists,
                from: source,
                variousAlbumKeys: variousAlbumKeys,
                sortDirectionRawValue: cache.key.sortDirection
            )
            if need == .artists {
                cache.artists = artists
            } else {
                cache.albumArtists = artists
            }
        }
    }

    private nonisolated static func albumTracks(
        _ tracks: [RemoteTrackItem], filter: BrowseFilter?, variousAlbumKeys: Set<String>
    ) -> [RemoteTrackItem] {
        guard let filter else { return tracks }
        let albums = Dictionary(grouping: tracks) { albumIdentity($0, variousAlbumKeys: variousAlbumKeys) }
        return albums.values.flatMap { album -> [RemoteTrackItem] in
            let isAudiobook = album.contains(where: filter.isAudiobook)
            guard filter.content.includes(isAudiobook: isAudiobook), album.contains(where: filter.matchesGenre) else { return [] }
            return album
        }
    }

    private nonisolated static func albumIdentity(_ track: RemoteTrackItem, variousAlbumKeys: Set<String>) -> String {
        let compilationKey = compilationAlbumIdentity(track)
        return variousAlbumKeys.contains(compilationKey) ? "various|\(compilationKey)" : track.albumKey
    }

    private nonisolated static func makeAlbums(
        from filteredTracks: [RemoteTrackItem],
        variousAlbumKeys: Set<String>,
        sortDirectionRawValue: String
    ) -> [RemoteAlbum] {
        let grouped = Dictionary(grouping: filteredTracks) { albumIdentity($0, variousAlbumKeys: variousAlbumKeys) }
        let result = grouped.compactMap { key, values -> RemoteAlbum? in
            let unique = Self.uniqueTracks(values)
            let sorted = unique.sorted {
                ($0.discNumber, $0.trackNumber, $0.title) < ($1.discNumber, $1.trackNumber, $1.title)
            }
            guard let first = sorted.first else { return nil }
            let artistName = key.hasPrefix("various|")
                ? "Various Artists"
                : Self.preferredDisplayName(sorted.map(\.albumArtist), fallback: first.albumArtist)
            let albumName = Self.preferredDisplayName(sorted.map(\.album), fallback: first.album)
            return RemoteAlbum(id: key, title: albumName, artist: artistName, tracks: sorted)
        }
        .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return sortDirectionRawValue == SortDirection.ascending.rawValue
            ? result
            : Array(result.reversed())
    }

    var filteredPlaylists: [RemotePlaylist] {
        let input = playlistSearchText.isEmpty ? playlists : playlists.filter {
            $0.name.localizedCaseInsensitiveContains(playlistSearchText)
            || $0.tracks.contains {
                [$0.title, $0.artist, $0.albumArtist, $0.album]
                    .contains { $0.localizedCaseInsensitiveContains(playlistSearchText) }
            }
        }
        return input.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var favoriteTracks: [RemoteTrackItem] {
        filteredTracks.filter(\.isFavorite)
    }

    var recentlyAddedTracks: [RemoteTrackItem] {
        filteredTracks
            .filter { $0.dateAdded != nil }
            .sorted { ($0.dateAdded ?? .distantPast) > ($1.dateAdded ?? .distantPast) }
    }

    var recentlyPlayedTracks: [RemoteTrackItem] {
        filteredTracks
            .filter { $0.lastPlayed != nil }
            .sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
    }

    private nonisolated static func remoteArtists(
        usingAlbumArtist: Bool,
        from filteredTracks: [RemoteTrackItem],
        variousAlbumKeys: Set<String>,
        sortDirectionRawValue: String
    ) -> [RemoteArtist] {
        let sourceTracks = Self.uniqueTracks(filteredTracks)
        var grouped = Dictionary(grouping: sourceTracks) { track in
            let sourceName = usingAlbumArtist ? track.albumArtist : track.artist
            return resonanceNormalizedRemoteKey(sourceName)
        }

        if !variousAlbumKeys.isEmpty {
            var variousTracks: [RemoteTrackItem] = []
            for key in Array(grouped.keys) {
                guard let values = grouped[key] else { continue }
                let regularTracks = values.filter {
                    !variousAlbumKeys.contains(Self.compilationAlbumIdentity($0))
                }
                variousTracks.append(contentsOf: values.filter {
                    variousAlbumKeys.contains(Self.compilationAlbumIdentity($0))
                })
                if regularTracks.isEmpty {
                    grouped.removeValue(forKey: key)
                } else {
                    grouped[key] = regularTracks
                }
            }
            if !variousTracks.isEmpty {
                grouped[resonanceNormalizedRemoteKey("Various Artists")] = variousTracks
            }
        }

        let rawArtists = grouped.compactMap { key, values -> RemoteArtist? in
            let unique = Self.uniqueTracks(values)
            guard !unique.isEmpty else { return nil }
            let names = unique.map { usingAlbumArtist ? $0.albumArtist : $0.artist }
            let displayName = key == resonanceNormalizedRemoteKey("Various Artists")
                ? "Various Artists"
                : Self.preferredDisplayName(names, fallback: names.first ?? "Unknown Artist")
            let albumGroupingKey: (RemoteTrackItem) -> String = { track in
                if variousAlbumKeys.contains(Self.compilationAlbumIdentity(track)) {
                    return Self.compilationAlbumIdentity(track)
                }
                return track.albumKey
            }
            let artistAlbums = Dictionary(grouping: unique) { track in
                albumGroupingKey(track)
            }.compactMap { albumKey, albumTracks -> RemoteAlbum? in
                let sorted = Self.uniqueTracks(albumTracks).sorted {
                    ($0.discNumber, $0.trackNumber, $0.title) < ($1.discNumber, $1.trackNumber, $1.title)
                }
                guard let first = sorted.first else { return nil }
                return RemoteAlbum(
                    id: "\(key)|\(albumKey)",
                    title: Self.preferredDisplayName(sorted.map(\.album), fallback: first.album),
                    artist: displayName,
                    tracks: sorted
                )
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            return RemoteArtist(id: "\(usingAlbumArtist ? "album" : "track")|\(key)", name: displayName, albums: artistAlbums, genreSummary: nil)
        }

        // Final display-name merge guarantees that visually identical artist
        // names appear once even if a server exposes inconsistent tag sources.
        let merged = Dictionary(grouping: rawArtists) { resonanceNormalizedRemoteKey($0.name) }
            .compactMap { key, artists -> RemoteArtist? in
                let allTracks = Self.uniqueTracks(artists.flatMap(\.tracks))
                guard !allTracks.isEmpty else { return nil }
                let name = Self.preferredDisplayName(artists.map(\.name), fallback: artists[0].name)
                let albums = Dictionary(grouping: allTracks) { track in
                    if variousAlbumKeys.contains(Self.compilationAlbumIdentity(track)) {
                        return Self.compilationAlbumIdentity(track)
                    }
                    return track.albumKey
                }.compactMap { albumKey, albumTracks -> RemoteAlbum? in
                    let sorted = Self.uniqueTracks(albumTracks).sorted {
                        ($0.discNumber, $0.trackNumber, $0.title) < ($1.discNumber, $1.trackNumber, $1.title)
                    }
                    guard let first = sorted.first else { return nil }
                    return RemoteAlbum(
                        id: "merged|\(key)|\(albumKey)",
                        title: Self.preferredDisplayName(sorted.map(\.album), fallback: first.album),
                        artist: name,
                        tracks: sorted
                    )
                }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
                return RemoteArtist(
                    id: "merged|\(usingAlbumArtist ? "album" : "track")|\(key)",
                    name: name,
                    albums: albums,
                    genreSummary: LibraryGenre.summary(allTracks.lazy.flatMap(\.browseGenres))
                )
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return sortDirectionRawValue == SortDirection.ascending.rawValue
            ? merged
            : Array(merged.reversed())
    }

    nonisolated private static func compilationAlbumIdentity(_ track: RemoteTrackItem) -> String {
        track.albumKey
    }

    nonisolated private static func compilationAlbumKeys(in tracks: [RemoteTrackItem]) -> Set<String> {
        Dictionary(grouping: tracks, by: compilationAlbumIdentity).compactMap { key, albumTracks in
            isVariousArtistsAlbum(albumTracks) ? key : nil
        }.reduce(into: Set<String>()) { result, key in
            result.insert(key)
        }
    }

    nonisolated private static func isVariousArtistsAlbum(_ tracks: [RemoteTrackItem]) -> Bool {
        tracks.contains { isVariousArtistsLabel(resonanceNormalizedRemoteKey($0.albumArtist)) }
    }

    nonisolated private static func isVariousArtistsLabel(_ value: String) -> Bool {
        ["various artists", "various artist", "various", "va"].contains(value)
    }

    nonisolated fileprivate static func uniqueTracks(_ values: [RemoteTrackItem]) -> [RemoteTrackItem] {
        var seenSourceIDs = Set<String>()
        var seenUUIDs = Set<UUID>()
        return values.filter { track in
            if let sourceID = track.sourceID?.nonEmpty {
                return seenSourceIDs.insert(sourceID).inserted
            }
            return seenUUIDs.insert(track.id).inserted
        }
    }

    nonisolated private static func preferredDisplayName(_ values: [String], fallback: String) -> String {
        let cleaned = values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return fallback }
        let grouped = Dictionary(grouping: cleaned, by: resonanceNormalizedRemoteKey)
        guard let candidates = grouped.values.max(by: { $0.count < $1.count }) else { return fallback }
        return candidates.sorted { lhs, rhs in
            let lhsAllCaps = lhs.count > 1 && lhs == lhs.uppercased() && lhs != lhs.lowercased()
            let rhsAllCaps = rhs.count > 1 && rhs == rhs.uppercased() && rhs != rhs.lowercased()
            if lhsAllCaps != rhsAllCaps { return !lhsAllCaps }
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.localizedStandardCompare(rhs) == .orderedAscending
        }.first ?? fallback
    }

    nonisolated fileprivate static func canonicalizeAlbumArtists(_ values: [RemoteTrackItem]) -> [RemoteTrackItem] {
        // Subsonic already assigned the album owner before filtering. Never infer it
        // from the performers, even when every track features the same guest.
        let unscoped = values.filter { $0.serverAlbumID?.nonEmpty == nil }
        guard !unscoped.isEmpty else { return values }
        let grouped = Dictionary(grouping: unscoped, by: \.albumKey)
        var canonicalNames: [UUID: String] = [:]

        for albumTracks in grouped.values {
            let artistKeys = Set(albumTracks.map { resonanceNormalizedRemoteKey($0.artist) })
            guard artistKeys.count == 1, let first = albumTracks.first else { continue }

            let albumArtistKeys = Set(albumTracks.map { resonanceNormalizedRemoteKey($0.albumArtist) })
            let albumArtistsMatchTrackArtist = albumArtistKeys.allSatisfy { artistKeys.contains($0) }
            let containsDisplayComposite = albumTracks.contains {
                $0.albumArtist.contains("•")
            }
            guard albumArtistsMatchTrackArtist || containsDisplayComposite else { continue }

            let canonical = preferredDisplayName(
                albumTracks.map(\.artist),
                fallback: first.artist
            )
            for track in albumTracks {
                canonicalNames[track.id] = canonical
            }
        }

        return values.map { track in
            guard let canonical = canonicalNames[track.id], track.albumArtist != canonical else { return track }
            return track.settingAlbumArtist(canonical)
        }
    }

    nonisolated private static func albumFingerprint(_ albums: [SubsonicAlbumSummary]) -> String {
        albums
            .map { "\($0.id)|\($0.songCount ?? 0)|\($0.coverArt ?? "")|\($0.year ?? 0)|\($0.owner)" }
            .sorted()
            .joined(separator: "\n")
            .data(using: .utf8)
            .map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() } ?? ""
    }

    func activateCachedCatalogAndCheckForChanges(using settings: AppSettings, forceCheck: Bool = false) async {
        await loadCachedStartupStateIfNeeded()
        guard !settings.streamHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        prepareForServerIdentity(using: settings)

        // Older cached Subsonic catalogs predate the stored file extension.
        // When Flac Alert is enabled, refresh that cache once so the Streaming
        // projection can identify albums containing FLAC without guessing.
        let needsRemoteFormatRefresh = settings.flacAlert
            && settings.streamBackend == .subsonic
            && (pendingSubsonicCache?.tracks.contains { $0.fileExtension == nil } ?? false)

        // Once a cached catalog is visible, automatic scene/view appearances do
        // not need to start another task just to discover that the check is
        // intentionally deferred. Settings' explicit check still bypasses this
        // guard and is the only path that should refresh cached content.
        if !forceCheck, !primaryTracks.isEmpty, !isDisplaySnapshotActive, !needsRemoteFormatRefresh { return }

        ResonanceDiagnostics.shared.recordDeferred(
            "remote.catalogCheck.begin",
            details: [
                "backend": settings.streamBackend.shortName,
                "force": String(forceCheck),
                "trackCount": String(tracks.count)
            ]
        )

        if settings.streamBackend == .subsonic,
           isDisplaySnapshotActive || primaryTracks.isEmpty,
           let cached = pendingSubsonicCache {
            do {
                let client = try makeSubsonicClient(using: settings)
                let restored = try cached.tracks.map { try client.restoreCachedTrack($0) }
                primaryTracks = applyingFavorites(Self.canonicalizeAlbumArtists(restored))
                isDisplaySnapshotActive = false
                persistDisplaySnapshot(cached)
                serverName = cached.serverName
                lastRefresh = cached.savedAt
                connectionStatus = "Showing cached catalog — remote check available in Settings"
                catalogSyncStatus = "Cached \(tracks.count) tracks"
                ResonanceDiagnostics.shared.recordDeferred(
                    "remote.catalogCache.activated",
                    details: ["trackCount": String(tracks.count)]
                )
                if !forceCheck, !needsRemoteFormatRefresh {
                    // Cached remote data is authoritative during startup. The
                    // explicit Streaming refresh control and Settings check
                    // remain available when the user wants server changes.
                    return
                }
            } catch {
                catalogSyncStatus = "Cached catalog could not be activated: \(error.localizedDescription)"
            }
        }

        let now = Date()
        if !forceCheck, let lastAutomaticCatalogCheck, now.timeIntervalSince(lastAutomaticCatalogCheck) < 300 {
            ResonanceDiagnostics.shared.recordDeferred("remote.catalogCheck.throttled")
            return
        }
        lastAutomaticCatalogCheck = now
        lastCatalogCheck = now

        guard !isLoading else { return }
        if settings.streamBackend == .resonanceManifest {
            if primaryTracks.isEmpty { await refresh(using: settings) }
            return
        }

        do {
            let client = try makeSubsonicClient(using: settings)
            let summaries = try await client.fetchAlbumSummaries()
            let newFingerprint = Self.albumFingerprint(summaries)
            let cachedFingerprint = pendingSubsonicCache?.albumFingerprint
            if primaryTracks.isEmpty || cachedFingerprint != newFingerprint || needsRemoteFormatRefresh {
                let previousIDs = Set(primaryTracks.compactMap(\.sourceID))
                await refresh(using: settings)
                let currentIDs = Set(primaryTracks.compactMap(\.sourceID))
                let added = currentIDs.subtracting(previousIDs).count
                let removed = previousIDs.subtracting(currentIDs).count
                catalogSyncStatus = "Catalog updated: +\(added), −\(removed), \(tracks.count) total"
                ResonanceDiagnostics.shared.recordDeferred(
                    "remote.catalogCheck.completed",
                    details: ["result": "updated", "trackCount": String(tracks.count)]
                )
            } else {
                connectionStatus = "Connected — cached catalog is up to date"
                catalogSyncStatus = "No remote library changes found"
                ResonanceDiagnostics.shared.recordDeferred(
                    "remote.catalogCheck.completed",
                    details: ["result": "unchanged", "trackCount": String(tracks.count)]
                )
            }
        } catch is CancellationError {
            connectionStatus = primaryTracks.isEmpty
                ? "Background catalog check cancelled"
                : "Offline — showing cached catalog"
            catalogSyncStatus = "Last check cancelled; cached catalog retained"
            ResonanceDiagnostics.shared.recordDeferred("remote.catalogCheck.cancelled")
        } catch let error as URLError where error.code == .cancelled {
            connectionStatus = primaryTracks.isEmpty
                ? "Background catalog check cancelled"
                : "Offline — showing cached catalog"
            catalogSyncStatus = "Last check cancelled; cached catalog retained"
            ResonanceDiagnostics.shared.recordDeferred("remote.catalogCheck.cancelled", details: ["error": "URLError.cancelled"])
        } catch {
            connectionStatus = primaryTracks.isEmpty ? "Background catalog check failed: \(error.localizedDescription)" : "Offline — showing cached catalog"
            catalogSyncStatus = "Last check failed: \(error.localizedDescription)"
            ResonanceDiagnostics.shared.recordDeferred(
                "remote.catalogCheck.failed",
                details: ["errorType": String(describing: type(of: error))]
            )
        }
    }

    func testConnection(using settings: AppSettings) async {
        isLoading = true
        defer { isLoading = false }

        do {
            switch settings.streamBackend {
            case .subsonic:
                let client = try makeSubsonicClient(using: settings)
                connectionStatus = "Testing Subsonic connection…"
                let server = try await client.ping()
                serverName = server.displayName
                connectionStatus = "Connected — \(server.displayName)"
            case .resonanceManifest:
                let url = try configuredContentURL(path: settings.streamManifestPath, using: settings)
                connectionStatus = "Testing \(url.host ?? "server")…"
                let (data, response) = try await URLSession.shared.data(for: request(for: url))
                try validate(response: response, data: data)
                let manifest = try JSONDecoder().decode(RemoteLibraryManifest.self, from: data)
                serverName = manifest.name?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? "Remote Library"
                connectionStatus = "Connected — \(manifest.tracks.count) tracks available"
            }
        } catch {
            connectionStatus = "Connection failed: \(error.localizedDescription)"
        }
    }

    func refresh(using settings: AppSettings) async {
        guard !isLoading, !settings.streamHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        prepareForServerIdentity(using: settings)
        isLoading = true
        defer { isLoading = false }

        do {
            switch settings.streamBackend {
            case .subsonic:
                try await refreshSubsonic(using: settings)
            case .resonanceManifest:
                try await refreshManifest(using: settings)
            }
        } catch {
            connectionStatus = "Refresh failed: \(error.localizedDescription)"
        }
    }

    func play(_ selected: RemoteTrackItem, in context: [RemoteTrackItem], using player: PlayerController) async {
        player.requestNowPlayingPresentation()
        let requestGeneration = beginPlaybackPreparation()
        let ordered = context.isEmpty ? [selected] : context
        let prepared = preparePlaybackTracks(ordered)
        guard requestGeneration == playbackPreparationGeneration else {
            ResonanceDiagnostics.shared.recordDeferred(
                "remote.playback.preparationDiscarded",
                details: ["operation": "track"]
            )
            return
        }
        guard let target = prepared.first(where: { $0.id == selected.id }) else { return }
        player.play(target, in: prepared, presentsNowPlaying: false)
    }

    func playAlbum(_ album: RemoteAlbum, using player: PlayerController, shuffle: Bool = false) async {
        player.requestNowPlayingPresentation()
        let requestGeneration = beginPlaybackPreparation()
        let prepared = preparePlaybackTracks(album.tracks)
        guard requestGeneration == playbackPreparationGeneration else {
            ResonanceDiagnostics.shared.recordDeferred(
                "remote.playback.preparationDiscarded",
                details: ["operation": "album"]
            )
            return
        }
        guard !prepared.isEmpty else { return }
        if shuffle {
            player.shuffleAndPlay(prepared, presentsNowPlaying: false)
        } else if prepared.first != nil {
            player.resumeAudiobookAlbum(
                prepared,
                albumArtist: album.artist,
                album: album.title,
                presentsNowPlaying: false
            )
        }
    }

    func playArtist(_ artist: RemoteArtist, using player: PlayerController, shuffle: Bool = false) async {
        player.requestNowPlayingPresentation()
        let requestGeneration = beginPlaybackPreparation()
        let ordered = artist.albums.flatMap(\.tracks)
        let prepared = preparePlaybackTracks(ordered)
        guard requestGeneration == playbackPreparationGeneration else {
            ResonanceDiagnostics.shared.recordDeferred(
                "remote.playback.preparationDiscarded",
                details: ["operation": "artist"]
            )
            return
        }
        guard !prepared.isEmpty else { return }
        if shuffle {
            player.shuffleAndPlay(prepared, presentsNowPlaying: false)
        } else if let first = prepared.first {
            player.play(first, in: prepared, presentsNowPlaying: false)
        }
    }

    func playNext(_ items: [RemoteTrackItem], using player: PlayerController) async {
        let requestGeneration = beginPlaybackPreparation()
        let prepared = preparePlaybackTracks(items)
        guard requestGeneration == playbackPreparationGeneration else { return }
        player.playNext(prepared)
    }

    func addToQueue(_ items: [RemoteTrackItem], using player: PlayerController) async {
        let requestGeneration = beginPlaybackPreparation()
        let prepared = preparePlaybackTracks(items)
        guard requestGeneration == playbackPreparationGeneration else { return }
        player.addToQueue(prepared)
    }

    // Keep optimistic choices scoped to this account across offline restarts.
    private var favoriteChanges = UserDefaults.standard.dictionary(forKey:"smart.favoriteChanges") as? [String:Bool] ?? [:]
    private var savingFavorites = Set<String>()
    private var lastPlayerIndex: Int?

    func playerItem(_ track:Track) -> RemoteTrackItem? {
        guard track.isRemote || (track.replayGainSourceID != nil && track.fileURL?.isFileURL != true) else { return nil }
        if let i = lastPlayerIndex, tracks.indices.contains(i), tracks[i].id == track.id { return tracks[i] }
        if let i = tracks.firstIndex(where:{ $0.id == track.id }) {
            lastPlayerIndex = i
            return tracks[i]
        }
        return playlists.lazy.compactMap { $0.tracks.first(where:{ $0.id == track.id }) }.first
    }

    private func applyingFavorites(_ items:[RemoteTrackItem], fresh:Bool = false) -> [RemoteTrackItem] {
        guard !favoriteChanges.isEmpty else { return items }
        let prefix = smartScope + "|"
        let oldCount = favoriteChanges.count
        var output = items
        for (index,t) in items.enumerated() {
            let key = prefix + t.id.uuidString
            guard let value = favoriteChanges[key] else { continue }
            if t.isFavorite != value { output[index] = t.settingStarred(value) }
            else if fresh && !savingFavorites.contains(key) { favoriteChanges[key] = nil }
        }
        if oldCount != favoriteChanges.count { UserDefaults.standard.set(favoriteChanges,forKey:"smart.favoriteChanges") }
        return output
    }

    private func applyingPlaylistFavorites(_ lists:[RemotePlaylist]) -> [RemotePlaylist] {
        guard !favoriteChanges.isEmpty else { return lists }
        return lists.map { list in
            RemotePlaylist(id:list.id,name:list.name,owner:list.owner,tracks:applyingFavorites(list.tracks))
        }
    }

    @discardableResult
    func toggleFavorite(_ item: RemoteTrackItem, using settings: AppSettings) async -> Bool {
        let scope = smartScope
        let key = (item.streamURL.extraServer ? item.streamURL.host ?? scope : scope) + "|" + item.id.uuidString
        guard !savingFavorites.contains(key) else { return false }
        let value = !(favoriteChanges[key] ?? tracks.first(where:{ $0.id == item.id })?.isFavorite ?? item.isFavorite)
        favoriteChanges[key] = value
        UserDefaults.standard.set(favoriteChanges,forKey:"smart.favoriteChanges")
        updateRemoteTrack(item.id) { $0.settingStarred(value) }
        if item.streamURL.extraServer { return true }
        savingFavorites.insert(key)
        defer { savingFavorites.remove(key) }
        do {
            guard let sourceID = item.sourceID, settings.streamBackend == .subsonic,
                  activeServerIdentity == serverIdentity(using:settings) else { throw RemoteLibraryError.invalidServerAddress }
            let client = try makeSubsonicClient(using: settings)
            guard item.id == Self.stableUUID(for:"subsonic|\(client.apiBaseURL.absoluteString)|\(sourceID)") else {
                throw RemoteLibraryError.invalidServerAddress
            }
            try await client.setStarred(songID:sourceID,starred:value)
            guard scope == smartScope else { return false }
            connectionStatus = value ? "Added to server favorites" : "Removed from server favorites"
            return true
        } catch {
            if scope == smartScope { connectionStatus = String(localized:"Favorite changed on this phone. Server sync failed.") }
            return false
        }
    }

    func markPlayed(trackID: UUID, using settings: AppSettings) async {
        if let item = tracks.first(where:{ $0.id == trackID }), item.streamURL.extraServer {
            updateRemoteTrack(trackID) { $0.settingLastPlayed(Date()) }
            return
        }
        guard let item = primaryTracks.first(where: { $0.id == trackID }),
              let sourceID = item.sourceID,
              settings.streamBackend == .subsonic else { return }
        updateRemoteTrack(trackID) { $0.settingLastPlayed(Date()) }
        if let client = try? makeSubsonicClient(using: settings) {
            try? await client.scrobble(songID: sourceID)
        }
    }

    private func updateRemoteTrack(_ id: UUID, transform: (RemoteTrackItem) -> RemoteTrackItem) {
        if let route = tracks.first(where:{ $0.id == id })?.streamURL, route.extraServer, let key = route.host {
            if let i = snapshots[key]?.songs.firstIndex(where:{ $0.track.id == id }),
               let t = snapshots[key]?.songs[i].track {
                let updated = transform(t)
                snapshots[key]?.songs[i].track = updated
                if let index = tracks.firstIndex(where:{ $0.id == id }) { tracks[index] = transform(tracks[index]) }
                return
            }
        }
        primaryTracks = primaryTracks.map { $0.id == id ? transform($0) : $0 }
        playlists = playlists.map { playlist in
            RemotePlaylist(
                id: playlist.id,
                name: playlist.name,
                owner: playlist.owner,
                tracks: playlist.tracks.map { $0.id == id ? transform($0) : $0 }
            )
        }
    }

    func artworkData(for item: RemoteTrackItem) async -> Data? {
        await RemoteArtworkDataCache.shared.artwork(for: item)
    }

    func refreshPlaylists(using settings: AppSettings) async {
        guard settings.streamBackend == .subsonic else {
            playlists = []
            connectionStatus = "Server playlists require the Subsonic backend"
            return
        }
        do {
            let client = try makeSubsonicClient(using: settings)
            playlists = applyingPlaylistFavorites(try await client.fetchPlaylists())
            connectionStatus = "Loaded \(playlists.count) server playlists"
        } catch {
            connectionStatus = "Playlist refresh failed: \(error.localizedDescription)"
        }
    }

    func createPlaylist(named rawName: String, using settings: AppSettings) async -> Bool {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, settings.streamBackend == .subsonic else { return false }
        do {
            let client = try makeSubsonicClient(using: settings)
            try await client.createPlaylist(name: name)
            playlists = applyingPlaylistFavorites(try await client.fetchPlaylists())
            connectionStatus = "Created playlist “\(name)”"
            return true
        } catch {
            connectionStatus = "Could not create playlist: \(error.localizedDescription)"
            return false
        }
    }

    func renamePlaylist(_ playlist: RemotePlaylist, to rawName: String, using settings: AppSettings) async -> Bool {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, settings.streamBackend == .subsonic else { return false }
        do {
            let client = try makeSubsonicClient(using: settings)
            try await client.updatePlaylist(id: playlist.id, name: name)
            playlists = applyingPlaylistFavorites(try await client.fetchPlaylists())
            connectionStatus = "Renamed playlist to “\(name)”"
            return true
        } catch {
            connectionStatus = "Could not rename playlist: \(error.localizedDescription)"
            return false
        }
    }

    func deletePlaylist(_ playlist: RemotePlaylist, using settings: AppSettings) async -> Bool {
        guard settings.streamBackend == .subsonic else { return false }
        do {
            let client = try makeSubsonicClient(using: settings)
            try await client.deletePlaylist(id: playlist.id)
            playlists.removeAll { $0.id == playlist.id }
            connectionStatus = "Deleted playlist “\(playlist.name)”"
            return true
        } catch {
            connectionStatus = "Could not delete playlist: \(error.localizedDescription)"
            return false
        }
    }

    func add(_ items: [RemoteTrackItem], to playlist: RemotePlaylist, using settings: AppSettings) async -> Bool {
        guard !items.contains(where:{ $0.streamURL.extraServer }) else { return false }
        let existing = Set(playlist.tracks.compactMap(\.sourceID))
        let songIDs = items.compactMap(\.sourceID).filter { !existing.contains($0) }
        guard !songIDs.isEmpty, settings.streamBackend == .subsonic else { return false }
        do {
            let client = try makeSubsonicClient(using: settings)
            try await client.updatePlaylist(id: playlist.id, songIDsToAdd: songIDs)
            if let refreshed = try? await client.fetchPlaylist(id: playlist.id),
               let index = playlists.firstIndex(where: { $0.id == playlist.id }) {
                playlists[index] = refreshed
            }
            connectionStatus = "Added \(songIDs.count) track\(songIDs.count == 1 ? "" : "s") to “\(playlist.name)”"
            return true
        } catch {
            connectionStatus = "Could not add tracks: \(error.localizedDescription)"
            return false
        }
    }

    func removeTrack(at index: Int, from playlist: RemotePlaylist, using settings: AppSettings) async -> Bool {
        guard playlist.tracks.indices.contains(index), settings.streamBackend == .subsonic else { return false }
        do {
            let client = try makeSubsonicClient(using: settings)
            try await client.updatePlaylist(id: playlist.id, songIndexesToRemove: [index])
            if let refreshed = try? await client.fetchPlaylist(id: playlist.id),
               let playlistIndex = playlists.firstIndex(where: { $0.id == playlist.id }) {
                playlists[playlistIndex] = refreshed
            }
            return true
        } catch {
            connectionStatus = "Could not remove track: \(error.localizedDescription)"
            return false
        }
    }

    func replacePlaylistOrder(
        _ playlist: RemotePlaylist,
        with orderedTracks: [RemoteTrackItem],
        using settings: AppSettings
    ) async -> Bool {
        guard !orderedTracks.contains(where:{ $0.streamURL.extraServer }) else { return false }
        let songIDs = orderedTracks.compactMap(\.sourceID)
        guard songIDs.count == orderedTracks.count, settings.streamBackend == .subsonic else { return false }
        do {
            let client = try makeSubsonicClient(using: settings)
            let indexes = Array(playlist.tracks.indices).sorted(by: >)
            try await client.updatePlaylist(
                id: playlist.id,
                songIDsToAdd: songIDs,
                songIndexesToRemove: indexes
            )
            if let refreshed = try? await client.fetchPlaylist(id: playlist.id),
               let playlistIndex = playlists.firstIndex(where: { $0.id == playlist.id }) {
                playlists[playlistIndex] = refreshed
            }
            connectionStatus = "Updated playlist order"
            return true
        } catch {
            connectionStatus = "Could not reorder playlist: \(error.localizedDescription)"
            return false
        }
    }

    func playPlaylist(_ playlist: RemotePlaylist, using player: PlayerController, shuffle: Bool = false) async {
        player.requestNowPlayingPresentation()
        let requestGeneration = beginPlaybackPreparation()
        let prepared = preparePlaybackTracks(playlist.tracks)
        guard requestGeneration == playbackPreparationGeneration else {
            ResonanceDiagnostics.shared.recordDeferred(
                "remote.playback.preparationDiscarded",
                details: ["operation": "playlist"]
            )
            return
        }
        guard !prepared.isEmpty else { return }
        if shuffle {
            player.shuffleAndPlay(prepared, presentsNowPlaying: false)
        } else if let first = prepared.first {
            player.play(first, in: prepared, presentsNowPlaying: false)
        }
    }

    private func refreshManifest(using settings: AppSettings) async throws {
        let identity = serverIdentity(using:settings)
        let manifestURL = try configuredContentURL(path: settings.streamManifestPath, using: settings)
        connectionStatus = "Loading Resonance manifest…"
        let (data, response) = try await URLSession.shared.data(for: request(for: manifestURL))
        try validate(response: response, data: data)
        let manifest = try JSONDecoder().decode(RemoteLibraryManifest.self, from: data)
        let resolved = manifest.tracks.compactMap { resolveManifestTrack($0, relativeTo: manifestURL) }
        let unique = Self.canonicalizeAlbumArtists(Self.uniqueTracks(resolved))
        try Task.checkCancellation()
        guard identity == serverIdentity(using:settings) else { throw CancellationError() }
        primaryTracks = applyingFavorites(unique)
        playlists = []
        serverName = manifest.name?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? "Remote Library"
        lastRefresh = Date()
        connectionStatus = "Connected — \(unique.count) tracks indexed"
        let cached = CachedManifestCatalog(
            serverIdentity: serverIdentity(using: settings),
            tracks: unique
        )
        cachedManifestIdentity = cached.serverIdentity
        if let stored = try? JSONEncoder().encode(cached) {
            try? stored.write(to: Self.cachedTracksURL, options: .atomic)
        }
    }

    private func refreshSubsonic(using settings: AppSettings) async throws {
        let identity = serverIdentity(using:settings)
        let client = try makeSubsonicClient(using: settings)
        connectionStatus = "Connecting to Navidrome / Subsonic…"
        let server = try await client.ping()
        serverName = server.displayName

        connectionStatus = "Loading album index…"
        let summaries = try await client.fetchAlbumSummaries()
        var resolved: [RemoteTrackItem] = []
        resolved.reserveCapacity(summaries.reduce(0) { $0 + max(0, $1.songCount ?? 0) })

        let batchSize = 8
        for batchStart in stride(from: 0, to: summaries.count, by: batchSize) {
            let batchEnd = min(batchStart + batchSize, summaries.count)
            let batch = Array(summaries[batchStart..<batchEnd])
            let batchTracks = try await withThrowingTaskGroup(of: [RemoteTrackItem].self, returning: [RemoteTrackItem].self) { group in
                for summary in batch {
                    group.addTask {
                        try await client.fetchTracks(for:summary,requireComplete:(summary.songCount ?? 0) > 0)
                    }
                }
                var result: [RemoteTrackItem] = []
                for try await albumTracks in group { result.append(contentsOf: albumTracks) }
                return result
            }
            resolved.append(contentsOf: batchTracks)
            if batchEnd == summaries.count || batchEnd % (batchSize * 8) == 0 {
                connectionStatus = "Indexing albums \(batchEnd) of \(summaries.count)…"
            }
        }

        let deduplicated = Self.canonicalizeAlbumArtists(Self.uniqueTracks(resolved))
        let sorted = deduplicated.sorted {
            ($0.artist, $0.album, $0.discNumber, $0.trackNumber, $0.title) <
            ($1.artist, $1.album, $1.discNumber, $1.trackNumber, $1.title)
        }
        connectionStatus = "Loading server playlists…"
        let refreshedLists = try? await client.fetchPlaylists()
        try Task.checkCancellation()
        guard identity == serverIdentity(using:settings), activeServerIdentity == identity else { throw CancellationError() }
        primaryTracks = applyingFavorites(sorted,fresh:true)
        if let refreshedLists { playlists = applyingPlaylistFavorites(refreshedLists) }
        let refreshedAt = Date()
        lastRefresh = refreshedAt
        connectionStatus = "Connected — \(primaryTracks.count) unique tracks and \(playlists.count) playlists from \(server.displayName)"
        let catalog = CachedRemoteCatalog(
            serverIdentity: serverIdentity(using: settings),
            serverName: server.displayName,
            savedAt: refreshedAt,
            albumFingerprint: Self.albumFingerprint(summaries),
            tracks: primaryTracks.compactMap(CachedRemoteTrack.init)
        )
        pendingSubsonicCache = catalog
        if let encoded = try? JSONEncoder().encode(catalog) {
            try? encoded.write(to: Self.cachedSubsonicCatalogURL, options: .atomic)
        }
        persistDisplaySnapshot(catalog)
        catalogSyncStatus = "Cached \(catalog.tracks.count) tracks for fast relaunch"
        // Authenticated Subsonic stream URLs are never written to disk.
        try? FileManager.default.removeItem(at: Self.cachedTracksURL)
    }

    private static func displayTrack(from cached: CachedRemoteTrack) -> RemoteTrackItem {
        RemoteTrackItem(
            id: cached.id,
            sourceID: cached.sourceID,
            title: cached.title,
            artist: cached.artist,
            albumArtist: Track.resolvedAlbumArtist(cached.albumArtist, artist: cached.artist),
            album: cached.album,
            trackNumber: cached.trackNumber,
            discNumber: cached.discNumber,
            releaseYear: cached.releaseYear,
            genre: cached.genre,
            genres: cached.genres,
            duration: cached.duration,
            fileSizeBytes: cached.fileSizeBytes,
            fileExtension: cached.fileExtension,
            originalFileName: cached.originalFileName,
            streamURL: URL(string: "resonance-cache://remote/\(cached.id.uuidString)")!,
            artworkURL: nil,
            artworkBase64: nil,
            coverArtID: cached.coverArtID,
            starred: cached.starred,
            dateAdded: cached.dateAdded,
            lastPlayed: cached.lastPlayed,
            replayGain: cached.replayGain, serverAlbumID: cached.serverAlbumID,
            playCount: cached.playCount, userRating: cached.userRating, technical: cached.technical
        )
    }

    private func persistDisplaySnapshot(_ catalog: CachedRemoteCatalog) {
        let displaySnapshot = CachedRemoteDisplaySnapshot(
            serverIdentity: catalog.serverIdentity,
            serverName: catalog.serverName,
            savedAt: catalog.savedAt,
            tracks: catalog.tracks
        )
        if let encoded = try? JSONEncoder().encode(displaySnapshot) {
            try? encoded.write(to: Self.cachedDisplaySnapshotURL, options: .atomic)
        }
    }

    // Older catalogs lack ReplayGain. Request only the selected song, never a library scan.
    func replayGain(for track: Track, using settings: AppSettings) async -> ReplayGainTags? {
        guard settings.streamBackend == .subsonic, let id = track.replayGainSourceID,
              let client = try? makeSubsonicClient(using: settings),
              track.id == Self.stableUUID(for: "subsonic|\(client.apiBaseURL.absoluteString)|\(id)")
        else { return nil }
        return try? await client.replayGain(for: id)
    }

    var smartScope: String {
        SHA256.hash(data: Data((activeServerIdentity ?? pendingSubsonicCache?.serverIdentity ?? cachedManifestIdentity ?? "").utf8))
            .map { String(format:"%02x",$0) }.joined()
    }

    // Serialize changes for the same song so that clearing a rating cannot be
    // overtaken by an earlier request still in flight.
    private var ratingWrites: [String:(UUID,Task<Void,Error>)] = [:]

    func syncRating(_ track: Track, stars: Int, using settings: AppSettings) async throws {
        if track.fileURL?.extraServer == true { return }
        guard settings.streamBackend == .subsonic, activeServerIdentity == serverIdentity(using:settings),
              let source = track.replayGainSourceID, (0...5).contains(stars) else { throw RemoteLibraryError.invalidServerAddress }
        let client = try makeSubsonicClient(using:settings)
        guard track.id == Self.stableUUID(for:"subsonic|\(client.apiBaseURL.absoluteString)|\(source)") else {
            throw RemoteLibraryError.invalidServerAddress
        }
        let key = smartScope + "|" + source
        let previous = ratingWrites[key]?.1
        let token = UUID()
        let write = Task {
            _ = await previous?.result
            try await client.rate(source,stars:stars)
        }
        ratingWrites[key] = (token,write)
        defer { if ratingWrites[key]?.0 == token { ratingWrites[key] = nil } }
        try await write.value
    }

    func loadMissingAlbums(using settings: AppSettings, progress:(Int,Int,Int)->Void) async throws {
        guard !isLoading, settings.streamBackend == .subsonic, activeServerIdentity == serverIdentity(using:settings)
        else { throw RemoteLibraryError.invalidServerAddress }
        let scope = smartScope
        let client = try makeSubsonicClient(using:settings)
        let summaries = try await client.fetchAlbumSummaries()
        let counts = Dictionary(grouping: primaryTracks.compactMap(\.serverAlbumID), by: { $0 }).mapValues(\.count)
        let missing = summaries.filter { counts[$0.id,default:0] < ($0.songCount ?? 1) }
        var received = [UUID:RemoteTrackItem]()
        var failed = 0
        defer {
            if !received.isEmpty, smartScope == scope, !isLoading, activeServerIdentity == serverIdentity(using:settings) {
                let merged = primaryTracks.map { existing -> RemoteTrackItem in
                    guard var fresh = received.removeValue(forKey:existing.id) else { return existing }
                    if let date = existing.lastPlayed, date > (fresh.lastPlayed ?? .distantPast) {
                        fresh = fresh.settingLastPlayed(date)
                    }
                    return fresh
                } + Array(received.values.sorted { $0.id.uuidString < $1.id.uuidString })
                primaryTracks = applyingFavorites(Self.uniqueTracks(merged))
                let catalog = CachedRemoteCatalog(serverIdentity:serverIdentity(using:settings),serverName:serverName,
                    savedAt:Date(),albumFingerprint:pendingSubsonicCache?.albumFingerprint ?? "",
                    tracks:primaryTracks.compactMap(CachedRemoteTrack.init))
                pendingSubsonicCache = catalog
                if let data = try? JSONEncoder().encode(catalog) { try? data.write(to:Self.cachedSubsonicCatalogURL,options:.atomic) }
                persistDisplaySnapshot(catalog)
            }
        }
        for (i,summary) in missing.enumerated() {
            try Task.checkCancellation()
            guard smartScope == scope, !isLoading else { throw CancellationError() }
            do {
                let items = try await client.fetchTracks(for:summary)
                if items.count < (summary.songCount ?? 1) { failed += 1 }
                for item in items { received[item.id] = item }
            } catch { try Task.checkCancellation(); failed += 1 }
            progress(i+1,missing.count,failed)
        }
        if missing.isEmpty { progress(0,0,0) }
    }

    func originalURL(for track: RemoteTrackItem, using settings: AppSettings) throws -> URL? {
        guard activeServerIdentity == serverIdentity(using: settings) else { return nil }
        if track.streamURL.extraServer {
            guard let route = ServerRoutes.shared.lookup(track.streamURL), route.song.track.id == track.id else { return nil }
            return try route.request(original:true).url
        }
        guard settings.streamBackend == .subsonic else { return track.streamURL }
        guard let id = track.sourceID?.nonEmpty else { return nil }
        let client = try makeSubsonicClient(using: settings)
        guard track.id == Self.stableUUID(for: "subsonic|\(client.apiBaseURL.absoluteString)|\(id)") else { return nil }
        return try client.endpointURL("download.view", queryItems: [
            URLQueryItem(name: "id", value: id), URLQueryItem(name: "format", value: "raw")
        ])
    }

    private func makeSubsonicClient(using settings: AppSettings) throws -> SubsonicClient {
        guard !settings.streamUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RemoteLibraryError.missingUsername
        }
        guard !settings.streamPassword.isEmpty else { throw RemoteLibraryError.missingPassword }
        let apiURL = try configuredContentURL(path: settings.streamManifestPath, using: settings)
        return SubsonicClient(
            apiBaseURL: apiURL,
            username: settings.streamUsername.trimmingCharacters(in: .whitespacesAndNewlines),
            password: settings.streamPassword
        )
    }

    private func serverIdentity(using settings: AppSettings) -> String {
        [
            settings.streamBackend.rawValue,
            settings.streamHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            settings.streamPort.trimmingCharacters(in: .whitespacesAndNewlines),
            "https",
            settings.streamManifestPath.trimmingCharacters(in: .whitespacesAndNewlines),
            settings.streamUsername.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        ].joined(separator: "|")
    }

    private func prepareForServerIdentity(using settings: AppSettings) {
        let identity = serverIdentity(using: settings)
        guard activeServerIdentity != identity else { return }

        let matchesCache = settings.streamBackend == .subsonic
            ? pendingSubsonicCache?.serverIdentity == identity
            : cachedManifestIdentity == identity
        if !matchesCache {
            // Never show or merge catalog entries from a different server.
            primaryTracks = []
            playlists = []
            pendingSubsonicCache = nil
            cachedManifestIdentity = nil
            isDisplaySnapshotActive = false
            try? FileManager.default.removeItem(at: Self.cachedSubsonicCatalogURL)
            try? FileManager.default.removeItem(at: Self.cachedDisplaySnapshotURL)
            try? FileManager.default.removeItem(at: Self.cachedTracksURL)
            connectionStatus = "Switching remote server…"
            catalogSyncStatus = "Old server catalog cleared"
        }
        activeServerIdentity = identity
    }

    private func configuredContentURL(path: String, using settings: AppSettings) throws -> URL {
        let rawHost = settings.streamHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawHost.isEmpty else { throw RemoteLibraryError.missingServerAddress }

        var components: URLComponents
        if rawHost.contains("://") {
            guard let supplied = URLComponents(string: rawHost) else {
                throw RemoteLibraryError.invalidServerAddress
            }
            guard supplied.scheme?.caseInsensitiveCompare("https") == .orderedSame else {
                if supplied.scheme?.caseInsensitiveCompare("http") == .orderedSame {
                    throw RemoteLibraryError.insecureServerAddress
                }
                throw RemoteLibraryError.invalidServerAddress
            }
            components = supplied
        } else {
            components = URLComponents()
            components.scheme = "https"
            components.host = rawHost
        }

        let trimmedPort = settings.streamPort.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPort.isEmpty, let port = Int(trimmedPort), port > 0 { components.port = port }
        components.query = nil
        components.fragment = nil

        guard let url = RemoteURLSupport.appendingPath(path, to: components, clearQueryAndFragment: true) else {
            throw RemoteLibraryError.invalidServerAddress
        }
        guard RemoteURLSupport.isHTTPS(url) else { throw RemoteLibraryError.insecureServerAddress }
        return url
    }

    private func preparePlaybackTracks(_ items: [RemoteTrackItem]) -> [Track] {
        guard !Task.isCancelled else { return [] }
        return items.map { item in
            var track = item.asTrack(artworkData: nil)
            if item.artworkURL != nil || item.artworkBase64 != nil {
                track.remoteArtworkSource = RemoteArtworkSource(url: item.artworkURL, base64: item.artworkBase64)
            }
            return track
        }
    }

    private func beginPlaybackPreparation() -> Int {
        playbackPreparationGeneration &+= 1
        return playbackPreparationGeneration
    }

    private func request(for url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadRevalidatingCacheData
        request.setValue("application/json, audio/*, image/*;q=0.9, */*;q=0.1", forHTTPHeaderField: "Accept")
        return request
    }

    private nonisolated static func secureManifestTrack(_ track: RemoteTrackItem) -> RemoteTrackItem? {
        guard RemoteURLSupport.isHTTPS(track.streamURL) else { return nil }
        let secureArtworkURL = track.artworkURL.flatMap { RemoteURLSupport.isHTTPS($0) ? $0 : nil }
        guard secureArtworkURL != track.artworkURL else { return track }
        return RemoteTrackItem(
            id: track.id,
            sourceID: track.sourceID,
            title: track.title,
            artist: track.artist,
            albumArtist: track.albumArtist,
            album: track.album,
            trackNumber: track.trackNumber,
            discNumber: track.discNumber,
            releaseYear: track.releaseYear,
            genre: track.genre,
            genres: track.genres,
            duration: track.duration,
            fileSizeBytes: track.fileSizeBytes,
            fileExtension: track.fileExtension,
            originalFileName: track.originalFileName,
            streamURL: track.streamURL,
            artworkURL: secureArtworkURL,
            artworkBase64: track.artworkBase64,
            coverArtID: track.coverArtID,
            starred: track.starred,
            dateAdded: track.dateAdded,
            lastPlayed: track.lastPlayed,
            replayGain: track.replayGain, serverAlbumID: track.serverAlbumID,
            playCount: track.playCount, userRating: track.userRating, technical: track.technical
        )
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw RemoteLibraryError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw RemoteLibraryError.httpStatus(http.statusCode, String(data: data.prefix(300), encoding: .utf8))
        }
    }

    private func resolveManifestTrack(_ record: RemoteTrackRecord, relativeTo manifestURL: URL) -> RemoteTrackItem? {
        guard let streamURL = RemoteURLSupport.resolveHTTPS(record.path, relativeTo: manifestURL) else { return nil }
        let artworkURL = record.artwork.flatMap { RemoteURLSupport.resolveHTTPS($0, relativeTo: manifestURL) }
        let stableSource = record.id?.nonEmpty ?? streamURL.absoluteString
        return RemoteTrackItem(
            id: UUID(uuidString: stableSource) ?? Self.stableUUID(for: stableSource),
            sourceID: record.id?.nonEmpty ?? record.path,
            title: record.title.nonEmpty ?? streamURL.deletingPathExtension().lastPathComponent,
            artist: record.artist.nonEmpty ?? "Unknown Artist",
            albumArtist: Track.resolvedAlbumArtist(record.albumArtist, artist: record.artist.nonEmpty ?? "Unknown Artist"),
            album: record.album.nonEmpty ?? "Unknown Album",
            trackNumber: max(0, record.trackNumber ?? 0),
            discNumber: max(1, record.discNumber ?? 1),
            releaseYear: max(0, record.releaseYear ?? 0),
            genre: record.genre?.nonEmpty,
            genres: record.genres,
            duration: max(0, record.duration ?? 0),
            fileSizeBytes: max(0, record.fileSize ?? 0),
            fileExtension: streamURL.pathExtension.nonEmpty,
            originalFileName: record.fileName.flatMap { remoteOriginalFileName(fromPath: $0) }
                ?? remoteOriginalFileName(fromPath: record.path),
            streamURL: streamURL,
            artworkURL: artworkURL,
            artworkBase64: record.artworkBase64,
            coverArtID: nil,
            starred: nil,
            dateAdded: nil,
            lastPlayed: nil
        )
    }

    nonisolated static func stableUUID(for string: String) -> UUID {
        func hash(seed: UInt64) -> UInt64 {
            var value = seed
            for byte in string.utf8 {
                value ^= UInt64(byte)
                value &*= 1_099_511_628_211
            }
            return value
        }
        let high = hash(seed: 14_695_981_039_346_656_037)
        let low = hash(seed: 7_801_984_618_907_684_001)
        let raw = String(format: "%016llX%016llX", high, low)
        let uuidString = "\(raw.prefix(8))-\(raw.dropFirst(8).prefix(4))-\(raw.dropFirst(12).prefix(4))-\(raw.dropFirst(16).prefix(4))-\(raw.dropFirst(20).prefix(12))"
        return UUID(uuidString: uuidString) ?? UUID()
    }
}

private final class SubsonicCoverURLs: @unchecked Sendable {
    private let urls = NSCache<NSString, NSURL>()

    init() { urls.countLimit = 2048 }

    func url(for id: String, make: () throws -> URL) rethrows -> URL {
        if let cached = urls.object(forKey: id as NSString) { return cached as URL }
        let url = try make()
        urls.setObject(url as NSURL, forKey: id as NSString)
        return url
    }
}

private struct SubsonicClient: Sendable {
    private let covers = SubsonicCoverURLs()
    var wifiOnly = false

    private func coverURL(_ id: String) throws -> URL {
        try covers.url(for: id) {
            try endpointURL("getCoverArt.view", queryItems: [
                URLQueryItem(name: "id", value: id),
                URLQueryItem(name: "size", value: "1200")
            ])
        }
    }

    let apiBaseURL: URL
    let username: String
    let password: String

    func replayGain(for id: String) async throws -> ReplayGainTags? {
        let result: ReplayGainEnvelope = try await fetch("getSong.view", queryItems: [URLQueryItem(name: "id", value: id)])
        return result.response.song?.replayGain
    }

    func ping() async throws -> SubsonicServerInfo {
        let envelope: SubsonicPingEnvelope = try await fetch("ping.view", queryItems: [])
        try validate(status: envelope.response.status, error: envelope.response.error)
        return SubsonicServerInfo(
            type: envelope.response.type,
            version: envelope.response.serverVersion,
            openSubsonic: envelope.response.openSubsonic ?? false
        )
    }

    func fetchAlbumSummaries() async throws -> [SubsonicAlbumSummary] {
        let pageSize = 500
        var offset = 0
        var albums: [SubsonicAlbumSummary] = []

        while true {
            let envelope: SubsonicAlbumListEnvelope = try await fetch(
                "getAlbumList2.view",
                queryItems: [
                    URLQueryItem(name: "type", value: "alphabeticalByName"),
                    URLQueryItem(name: "size", value: String(pageSize)),
                    URLQueryItem(name: "offset", value: String(offset))
                ]
            )
            try validate(status: envelope.response.status, error: envelope.response.error)
            let page = envelope.response.albumList2?.album ?? []
            albums.append(contentsOf: page)
            if page.count < pageSize { break }
            offset += page.count
            if offset >= 100_000 { break }
        }
        return albums
    }

    func fetchTracks(for summary: SubsonicAlbumSummary, requireComplete: Bool = false) async throws -> [RemoteTrackItem] {
        let envelope: SubsonicAlbumEnvelope = try await fetch(
            "getAlbum.view",
            queryItems: [URLQueryItem(name: "id", value: summary.id)]
        )
        try validate(status: envelope.response.status, error: envelope.response.error)
        guard let album = envelope.response.album else {
            if requireComplete { throw OfflineFailure.incomplete }
            return []
        }
        if requireComplete {
            guard album.id == summary.id, let songs = album.song, !songs.isEmpty,
                  album.songCount.map({ $0 == songs.count }) ?? true,
                  Set(songs.map(\.id)).count == songs.count else { throw OfflineFailure.incomplete }
        }

        // Resolve once per album, including guest performances. Playlists lack an album summary.
        let owner = summary.resolvedOwner(detail: album)
        return try (album.song ?? []).map { song in
            try makeRemoteTrack(
                from: song,
                fallbackAlbum: album.name, fallbackAlbumID: album.id, albumOwner: owner,
                fallbackArtist: album.artist ?? summary.artist,
                fallbackCoverArt: album.coverArt ?? summary.coverArt,
                fallbackYear: album.year ?? summary.year,
                fallbackGenre: album.genre,
                fallbackGenres: album.genres?.map(\.name)
            )
        }
    }

    func fetchPlaylists() async throws -> [RemotePlaylist] {
        let envelope: SubsonicPlaylistsEnvelope = try await fetch("getPlaylists.view", queryItems: [])
        try validate(status: envelope.response.status, error: envelope.response.error)
        let summaries = envelope.response.playlists?.playlist ?? []
        return await withTaskGroup(of: RemotePlaylist?.self, returning: [RemotePlaylist].self) { group in
            for summary in summaries {
                group.addTask { try? await self.fetchPlaylist(id: summary.id) }
            }
            var result: [RemotePlaylist] = []
            for await playlist in group {
                if let playlist { result.append(playlist) }
            }
            return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    func fetchPlaylist(id: String, requireComplete:Bool = false) async throws -> RemotePlaylist {
        let envelope: SubsonicPlaylistEnvelope = try await fetch(
            "getPlaylist.view",
            queryItems: [URLQueryItem(name: "id", value: id)]
        )
        try validate(status: envelope.response.status, error: envelope.response.error)
        guard let playlist = envelope.response.playlist else {
            throw RemoteLibraryError.invalidResponse
        }
        if requireComplete {
            guard playlist.id == id, playlist.entry != nil || playlist.songCount == 0,
                  playlist.songCount.map({ $0 == (playlist.entry?.count ?? 0) }) ?? true
            else { throw OfflineFailure.incomplete }
        }
        let tracks = try (playlist.entry ?? []).map {
            try makeRemoteTrack(
                from: $0,
                fallbackAlbum: $0.album,
                fallbackArtist: $0.albumArtist ?? $0.artist,
                fallbackCoverArt: playlist.coverArt,
                fallbackYear: $0.year
            )
        }
        return RemotePlaylist(
            id: playlist.id,
            name: playlist.name,
            owner: playlist.owner,
            tracks: RemoteLibraryStore.uniqueTracks(tracks)
        )
    }

    func createPlaylist(name: String, songIDs: [String] = []) async throws {
        var items = [URLQueryItem(name: "name", value: name)]
        items.append(contentsOf: songIDs.map { URLQueryItem(name: "songId", value: $0) })
        let envelope: SubsonicStatusEnvelope = try await fetch("createPlaylist.view", queryItems: items)
        try validate(status: envelope.response.status, error: envelope.response.error)
    }

    func updatePlaylist(
        id: String,
        name: String? = nil,
        songIDsToAdd: [String] = [],
        songIndexesToRemove: [Int] = []
    ) async throws {
        var items = [URLQueryItem(name: "playlistId", value: id)]
        if let name { items.append(URLQueryItem(name: "name", value: name)) }
        items.append(contentsOf: songIDsToAdd.map { URLQueryItem(name: "songIdToAdd", value: $0) })
        items.append(contentsOf: songIndexesToRemove.map { URLQueryItem(name: "songIndexToRemove", value: String($0)) })
        let envelope: SubsonicStatusEnvelope = try await fetch("updatePlaylist.view", queryItems: items)
        try validate(status: envelope.response.status, error: envelope.response.error)
    }

    func deletePlaylist(id: String) async throws {
        let envelope: SubsonicStatusEnvelope = try await fetch(
            "deletePlaylist.view",
            queryItems: [URLQueryItem(name: "id", value: id)]
        )
        try validate(status: envelope.response.status, error: envelope.response.error)
    }

    private func makeRemoteTrack(
        from song: SubsonicSong,
        fallbackAlbum: String?, fallbackAlbumID: String? = nil, albumOwner: String? = nil,
        fallbackArtist: String?,
        fallbackCoverArt: String?,
        fallbackYear: Int?,
        fallbackGenre: String? = nil,
        fallbackGenres: [String]? = nil
    ) throws -> RemoteTrackItem {
        let streamURL = try endpointURL(
            "stream.view",
            queryItems: [
                URLQueryItem(name: "id", value: song.id),
                URLQueryItem(name: "format", value: "raw"),
                URLQueryItem(name: "estimateContentLength", value: "true")
            ]
        )
        let coverIdentifier = song.coverArt?.nonEmpty ?? fallbackCoverArt?.nonEmpty
        let artworkURL = try coverIdentifier.map(coverURL)
        let artist = song.artist?.nonEmpty
            ?? fallbackArtist?.nonEmpty
            ?? song.albumArtist?.nonEmpty
            ?? song.displayAlbumArtist?.nonEmpty
            ?? "Unknown Artist"
        let albumArtist = albumOwner ?? Track.resolvedAlbumArtist(song.albumArtist, artist: artist)
        let albumTitle = song.album?.nonEmpty ?? fallbackAlbum?.nonEmpty ?? "Unknown Album"
        let stableSource = "subsonic|\(apiBaseURL.absoluteString)|\(song.id)"

        return RemoteTrackItem(
            id: RemoteLibraryStore.stableUUID(for: stableSource),
            sourceID: song.id,
            title: song.title.nonEmpty ?? "Unknown Track",
            artist: artist,
            albumArtist: albumArtist,
            album: albumTitle,
            trackNumber: max(0, song.track ?? 0),
            discNumber: max(1, song.discNumber ?? 1),
            releaseYear: max(0, song.year ?? fallbackYear ?? 0),
            genre: song.genre?.nonEmpty ?? fallbackGenre,
            genres: song.genres.flatMap { $0.isEmpty ? nil : $0.map(\.name) } ?? fallbackGenres,
            duration: max(0, song.duration ?? 0),
            fileSizeBytes: max(0, song.size ?? 0),
            fileExtension: song.suffix?.nonEmpty,
            originalFileName: remoteOriginalFileName(fromPath: song.path),
            streamURL: streamURL,
            artworkURL: artworkURL,
            artworkBase64: nil,
            coverArtID: coverIdentifier,
            starred: song.starred != nil,
            dateAdded: parseSubsonicDate(song.created),
            lastPlayed: parseSubsonicDate(song.played),
            replayGain: song.replayGain, serverAlbumID: song.albumId ?? fallbackAlbumID,
            playCount: song.playCount, userRating: song.userRating,
            technical: SmartAudio(channels: song.channelCount.flatMap { $0 > 0 ? $0 : nil },
                                  rate: song.samplingRate.flatMap { $0 > 0 ? $0 : nil },
                                  bits: song.bitDepth.flatMap { $0 > 0 ? $0 : nil })
        )
    }

    func restoreCachedTrack(_ cached: CachedRemoteTrack) throws -> RemoteTrackItem {
        let streamURL = try endpointURL(
            "stream.view",
            queryItems: [
                URLQueryItem(name: "id", value: cached.sourceID),
                URLQueryItem(name: "format", value: "raw"),
                URLQueryItem(name: "estimateContentLength", value: "true")
            ]
        )
        let artworkURL = try cached.coverArtID.map(coverURL)
        return RemoteTrackItem(
            id: cached.id,
            sourceID: cached.sourceID,
            title: cached.title,
            artist: cached.artist,
            albumArtist: Track.resolvedAlbumArtist(cached.albumArtist, artist: cached.artist),
            album: cached.album,
            trackNumber: cached.trackNumber,
            discNumber: cached.discNumber,
            releaseYear: cached.releaseYear,
            genre: cached.genre,
            genres: cached.genres,
            duration: cached.duration,
            fileSizeBytes: cached.fileSizeBytes,
            fileExtension: cached.fileExtension,
            originalFileName: cached.originalFileName,
            streamURL: streamURL,
            artworkURL: artworkURL,
            artworkBase64: nil,
            coverArtID: cached.coverArtID,
            starred: cached.starred,
            dateAdded: cached.dateAdded,
            lastPlayed: cached.lastPlayed,
            replayGain: cached.replayGain, serverAlbumID: cached.serverAlbumID,
            playCount: cached.playCount, userRating: cached.userRating, technical: cached.technical
        )
    }

    func rate(_ id: String, stars: Int) async throws {
        let envelope: SubsonicStatusEnvelope = try await fetch("setRating.view", queryItems: [
            URLQueryItem(name:"id", value:id), URLQueryItem(name:"rating", value:String(stars))
        ])
        try validate(status: envelope.response.status, error: envelope.response.error)
    }

    func setStarred(songID: String, starred: Bool) async throws {
        let endpoint = starred ? "star.view" : "unstar.view"
        let envelope: SubsonicStatusEnvelope = try await fetch(
            endpoint,
            queryItems: [URLQueryItem(name: "id", value: songID)]
        )
        try validate(status: envelope.response.status, error: envelope.response.error)
    }

    func scrobble(songID: String) async throws {
        let envelope: SubsonicStatusEnvelope = try await fetch(
            "scrobble.view",
            queryItems: [
                URLQueryItem(name: "id", value: songID),
                URLQueryItem(name: "submission", value: "true")
            ]
        )
        try validate(status: envelope.response.status, error: envelope.response.error)
    }

    private func fetch<T: Decodable & Sendable>(_ endpoint: String, queryItems: [URLQueryItem]) async throws -> T {
        let url = try endpointURL(endpoint, queryItems: queryItems)
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if wifiOnly { request.allowsCellularAccess = false }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw RemoteLibraryError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw RemoteLibraryError.httpStatus(http.statusCode, String(data: data.prefix(300), encoding: .utf8))
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let preview = String(data: data.prefix(300), encoding: .utf8)
            throw RemoteLibraryError.subsonicDecoding(preview)
        }
    }

    func endpointURL(_ endpoint: String, queryItems: [URLQueryItem]) throws -> URL {
        guard RemoteURLSupport.isHTTPS(apiBaseURL),
              let baseComponents = URLComponents(url: apiBaseURL, resolvingAgainstBaseURL: false),
              let endpointURL = RemoteURLSupport.appendingPath(endpoint, to: baseComponents),
              var components = URLComponents(url: endpointURL, resolvingAgainstBaseURL: false) else {
            throw RemoteLibraryError.invalidServerAddress
        }

        let salt = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased()
        let tokenSource = Data((password + salt).utf8)
        let token = Insecure.MD5.hash(data: tokenSource).map { String(format: "%02x", $0) }.joined()
        components.queryItems = [
            URLQueryItem(name: "u", value: username),
            URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "s", value: salt),
            URLQueryItem(name: "v", value: "1.16.1"),
            URLQueryItem(name: "c", value: "MeiKyo"),
            URLQueryItem(name: "f", value: "json")
        ] + queryItems
        guard let url = components.url, RemoteURLSupport.isHTTPS(url) else {
            throw RemoteLibraryError.insecureServerAddress
        }
        return url
    }

    private func validate(status: String, error: SubsonicErrorInfo?) throws {
        guard status.lowercased() == "ok" else {
            throw RemoteLibraryError.subsonicError(error?.code, error?.message)
        }
    }
}

private struct SubsonicServerInfo: Sendable {
    let type: String?
    let version: String?
    let openSubsonic: Bool

    var displayName: String {
        let server = type?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? "Subsonic server"
        if let version = version?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty {
            return "\(server) \(version)"
        }
        return openSubsonic ? "\(server) (OpenSubsonic)" : server
    }
}

private struct SubsonicErrorInfo: Decodable, Sendable {
    let code: Int?
    let message: String?
}

private struct SubsonicPingEnvelope: Decodable, Sendable {
    let response: Response
    enum CodingKeys: String, CodingKey { case response = "subsonic-response" }

    struct Response: Decodable, Sendable {
        let status: String
        let type: String?
        let serverVersion: String?
        let openSubsonic: Bool?
        let error: SubsonicErrorInfo?
    }
}

private struct SubsonicAlbumListEnvelope: Decodable, Sendable {
    let response: Response
    enum CodingKeys: String, CodingKey { case response = "subsonic-response" }

    struct Response: Decodable, Sendable {
        let status: String
        let albumList2: AlbumList?
        let error: SubsonicErrorInfo?
    }

    struct AlbumList: Decodable, Sendable {
        let album: [SubsonicAlbumSummary]?
    }
}

private struct SubsonicAlbumSummary: Decodable, Sendable {
    let id: String
    let name: String
    let artist: String?
    let albumArtist: String?

    var owner: String {
        Track.resolvedAlbumArtist(albumArtist, artist: Track.resolvedAlbumArtist(artist, artist: ""))
    }

    func resolvedOwner(detail: SubsonicAlbumEnvelope.Album) -> String? {
        if !owner.isEmpty { return owner }
        let fallback = Track.resolvedAlbumArtist(detail.artist, artist: "")
        return Track.resolvedAlbumArtist(detail.albumArtist, artist: fallback).nonEmpty
    }

    let coverArt: String?
    let songCount: Int?
    let year: Int?
}

private struct SubsonicAlbumEnvelope: Decodable, Sendable {
    let response: Response
    enum CodingKeys: String, CodingKey { case response = "subsonic-response" }

    struct Response: Decodable, Sendable {
        let status: String
        let album: Album?
        let error: SubsonicErrorInfo?
    }

    struct Album: Decodable, Sendable {
        let id: String
        let name: String
        let artist: String?
        let albumArtist: String?
        let coverArt: String?
        let year: Int?
        let genre: String?
        let genres: [SubsonicItemGenre]?
        let song: [SubsonicSong]?
        let songCount: Int?
    }
}

private struct SubsonicItemGenre: Decodable, Sendable {
    let name: String
}

private struct ReplayGainEnvelope: Decodable, Sendable {
    struct Response: Decodable, Sendable {
        let song: SubsonicSong?
    }
    let response: Response
    enum CodingKeys: String, CodingKey { case response = "subsonic-response" }
}

private struct SubsonicSong: Decodable, Sendable {
    let replayGain: ReplayGainTags?
    let albumId: String?
    let playCount: Int?
    let userRating: Int?
    let channelCount: Int?
    let samplingRate: Int?
    let bitDepth: Int?
    let id: String
    let title: String
    let album: String?
    let artist: String?
    let albumArtist: String?
    let displayAlbumArtist: String?
    let track: Int?
    let discNumber: Int?
    let year: Int?
    let genre: String?
    let genres: [SubsonicItemGenre]?
    let duration: Double?
    let size: Int64?
    let suffix: String?
    let path: String?
    let coverArt: String?
    let starred: String?
    let created: String?
    let played: String?
}


private struct SubsonicStatusEnvelope: Decodable, Sendable {
    let response: Response
    enum CodingKeys: String, CodingKey { case response = "subsonic-response" }

    struct Response: Decodable, Sendable {
        let status: String
        let error: SubsonicErrorInfo?
    }
}

private struct SubsonicPlaylistsEnvelope: Decodable, Sendable {
    let response: Response
    enum CodingKeys: String, CodingKey { case response = "subsonic-response" }

    struct Response: Decodable, Sendable {
        let status: String
        let playlists: PlaylistContainer?
        let error: SubsonicErrorInfo?
    }

    struct PlaylistContainer: Decodable, Sendable {
        let playlist: [Summary]?
    }

    struct Summary: Decodable, Sendable {
        let id: String
        let name: String
        let owner: String?
        let songCount: Int?
        let duration: Double?
        let coverArt: String?
    }
}

private struct SubsonicPlaylistEnvelope: Decodable, Sendable {
    let response: Response
    enum CodingKeys: String, CodingKey { case response = "subsonic-response" }

    struct Response: Decodable, Sendable {
        let status: String
        let playlist: PlaylistPayload?
        let error: SubsonicErrorInfo?
    }

    struct PlaylistPayload: Decodable, Sendable {
        let id: String
        let name: String
        let owner: String?
        let coverArt: String?
        let entry: [SubsonicSong]?
        let songCount: Int?
    }
}

enum RemoteLibraryError: LocalizedError {
    case invalidResponse
    case invalidServerAddress
    case insecureServerAddress
    case missingServerAddress
    case missingUsername
    case missingPassword
    case httpStatus(Int, String?)
    case subsonicError(Int?, String?)
    case subsonicDecoding(String?)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "The server returned an invalid response."
        case .invalidServerAddress:
            return "The server address or API path is invalid."
        case .insecureServerAddress:
            return "Remote servers must use HTTPS (https://). HTTP addresses are not supported."
        case .missingServerAddress:
            return "Enter a server URL or Tailscale host first."
        case .missingUsername:
            return "Enter the Navidrome / Subsonic username."
        case .missingPassword:
            return "Enter the Navidrome / Subsonic password."
        case let .httpStatus(code, message):
            if let message = message?.trimmingCharacters(in: .whitespacesAndNewlines), !message.isEmpty {
                return "Server returned HTTP \(code): \(message)"
            }
            return "Server returned HTTP \(code)."
        case let .subsonicError(code, message):
            let codeText = code.map { " (code \($0))" } ?? ""
            return (message?.nonEmpty ?? "The Subsonic server rejected the request") + codeText
        case let .subsonicDecoding(preview):
            if let preview = preview?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty {
                return "The server did not return Subsonic JSON: \(preview)"
            }
            return "The server did not return valid Subsonic JSON."
        }
    }
}


private func parseSubsonicDate(_ value: String?) -> Date? {
    guard let value, !value.isEmpty else { return nil }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = formatter.date(from: value) { return date }
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: value)
}

nonisolated func resonanceNormalizedRemoteKey(_ value: String) -> String {
    let cleanedScalars = value.unicodeScalars.filter { scalar in
        !CharacterSet.controlCharacters.contains(scalar) && !CharacterSet.illegalCharacters.contains(scalar)
    }
    let folded = String(String.UnicodeScalarView(cleanedScalars)).folding(
        options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
        locale: Locale(identifier: "en_US_POSIX")
    )
    return String(
        folded
            .map { character -> Character in
                // A plus can distinguish artist credits in both streaming browse modes.
                character.isLetter || character.isNumber || character == "+" ? character : " "
            }
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    ).lowercased()
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

actor RemoteArtworkDataCache {
    static let shared = RemoteArtworkDataCache()
    private var pending: [String: Task<Data?, Never>] = [:]
    // NSCache supports concurrent reads. Keep persistent storage and pending work actor-isolated.
    private final class ArtworkMemory: @unchecked Sendable {
        let cache = NSCache<NSString,NSData>()
        init() {
            cache.totalCostLimit = 32 * 1024 * 1024
            cache.countLimit = 200
        }
    }
    private nonisolated let sourceData = ArtworkMemory()
    nonisolated func cached(_ source:RemoteArtworkSource) -> Data? {
        if let url = source.url, url.extraServer && ServerRoutes.shared.lookup(url) == nil { return nil }
        return sourceData.cache.object(forKey:source.cacheKey as NSString) as Data?
    }
    private let diskDirectory: URL

    init() {
        diskDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ResonanceRemoteArtwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDirectory, withIntermediateDirectories: true)
    }

    func artwork(for track: RemoteTrackItem) async -> Data? {
        guard track.artworkURL != nil || track.artworkBase64 != nil else { return nil }
        let source = RemoteArtworkSource(url: track.artworkURL, base64: track.artworkBase64)
        return await artwork(for: source)
    }

    func artwork(for source: RemoteArtworkSource) async -> Data? {
        await data(url: source.url, base64: source.base64, sourceKey: source.cacheKey)
    }

    private func data(
        url: URL?,
        base64: String?,
        sourceKey: String
    ) async -> Data? {
        guard !Task.isCancelled else { return nil }
        if let url, url.extraServer && ServerRoutes.shared.lookup(url) == nil { return nil }
        let key = sourceKey as NSString
        if let cached = sourceData.cache.object(forKey: key) { return cached as Data }
        if let existing = pending[sourceKey] { return await existing.value }
        if let cached = loadPersistedData(for: sourceKey) {
            sourceData.cache.setObject(cached as NSData, forKey: key, cost: cached.count)
            return cached
        }

        let task = Task { await self.fetch(url: url, base64: base64) }
        pending[sourceKey] = task
        let result = await task.value
        pending[sourceKey] = nil
        guard let imageData = result else { return nil }
        sourceData.cache.setObject(imageData as NSData, forKey: key, cost: imageData.count)
        persist(imageData, for: sourceKey)
        return imageData
    }

    private func fetch(url: URL?, base64: String?) async -> Data? {
        let imageData: Data
        if let base64 {
            guard let decoded = Data(base64Encoded: base64) else { return nil }
            imageData = decoded
        } else if let url, url.extraServer {
            guard let route = ServerRoutes.shared.lookup(url) else { return nil }
            do {
                if route.server.folder {
                    guard let path = route.song.cover else { return nil }
                    imageData = try await FolderSource(route.server,route.secret).artwork(path)
                } else { imageData = try await ServerTransport.data(route.request(art:true)) }
            } catch { return nil }
        } else if let url, RemoteURLSupport.isHTTPS(url) {
            do {
                var request = URLRequest(url: url)
                request.cachePolicy = .returnCacheDataElseLoad
                request.timeoutInterval = 20
                let (downloaded, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode) else { return nil }
                imageData = downloaded
            } catch {
                return nil
            }
        } else {
            return nil
        }
        guard !imageData.isEmpty, imageData.count <= 12 * 1_048_576 else { return nil }
        return MetadataReader.renderableArtworkData(from: imageData)
    }

    private func persist(_ data: Data, for key: String) {
        let destination = diskURL(for: key)
        try? data.write(to: destination, options: .atomic)
    }

    private func loadPersistedData(for key: String) -> Data? {
        let destination = diskURL(for: key)
        guard let data = try? Data(contentsOf: destination), !data.isEmpty else { return nil }
        return data
    }

    private func diskURL(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return diskDirectory.appendingPathComponent(digest).appendingPathExtension("artwork")
    }

}

private struct OfflineStarred: Decodable, Sendable {
    enum CodingKeys:String,CodingKey { case response = "subsonic-response" }
    struct Response:Decodable,Sendable {
        let status:String
        let error:SubsonicErrorInfo?
        let starred2:Songs?
    }
    struct Songs:Decodable,Sendable { let song:[SubsonicSong]? }
    let response:Response
}

private extension SubsonicClient {
    func offlineFavorites() async throws -> [RemoteTrackItem] {
        let data:OfflineStarred = try await fetch("getStarred2.view",queryItems:[])
        try validate(status:data.response.status,error:data.response.error)
        guard let favorites = data.response.starred2 else { throw OfflineFailure.incomplete }
        return try (favorites.song ?? []).map {
            try makeRemoteTrack(from:$0,fallbackAlbum:$0.album,fallbackArtist:$0.artist,
                                fallbackCoverArt:$0.coverArt,fallbackYear:$0.year)
        }
    }
}

extension RemoteLibraryStore {
    func offlineScope(_ settings:AppSettings) -> String {
        SHA256.hash(data:Data(serverIdentity(using:settings).utf8)).map { String(format:"%02x",$0) }.joined()
    }

    func offlineProvider(_ settings:AppSettings, wifi:Bool) throws -> OfflineProvider {
        guard activeServerIdentity == serverIdentity(using:settings), !isLoading, !isDisplaySnapshotActive
        else { throw OfflineFailure.incomplete }
        let group = settings.streamingCompilations
        var api = settings.streamBackend == .subsonic ? try makeSubsonicClient(using:settings) : nil
        api?.wifiOnly = wifi
        let client = api
        return OfflineProvider(subsonic:client != nil, artist:{ name,owner,tracks in
            let various = group ? Self.compilationAlbumKeys(in:tracks) : []
            let groups = Self.remoteArtists(usingAlbumArtist:owner,from:tracks,variousAlbumKeys:various,
                                            sortDirectionRawValue:SortDirection.ascending.rawValue)
            guard let match = groups.first(where:{ resonanceNormalizedRemoteKey($0.name) == name })
            else { throw OfflineFailure.incomplete }
            return match.tracks
        }, fetch:{ pin in
            guard let client else { throw OfflineFailure.incomplete }
            switch pin {
            case .favorites: return try await client.offlineFavorites()
            case .server(let id): return try await client.fetchPlaylist(id:id,requireComplete:true).tracks
            case .album(let id):
                let summary = SubsonicAlbumSummary(id:id,name:"",artist:nil,albumArtist:nil,coverArt:nil,songCount:nil,year:nil)
                return try await client.fetchTracks(for:summary,requireComplete:true)
            default: throw OfflineFailure.incomplete
            }
        }, original:{ item in
            guard let client else { return item.streamURL }
            guard let id = item.sourceID, !id.isEmpty,
                  item.id == Self.stableUUID(for:"subsonic|\(client.apiBaseURL.absoluteString)|\(id)")
            else { throw OfflineFailure.incomplete }
            return try client.endpointURL("download.view",queryItems:[
                URLQueryItem(name:"id",value:id),URLQueryItem(name:"format",value:"raw")
            ])
        })
    }
}

extension RemoteLibraryStore {
    // A display snapshot normally contains complete track metadata. Request details
    // only for selected Subsonic albums still missing after cached URL restoration.
    func prepareRadioArtist(_ artist:RemoteArtist,settings:AppSettings) async {
        guard settings.streamBackend == .subsonic, !isLoading,
              activeServerIdentity == serverIdentity(using:settings),
              let client = try? makeSubsonicClient(using:settings) else { return }
        let scope = smartScope
        let snapshot = primaryTracks
        let missing = await Task.detached(priority:.userInitiated) {
            let ids = Set(artist.tracks.filter { !$0.streamURL.extraServer }.compactMap(\.serverAlbumID))
            let indexed = Set(snapshot.lazy.filter { $0.streamURL.scheme == "https" }.compactMap(\.serverAlbumID))
            return ids.subtracting(indexed)
        }.value
        var received = [RemoteTrackItem]()
        for id in missing {
            guard !Task.isCancelled, smartScope == scope else { return }
            let summary = SubsonicAlbumSummary(id:id,name:"",artist:nil,albumArtist:nil,coverArt:nil,songCount:nil,year:nil)
            if let items = try? await client.fetchTracks(for:summary,requireComplete:true) { received += items }
        }
        guard !received.isEmpty, !Task.isCancelled, !isLoading, smartScope == scope,
              activeServerIdentity == serverIdentity(using:settings) else { return }
        primaryTracks = applyingFavorites(Self.uniqueTracks(received + primaryTracks))
    }

    func prepareOfflineIndex(_ settings:AppSettings) async {
        await loadCachedStartupStateIfNeeded()
        guard !isLoading, activeServerIdentity == nil || activeServerIdentity == serverIdentity(using:settings) else { return }
        guard activeServerIdentity == nil || isDisplaySnapshotActive else { return }
        let identity = serverIdentity(using:settings)
        if settings.streamBackend == .subsonic {
            guard let cached = pendingSubsonicCache, cached.serverIdentity == identity,
                  let client = try? makeSubsonicClient(using:settings) else { return }
            let revision = browseRevisionForViews
            let worker = Task.detached(priority:.userInitiated) {
                try Self.canonicalizeAlbumArtists(cached.tracks.map {
                    try Task.checkCancellation()
                    return try client.restoreCachedTrack($0)
                })
            }
            let restored = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, let restored, !isLoading, revision == browseRevisionForViews,
                  identity == serverIdentity(using:settings) else { return }
            primaryTracks = applyingFavorites(restored)
            isDisplaySnapshotActive = false
        } else if cachedManifestIdentity != identity { return }
        activeServerIdentity = identity
    }
}

private struct ServerSearch:Decodable,Sendable {
    struct Response:Decodable,Sendable {
        struct Result:Decodable,Sendable { let song:[SubsonicSong]? }
        let status:String
        let error:SubsonicErrorInfo?
        let searchResult3:Result?
    }
    enum CodingKeys:String,CodingKey { case response = "subsonic-response" }
    let response:Response
}

private extension SubsonicClient {
    func searchCatalog() async throws -> [RemoteTrackItem] {
        var result = [RemoteTrackItem](), seen = Set<String>()
        while true {
            try Task.checkCancellation()
            let page:ServerSearch = try await fetch("search3.view",queryItems:[
                .init(name:"query",value:""),.init(name:"artistCount",value:"0"),.init(name:"albumCount",value:"0"),
                .init(name:"songCount",value:"500"),.init(name:"songOffset",value:String(result.count))
            ])
            try validate(status:page.response.status,error:page.response.error)
            guard let rows = page.response.searchResult3 else { throw ServerFailure.invalid }
            let songs = rows.song ?? []
            if songs.isEmpty { break }
            for song in songs {
                guard seen.insert(song.id).inserted else { throw ServerFailure.invalid }
                result.append(try makeRemoteTrack(from:song,fallbackAlbum:song.album,fallbackArtist:song.artist,
                                                  fallbackCoverArt:song.coverArt,fallbackYear:song.year))
            }
        }
        return result
    }
}

extension MusicServer {
    func navRequest(_ song:ServerSong,secret:String,art:Bool,original:Bool) throws -> URLRequest {
        let client = SubsonicClient(apiBaseURL:endpoint,username:account,password:secret)
        let call = art ? "getCoverArt.view" : (original ? "download.view" : "stream.view")
        let id = art ? song.cover : song.key
        guard provider == .nav,let id else { throw ServerFailure.invalid }
        return try URLRequest(url:client.endpointURL(call,queryItems:[
            .init(name:"id",value:id),art ? .init(name:"size",value:"1200") : .init(name:"format",value:"raw")
        ]))
    }
    func fetch(_ secret:String,album:String? = nil) async throws -> [ServerSong] {
        if folder { return try await FolderSource(self,secret).catalog(album:album) }
        if provider == .jellyfin { return try await JellyfinAPI().catalog(self,token:secret,album:album) }
        if plex { return try await PlexAPI.catalog(self,token:secret,album:album) }
        let client = SubsonicClient(apiBaseURL:endpoint,username:account,password:secret)
        let rows:[RemoteTrackItem]
        if let album {
            let summary = SubsonicAlbumSummary(id:album,name:"",artist:nil,albumArtist:nil,coverArt:nil,songCount:nil,year:nil)
            rows = try await client.fetchTracks(for:summary,requireComplete:true)
        } else {
            _ = try await client.ping()
            rows = try await client.searchCatalog()
        }
        return try rows.map {
            try Task.checkCancellation()
            guard let key = $0.sourceID else { throw ServerFailure.invalid }
            return try ServerSong($0,server:self,key:key,album:$0.serverAlbumID ?? "",cover:$0.coverArtID)
        }
    }
}

extension RemoteLibraryStore {
    private static func savedServers() -> [MusicServer] {
        guard let data = UserDefaults.standard.data(forKey:"stream.servers.v1") else { return [] }
        return (try? JSONDecoder().decode([MusicServer].self,from:data)) ?? []
    }
    private func persistServers() {
        UserDefaults.standard.set(try? JSONEncoder().encode(servers),forKey:"stream.servers.v1")
    }
    private func publishServers() {
        guard !servers.isEmpty else { tracks = primaryTracks; return }
        var combined = primaryTracks
        for server in servers {
            guard let snapshot = snapshots[server.id] else { continue }
            for song in snapshot.songs {
                var t = song.track
                if let value = favoriteChanges[server.id+"|"+t.id.uuidString] { t = t.settingStarred(value) }
                combined.append(t)
            }
        }
        tracks = combined
    }
    private func restoreServers() async {
        guard !extrasRestored else { return }
        extrasRestored = true
        for server in servers {
            let key = server.id
            let version = generations[key]
            let cached = await Task.detached(priority:.utility) { ServerSnapshot.read(server) }.value
            guard let cached, generations[key] == version, servers.contains(where:{ $0.id == key }),
                  let secret = KeychainCredentialStore.load(account:server.credential) else { continue }
            snapshots[key] = cached
            ServerRoutes.shared.publish(cached,secret:secret)
        }
        if !snapshots.isEmpty { publishServers() }
    }
    func cancelFolder(_ server:MusicServer) {
        guard server.folder else { return }
        generations[server.id] = UUID()
        folderWorkers.removeValue(forKey:server.id)?.cancel()
        rebuilding.remove(server.id)
    }
    func disconnect(_ server:MusicServer) {
        cancelFolder(server)
        let key = server.id
        generations[key] = UUID()
        rebuilding.remove(key)
        ServerRoutes.shared.remove(key)
        snapshots[key] = nil
        servers.removeAll { $0.id == key }
        persistServers()
        KeychainCredentialStore.save("",account:server.credential)
        try? FileManager.default.removeItem(at:ServerSnapshot.file(key))
        publishServers()
    }
    func renewJellyfin(_ login:JellyfinAPI.Login) throws {
        for server in servers where login.matches(server) {
            let key = server.id
            guard KeychainCredentialStore.load(account:server.credential) != login.token else { continue }
            KeychainCredentialStore.save(login.token,account:server.credential)
            guard KeychainCredentialStore.load(account:server.credential) == login.token else { throw ServerFailure.invalid }
            if rebuilding.contains(key) {
                generations[key] = UUID()
                rebuilding.remove(key)
            }
            if let snapshot = snapshots[key] { ServerRoutes.shared.publish(snapshot,secret:login.token) }
        }
    }

    func connect(_ server:MusicServer, grant:String? = nil, settings:AppSettings, albums:Set<String>? = nil) async throws {
        let key = server.id
        guard let secret = grant ?? KeychainCredentialStore.load(account:server.credential), !secret.isEmpty,
              grant != nil || servers.contains(where:{ $0.id == key }) else { throw ServerFailure.invalid }
        if server.provider == .nav, settings.streamBackend == .subsonic,
           let primary = try? MusicServer.nav(settings.streamHost,port:settings.streamPort,path:settings.streamManifestPath,user:settings.streamUsername),
           server.endpoint == primary.endpoint, server.account.caseInsensitiveCompare(primary.account) == .orderedSame {
            throw ServerFailure.duplicate
        }
        let version = UUID()
        generations[key] = version
        rebuilding.insert(key)
        defer {
            if generations[key] == version {
                rebuilding.remove(key)
                folderWorkers[key] = nil
            }
        }
        let old = snapshots[key]
        let worker = Task.detached(priority:.utility) {
            var rows = [ServerSong]()
            if let albums,let old {
                rows = old.songs.filter { !albums.contains($0.album) }
                for album in albums {
                    let replacement = try await server.fetch(secret,album:album)
                    guard !replacement.isEmpty else { throw ServerFailure.invalid }
                    rows += replacement
                }
            } else { rows = try await server.fetch(secret) }
            try Task.checkCancellation()
            guard Set(rows.map(\.track.id)).count == rows.count else { throw ServerFailure.invalid }
            rows.sort { a,b in
                let x = a.track, y = b.track
                if server.folder, a.album == b.album, x.trackNumber == y.trackNumber {
                    let order = x.title.caseInsensitiveCompare(y.title)
                    return order == .orderedSame ? a.key < b.key : order == .orderedAscending
                }
                return (a.album,x.discNumber,x.trackNumber,x.title) < (b.album,y.discNumber,y.trackNumber,y.title)
            }
            let snapshot = ServerSnapshot(server:server,songs:rows)
            return (snapshot,try JSONEncoder().encode(snapshot))
        }
        if server.folder { folderWorkers.updateValue(worker,forKey:key)?.cancel() }
        let (value,bytes) = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        try Task.checkCancellation()
        guard generations[key] == version else { throw CancellationError() }
        let previous = KeychainCredentialStore.load(account:server.credential)
        if grant != nil {
            KeychainCredentialStore.save(secret,account:server.credential)
            guard KeychainCredentialStore.load(account:server.credential) == secret else { throw ServerFailure.invalid }
        }
        do { try value.write(bytes) } catch {
            if grant != nil { KeychainCredentialStore.save(previous ?? "",account:server.credential) }
            throw error
        }
        ServerRoutes.shared.publish(value,secret:secret)
        snapshots[key] = value
        if let index = servers.firstIndex(where:{ $0.id == key }) { servers[index] = server }
        else { servers.append(server) }
        persistServers()
        publishServers()
    }
    func refreshAll(_ settings:AppSettings) async {
        await refresh(using:settings)
        for server in servers {
            guard !Task.isCancelled else { return }
            do { try await connect(server,settings:settings) }
            catch { connectionStatus = String(localized:"Could not load music. Check the server address, credentials and library access.") }
        }
    }
    func refreshAlbums(_ items:[RemoteTrackItem], settings:AppSettings) async {
        let groups = Dictionary(grouping:items.filter { $0.streamURL.extraServer },by:{ $0.streamURL.host ?? "" })
        do {
            for server in servers {
                guard let values = groups[server.id] else { continue }
                let ids = Set(values.compactMap { ServerRoutes.shared.lookup($0.streamURL)?.song.album }.filter { !$0.isEmpty })
                if !ids.isEmpty { try await connect(server,settings:settings,albums:ids) }
            }
            let primary = items.filter { !$0.streamURL.extraServer }
            guard activeServerIdentity == serverIdentity(using:settings), settings.streamBackend == .subsonic, !primary.isEmpty, !isLoading else { return }
            let scope = smartScope, client = try makeSubsonicClient(using:settings)
            let ids = Set(primary.compactMap(\.serverAlbumID))
            guard !ids.isEmpty else { return }
            let revision = trackRevision
            var rows = [RemoteTrackItem]()
            for id in ids {
                let summary = SubsonicAlbumSummary(id:id,name:"",artist:nil,albumArtist:nil,coverArt:nil,songCount:nil,year:nil)
                rows += try await client.fetchTracks(for:summary,requireComplete:true)
            }
            guard !Task.isCancelled, !isLoading, smartScope == scope, revision == trackRevision else { return }
            primaryTracks = applyingFavorites(Self.uniqueTracks(primaryTracks.filter { !ids.contains($0.serverAlbumID ?? "") } + rows))
            let catalog = CachedRemoteCatalog(serverIdentity:serverIdentity(using:settings),serverName:serverName,
                savedAt:Date(),albumFingerprint:pendingSubsonicCache?.albumFingerprint ?? "",
                tracks:primaryTracks.compactMap(CachedRemoteTrack.init))
            pendingSubsonicCache = catalog
            try JSONEncoder().encode(catalog).write(to:Self.cachedSubsonicCatalogURL,options:.atomic)
            persistDisplaySnapshot(catalog)
        } catch { connectionStatus = String(localized:"Could not load music. Check the server address, credentials and library access.") }
    }
}
