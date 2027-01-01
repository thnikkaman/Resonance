import CryptoKit
import Foundation
import UniformTypeIdentifiers

private struct LibraryDocumentInventory: Sendable {
    let urls: [URL]
    let modificationDates: [String: Date]
    let sharedFolderTrackCount: Int
    let companionData: [String: Data]
    let lrcFileCount: Int
    let derivedCandidateCount: Int
    let enumeratedMatchCount: Int
}

private enum FileDeletionResult {
    case deleted
    case missing
}

private struct CachedLibraryDisplayTrack: Codable, Sendable {
    let id: UUID
    let title: String
    let artist: String
    let albumArtist: String
    let album: String
    let trackNumber: Int
    let discNumber: Int
    let releaseYear: Int
    let genre: String?
    let duration: Double
    let fileURL: URL?
    let artworkKey: String?
    let artworkIsEmbedded: Bool
    let dateAdded: Date
    let sourceByteSize: Int64

    init(_ track: Track, artworkKey: String?) {
        id = track.id
        title = track.title
        artist = track.artist
        albumArtist = track.albumArtist
        album = track.album
        trackNumber = track.trackNumber
        discNumber = track.discNumber
        releaseYear = track.releaseYear
        genre = track.genre
        duration = track.duration
        fileURL = track.fileURL
        self.artworkKey = artworkKey
        artworkIsEmbedded = track.artworkIsEmbedded
        dateAdded = track.dateAdded
        sourceByteSize = track.sourceByteSize
    }

    func track(artworkData: Data?, documentsURL: URL) -> Track {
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
            fileURL: LibraryStore.resolvedLocalURL(fileURL, documentsURL: documentsURL),
            artworkData: artworkData,
            artworkIsEmbedded: artworkIsEmbedded,
            dateAdded: dateAdded,
            sourceByteSize: sourceByteSize
        )
    }
}

private struct CachedLibraryDisplaySnapshot: Codable, Sendable {
    let tracks: [CachedLibraryDisplayTrack]
    let artworkByAlbum: [String: Data]
    let artworkByTrack: [String: Data]

    init(tracks: [CachedLibraryDisplayTrack], artworkByAlbum: [String: Data], artworkByTrack: [String: Data]) {
        self.tracks = tracks
        self.artworkByAlbum = artworkByAlbum
        self.artworkByTrack = artworkByTrack
    }

    private enum CodingKeys: String, CodingKey {
        case tracks
        case artworkByAlbum
        case artworkByTrack
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tracks = try container.decode([CachedLibraryDisplayTrack].self, forKey: .tracks)
        artworkByAlbum = try container.decode([String: Data].self, forKey: .artworkByAlbum)
        artworkByTrack = try container.decodeIfPresent([String: Data].self, forKey: .artworkByTrack) ?? [:]
    }
}

@MainActor
final class LibraryStore: ObservableObject {
    static let sharedMusicFolderName = "Resonance Music"

    @Published private(set) var tracks: [Track] = [] {
        didSet {
            updateGenreIndex()
            invalidateBrowseCaches()
            browseRevision &+= 1
        }
    }
    @Published var isScanning = false
    @Published var searchText = ""
    @Published var grouping: LibraryGrouping = .artists {
        didSet { UserDefaults.standard.set(grouping.rawValue, forKey: PersistenceKey.grouping) }
    }
    @Published var sortDirection: SortDirection = .ascending {
        didSet { UserDefaults.standard.set(sortDirection.rawValue, forKey: PersistenceKey.sortDirection) }
    }
    @Published var content: LibraryContent = .all {
        didSet {
            UserDefaults.standard.set(content.rawValue, forKey: PersistenceKey.content)
            updateBrowseSelection()
        }
    }
    @Published var genreID: String? {
        didSet {
            UserDefaults.standard.set(genreID, forKey: PersistenceKey.genreID)
            updateBrowseSelection()
        }
    }
    @Published var sort: LibrarySort = .title {
        didSet {
            UserDefaults.standard.set(sort.rawValue, forKey: PersistenceKey.sort)
            invalidateBrowseCaches()
        }
    }
    @Published private(set) var genres: [LibraryGenre] = []
    @Published private(set) var taggedAudiobookAlbumKeys: Set<String> = []
    @Published private(set) var lastSharedFolderScan: Date?
    @Published private(set) var sharedFolderTrackCount = 0
    @Published private(set) var sharedFolderIsReady = false
    @Published private(set) var persistentMusicFolderName: String?
    @Published private(set) var persistentMusicFolderIsConnected = false
    @Published private(set) var isBootstrapping = true
    @Published private(set) var scanStatus = "Waiting for first scan"
    @Published private(set) var favoriteTrackIDs: Set<UUID> = []
    @Published private(set) var recentPlayDates: [UUID: Date] = [:]
    @Published private(set) var playlists: [UserPlaylist] = []
    @Published private(set) var metadataOverrides: [UUID: TrackMetadataOverride] = [:] {
        didSet {
            invalidateBrowseCaches()
            browseRevision &+= 1
        }
    }
    private var downloadedCatalogMetadata: [UUID: TrackMetadataOverride] = [:]
    @Published private(set) var artistMetadataOverrides: [String: ArtistMetadataOverride] = [:] {
        didSet {
            invalidateBrowseCaches()
            browseRevision &+= 1
        }
    }
    @Published private(set) var browseRevision = 0

    private let database = LibraryDatabase()
    let gainAnalysis = GainAnalysisJob()

    func startGainAnalysis(_ groups: [[Track]], album: Bool, player: PlayerController) {
        gainAnalysis.start(groups: groups, album: album, database: database, player: player)
    }

    func playbackGain(at url: URL) async -> ReplayGainTags {
        await MetadataReader().playbackGain(at: url, database: database)
    }
    private let reader = MetadataReader()
    private var ignoredLocalPaths: Set<String> = []
    private var knownModificationDates: [String: Date] = [:]
    private var didBootstrap = false
    private var displaySnapshotDeferralDepth = 0
    private var displaySnapshotDirty = false
    private var displaySnapshotWriteTask: Task<Void, Never>?
    private var libraryMutationGeneration = 0
    private var persistentMusicFolderURL: URL?
    private var persistentMusicFolderAccessIsActive = false
    private var cachedFilteredTracks: [String: [Track]] = [:]
    private var cachedArtists: [String: [Artist]] = [:]
    private var cachedAlbums: [String: [Album]] = [:]
    private var audiobookSelection = AudiobookAlbumSelection()

    private nonisolated static let displaySnapshotURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("library-display-cache.json")
    }()

    private nonisolated static let displayArtworkDirectoryURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("LibraryDisplayArtwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    private nonisolated static let maximumLegacyDisplaySnapshotBytes: Int64 = 25 * 1_048_576

    private enum PersistenceKey {
        static let favorites = "resonance.favoriteTrackIDs"
        static let recentPlays = "resonance.recentPlayDates"
        static let playlists = "resonance.playlists"
        static let ignoredLocalPaths = "resonance.ignoredLocalPaths"
        static let grouping = "resonance.library.grouping"
        static let sortDirection = "resonance.library.sortDirection"
        static let content = "resonance.library.content"
        static let genreID = "resonance.library.genreID"
        static let sort = "resonance.library.sort"
    }

    init() {
        let defaults = UserDefaults.standard
        grouping = defaults.string(forKey: PersistenceKey.grouping).flatMap(LibraryGrouping.init(rawValue:)) ?? .artists
        sortDirection = defaults.string(forKey: PersistenceKey.sortDirection).flatMap(SortDirection.init(rawValue:)) ?? .ascending
        content = defaults.string(forKey: PersistenceKey.content).flatMap(LibraryContent.init(rawValue:)) ?? .all
        genreID = defaults.string(forKey: PersistenceKey.genreID)
        sort = defaults.string(forKey: PersistenceKey.sort).flatMap(LibrarySort.init(rawValue:)) ?? .title
        restorePersistentMusicFolderAccess()
        favoriteTrackIDs = Self.loadFavoriteIDs()
        recentPlayDates = Self.loadRecentPlayDates()
        playlists = Self.loadPlaylists()
        metadataOverrides = Self.loadMetadataOverrides()
        downloadedCatalogMetadata = Self.loadDownloadedCatalogMetadata()
        artistMetadataOverrides = Self.loadArtistMetadataOverrides()
        ignoredLocalPaths = Self.loadIgnoredLocalPaths()
    }

    var filteredTracks: [Track] {
        let key = browseCacheKey("tracks")
        if let cached = cachedFilteredTracks[key] { return cached }
        let base = tracks.filter { matchesContent($0) && matchesGenre($0) && matchesSearch($0) }
        let result = sort.ordered(base, direction: sortDirection)
        cachedFilteredTracks[key] = result
        return result
    }

    var artists: [Artist] {
        cachedArtistsResult(useAlbumArtist: false)
    }

    var albumArtists: [Artist] {
        cachedArtistsResult(useAlbumArtist: true)
    }

    var albums: [Album] { catalogAlbums(applyBrowseFilters: true) }

    func catalogAlbums(applyBrowseFilters: Bool = false) -> [Album] {
        let key = browseCacheKey(applyBrowseFilters ? "albums" : "full-catalog-albums")
        if let cached = cachedAlbums[key] { return cached }
        let variousKeys = Self.mixedArtistAlbumKeys(in: tracks)
        let source = applyBrowseFilters ? albumTracks(variousKeys: variousKeys) : tracks
        var albums = makeAlbums(from: source, variousAlbumKeys: variousKeys)
        if applyBrowseFilters, !searchText.isEmpty {
            albums = albums.filter { album in
                album.title.localizedCaseInsensitiveContains(searchText) ||
                    album.artist.localizedCaseInsensitiveContains(searchText) || album.tracks.contains(where: matchesSearch)
            }
        }
        let result = sort.ordered(albums, direction: sortDirection)
        cachedAlbums[key] = result
        return result
    }

    func updateAudiobookSelection(_ selection: AudiobookAlbumSelection) {
        guard audiobookSelection != selection else { return }
        audiobookSelection = selection
        if content != .all { updateBrowseSelection() }
    }

    var filteredPlaylists: [UserPlaylist] {
        guard !searchText.isEmpty else { return playlists }
        return playlists.filter { playlist in
            if playlist.name.localizedCaseInsensitiveContains(searchText) { return true }
            return tracks(in: playlist.id).contains { track in
                [track.title, track.artist, track.albumArtist, track.album]
                    .contains { $0.localizedCaseInsensitiveContains(searchText) }
            }
        }
    }

    var favoriteTracks: [Track] {
        filteredTracks.filter { favoriteTrackIDs.contains($0.id) }
    }

    var recentlyAddedTracks: [Track] {
        Array(filteredTracks.sorted { $0.dateAdded > $1.dateAdded }.prefix(100))
    }

    var recentlyPlayedTracks: [Track] {
        let byID = Dictionary(uniqueKeysWithValues: filteredTracks.map { ($0.id, $0) })
        return recentPlayDates
            .sorted { $0.value > $1.value }
            .compactMap { byID[$0.key] }
            .prefix(100)
            .map { $0 }
    }

    var sharedMusicFolderURL: URL {
        persistentMusicFolderURL ?? legacySharedMusicFolderURL
    }

    var sharedMusicFolderDisplayPath: String {
        if let persistentMusicFolderName {
            return "Files › \(persistentMusicFolderName)"
        }
        return "On My Device › MeiKyo › \(Self.sharedMusicFolderName)"
    }

    var usesPersistentMusicFolder: Bool {
        persistentMusicFolderURL != nil
    }

    var activeMusicFolderName: String {
        persistentMusicFolderName ?? Self.sharedMusicFolderName
    }

    /// Selects a user-owned Files folder as the library root. Existing music
    /// is copied into it without deleting the app-container copy, preserving
    /// the existing folder tree and making the migration recoverable.
    func configurePersistentMusicFolder(at selectedURL: URL) async -> String? {
        // Keep the exact picker URL for the access request and all coordinated
        // operations. Normalizing it first can strip the security scope.
        let destination = selectedURL
        guard destination.isFileURL else { return "Choose a folder from the Files app." }

        let destinationAccess = destination.startAccessingSecurityScopedResource()
        guard destinationAccess else {
            return "MeiKyo could not access that Files folder. Choose it again and allow access."
        }

        let previousRoot = sharedMusicFolderURL
        let previousPersistentURL = persistentMusicFolderURL
        let legacyRoot = legacySharedMusicFolderURL

        do {
            if previousRoot.standardizedFileURL.path != destination.standardizedFileURL.path {
                try await Task.detached(priority: .utility) {
                    try Self.copyDirectoryContentsIfPresent(from: previousRoot, to: destination)
                }.value
            }
            let bookmark = try destination.bookmarkData(
                options: .minimalBookmark,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            if persistentMusicFolderAccessIsActive, let previousPersistentURL {
                previousPersistentURL.stopAccessingSecurityScopedResource()
            }
            persistentMusicFolderURL = destination
            persistentMusicFolderName = destination.lastPathComponent
            persistentMusicFolderAccessIsActive = destinationAccess
            persistentMusicFolderIsConnected = true
            PersistentMusicFolderBookmarkStore.save(bookmark)
            ensureSharedMusicFolder()
            await scanDocuments(forceMetadataRefresh: true)
            let copiedFromLegacy = previousRoot.standardizedFileURL.path == legacyRoot.standardizedFileURL.path
            return copiedFromLegacy
                ? "Your music was copied to the persistent Files folder. The original Finder copy was left untouched."
                : "The persistent Files folder is now active."
        } catch {
            destination.stopAccessingSecurityScopedResource()
            return "MeiKyo could not prepare that folder: \(error.localizedDescription)"
        }
    }

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        defer { isBootstrapping = false }
        // Keychain access can be unavailable before the first unlock after a
        // reboot. Retry the existing bookmark as the app becomes active; this
        // restores access without scanning or replacing the cached catalog.
        restorePersistentMusicFolderAccess()
        if usesPersistentMusicFolder {
            sharedFolderIsReady = persistentMusicFolderIsConnected
        } else {
            ensureSharedMusicFolder()
        }

        let startupGeneration = libraryMutationGeneration
        let cachedTracks = await Task.detached(priority: .utility) {
            Self.loadDisplaySnapshot()
        }.value
        guard startupGeneration == libraryMutationGeneration, !isScanning else { return }
        if !cachedTracks.isEmpty {
            tracks = rebaseCachedTracks(cachedTracks).map(applyMetadataOverride)
            scanStatus = "Cached library ready — \(tracks.count) tracks"
        }

        let stored = await database.loadAll(includeArtwork: false).filter { track in
            guard let url = track.fileURL else { return true }
            return !ignoredLocalPaths.contains(Self.normalizedPathForInventory(url))
        }
        guard startupGeneration == libraryMutationGeneration, !isScanning else { return }
        if !stored.isEmpty {
            let rebasedStored = rebaseCachedTracks(stored)
            reconcilePersistedIndex(rebasedStored, preservingArtworkFrom: cachedTracks)
        } else if cachedTracks.isEmpty {
            scanStatus = "Scan your music folder to build the library"
        }

        if !stored.isEmpty {
            Task { [weak self] in
                guard let self else { return }
                let hydrated = await self.database.loadAll(includeArtwork: true)
                guard startupGeneration == self.libraryMutationGeneration, !self.isScanning else { return }
                self.mergeCachedArtwork(from: hydrated)
                self.persistDisplaySnapshot()
            }
        }
    }

    private func reconcilePersistedIndex(
        _ stored: [Track],
        preservingArtworkFrom cachedTracks: [Track]
    ) {
        let cachedByID = Dictionary(uniqueKeysWithValues: cachedTracks.map { ($0.id, $0) })
        tracks = stored.map { storedTrack in
            var merged = applyMetadataOverride(storedTrack)
            if let cached = cachedByID[storedTrack.id], let artworkData = cached.artworkData {
                merged.artworkData = artworkData
                merged.artworkIsEmbedded = cached.artworkIsEmbedded
            }
            return merged
        }
        scanStatus = "Cached library ready — \(tracks.count) tracks"
    }

    private func rebaseCachedTracks(_ source: [Track]) -> [Track] {
        let rebased = source.map(rebaseTrackIntoSelectedMusicFolder)
        let changedCount = zip(source, rebased).reduce(into: 0) { count, pair in
            if pair.0.fileURL != pair.1.fileURL { count += 1 }
        }
        ResonanceDiagnostics.shared.recordDeferred(
            "library.cached.fileprovider.rebase",
            details: [
                "changedCount": String(changedCount),
                "trackCount": String(source.count)
            ]
        )
        return rebased
    }

    /// The display snapshot and SQLite index can outlive a change from the
    /// app-managed music folder to a user-selected Files folder. Rebase old
    /// managed-folder URLs before they enter the playback queue, otherwise
    /// adjacent files such as audiobook `.lrc` companions remain invisible
    /// even though the selected folder is the active library root.
    private func rebaseTrackIntoSelectedMusicFolder(_ track: Track) -> Track {
        guard usesPersistentMusicFolder,
              let fileURL = track.fileURL,
              fileURL.isFileURL else { return track }

        let legacyRoot = legacySharedMusicFolderURL.standardizedFileURL
        let path = fileURL.standardizedFileURL.path
        let rootPath = legacyRoot.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        if path.hasPrefix(prefix) {
            let relativePath = String(path.dropFirst(prefix.count))
            guard !relativePath.isEmpty else { return track }
            var rebased = track
            rebased.fileURL = sharedMusicFolderURL.appendingPathComponent(relativePath)
            return rebased
        }

        guard let persistentMusicFolderURL,
              let rebasedURL = PersistentMusicFolderBookmarkStore.rebasedCachedTrackURL(
                fileURL,
                selectedFolder: persistentMusicFolderURL
              ) else { return track }
        var rebased = track
        rebased.fileURL = rebasedURL
        return rebased
    }

    private func mergeCachedArtwork(from cachedTracks: [Track]) {
        let artworkByID = Dictionary(
            uniqueKeysWithValues: cachedTracks.compactMap { track -> (UUID, (Data, Bool))? in
                guard let artworkData = track.artworkData else { return nil }
                return (track.id, (artworkData, track.artworkIsEmbedded))
            }
        )
        guard !artworkByID.isEmpty else { return }
        tracks = tracks.map { track in
            guard let (artworkData, artworkIsEmbedded) = artworkByID[track.id] else {
                return track
            }
            guard track.artworkData != artworkData || track.artworkIsEmbedded != artworkIsEmbedded else {
                return track
            }
            var hydrated = track
            hydrated.artworkData = artworkData
            hydrated.artworkIsEmbedded = artworkIsEmbedded
            return hydrated
        }
    }

    func refreshForActiveState() async {
        restorePersistentMusicFolderAccess()
        await bootstrap()
    }

    private func restorePersistentMusicFolderAccess() {
        guard !persistentMusicFolderAccessIsActive else { return }
        guard let bookmark = PersistentMusicFolderBookmarkStore.load() else {
            persistentMusicFolderIsConnected = false
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "library.folder_bookmark.restore",
                details: ["result": "missing"]
            )
            return
        }

        var isStale = false
        do {
            let url = try URL(
                resolvingBookmarkData: bookmark,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            // Use the bookmark's URL directly; normalizing it first can strip
            // the security-scoped capability returned by Files.
            let accessStarted = url.startAccessingSecurityScopedResource()
            persistentMusicFolderURL = url
            persistentMusicFolderName = url.lastPathComponent
            persistentMusicFolderAccessIsActive = accessStarted
            persistentMusicFolderIsConnected = accessStarted
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "library.folder_bookmark.restore",
                details: ["result": accessStarted ? "access-started" : "access-denied", "stale": String(isStale)]
            )
            if isStale, let refreshed = try? url.bookmarkData(
                options: .minimalBookmark,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            ) {
                PersistentMusicFolderBookmarkStore.save(refreshed)
            }
        } catch {
            persistentMusicFolderIsConnected = false
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "library.folder_bookmark.restore",
                details: ["result": "resolution-failed"]
            )
        }
    }

    func scanSharedMusicFolder(forceMetadataRefresh: Bool = true) async {
        ensureSharedMusicFolder()
        await scanDocuments(forceMetadataRefresh: forceMetadataRefresh)
    }

    func refreshDownloadedTrack(
        at url: URL,
        parsedTrack: Track? = nil,
        catalogTrack: Track? = nil
    ) async {
        await refreshDownloadedTracks([(
            url: url,
            parsedTrack: parsedTrack,
            catalogTrack: catalogTrack
        )])
    }

    /// Applies several completed downloads as one visible library update. A
    /// large download batch must not publish a SwiftUI/database/display
    /// snapshot mutation for every file; that turns a network transfer into a
    /// sustained main-actor workload even when the visualizer is closed.
    func refreshDownloadedTracks(
        _ refreshes: [(url: URL, parsedTrack: Track?, catalogTrack: Track?)]
    ) async {
        guard !refreshes.isEmpty else {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "library.download_refresh.empty_request"
            )
            return
        }
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "library.download_refresh.begin",
            details: [
                "requestedCount": String(refreshes.count),
                "beforeTrackCount": String(tracks.count),
                "contentFilter": content.rawValue,
                "genreFilterActive": String(genreID != nil),
                "genreFilterID": genreID ?? "none",
                "searchActive": String(!searchText.isEmpty),
                "grouping": String(describing: grouping)
            ]
        )
        // Invalidate an in-flight scan before any asynchronous rereads or
        // database writes. Otherwise that scan could publish its older
        // snapshot after this targeted refresh completes.
        libraryMutationGeneration &+= 1
        var refreshedCount = 0
        var addedCount = 0
        var unsupportedExtensionCount = 0
        var missingMetadataCount = 0
        var catalogMetadataCount = 0
        var artistMismatchCount = 0
        var albumArtistMismatchCount = 0
        var albumMismatchCount = 0
        var updatedTracks = tracks
        var databaseUpdates: [Track] = []
        databaseUpdates.reserveCapacity(refreshes.count)
        for refresh in refreshes {
            let url = refresh.url
            guard MetadataReader.supportedExtensions.contains(url.pathExtension.lowercased()) else {
                unsupportedExtensionCount += 1
                continue
            }
            // Download finalization already knows the destination inside the
            // app's Documents folder. Resolving symlinks here performs
            // synchronous file system work on the main actor and can trip the
            // iOS watchdog while a large background batch is completing.
            let path = normalizedDownloadPath(url)
            let parsed: Track?
            if let catalogTrack = refresh.catalogTrack {
                parsed = catalogTrack
                catalogMetadataCount += 1
                if let fileTrack = refresh.parsedTrack {
                    if fileTrack.artist.localizedCaseInsensitiveCompare(catalogTrack.artist) != .orderedSame {
                        artistMismatchCount += 1
                    }
                    if fileTrack.albumArtist.localizedCaseInsensitiveCompare(catalogTrack.albumArtist) != .orderedSame {
                        albumArtistMismatchCount += 1
                    }
                    if fileTrack.album.localizedCaseInsensitiveCompare(catalogTrack.album) != .orderedSame {
                        albumMismatchCount += 1
                    }
                }
            } else if let parsedTrack = refresh.parsedTrack {
                parsed = parsedTrack
            } else {
                parsed = await reader.track(from: url)
            }
            guard let parsed else {
                missingMetadataCount += 1
                continue
            }
            let existingIndex = updatedTracks.firstIndex { track in
                guard let fileURL = track.fileURL else { return false }
                return normalizedDownloadPath(fileURL) == path
            }
            let existing = existingIndex.map { updatedTracks[$0] }
            let refreshed = applyMetadataOverride(preservingIdentity(of: parsed, existing: existing))

            if let existingIndex {
                updatedTracks[existingIndex] = refreshed
            } else {
                updatedTracks.append(refreshed)
                addedCount += 1
            }
            ignoredLocalPaths.remove(path)
            knownModificationDates[path] = modificationDate(for: url)
            if refresh.catalogTrack != nil {
                downloadedCatalogMetadata[refreshed.id] = Self.catalogMetadataOverride(from: parsed)
            }
            databaseUpdates.append(refreshed)
            refreshedCount += 1
        }
        guard refreshedCount > 0 else {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "library.download_refresh.end",
                details: [
                    "result": "no_tracks_indexed",
                    "requestedCount": String(refreshes.count),
                    "unsupportedExtensions": String(unsupportedExtensionCount),
                    "missingMetadata": String(missingMetadataCount),
                    "trackCount": String(tracks.count)
                ]
            )
            return
        }
        if catalogMetadataCount > 0 {
            persistDownloadedCatalogMetadata()
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "library.download_refresh.catalog_metadata",
                details: [
                    "trackCount": String(catalogMetadataCount),
                    "artistMismatches": String(artistMismatchCount),
                    "albumArtistMismatches": String(albumArtistMismatchCount),
                    "albumMismatches": String(albumMismatchCount)
                ]
            )
        }
        let databaseWriteStart = Date()
        let databaseWriteSucceeded = await database.upsert(databaseUpdates)
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "library.download_refresh.database_batch",
            details: [
                "trackCount": String(databaseUpdates.count),
                "durationMs": String(Int(Date().timeIntervalSince(databaseWriteStart) * 1_000)),
                "committed": String(databaseWriteSucceeded)
            ]
        )
        tracks = updatedTracks
        sharedFolderTrackCount += addedCount
        persistIgnoredLocalPaths()
        cleanPersistedCollections()
        persistDisplaySnapshot()
        lastSharedFolderScan = Date()
        scanStatus = "Indexed \(tracks.count) track\(tracks.count == 1 ? "" : "s")"
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "library.download_refresh.end",
            details: [
                "result": "indexed",
                "requestedCount": String(refreshes.count),
                "refreshedCount": String(refreshedCount),
                "addedCount": String(addedCount),
                "updatedCount": String(refreshedCount - addedCount),
                "unsupportedExtensions": String(unsupportedExtensionCount),
                "missingMetadata": String(missingMetadataCount),
                "trackCount": String(tracks.count),
                "contentFilter": content.rawValue,
                "genreFilterActive": String(genreID != nil),
                "genreFilterID": genreID ?? "none",
                "searchActive": String(!searchText.isEmpty),
                "grouping": String(describing: grouping)
            ]
        )
    }

    func beginDisplaySnapshotDeferral() {
        displaySnapshotDeferralDepth += 1
    }

    func endDisplaySnapshotDeferral() {
        displaySnapshotDeferralDepth = max(0, displaySnapshotDeferralDepth - 1)
        guard displaySnapshotDeferralDepth == 0, displaySnapshotDirty else { return }
        persistDisplaySnapshot()
    }

    func importURLs(_ urls: [URL]) async {
        isScanning = true
        scanStatus = "Reading selected music…"
        defer { isScanning = false }
        var importedURLs: [URL] = []
        var selectedLibraryFolder = false

        for selectedURL in urls {
            let selectedURLAccess = selectedURL.startAccessingSecurityScopedResource()
            var retainSelectedURLAccess = false
            defer {
                if selectedURLAccess && !retainSelectedURLAccess {
                    selectedURL.stopAccessingSecurityScopedResource()
                }
            }
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: selectedURL.path, isDirectory: &isDirectory)
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "library.folder_bookmark.selection_access",
                details: [
                    "scopeStarted": String(selectedURLAccess),
                    "isDirectory": String(isDirectory.boolValue)
                ]
            )

            // A selected folder is the user's library, not an import source.
            // Keep its security-scoped bookmark and scan it in place so files
            // beside the audio—especially audiobook LRC companions—remain
            // discoverable at their original URLs.
            if isDirectory.boolValue {
                guard selectedURLAccess,
                      let bookmark = try? selectedURL.bookmarkData(
                    options: .minimalBookmark,
                    includingResourceValuesForKeys: nil,
                    relativeTo: nil
                ) else {
                    continue
                }
                if persistentMusicFolderAccessIsActive,
                   let previousPersistentURL = persistentMusicFolderURL {
                    previousPersistentURL.stopAccessingSecurityScopedResource()
                }
                persistentMusicFolderURL = selectedURL
                persistentMusicFolderName = selectedURL.lastPathComponent
                persistentMusicFolderAccessIsActive = true
                persistentMusicFolderIsConnected = true
                retainSelectedURLAccess = true
                PersistentMusicFolderBookmarkStore.save(bookmark)
                ResonanceDiagnostics.shared.recordDeferredAlways(
                    "library.folder_bookmark.selection_saved",
                    details: ["bookmarkBytes": String(bookmark.count)]
                )
                selectedLibraryFolder = true
                continue
            }

            ensureSharedMusicFolder()

            let sources = isDirectory.boolValue ? expandDirectory(selectedURL) : [selectedURL]
            let destinationRoot = isDirectory.boolValue
                ? sharedMusicFolderURL.appendingPathComponent(selectedURL.lastPathComponent, isDirectory: true)
                : sharedMusicFolderURL

            for source in sources {
                guard MetadataReader.supportedExtensions.contains(source.pathExtension.lowercased()) else { continue }
                let relativePath = isDirectory.boolValue
                    ? source.path.replacingOccurrences(of: selectedURL.path + "/", with: "")
                    : source.lastPathComponent

                do {
                    let importedURL = try ExternalFileCoordinator.read(at: source) { coordinatedSource in
                        try ExternalFileCoordinator.write(at: destinationRoot) { coordinatedRoot in
                            let target = coordinatedRoot.appendingPathComponent(relativePath)
                            try FileManager.default.createDirectory(
                                at: target.deletingLastPathComponent(),
                                withIntermediateDirectories: true
                            )
                            if !FileManager.default.fileExists(atPath: target.path) {
                                try FileManager.default.copyItem(at: coordinatedSource, to: target)
                            }
                            return target
                        }
                    }
                    ignoredLocalPaths.remove(normalizedPath(importedURL))
                    importedURLs.append(importedURL)
                } catch {
                    continue
                }
            }
        }

        isScanning = false
        persistIgnoredLocalPaths()
        if selectedLibraryFolder {
            await scanSharedMusicFolder(forceMetadataRefresh: true)
        }
        for url in importedURLs {
            await refreshDownloadedTrack(at: url)
        }
    }

    func isFavorite(_ track: Track) -> Bool {
        favoriteTrackIDs.contains(track.id)
    }

    func toggleFavorite(_ track: Track) {
        if favoriteTrackIDs.contains(track.id) {
            favoriteTrackIDs.remove(track.id)
        } else {
            favoriteTrackIDs.insert(track.id)
        }
        persistFavorites()
    }

    func isAlbumFavorite(_ album: Album) -> Bool {
        !album.tracks.isEmpty && album.tracks.allSatisfy { favoriteTrackIDs.contains($0.id) }
    }

    func toggleFavorite(_ album: Album) {
        let ids = Set(album.tracks.map(\.id))
        if ids.isSubset(of: favoriteTrackIDs) {
            favoriteTrackIDs.subtract(ids)
        } else {
            favoriteTrackIDs.formUnion(ids)
        }
        persistFavorites()
    }

    func markPlayed(_ track: Track) {
        recentPlayDates[track.id] = Date()
        if recentPlayDates.count > 250 {
            let retained = recentPlayDates.sorted { $0.value > $1.value }.prefix(200)
            recentPlayDates = Dictionary(uniqueKeysWithValues: retained.map { ($0.key, $0.value) })
        }
        persistRecentPlays()
    }

    @discardableResult
    func createPlaylist(named rawName: String) -> UUID? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let playlist = UserPlaylist(name: name)
        playlists.append(playlist)
        playlists.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        persistPlaylists()
        return playlist.id
    }

    func renamePlaylist(_ playlistID: UUID, to rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[index].name = name
        playlists[index].modifiedAt = Date()
        playlists.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        persistPlaylists()
    }

    func deletePlaylist(_ playlistID: UUID) {
        playlists.removeAll { $0.id == playlistID }
        persistPlaylists()
    }

    func add(_ track: Track, to playlistID: UUID) {
        _ = add([track], to: playlistID)
    }

    @discardableResult
    func add(_ tracksToAdd: [Track], to playlistID: UUID) -> Int {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return 0 }
        var existingIDs = Set(playlists[index].trackIDs)
        let newIDs = tracksToAdd.map(\.id).filter { existingIDs.insert($0).inserted }
        guard !newIDs.isEmpty else { return 0 }
        playlists[index].trackIDs.append(contentsOf: newIDs)
        playlists[index].modifiedAt = Date()
        persistPlaylists()
        return newIDs.count
    }

    func remove(_ track: Track, from playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[index].trackIDs.removeAll { $0 == track.id }
        playlists[index].modifiedAt = Date()
        persistPlaylists()
    }

    func moveTracks(in playlistID: UUID, from offsets: IndexSet, to destination: Int) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        var ids = playlists[index].trackIDs
        let validOffsets = offsets.filter { ids.indices.contains($0) }.sorted()
        let moving = validOffsets.map { ids[$0] }
        for offset in validOffsets.reversed() { ids.remove(at: offset) }
        let removedBeforeDestination = validOffsets.filter { $0 < destination }.count
        let insertionIndex = max(0, min(ids.count, destination - removedBeforeDestination))
        ids.insert(contentsOf: moving, at: insertionIndex)
        playlists[index].trackIDs = ids
        playlists[index].modifiedAt = Date()
        persistPlaylists()
    }

    func playlist(id: UUID) -> UserPlaylist? {
        playlists.first { $0.id == id }
    }

    func tracks(in playlistID: UUID) -> [Track] {
        guard let playlist = playlist(id: playlistID) else { return [] }
        let byID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        return playlist.trackIDs.compactMap { byID[$0] }
    }

    func artworkData(for track: Track) -> Data? {
        track.artworkData
    }

    func artworkIsEmbedded(for track: Track) -> Bool {
        track.artworkIsEmbedded
    }

    func hasMetadataOverride(_ track: Track) -> Bool {
        metadataOverrides[track.id] != nil
    }

    func applyArtworkToApp(for trackID: UUID, data: Data) {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        objectWillChange.send()
        var override = metadataOverrides[trackID] ?? TrackMetadataOverride()
        override.artworkData = data
        override.hasArtworkOverride = true
        metadataOverrides[trackID] = override
        tracks[index] = override.applying(to: tracks[index])
        persistMetadataOverrides()
    }

    func writeArtworkToFile(at url: URL, from track: Track, data: Data) async -> Bool {
        guard !data.isEmpty else { return false }
        let values = MetadataTagValues(
            title: track.title,
            artist: track.artist,
            albumArtist: track.albumArtist,
            album: track.album,
            trackNumber: track.trackNumber,
            discNumber: track.discNumber,
            releaseYear: track.releaseYear
        )
        do {
            try await Task.detached(priority: .utility) {
                try ExternalFileCoordinator.write(at: url) { coordinatedURL in
                    try MetadataTagWriter.write(
                        to: coordinatedURL,
                        values: values,
                        artworkData: data,
                        replaceArtwork: true
                    )
                }
            }.value
            return true
        } catch {
            ResonanceDiagnostics.shared.recordDeferred(
                "download.artworkEmbed.failed",
                details: ["format": url.pathExtension.lowercased()]
            )
            return false
        }
    }

    func applyArtworkToApp(forAlbumTrackIDs trackIDs: [UUID], data: Data) {
        objectWillChange.send()
        for trackID in trackIDs {
            guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { continue }
            var override = metadataOverrides[trackID] ?? TrackMetadataOverride()
            override.artworkData = data
            override.hasArtworkOverride = true
            metadataOverrides[trackID] = override
            tracks[index] = override.applying(to: tracks[index])
        }
        persistMetadataOverrides()
    }

    func applyArtworkToApp(for artist: Artist, data: Data) {
        let key = artistOverrideKey(name: artist.name, useAlbumArtist: artist.usesAlbumArtist)
        objectWillChange.send()
        artistMetadataOverrides[key] = ArtistMetadataOverride(artworkData: data, hasArtworkOverride: true)
        persistArtistMetadataOverrides()
    }

    func updateTrackMetadata(
        trackID: UUID,
        title: String,
        artist: String,
        albumArtist: String,
        album: String,
        trackNumber: Int,
        discNumber: Int,
        releaseYear: Int,
        artworkData: Data?,
        replaceArtwork: Bool
    ) async -> String? {
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "library.metadata.trackSave.begin",
            details: [
                "track": String(trackID.uuidString.prefix(8)),
                "artworkBytes": String(artworkData?.count ?? 0),
                "replaceArtwork": String(replaceArtwork)
            ]
        )
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "library.metadata.trackSave.rejected",
                details: ["reason": "track-not-in-library"]
            )
            return "The selected track is no longer in the local library."
        }
        let track = tracks[index]
        guard let url = track.fileURL, !track.isRemote else {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "library.metadata.trackSave.rejected",
                details: ["reason": track.isRemote ? "remote-track" : "missing-file-url"]
            )
            return "Metadata tags can only be edited on local files."
        }

        let values = MetadataTagValues(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            artist: artist.trimmingCharacters(in: .whitespacesAndNewlines),
            albumArtist: albumArtist.trimmingCharacters(in: .whitespacesAndNewlines),
            album: album.trimmingCharacters(in: .whitespacesAndNewlines),
            trackNumber: max(0, trackNumber),
            discNumber: max(1, discNumber),
            releaseYear: max(0, releaseYear)
        )
        let result = await MetadataWriteBatch.write([
            MetadataWriteRequest(
                id: trackID,
                url: url,
                values: values,
                artworkData: artworkData,
                replaceArtwork: replaceArtwork
            )
        ])
        if let failure = result.failures.first {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "library.metadata.trackSave.failed",
                details: [
                    "track": String(trackID.uuidString.prefix(8)),
                    "failureCount": String(result.failures.count),
                    "error": failure
                ]
            )
            return failure
        }

        metadataOverrides.removeValue(forKey: trackID)
        persistMetadataOverrides()
        ResonanceDiagnostics.shared.recordDeferred(
            "library.metadata.trackSave",
            details: [
                "writableCount": "1",
                "failureCount": "0",
                "extension": url.pathExtension.lowercased()
            ]
        )
        await refreshMetadataFiles(from: result, requests: [
            MetadataWriteRequest(
                id: trackID,
                url: url,
                values: values,
                artworkData: artworkData,
                replaceArtwork: replaceArtwork
            )
        ])
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "library.metadata.trackSave.rereadRequested",
            details: ["track": String(trackID.uuidString.prefix(8))]
        )
        return nil
    }

    func updateTrackMetadataInBackground(
        trackID: UUID,
        title: String,
        artist: String,
        albumArtist: String,
        album: String,
        trackNumber: Int,
        discNumber: Int,
        releaseYear: Int,
        artworkData: Data?,
        replaceArtwork: Bool
    ) {
        Task { [weak self] in
            guard let self else { return }
            let error = await self.updateTrackMetadata(
                trackID: trackID,
                title: title,
                artist: artist,
                albumArtist: albumArtist,
                album: album,
                trackNumber: trackNumber,
                discNumber: discNumber,
                releaseYear: releaseYear,
                artworkData: artworkData,
                replaceArtwork: replaceArtwork
            )
            ResonanceDiagnostics.shared.recordDeferred(
                "library.metadata.trackSave.complete",
                details: [
                    "success": String(error == nil),
                    "failureCount": error == nil ? "0" : "1"
                ]
            )
        }
    }

    func refreshedArtist(_ artist: Artist) -> Artist {
        let variousKeys = Self.mixedArtistAlbumKeys(in: tracks)
        let source = albumTracks(variousKeys: variousKeys)
        let currentTracks = source.filter { track in
            let trackIsVarious = variousKeys.contains(LibraryBrowseGrouping.mixedArtistAlbumIdentity(for: track))
            if trackIsVarious { return artist.name == "Various Artists" }
            let currentName = artist.usesAlbumArtist ? track.albumArtist : track.artist
            return currentName.localizedCaseInsensitiveCompare(artist.name) == .orderedSame
        }
        return makeArtist(
            name: artist.name,
            tracks: currentTracks,
            useAlbumArtist: artist.usesAlbumArtist,
            variousAlbumKeys: variousKeys
        )
    }

    func updateArtistMetadata(
        artist: Artist,
        name: String,
        albumArtist: String,
        artworkData: Data?,
        replaceArtwork: Bool,
        clearArtworkOverride: Bool
    ) async -> String? {
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "library.metadata.artistSave.begin",
            details: [
                "artistTrackCount": String(artist.albums.flatMap(\.tracks).count),
                "artworkBytes": String(artworkData?.count ?? 0),
                "replaceArtwork": String(replaceArtwork),
                "clearArtworkOverride": String(clearArtworkOverride)
            ]
        )
        let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedAlbumArtist = albumArtist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedName.isEmpty else { return "Enter an artist name." }
        guard !cleanedAlbumArtist.isEmpty else { return "Enter an album artist name." }

        let ids = Set(artist.albums.flatMap(\.tracks).map(\.id))
        guard !ids.isEmpty else { return "The selected artist has no tracks." }
        let oldName = artist.name
        let shouldRewriteTags = tracks.contains { track in
            ids.contains(track.id) && (
                track.artist.localizedCaseInsensitiveCompare(cleanedName) != .orderedSame
                || track.albumArtist.localizedCaseInsensitiveCompare(cleanedAlbumArtist) != .orderedSame
            )
        }
        let requests = shouldRewriteTags ? tracks.compactMap { track -> MetadataWriteRequest? in
            guard ids.contains(track.id), let url = track.fileURL, !track.isRemote else { return nil }
            let values = MetadataTagValues(
                title: track.title,
                artist: cleanedName,
                albumArtist: cleanedAlbumArtist,
                album: track.album,
                trackNumber: track.trackNumber,
                discNumber: track.discNumber,
                releaseYear: track.releaseYear
            )
            return MetadataWriteRequest(
                id: track.id,
                url: url,
                values: values,
                // Artist artwork is an app-level artist override. It must not
                // be copied into every song in the artist's catalog.
                artworkData: nil,
                replaceArtwork: false
            )
        } : []
        let writeResult = await MetadataWriteBatch.write(requests)
        let writableIDs = writeResult.successfulIDs
        let failures = writeResult.failures

        let oldKey = artistOverrideKey(name: oldName, useAlbumArtist: artist.usesAlbumArtist)
        let newKey = artistOverrideKey(name: cleanedName, useAlbumArtist: artist.usesAlbumArtist)

        objectWillChange.send()
        let previousOverride = artistMetadataOverrides[oldKey]
        artistMetadataOverrides.removeValue(forKey: oldKey)
        artistMetadataOverrides.removeValue(forKey: newKey)
        if clearArtworkOverride {
            // The explicit remove action wins over a rename or an existing
            // fallback image.
        } else if let artworkData, replaceArtwork {
            artistMetadataOverrides[newKey] = ArtistMetadataOverride(
                artworkData: artworkData,
                hasArtworkOverride: true
            )
        } else if let previousOverride {
            // Renaming an artist should not orphan its artist-only artwork.
            artistMetadataOverrides[newKey] = previousOverride
        }

        for id in writableIDs { metadataOverrides.removeValue(forKey: id) }
        persistMetadataOverrides()
        persistArtistMetadataOverrides()
        await refreshMetadataFiles(from: writeResult, requests: requests)
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "library.metadata.artistSave.end",
            details: [
                "requestCount": String(requests.count),
                "successCount": String(writableIDs.count),
                "failureCount": String(failures.count)
            ]
        )
        return failures.isEmpty ? nil : failures.first
    }

    func updateArtistMetadataInBackground(
        artist: Artist,
        name: String,
        albumArtist: String,
        artworkData: Data?,
        replaceArtwork: Bool,
        clearArtworkOverride: Bool
    ) {
        Task { [weak self] in
            guard let self else { return }
            let error = await self.updateArtistMetadata(
                artist: artist,
                name: name,
                albumArtist: albumArtist,
                artworkData: artworkData,
                replaceArtwork: replaceArtwork,
                clearArtworkOverride: clearArtworkOverride
            )
            ResonanceDiagnostics.shared.recordDeferred(
                "library.metadata.artistSave.complete",
                details: [
                    "success": String(error == nil),
                    "failureCount": error == nil ? "0" : "1"
                ]
            )
        }
    }

    func updateAlbumMetadata(
        trackIDs: [UUID],
        album: String,
        artist: String,
        albumArtist: String,
        discNumber: Int?,
        releaseYear: Int,
        artworkData: Data?,
        replaceArtwork: Bool
    ) async -> String? {
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "library.metadata.albumSave.begin",
            details: [
                "trackCount": String(trackIDs.count),
                "artworkBytes": String(artworkData?.count ?? 0),
                "replaceArtwork": String(replaceArtwork)
            ]
        )
        let ids = Set(trackIDs)
        guard !ids.isEmpty else { return "The selected album has no tracks." }
        let requests = tracks.compactMap { track -> MetadataWriteRequest? in
            guard ids.contains(track.id), let url = track.fileURL, !track.isRemote else { return nil }
            let values = MetadataTagValues(
                title: track.title,
                artist: artist.trimmingCharacters(in: .whitespacesAndNewlines),
                albumArtist: albumArtist.trimmingCharacters(in: .whitespacesAndNewlines),
                album: album.trimmingCharacters(in: .whitespacesAndNewlines),
                trackNumber: track.trackNumber,
                discNumber: discNumber.map { max(1, $0) } ?? track.discNumber,
                releaseYear: max(0, releaseYear)
            )
            return MetadataWriteRequest(
                id: track.id,
                url: url,
                values: values,
                artworkData: artworkData,
                replaceArtwork: replaceArtwork
            )
        }
        let writeResult = await MetadataWriteBatch.write(requests)
        let writableIDs = writeResult.successfulIDs
        let failures = writeResult.failures

        let preservingArtworkOverride = replaceArtwork && artworkData != nil
        ResonanceDiagnostics.shared.recordDeferred(
            "library.metadata.albumSave",
            details: [
                "trackCount": String(ids.count),
                "writableCount": String(writableIDs.count),
                "failureCount": String(failures.count),
                "preservingArtworkOverride": String(preservingArtworkOverride)
            ]
        )

        if writableIDs.isEmpty, let artworkData, replaceArtwork, failures.isEmpty {
            applyArtworkToApp(forAlbumTrackIDs: Array(ids), data: artworkData)
            return nil
        }

        // Artwork saved to the audio file is confirmed file artwork, not an
        // app-only suggestion. Removing sidecar overrides lets the targeted
        // reread mark the embedded image as authoritative.
        for id in writableIDs { metadataOverrides.removeValue(forKey: id) }
        persistMetadataOverrides()
        await refreshMetadataFiles(from: writeResult, requests: requests)
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "library.metadata.albumSave.end",
            details: [
                "requestCount": String(requests.count),
                "successCount": String(writableIDs.count),
                "failureCount": String(failures.count)
            ]
        )
        return failures.isEmpty ? nil : failures.first
    }

    /// Starts an album metadata save without making the editor wait for every
    /// file and artwork block to finish. The individual writes remain
    /// sequential and the targeted read-back still updates the library.
    func updateAlbumMetadataInBackground(
        trackIDs: [UUID],
        album: String,
        artist: String,
        albumArtist: String,
        discNumber: Int?,
        releaseYear: Int,
        artworkData: Data?,
        replaceArtwork: Bool
    ) {
        Task { [weak self] in
            guard let self else { return }
            let error = await self.updateAlbumMetadata(
                trackIDs: trackIDs,
                album: album,
                artist: artist,
                albumArtist: albumArtist,
                discNumber: discNumber,
                releaseYear: releaseYear,
                artworkData: artworkData,
                replaceArtwork: replaceArtwork
            )
            ResonanceDiagnostics.shared.recordDeferred(
                "library.metadata.albumSave.complete",
                details: [
                    "success": String(error == nil),
                    "failureCount": error == nil ? "0" : "1"
                ]
            )
        }
    }

    /// Metadata saves already know exactly which files were written. Reread
    /// those files only; a full Documents rescan can otherwise keep the editor
    /// in its Saving state while thousands of unrelated tracks are parsed.
    private func refreshMetadataFiles(
        from result: MetadataWriteBatchResult,
        requests: [MetadataWriteRequest]
    ) async {
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "library.metadata.reread.begin",
            details: [
                "requestCount": String(requests.count),
                "successfulCount": String(result.successfulIDs.count)
            ]
        )
        let successfulRequests = requests.filter { result.successfulIDs.contains($0.id) }
        for request in successfulRequests {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "library.metadata.reread.request",
                details: ["track": String(request.id.uuidString.prefix(8))]
            )
        }
        // Re-read the whole album as one library mutation. Calling the single
        // track helper repeatedly rewrites the database/display snapshot and
        // republishes the entire library for every track; a large album save
        // can otherwise make the player feel stalled while it catches up.
        await refreshDownloadedTracks(successfulRequests.map { (url: $0.url, parsedTrack: nil, catalogTrack: nil) })
        for request in successfulRequests {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "library.metadata.reread.completed",
                details: ["track": String(request.id.uuidString.prefix(8))]
            )
        }
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "library.metadata.reread.end",
            details: ["requestCount": String(requests.count)]
        )
    }

    func resetMetadataOverrides(for trackIDs: [UUID]) async {
        let ids = Set(trackIDs)
        for id in ids { metadataOverrides.removeValue(forKey: id) }
        persistMetadataOverrides()
        // The affected files are already known; reread only those tracks
        // instead of forcing a full-library metadata scan.
        let affectedURLs = tracks.compactMap { track -> URL? in
            guard ids.contains(track.id), let url = track.fileURL, !track.isRemote else { return nil }
            return url
        }
        for url in affectedURLs {
            await refreshDownloadedTrack(at: url)
        }
    }

    func removeArtist(_ artist: Artist, deletingFiles: Bool) async {
        let ids = Set(artist.albums.flatMap(\.tracks).map(\.id))
        await removeTracks(tracks.filter { ids.contains($0.id) }, deletingFiles: deletingFiles)
        artistMetadataOverrides.removeValue(
            forKey: artistOverrideKey(name: artist.name, useAlbumArtist: artist.usesAlbumArtist)
        )
        persistArtistMetadataOverrides()
    }

    func removeTracks(_ tracksToRemove: [Track], deletingFiles: Bool, alreadyRemoved: Bool = false) async {
        let requestedIDs = Set(tracksToRemove.map(\.id))
        let requestedTracks = tracks.filter { requestedIDs.contains($0.id) }
        guard !requestedTracks.isEmpty else { return }

        // Album artist browsing collapses duplicate local copies into one row.
        // Expand removals back to every local record for the selected logical
        // track so deleting an album also removes copies hidden by that view.
        let requestedTrackKeys = Set(requestedTracks.map(Self.albumArtistTrackIdentity))
        let removed = alreadyRemoved ? requestedTracks : tracks.filter { requestedTrackKeys.contains(Self.albumArtistTrackIdentity($0)) }
        let ids = Set(removed.map(\.id))
        guard !removed.isEmpty else { return }
        libraryMutationGeneration &+= 1
        tracks.removeAll { ids.contains($0.id) }
        favoriteTrackIDs.subtract(ids)
        recentPlayDates = recentPlayDates.filter { !ids.contains($0.key) }
        metadataOverrides = metadataOverrides.filter { !ids.contains($0.key) }
        downloadedCatalogMetadata = downloadedCatalogMetadata.filter { !ids.contains($0.key) }
        for index in playlists.indices {
            playlists[index].trackIDs.removeAll { ids.contains($0) }
        }
        persistFavorites()
        persistRecentPlays()
        persistPlaylists()
        persistMetadataOverrides()
        persistDownloadedCatalogMetadata()
        var deletedCount = 0
        var failedDeleteCount = 0
        var missingCount = 0
        for track in removed {
            guard let url = track.fileURL else { continue }
            let path = normalizedPath(url)
            if alreadyRemoved { ignoredLocalPaths.remove(path); continue }
            if deletingFiles {
                ignoredLocalPaths.remove(path)
                do {
                    let result = try ExternalFileCoordinator.write(at: url, options: .forDeleting) { coordinatedURL -> FileDeletionResult in
                        guard FileManager.default.fileExists(atPath: coordinatedURL.path) else { return .missing }
                        try FileManager.default.removeItem(at: coordinatedURL)
                        return .deleted
                    }
                    switch result {
                    case .deleted: deletedCount += 1
                    case .missing: missingCount += 1
                    }
                } catch {
                    failedDeleteCount += 1
                }
            } else {
                ignoredLocalPaths.insert(path)
            }
        }
        if deletingFiles {
            ResonanceDiagnostics.shared.recordDeferred(
                "library.fileDelete",
                details: [
                    "requested": String(requestedTracks.filter { $0.fileURL != nil }.count),
                    "expanded": String(removed.filter { $0.fileURL != nil }.count),
                    "duplicateCopiesIncluded": String(max(
                        0,
                        removed.filter { $0.fileURL != nil }.count - requestedTracks.filter { $0.fileURL != nil }.count
                    )),
                    "persistentMusicFolder": String(usesPersistentMusicFolder),
                    "deleted": String(deletedCount),
                    "missing": String(missingCount),
                    "failed": String(failedDeleteCount)
                ]
            )
        }
        persistIgnoredLocalPaths()
        let persistedIDs = Set(removed.filter { $0.fileURL != nil }.map(\.id))
        await database.delete(ids: persistedIDs)
        persistDisplaySnapshot()
    }

    func resetDemoLibrary() async {
        tracks = Self.demoTracks
        await database.replaceAll(with: [])
        try? FileManager.default.removeItem(at: Self.displaySnapshotURL)
    }

    private var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private var legacySharedMusicFolderURL: URL {
        documentsURL.appendingPathComponent(Self.sharedMusicFolderName, isDirectory: true)
    }

    private func persistDisplaySnapshot() {
        displaySnapshotDirty = true
        guard displaySnapshotDeferralDepth == 0 else { return }

        var cachedTracks: [CachedLibraryDisplayTrack] = []
        var artworkRecords: [(key: String, data: Data)] = []
        cachedTracks.reserveCapacity(tracks.count)

        for track in tracks {
            let artworkKey: String?
            if let artworkData = track.artworkData, !artworkData.isEmpty {
                let trackKey = track.id.uuidString
                artworkRecords.append((key: trackKey, data: artworkData))
                artworkKey = trackKey
            } else {
                artworkKey = nil
            }
            cachedTracks.append(CachedLibraryDisplayTrack(track, artworkKey: artworkKey))
        }

        let snapshot = CachedLibraryDisplaySnapshot(
            tracks: cachedTracks,
            artworkByAlbum: [:],
            artworkByTrack: [:]
        )
        let destination = Self.displaySnapshotURL
        let artworkDirectory = Self.displayArtworkDirectoryURL
        displaySnapshotWriteTask?.cancel()
        displaySnapshotWriteTask = Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
            for record in artworkRecords {
                guard !Task.isCancelled else { return }
                let artworkURL = artworkDirectory.appendingPathComponent(record.key).appendingPathExtension("data")
                try? record.data.write(to: artworkURL, options: .atomic)
            }
            guard !Task.isCancelled, let encoded = try? JSONEncoder().encode(snapshot) else { return }
            try? encoded.write(to: destination, options: .atomic)
        }
        displaySnapshotDirty = false
    }

    fileprivate nonisolated static func resolvedLocalURL(_ url: URL?, documentsURL: URL) -> URL? {
        guard let url, url.isFileURL else { return url }

        // Cached snapshots historically stored absolute URLs. An in-place app
        // update can change the container UUID while preserving Documents, so
        // restore files beneath the current Documents directory instead of
        // trusting the stale container component.
        let path = url.standardizedFileURL.path
        let marker = "/Documents/"
        guard let range = path.range(of: marker) else { return url }
        let relativePath = String(path[range.upperBound...])
        return documentsURL.appendingPathComponent(relativePath)
    }

    private nonisolated static func loadDisplaySnapshot() -> [Track] {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: displaySnapshotURL.path),
              let byteCount = attributes[.size] as? NSNumber,
              byteCount.int64Value <= maximumLegacyDisplaySnapshotBytes,
              let data = try? Data(contentsOf: displaySnapshotURL),
              let snapshot = try? JSONDecoder().decode(CachedLibraryDisplaySnapshot.self, from: data)
        else { return [] }

        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return snapshot.tracks.map { cached in
            let sidecarArtwork = cached.artworkKey.flatMap { key -> Data? in
                let url = displayArtworkDirectoryURL
                    .appendingPathComponent(key)
                    .appendingPathExtension("data")
                return try? Data(contentsOf: url)
            }
            return cached.track(
                artworkData: sidecarArtwork
                    ?? cached.artworkKey.flatMap { snapshot.artworkByTrack[$0] ?? snapshot.artworkByAlbum[$0] },
                documentsURL: documentsURL
            )
        }
    }

    private func ensureSharedMusicFolder() {
        guard !usesPersistentMusicFolder || persistentMusicFolderIsConnected else {
            sharedFolderIsReady = false
            scanStatus = "Reconnect the persistent Files music folder"
            return
        }
        do {
            if usesPersistentMusicFolder {
                try ExternalFileCoordinator.write(at: sharedMusicFolderURL) { coordinatedURL in
                    try FileManager.default.createDirectory(
                        at: coordinatedURL,
                        withIntermediateDirectories: true
                    )
                }
            } else {
                try FileManager.default.createDirectory(
                    at: sharedMusicFolderURL,
                    withIntermediateDirectories: true
                )
            }
            sharedFolderIsReady = true
        } catch {
            sharedFolderIsReady = false
            scanStatus = "Could not create the shared music folder"
        }
    }

    private func scanDocuments(forceMetadataRefresh: Bool) async {
        guard !isScanning else { return }
        libraryMutationGeneration &+= 1
        let scanGeneration = libraryMutationGeneration
        let hadExistingContent = !tracks.isEmpty
        // Keep the scan gate active even when cached content is already
        // visible. Previously this was false for an existing library, so a
        // second refresh could start another full metadata scan concurrently.
        isScanning = true
        scanStatus = hadExistingContent ? "Checking transferred music…" : "Scanning transferred music…"
        let scanStarted = Date()
        ResonanceDiagnostics.shared.recordDeferred(
            "library.scan.begin",
            details: [
                "forceMetadataRefresh": String(forceMetadataRefresh),
                "existingTrackCount": String(tracks.count),
                "contentVisible": String(hadExistingContent)
            ]
        )
        defer { isScanning = false }

        let scanRootURL = sharedMusicFolderURL
        let sharedRootPath = scanRootURL.standardizedFileURL.path + "/"
        let ignoredPaths = ignoredLocalPaths
        let inventory: LibraryDocumentInventory
        do {
            inventory = try await Task.detached(priority: .utility) {
                try ExternalFileCoordinator.read(at: scanRootURL) { coordinatedRoot in
                    try Self.collectDocumentInventory(
                        scanRootURL: coordinatedRoot,
                        sharedFolderPath: sharedRootPath,
                        ignoredPaths: ignoredPaths
                    )
                }
            }.value
        } catch {
            scanStatus = "Could not read the selected music folder"
            ResonanceDiagnostics.shared.recordDeferred(
                "library.scan.failed",
                details: ["reason": "external-folder-access"]
            )
            return
        }
        let urls = inventory.urls

        let currentPaths = Set(urls.map(normalizedPath))
        let existingByPath = Dictionary(
            uniqueKeysWithValues: tracks.compactMap { track -> (String, Track)? in
                guard let url = track.fileURL else { return nil }
                return (normalizedPath(url), track)
            }
        )

        let knownPaths = Set(existingByPath.keys)
        let modificationsChanged = inventory.modificationDates.contains { path, modified in
            knownModificationDates[path] != modified
        }
        let needsRefresh = forceMetadataRefresh || currentPaths != knownPaths || modificationsChanged

        ResonanceDiagnostics.shared.recordDeferredAlways(
            "library.scan.inventory",
            details: [
                "fileCount": String(urls.count),
                "companionCount": String(inventory.companionData.count),
                "lrcFileCount": String(inventory.lrcFileCount),
                "derivedCandidateCount": String(inventory.derivedCandidateCount),
                "enumeratedMatchCount": String(inventory.enumeratedMatchCount),
                "needsRefresh": String(needsRefresh),
                "durationMs": String(format: "%.1f", Date().timeIntervalSince(scanStarted) * 1000)
            ]
        )

        guard !currentPaths.isEmpty || knownPaths.isEmpty else {
            scanStatus = "No files returned — kept the cached library"
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "library.scan.keptCache",
                details: ["reason": "empty-inventory", "cachedTrackCount": String(tracks.count)]
            )
            return
        }
        guard scanGeneration == libraryMutationGeneration else { return }
        await Task.detached(priority: .utility) {
            PersistentLyricsCompanionDataStore.save(inventory.companionData)
        }.value
        guard scanGeneration == libraryMutationGeneration else { return }

        guard needsRefresh else {
            sharedFolderTrackCount = inventory.sharedFolderTrackCount
            lastSharedFolderScan = Date()
            scanStatus = "Up to date — \(sharedFolderTrackCount) file\(sharedFolderTrackCount == 1 ? "" : "s") in \(Self.sharedMusicFolderName)"
            ResonanceDiagnostics.shared.recordDeferred(
                "library.scan.complete",
                details: [
                    "result": "unchanged",
                    "trackCount": String(tracks.count),
                    "durationMs": String(format: "%.1f", Date().timeIntervalSince(scanStarted) * 1000)
                ]
            )
            return
        }

        var refreshed: [Track] = []
        let newModificationDates = inventory.modificationDates

        for url in urls {
            let path = normalizedPath(url)
            let modified = newModificationDates[path] ?? .distantPast
            let existing = existingByPath[path]
            let changed = knownModificationDates[path] != modified

            if !forceMetadataRefresh, !changed, let existing {
                refreshed.append(existing)
                continue
            }

            if let parsed = await reader.track(from: url) {
                refreshed.append(applyMetadataOverride(preservingIdentity(of: parsed, existing: existing)))
            } else if let existing {
                refreshed.append(existing)
            }
        }

        guard scanGeneration == libraryMutationGeneration else {
            scanStatus = "Library changed during scan; current library kept"
            ResonanceDiagnostics.shared.recordDeferred(
                "library.scan.discarded",
                details: [
                    "reason": "library-mutated-during-scan",
                    "trackCount": String(refreshed.count),
                    "durationMs": String(format: "%.1f", Date().timeIntervalSince(scanStarted) * 1000)
                ]
            )
            return
        }

        let refreshedTracks = deduplicate(refreshed)
        await database.replaceAll(with: refreshedTracks)

        guard scanGeneration == libraryMutationGeneration else {
            scanStatus = "Library changed during scan; current library kept"
            ResonanceDiagnostics.shared.recordDeferred(
                "library.scan.discarded",
                details: [
                    "reason": "library-mutated-during-database-write",
                    "trackCount": String(refreshedTracks.count),
                    "durationMs": String(format: "%.1f", Date().timeIntervalSince(scanStarted) * 1000)
                ]
            )
            return
        }

        sharedFolderTrackCount = inventory.sharedFolderTrackCount
        knownModificationDates = newModificationDates
        tracks = refreshedTracks
        cleanPersistedCollections()
        persistDisplaySnapshot()
        lastSharedFolderScan = Date()
        scanStatus = "Indexed \(tracks.count) track\(tracks.count == 1 ? "" : "s")"
        ResonanceDiagnostics.shared.recordDeferred(
            "library.scan.complete",
            details: [
                "result": "indexed",
                "trackCount": String(tracks.count),
                "durationMs": String(format: "%.1f", Date().timeIntervalSince(scanStarted) * 1000)
            ]
        )
    }

    private nonisolated static func collectDocumentInventory(
        scanRootURL: URL,
        sharedFolderPath: String,
        ignoredPaths: Set<String>
    ) throws -> LibraryDocumentInventory {
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
        var enumerationError: Error?
        guard let enumerator = FileManager.default.enumerator(
            at: scanRootURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, error in
                enumerationError = error
                return false
            }
        ) else {
            throw CocoaError(.fileReadUnknown)
        }
        let entries = enumerator.allObjects.compactMap { $0 as? URL }
        if let enumerationError { throw enumerationError }
        let allFiles = try entries.filter { url in
            try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        }
        let lrcURLs = allFiles.filter { $0.pathExtension.caseInsensitiveCompare("lrc") == .orderedSame }
        let lrcByMatchKey = Dictionary(grouping: lrcURLs) { lrcURL in
            LyricsCompanionMatcher.matchKey(
                parentPath: normalizedPathForInventory(lrcURL.deletingLastPathComponent()),
                stem: lrcURL.deletingPathExtension().lastPathComponent
            )
        }
        let urls = allFiles
            .filter { url in
                guard MetadataReader.supportedExtensions.contains(url.pathExtension.lowercased()) else {
                    return false
                }
                guard !ignoredPaths.contains(normalizedPathForInventory(url)) else { return false }
                return (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }

        var modificationDates: [String: Date] = [:]
        modificationDates.reserveCapacity(urls.count)
        for url in urls {
            modificationDates[normalizedPathForInventory(url)] =
                (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                ?? .distantPast
        }

        let sharedFolderTrackCount = urls.reduce(into: 0) { count, url in
            if url.standardizedFileURL.path.hasPrefix(sharedFolderPath) {
                count += 1
            }
        }
        var companionData: [String: Data] = [:]
        var derivedCandidateCount = 0
        var enumeratedMatchCount = 0
        for audioURL in urls {
            let parentURL = audioURL.deletingLastPathComponent()
            let normalizedParentPath = normalizedPathForInventory(parentURL)
            let stemKey = LyricsCompanionMatcher.matchKey(
                parentPath: normalizedParentPath,
                stem: audioURL.deletingPathExtension().lastPathComponent
            )
            let fullNameKey = LyricsCompanionMatcher.matchKey(
                parentPath: normalizedParentPath,
                stem: audioURL.lastPathComponent
            )
            let enumeratedMatches = (lrcByMatchKey[stemKey] ?? []) + (lrcByMatchKey[fullNameKey] ?? [])
            enumeratedMatchCount += enumeratedMatches.count

            let derivedCandidates = [
                audioURL.deletingPathExtension().appendingPathExtension("lrc"),
                audioURL.appendingPathExtension("lrc")
            ]
            derivedCandidateCount += derivedCandidates.reduce(into: 0) { count, candidate in
                if FileManager.default.fileExists(atPath: candidate.path) { count += 1 }
            }
            let candidates = derivedCandidates + enumeratedMatches
            guard let data = candidates.lazy.compactMap({ try? Data(contentsOf: $0) }).first else { continue }
            companionData[normalizedPathForInventory(audioURL)] = data
        }
        return LibraryDocumentInventory(
            urls: urls,
            modificationDates: modificationDates,
            sharedFolderTrackCount: sharedFolderTrackCount,
            companionData: companionData,
            lrcFileCount: lrcURLs.count,
            derivedCandidateCount: derivedCandidateCount,
            enumeratedMatchCount: enumeratedMatchCount
        )
    }

    private nonisolated static func normalizedPathForInventory(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private nonisolated static func copyDirectoryContentsIfPresent(from source: URL, to destination: URL) throws {
        try ExternalFileCoordinator.read(at: source) { coordinatedSource in
            try ExternalFileCoordinator.write(at: destination) { coordinatedDestination in
                var sourceIsDirectory: ObjCBool = false
                guard FileManager.default.fileExists(
                    atPath: coordinatedSource.path,
                    isDirectory: &sourceIsDirectory
                ), sourceIsDirectory.boolValue else {
                    return
                }

                try FileManager.default.createDirectory(
                    at: coordinatedDestination,
                    withIntermediateDirectories: true
                )
                let sourcePath = coordinatedSource.standardizedFileURL.path
                let enumerator = FileManager.default.enumerator(
                    at: coordinatedSource,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: []
                )
                if let enumerator {
                    for case let item as URL in enumerator {
                        let relativePath = String(item.standardizedFileURL.path.dropFirst(sourcePath.count))
                            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                        guard !relativePath.isEmpty else { continue }
                        let target = coordinatedDestination.appendingPathComponent(relativePath)
                        let isDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                        if isDirectory {
                            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                        } else if !FileManager.default.fileExists(atPath: target.path) {
                            try FileManager.default.createDirectory(
                                at: target.deletingLastPathComponent(),
                                withIntermediateDirectories: true
                            )
                            try FileManager.default.copyItem(at: item, to: target)
                        }
                    }
                }
            }
        }
    }

    private func preservingIdentity(of parsed: Track, existing: Track?) -> Track {
        guard let existing else { return parsed }
        let artworkData = parsed.artworkData
            ?? existing.artworkData.flatMap { MetadataReader.renderableArtworkData(from: $0) }
        return Track(
            id: existing.id,
            title: parsed.title,
            artist: parsed.artist,
            albumArtist: parsed.albumArtist,
            album: parsed.album,
            trackNumber: parsed.trackNumber,
            discNumber: parsed.discNumber,
            releaseYear: parsed.releaseYear,
            genre: parsed.genre,
            duration: parsed.duration,
            fileURL: parsed.fileURL,
            artworkData: artworkData,
            artworkIsEmbedded: artworkData != nil,
            dateAdded: existing.dateAdded
        )
    }

    private func allDocumentAudioURLs() -> [URL] {
        expandDirectory(documentsURL)
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private func expandDirectory(_ url: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
        let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        )
        return (enumerator?.allObjects as? [URL] ?? []).filter {
            MetadataReader.supportedExtensions.contains($0.pathExtension.lowercased())
        }
    }

    private func modificationDate(for url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    private func normalizedPath(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private func normalizedDownloadPath(_ url: URL) -> String {
        url.standardizedFileURL.path
    }

    private func browseCacheKey(_ surface: String) -> String {
        "\(surface)|\(sortDirection.rawValue)|\(searchText)"
    }

    private func updateBrowseSelection() {
        invalidateBrowseCaches()
        browseRevision &+= 1
    }

    private func updateGenreIndex() {
        var genresByID: [String: LibraryGenre] = [:]
        var taggedAlbums: Set<String> = []
        for track in tracks {
            if let genre = LibraryGenre(track.genre) {
                if genresByID[genre.id].map({ genre.name < $0.name }) ?? true {
                    genresByID[genre.id] = genre
                }
                if genre.isAudiobook { taggedAlbums.insert(AudiobookAlbumSelection.key(for: track)) }
            }
            if track.fileURL?.pathExtension.caseInsensitiveCompare("m4b") == .orderedSame {
                taggedAlbums.insert(AudiobookAlbumSelection.key(for: track))
            }
        }
        let sortedGenres = genresByID.values.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        if genres != sortedGenres { genres = sortedGenres }
        if taggedAudiobookAlbumKeys != taggedAlbums { taggedAudiobookAlbumKeys = taggedAlbums }
    }

    private func matchesGenre(_ track: Track) -> Bool {
        guard let genreID else { return true }
        return (LibraryGenre(track.genre)?.id ?? "") == genreID
    }

    private func matchesContent(_ track: Track) -> Bool {
        guard content != .all else { return true }
        let isAudiobook = audiobookSelection.contains(AudiobookAlbumSelection.key(for: track), local: true)
        return content.includes(isAudiobook: isAudiobook)
    }

    private func matchesSearch(_ track: Track) -> Bool {
        searchText.isEmpty || [track.title, track.artist, track.albumArtist, track.album, track.genre ?? ""]
            .contains { $0.localizedCaseInsensitiveContains(searchText) }
    }

    private func albumTracks(variousKeys: Set<String>) -> [Track] {
        guard content != .all || genreID != nil else { return tracks }
        let grouped = Dictionary(grouping: tracks) { albumIdentity(for: $0, variousKeys: variousKeys) }
        return grouped.values.flatMap { album -> [Track] in
            let isAudiobook = content != .all && album.contains { track in
                audiobookSelection.contains(AudiobookAlbumSelection.key(for: track), local: true)
            }
            guard content.includes(isAudiobook: isAudiobook), album.contains(where: matchesGenre) else { return [] }
            return album
        }
    }

    private func invalidateBrowseCaches() {
        cachedFilteredTracks.removeAll(keepingCapacity: true)
        cachedArtists.removeAll(keepingCapacity: true)
        cachedAlbums.removeAll(keepingCapacity: true)
    }

    private func deduplicate(_ input: [Track]) -> [Track] {
        Array(
            Dictionary(
                grouping: input,
                by: { $0.fileURL.map(normalizedPath) ?? $0.id.uuidString }
            ).compactMap(\.value.last)
        )
    }

    func catalogArtists() -> [Artist] {
        cachedArtistsResult(useAlbumArtist: false, applyBrowseFilters: false)
    }

    private func cachedArtistsResult(useAlbumArtist: Bool, applyBrowseFilters: Bool = true) -> [Artist] {
        let surface = useAlbumArtist ? "album-artists" : "artists"
        let key = browseCacheKey(applyBrowseFilters ? surface : "full-catalog-\(surface)")
        if let cached = cachedArtists[key] { return cached }
        let result = makeArtists(useAlbumArtist: useAlbumArtist, applyBrowseFilters: applyBrowseFilters)
        cachedArtists[key] = result
        return result
    }

    private func makeArtists(useAlbumArtist: Bool, applyBrowseFilters: Bool) -> [Artist] {
        let variousAlbumKeys = Self.mixedArtistAlbumKeys(in: tracks)
        var groups: [String: (name: String, tracks: [Track])] = [:]
        let source = applyBrowseFilters ? albumTracks(variousKeys: variousAlbumKeys) : tracks
        for track in source {
            let isVarious = variousAlbumKeys.contains(LibraryBrowseGrouping.mixedArtistAlbumIdentity(for: track))
            let name = isVarious ? "Various Artists" : (useAlbumArtist ? track.albumArtist : track.artist)
            let key = isVarious ? "various-artists" : "artist|\(name)"
            groups[key, default: (name: name, tracks: [])].tracks.append(track)
        }
        var mapped = groups.values.map { group in
            makeArtist(
                name: group.name,
                tracks: group.tracks,
                useAlbumArtist: useAlbumArtist,
                variousAlbumKeys: variousAlbumKeys
            )
        }
        if applyBrowseFilters, !searchText.isEmpty {
            mapped = mapped.filter { artist in
                artist.name.localizedCaseInsensitiveContains(searchText) ||
                artist.albums.contains { $0.tracks.contains(where: matchesSearch) }
            }
        }
        return mapped.sorted {
            sortDirection == .ascending
                ? $0.name.localizedStandardCompare($1.name) == .orderedAscending
                : $0.name.localizedStandardCompare($1.name) == .orderedDescending
        }
    }

    private func makeArtist(
        name: String,
        tracks: [Track],
        useAlbumArtist: Bool,
        variousAlbumKeys: Set<String>
    ) -> Artist {
        let key = artistOverrideKey(name: name, useAlbumArtist: useAlbumArtist)
        let artworkOverride = artistMetadataOverrides[key]
        let browseTracks = useAlbumArtist ? deduplicatedAlbumArtistTracks(tracks) : tracks
        let hasTrackOverride = tracks.contains { track in
            guard let override = metadataOverrides[track.id] else { return false }
            return useAlbumArtist ? override.albumArtist != nil : override.artist != nil
        }
        return Artist(
            id: key,
            name: name,
            albums: makeAlbums(from: browseTracks, variousAlbumKeys: variousAlbumKeys),
            usesAlbumArtist: useAlbumArtist,
            customArtworkData: artworkOverride?.artworkData,
            hasArtworkOverride: artworkOverride?.hasArtworkOverride ?? false,
            hasMetadataOverride: hasTrackOverride || artworkOverride != nil,
            genreSummary: LibraryGenre.summary(tracks.lazy.compactMap(\.browseGenre))
        )
    }

    private func artistOverrideKey(name: String, useAlbumArtist: Bool) -> String {
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(useAlbumArtist ? "albumArtist" : "artist")|\(normalizedName)"
    }

    private func albumIdentity(for track: Track, variousKeys: Set<String>) -> String {
        let mixedKey = LibraryBrowseGrouping.mixedArtistAlbumIdentity(for: track)
        if variousKeys.contains(mixedKey) { return "various|\(mixedKey)" }
        return "\(track.albumArtist)|\(track.album)"
    }

    /// An album-artist page can contain duplicate local copies with different
    /// track-artist tags. Keep one row for a matching album position and prefer
    /// the catalog-backed copy, which preserves the streaming catalog's tags.
    private func deduplicatedAlbumArtistTracks(_ source: [Track]) -> [Track] {
        let groups = Dictionary(grouping: source, by: Self.albumArtistTrackIdentity)
        let selected = groups.values.compactMap { candidates in
            candidates.sorted { lhs, rhs in
                let lhsHasCatalogMetadata = downloadedCatalogMetadata[lhs.id] != nil
                let rhsHasCatalogMetadata = downloadedCatalogMetadata[rhs.id] != nil
                if lhsHasCatalogMetadata != rhsHasCatalogMetadata {
                    return lhsHasCatalogMetadata
                }
                let lhsArtistIsDistinct = Self.normalizedArtistKey(lhs.artist) != Self.normalizedArtistKey(lhs.albumArtist)
                let rhsArtistIsDistinct = Self.normalizedArtistKey(rhs.artist) != Self.normalizedArtistKey(rhs.albumArtist)
                if lhsArtistIsDistinct != rhsArtistIsDistinct {
                    return lhsArtistIsDistinct
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }.first
        }
        return selected.sorted {
            ($0.discNumber, $0.trackNumber, $0.title, $0.id.uuidString)
                < ($1.discNumber, $1.trackNumber, $1.title, $1.id.uuidString)
        }
    }

    private nonisolated static func albumArtistTrackIdentity(_ track: Track) -> String {
        [
            normalizedArtistKey(track.albumArtist),
            normalizedArtistKey(track.album),
            String(track.discNumber),
            String(track.trackNumber),
            normalizedArtistKey(track.title)
        ].joined(separator: "|")
    }

    private func makeAlbums(from tracks: [Track], variousAlbumKeys: Set<String> = []) -> [Album] {
        Dictionary(grouping: tracks) { albumIdentity(for: $0, variousKeys: variousAlbumKeys) }.map { key, values in
            let sorted = values.sorted { ($0.discNumber, $0.trackNumber, $0.title) < ($1.discNumber, $1.trackNumber, $1.title) }
            let isVarious = key.hasPrefix("various|")
            return Album(
                id: key,
                title: sorted.first?.album ?? "Unknown Album",
                artist: isVarious ? "Various Artists" : (sorted.first?.albumArtist ?? "Unknown Artist"),
                tracks: sorted
            )
        }.sorted {
            sortDirection == .ascending
                ? $0.title.localizedStandardCompare($1.title) == .orderedAscending
                : $0.title.localizedStandardCompare($1.title) == .orderedDescending
        }
    }

    private nonisolated static func mixedArtistAlbumKeys(in tracks: [Track]) -> Set<String> {
        Dictionary(grouping: tracks, by: LibraryBrowseGrouping.mixedArtistAlbumIdentity)
            .compactMap { key, albumTracks -> String? in
                let trackArtists = Set(albumTracks.map { normalizedArtistKey($0.artist) }.filter { !$0.isEmpty })
                let albumArtists = Set(albumTracks.map { normalizedArtistKey($0.albumArtist) }.filter { !$0.isEmpty })
                let hasExplicitVariousAlbumArtist = albumArtists.contains { ["various artists", "various artist", "various", "va"].contains($0) }
                // A mismatch between track artist and a single named album
                // artist is normal (for example, Jimi Hendrix on a Jimi Hendrix
                // Experience album). Only an explicit Various label or
                // multiple album-artist values signals a compilation.
                return hasExplicitVariousAlbumArtist || (trackArtists.count > 1 && albumArtists.count > 1)
                    ? key
                    : nil
            }
            .reduce(into: Set<String>()) { result, key in result.insert(key) }
    }

    private nonisolated static func normalizedArtistKey(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func cleanPersistedCollections() {
        let validIDs = Set(tracks.map(\.id))
        favoriteTrackIDs.formIntersection(validIDs)
        recentPlayDates = recentPlayDates.filter { validIDs.contains($0.key) }
        metadataOverrides = metadataOverrides.filter { validIDs.contains($0.key) }
        downloadedCatalogMetadata = downloadedCatalogMetadata.filter { validIDs.contains($0.key) }
        persistFavorites()
        persistRecentPlays()
        persistMetadataOverrides()
        persistDownloadedCatalogMetadata()
    }

    private func applyMetadataOverride(_ track: Track) -> Track {
        let catalogTrack = downloadedCatalogMetadata[track.id]?.applying(to: track) ?? track
        return metadataOverrides[track.id]?.applying(to: catalogTrack) ?? catalogTrack
    }

    private static func catalogMetadataOverride(from track: Track) -> TrackMetadataOverride {
        return TrackMetadataOverride(
            title: track.title,
            artist: track.artist,
            albumArtist: track.albumArtist,
            album: track.album,
            trackNumber: track.trackNumber,
            discNumber: track.discNumber,
            releaseYear: track.releaseYear,
            artworkData: nil,
            artworkFileName: nil
        )
    }

    private nonisolated static var downloadedCatalogMetadataURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("downloaded-catalog-metadata.json")
    }

    private func persistDownloadedCatalogMetadata() {
        let stored = Dictionary(uniqueKeysWithValues: downloadedCatalogMetadata.map { ($0.key.uuidString, $0.value) })
        guard let data = try? JSONEncoder().encode(stored) else { return }
        try? data.write(to: Self.downloadedCatalogMetadataURL, options: .atomic)
    }

    private static func loadDownloadedCatalogMetadata() -> [UUID: TrackMetadataOverride] {
        guard let data = try? Data(contentsOf: downloadedCatalogMetadataURL),
              let stored = try? JSONDecoder().decode([String: TrackMetadataOverride].self, from: data) else { return [:] }
        var result: [UUID: TrackMetadataOverride] = [:]
        for (key, value) in stored {
            guard let id = UUID(uuidString: key) else { continue }
            result[id] = value
        }
        return result
    }

    private func persistFavorites() {
        UserDefaults.standard.set(favoriteTrackIDs.map(\.uuidString), forKey: PersistenceKey.favorites)
    }

    private func persistRecentPlays() {
        let stored = Dictionary(uniqueKeysWithValues: recentPlayDates.map { ($0.key.uuidString, $0.value.timeIntervalSince1970) })
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: PersistenceKey.recentPlays)
        }
    }

    private func persistPlaylists() {
        if let data = try? JSONEncoder().encode(playlists) {
            UserDefaults.standard.set(data, forKey: PersistenceKey.playlists)
        }
    }

    private nonisolated static var metadataOverridesURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("metadata-overrides.json")
    }

    private nonisolated static var artworkOverridesDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("ArtworkOverrides", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func persistMetadataOverrides() {
        var stored: [String: TrackMetadataOverride] = [:]
        for (id, var override) in metadataOverrides {
            if let artworkData = override.artworkData {
                let fileName = "track-\(id.uuidString).jpg"
                try? artworkData.write(to: Self.artworkOverridesDirectoryURL.appendingPathComponent(fileName), options: .atomic)
                override.artworkData = nil
                override.artworkFileName = fileName
            }
            stored[id.uuidString] = override
        }
        guard let data = try? JSONEncoder().encode(stored) else { return }
        try? data.write(to: Self.metadataOverridesURL, options: .atomic)
    }

    private static func loadMetadataOverrides() -> [UUID: TrackMetadataOverride] {
        guard let data = try? Data(contentsOf: metadataOverridesURL),
              let stored = try? JSONDecoder().decode([String: TrackMetadataOverride].self, from: data) else { return [:] }
        var result: [UUID: TrackMetadataOverride] = [:]
        for (key, value) in stored {
            guard let id = UUID(uuidString: key) else { continue }
            var restored = value
            if let fileName = value.artworkFileName {
                restored.artworkData = try? Data(contentsOf: artworkOverridesDirectoryURL.appendingPathComponent(fileName))
            }
            result[id] = restored
        }
        return result
    }

    private nonisolated static var artistMetadataOverridesURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("artist-metadata-overrides.json")
    }

    private func persistArtistMetadataOverrides() {
        let snapshot = artistMetadataOverrides
        Task.detached(priority: .utility) {
            var stored = snapshot
            for (key, var override) in snapshot {
                guard let artworkData = override.artworkData else { continue }
                let fileName = "artist-\(Self.stableArtworkFileName(for: key)).jpg"
                try? artworkData.write(to: Self.artworkOverridesDirectoryURL.appendingPathComponent(fileName), options: .atomic)
                override.artworkData = nil
                override.artworkFileName = fileName
                stored[key] = override
            }
            guard let data = try? JSONEncoder().encode(stored) else { return }
            try? data.write(to: Self.artistMetadataOverridesURL, options: .atomic)
        }
    }

    private static func loadArtistMetadataOverrides() -> [String: ArtistMetadataOverride] {
        guard let data = try? Data(contentsOf: artistMetadataOverridesURL),
              let stored = try? JSONDecoder().decode([String: ArtistMetadataOverride].self, from: data) else { return [:] }
        return stored.mapValues { value in
            var restored = value
            if let fileName = value.artworkFileName {
                restored.artworkData = try? Data(contentsOf: artworkOverridesDirectoryURL.appendingPathComponent(fileName))
            }
            return restored
        }
    }

    private nonisolated static func stableArtworkFileName(for value: String) -> String {
        value.utf8.map { String(format: "%02x", $0) }.joined()
    }

    private func persistIgnoredLocalPaths() {
        UserDefaults.standard.set(Array(ignoredLocalPaths).sorted(), forKey: PersistenceKey.ignoredLocalPaths)
    }

    private static func loadIgnoredLocalPaths() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: PersistenceKey.ignoredLocalPaths) ?? [])
    }

    private static func loadFavoriteIDs() -> Set<UUID> {
        let values = UserDefaults.standard.stringArray(forKey: PersistenceKey.favorites) ?? []
        return Set(values.compactMap(UUID.init(uuidString:)))
    }

    private static func loadRecentPlayDates() -> [UUID: Date] {
        guard let data = UserDefaults.standard.data(forKey: PersistenceKey.recentPlays),
              let stored = try? JSONDecoder().decode([String: Double].self, from: data) else { return [:] }
        var result: [UUID: Date] = [:]
        for (key, value) in stored {
            guard let id = UUID(uuidString: key) else { continue }
            result[id] = Date(timeIntervalSince1970: value)
        }
        return result
    }

    private static func loadPlaylists() -> [UserPlaylist] {
        guard let data = UserDefaults.standard.data(forKey: PersistenceKey.playlists),
              let decoded = try? JSONDecoder().decode([UserPlaylist].self, from: data) else { return [] }
        return decoded.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static let demoTracks: [Track] = [
        Track(title: "Glass Horizon", artist: "Northstar", album: "Night Signals", trackNumber: 1, releaseYear: 2024, duration: 254),
        Track(title: "Between Stations", artist: "Northstar", album: "Night Signals", trackNumber: 2, releaseYear: 2024, duration: 221),
        Track(title: "Afterimage", artist: "Northstar", album: "Night Signals", trackNumber: 3, releaseYear: 2024, duration: 289),
        Track(title: "Slow Current", artist: "Northstar", album: "Tidal Memory", trackNumber: 1, releaseYear: 2021, duration: 312),
        Track(title: "Low Light", artist: "Violet Static", album: "Soft Machines", trackNumber: 1, releaseYear: 2023, duration: 198),
        Track(title: "Signal Bloom", artist: "Violet Static", album: "Soft Machines", trackNumber: 2, releaseYear: 2023, duration: 247),
        Track(title: "Open Circuit", artist: "Violet Static", album: "Soft Machines", trackNumber: 3, releaseYear: 2023, duration: 230)
    ]
}

struct GainAnalysisProgress: Sendable {
    var total = 0
    var completed = 0
    var measured = 0
    var skipped = 0
    var failed = 0
    var albums = 0
    var fraction = 0.0
    var current = ""
    var cancelled = false
}

@MainActor
final class GainAnalysisJob: ObservableObject {
    @Published private(set) var progress: GainAnalysisProgress?
    @Published private(set) var running = false
    @Published private(set) var cancelling = false
    private var task: Task<Void, Never>?

    func cancel() {
        cancelling = true
        task?.cancel()
    }

    func start(groups: [[Track]], album: Bool, database: LibraryDatabase, player: PlayerController) {
        guard !running, !groups.isEmpty else { return }
        running = true
        cancelling = false
        progress = GainAnalysisProgress(total: groups.reduce(0) { $0 + $1.count })
        task = Task.detached(priority: .utility) { [weak self, weak player] in
            let result = await Self.analyze(groups: groups, album: album, database: database) { [weak self] update in
                self?.progress = update
            }
            await self?.finish(result, player: player)
        }
    }

    private func finish(_ result: GainAnalysisProgress, player: PlayerController?) {
        progress = result
        running = false
        cancelling = false
        task = nil
        if result.measured > 0 || result.albums > 0 { player?.reloadAnalyzedGain() }
        ResonanceDiagnostics.shared.recordDeferred("replayGain.analysis", details: [
            "measured": String(result.measured), "skipped": String(result.skipped),
            "failed": String(result.failed), "albums": String(result.albums), "cancelled": String(result.cancelled)
        ])
    }

    nonisolated static func analyze(groups: [[Track]], album: Bool, database: LibraryDatabase,
                                    publish: @MainActor @Sendable (GainAnalysisProgress) -> Void) async -> GainAnalysisProgress {
        var state = GainAnalysisProgress(total: groups.reduce(0) { $0 + $1.count })
        var lastPublish = -Double.infinity
        var seen = Set<URL>()
        for group in groups {
            if Task.isCancelled { break }
            // Check stamps and existing tags before deciding whether the whole
            // album needs measurements. A repeated pass never reads cached PCM.
            var inputs: [(String, GainRecord, ReplayGainTags)] = []
            var complete = true
            for track in group {
                if Task.isCancelled { break }
                do {
                    guard let url = track.fileURL, url.isFileURL else { throw CocoaError(.fileReadNoSuchFile) }
                    guard seen.insert(url).inserted else {
                        state.skipped += 1
                        state.completed += 1
                        continue
                    }
                    let record = try await database.gainRecord(url, includeBlocks: false)
                    let tags: ReplayGainTags
                    if record.cached { tags = record.tags }
                    else { tags = await MetadataReader().replayGain(at: url) }
                    inputs.append((track.title, record, tags))
                } catch {
                    if Task.isCancelled { break }
                    complete = false
                    state.completed += 1
                    state.failed += 1
                }
            }
            let batch = inputs.first?.1.albumBatch
            let current = batch?.hasPrefix("\(inputs.count):") == true && inputs.allSatisfy { $0.1.albumBatch == batch }
            let needsAlbum = album && complete && !current && inputs.contains { $0.2.albumGain == nil || $0.1.albumBatch != nil }
            var records: [GainRecord] = []
            var combined = GainMeasurement()
            for (title, original, tags) in inputs {
                if Task.isCancelled { break }
                state.current = title
                state.fraction = 0
                let now = ProcessInfo.processInfo.systemUptime
                if now - lastPublish > 0.25 {
                    await publish(state)
                    lastPublish = now
                }
                do {
                    var record = original
                    if record.cached {
                        if needsAlbum {
                            record = try await database.gainRecord(record.url, includeBlocks: true)
                            guard record.stamp == original.stamp, record.measurement != nil else {
                                throw CocoaError(.fileReadCorruptFile)
                            }
                        }
                        state.skipped += 1
                    } else if tags.trackGain == nil || needsAlbum {
                        let snapshot = state
                        let measurement = try await GainMeasurement.measure(record.url) { fraction in
                            var updated = snapshot
                            updated.fraction = fraction
                            await publish(updated)
                        }
                        try Task.checkCancellation()
                        record.measurement = measurement
                        record.tags = tags
                        if tags.trackGain == nil {
                            record.tags.trackGain = measurement.gain
                            record.tags.trackPeak = measurement.peak
                        }
                        try await database.saveGain(record)
                        if measurement.gain == nil { state.skipped += 1 } else { state.measured += 1 }
                    } else {
                        state.skipped += 1
                    }
                    if needsAlbum, let m = record.measurement {
                        combined.energies.append(contentsOf: m.energies)
                        combined.peak = max(combined.peak, m.peak)
                        record.measurement = nil
                        records.append(record)
                    }
                } catch {
                    if Task.isCancelled { break }
                    state.failed += 1
                    complete = false
                    ResonanceDiagnostics.shared.recordDeferred("replayGain.analysis.fileError",
                        details: ["code": String((error as NSError).code)])
                }
                state.completed += 1
            }
            if Task.isCancelled { break }
            if complete && needsAlbum && records.count == inputs.count, let gain = combined.gain {
                do {
                    try await database.saveAlbumGain(records, gain: gain, peak: combined.peak)
                    state.albums += 1
                } catch {
                    if !Task.isCancelled { state.failed += 1 }
                }
            }
        }
        state.cancelled = Task.isCancelled
        state.fraction = 0
        state.current = ""
        return state
    }
}

// Metadata is sufficient to avoid a download, never to authorize a deletion.
struct SongKey: Hashable, Sendable {
    let fields: [String]
    let disc: Int
    static func normalized(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }
    init?(_ artist: String, _ owner: String, _ album: String, _ title: String, _ disc: Int) {
        let a = Self.normalized(artist), o = Self.normalized(owner)
        fields = [a, o.isEmpty ? a : o, Self.normalized(album), Self.normalized(title)]
        self.disc = disc
        guard !fields.contains(where: { ["","unknown artist","unknown album","unknown track"].contains($0) }) else { return nil }
    }
    init?(_ t: Track) { self.init(t.artist,t.albumArtist,t.album,t.title,t.discNumber) }
    init?(_ t: RemoteTrackItem) { self.init(t.artist,t.albumArtist,t.album,t.title,t.discNumber) }
    static func compatible(_ x: Int, _ y: Int) -> Bool { x <= 0 || y <= 0 || x == y }
}

enum LocalCopies {
    struct Identity: Hashable, Codable, Sendable {
        let device: UInt64
        let inode: UInt64
        let bytes: Int64
        let modified: Date
        init?(_ url: URL) {
            guard url.isFileURL, FileManager.default.isReadableFile(atPath: url.path),
                  let a = try? FileManager.default.attributesOfItem(atPath: url.path),
                  a[.type] as? FileAttributeType == .typeRegular,
                  let dev = a[.systemNumber] as? NSNumber, let ino = a[.systemFileNumber] as? NSNumber,
                  let size = a[.size] as? NSNumber, size.int64Value > 0, let date = a[.modificationDate] as? Date else { return nil }
            device = dev.uint64Value
            inode = ino.uint64Value
            bytes = size.int64Value
            modified = date
        }
    }
    struct Entry: Identifiable, Sendable {
        let id: UUID
        let url: URL
        let identity: Identity
        let digest: Data
    }
    struct Group: Identifiable, Sendable {
        let id = UUID()
        let title: String
        let copies: [Entry]
    }
    struct Review: Sendable {
        var groups: [Group] = []
        var unread = 0
    }
    private static func read(_ id: UUID, _ url: URL) throws -> Entry {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let identity = Identity(url) else { throw CocoaError(.fileReadUnknown) }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        var count: Int64 = 0
        while true {
            try Task.checkCancellation()
            guard let data = try file.read(upToCount: 128 * 1024), !data.isEmpty else { break }
            count += Int64(data.count)
            hash.update(data: data)
        }
        guard count == identity.bytes, Identity(url) == identity else { throw CocoaError(.fileReadCorruptFile) }
        return Entry(id: id, url: url, identity: identity, digest: Data(hash.finalize()))
    }
    static func review(_ tracks: [Track]) throws -> Review {
        var buckets = [SongKey: [Track]]()
        for t in tracks where t.fileURL?.isFileURL == true {
            if let key = SongKey(t) { buckets[key,default: []].append(t) }
        }
        var result = Review()
        for list in buckets.values where list.count > 1 {
            var seen = Set<Identity>()
            var matches = [Data: [Entry]]()
            for t in list {
                try Task.checkCancellation()
                guard let url = t.fileURL else { continue }
                do {
                    let entry = try ExternalFileCoordinator.read(at: url) { try read(t.id,$0) }
                    if seen.insert(entry.identity).inserted { matches[entry.digest,default: []].append(entry) }
                } catch is CancellationError { throw CancellationError() }
                catch { result.unread += 1 }
            }
            for copies in matches.values where copies.count > 1 {
                result.groups.append(Group(title: list[0].title + " · " + list[0].artist, copies: copies))
            }
        }
        try Task.checkCancellation()
        return result
    }
    static func remove(_ groups: [Group], selected: Set<UUID>) -> Set<UUID> {
        var deleted = Set<UUID>()
        for group in groups {
            guard let keeper = group.copies.first(where: { !selected.contains($0.id) }) else { continue }
            for target in group.copies where selected.contains(target.id) {
                guard !Task.isCancelled, target.identity != keeper.identity,
                      target.digest == keeper.digest, target.identity.bytes == keeper.identity.bytes else { continue }
                var error: NSError?
                NSFileCoordinator().coordinate(readingItemAt: keeper.url, options: [], writingItemAt: target.url,
                                              options: .forDeleting, error: &error) { kept, removed in
                    guard kept.standardizedFileURL == keeper.url.standardizedFileURL,
                          removed.standardizedFileURL == target.url.standardizedFileURL,
                          let a = try? read(keeper.id, kept), a.identity == keeper.identity, a.digest == keeper.digest,
                          let b = try? read(target.id, removed), b.identity == target.identity, b.digest == target.digest,
                          Identity(kept) == keeper.identity, Identity(removed) == target.identity, !Task.isCancelled else { return }
                    do { try FileManager.default.removeItem(at: removed); deleted.insert(target.id) } catch { return }
                }
            }
        }
        return deleted
    }
}

extension LibraryStore {
    func removeConfirmedCopies(_ groups: [LocalCopies.Group], selected: Set<UUID>) async -> Set<UUID> {
        let current = Dictionary(tracks.compactMap { track in track.fileURL.map { (track.id,$0) } }, uniquingKeysWith: { a,_ in a })
        let valid = groups.filter { $0.copies.allSatisfy { current[$0.id] == $0.url } }
        let ids = await Task.detached(priority: .utility) { LocalCopies.remove(valid, selected: selected) }.value
        let removed = tracks.filter { track in
            guard ids.contains(track.id), let url = track.fileURL, url == current[track.id] else { return false }
            return !FileManager.default.fileExists(atPath: url.path)
        }
        await removeTracks(removed, deletingFiles: false, alreadyRemoved: true)
        return ids
    }
}
