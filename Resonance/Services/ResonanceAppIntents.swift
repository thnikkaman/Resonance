import AppIntents
import Foundation
import MediaIntents

@MainActor
final class ResonanceAppIntentRuntime {
    static let shared = ResonanceAppIntentRuntime()

    private weak var library: LibraryStore?
    private weak var player: PlayerController?
    private weak var remoteLibrary: RemoteLibraryStore?

    func configure(
        library: LibraryStore,
        player: PlayerController,
        remoteLibrary: RemoteLibraryStore
    ) {
        self.library = library
        self.player = player
        self.remoteLibrary = remoteLibrary
    }

    func playSong(named name: String) async throws {
        guard let player else { throw ResonanceIntentError.runtimeUnavailable }
        let query = name.resonanceIntentQuery

        if let local = library?.tracks.first(where: { $0.title.resonanceIntentQuery == query }) {
            player.play(local, in: library?.tracks ?? [local])
            return
        }

        if let remote = remoteLibrary?.tracks.first(where: { $0.title.resonanceIntentQuery == query }),
           let remoteLibrary
        {
            await remoteLibrary.play(remote, in: remoteLibrary.tracks, using: player)
            return
        }

        throw ResonanceIntentError.notFound("I couldn't find the song \(name) in MeiKyo.")
    }

    @available(iOS 27.0, *)
    func searchSongs(matching query: String?, isUnspecified: Bool = false) -> [MeiKyoSongEntity] {
        let localTracks = library?.tracks ?? []
        let remoteTracks = remoteLibrary?.tracks ?? []
        let candidates: [(String, String, String, String, String)]
        if isUnspecified {
            let current = player?.currentTrack.map {
                ("local:\($0.id.uuidString)", $0.title, $0.artist, $0.albumArtist, $0.album)
            }
            let localFavorites = (library?.favoriteTracks ?? []).prefix(10).map {
                ("local:\($0.id.uuidString)", $0.title, $0.artist, $0.albumArtist, $0.album)
            }
            let remoteFavorites = remoteTracks.filter(\.isFavorite).prefix(10).map {
                ("streaming:\($0.id.uuidString)", $0.title, $0.artist, $0.albumArtist, $0.album)
            }
            candidates = (current.map { [$0] } ?? []) + localFavorites + remoteFavorites
        } else {
            let terms = Self.searchTerms(query ?? "")
            guard !terms.isEmpty else { return [] }
            let localMatches = localTracks.compactMap { track -> (String, String, String, String, String)? in
                let candidate = "\(track.title) \(track.artist) \(track.albumArtist) \(track.album) \(track.genre ?? "")"
                guard Self.matches(terms, in: candidate) else { return nil }
                return ("local:\(track.id.uuidString)", track.title, track.artist, track.albumArtist, track.album)
            }
            let remoteMatches = remoteTracks.compactMap { track -> (String, String, String, String, String)? in
                let candidate = "\(track.title) \(track.artist) \(track.albumArtist) \(track.album) \(track.genre ?? "")"
                guard Self.matches(terms, in: candidate) else { return nil }
                return ("streaming:\(track.id.uuidString)", track.title, track.artist, track.albumArtist, track.album)
            }
            candidates = localMatches + remoteMatches
        }

        var seen = Set<String>()
        let results = candidates
            .filter { seen.insert("\($0.1.resonanceIntentQuery)|\($0.2.resonanceIntentQuery)|\($0.4.resonanceIntentQuery)").inserted }
            .prefix(20)
            .map { MeiKyoSongEntity(id: $0.0, title: $0.1, artistName: $0.2, albumTitle: $0.4) }
        ResonanceDiagnostics.shared.recordDeferred(
            "carplay.siri.search.results",
            details: [
                "queryLength": String(query?.count ?? 0),
                "unspecified": String(isUnspecified),
                "count": String(results.count)
            ]
        )
        return results
    }

    @available(iOS 27.0, *)
    func resolveSong(identifier: String) -> MeiKyoSongEntity? {
        let parts = identifier.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let id = UUID(uuidString: String(parts[1])) else { return nil }
        if parts[0] == "local", let track = library?.tracks.first(where: { $0.id == id }) {
            return MeiKyoSongEntity(id: identifier, title: track.title, artistName: track.artist, albumTitle: track.album)
        }
        if parts[0] == "streaming", let track = remoteLibrary?.tracks.first(where: { $0.id == id }) {
            return MeiKyoSongEntity(id: identifier, title: track.title, artistName: track.artist, albumTitle: track.album)
        }
        return nil
    }

    @available(iOS 27.0, *)
    func playSong(identifier: String, attributes: Set<MeiKyoPlaybackAttribute>, queueLocation: MeiKyoQueueInsertionLocation?) async throws {
        guard let player else { throw ResonanceIntentError.runtimeUnavailable }
        let parts = identifier.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let id = UUID(uuidString: String(parts[1])) else {
            throw ResonanceIntentError.notFound("I couldn't find that song in MeiKyo.")
        }
        let isShuffle = attributes.contains(.shuffle)

        if parts[0] == "local", let library,
           let track = library.tracks.first(where: { $0.id == id }) {
            switch queueLocation {
            case .next: player.playNext([track])
            case .tail: player.addToQueue([track])
            case nil:
                if isShuffle { player.shuffleEnabled = true }
                if attributes.contains(.repeat) { player.repeatMode = .all }
                let albumTracks = library.tracks.filter {
                    $0.albumArtist == track.albumArtist && $0.album == track.album
                }
                player.play(track, in: albumTracks.isEmpty ? [track] : albumTracks)
            }
            return
        }

        if parts[0] == "streaming", let remoteLibrary,
           let track = remoteLibrary.tracks.first(where: { $0.id == id }) {
            switch queueLocation {
            case .next: player.playNext([track.asTrack(artworkData: nil)])
            case .tail: player.addToQueue([track.asTrack(artworkData: nil)])
            case nil:
                await remoteLibrary.play(track, in: remoteLibrary.tracks, using: player)
            }
            return
        }

        throw ResonanceIntentError.notFound("I couldn't find that song in MeiKyo.")
    }

    private static func searchTerms(_ value: String) -> [String] {
        let stopWords: Set<String> = ["play", "song", "track", "music", "please", "in", "on", "meikyo", "the", "a", "an", "by"]
        let folded = value.resonanceIntentQuery
        return folded
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !stopWords.contains($0) }
    }

    private static func matches(_ terms: [String], in candidate: String) -> Bool {
        let folded = candidate.resonanceIntentQuery
        return terms.allSatisfy { folded.contains($0) }
    }

    func playAlbum(named name: String) async throws {
        guard let player else { throw ResonanceIntentError.runtimeUnavailable }
        let query = name.resonanceIntentQuery

        if let local = library?.albums.first(where: { $0.title.resonanceIntentQuery == query }) {
            player.resumeAudiobookAlbum(local.tracks, albumArtist: local.artist, album: local.title)
            return
        }

        if let remote = remoteLibrary?.albums.first(where: { $0.title.resonanceIntentQuery == query }),
           let remoteLibrary
        {
            await remoteLibrary.playAlbum(remote, using: player)
            return
        }

        throw ResonanceIntentError.notFound("I couldn't find the album \(name) in MeiKyo.")
    }

    func playArtist(named name: String) async throws {
        guard let player else { throw ResonanceIntentError.runtimeUnavailable }
        let query = name.resonanceIntentQuery

        if let local = library?.artists.first(where: { $0.name.resonanceIntentQuery == query }) {
            let tracks = local.albums.flatMap(\.tracks)
            guard let first = tracks.first else { throw ResonanceIntentError.notFound("That artist has no playable tracks.") }
            player.play(first, in: tracks)
            return
        }

        if let remote = remoteLibrary?.artists.first(where: { $0.name.resonanceIntentQuery == query }),
           let remoteLibrary
        {
            await remoteLibrary.playArtist(remote, using: player)
            return
        }

        throw ResonanceIntentError.notFound("I couldn't find the artist \(name) in MeiKyo.")
    }

    func resumeAudiobook() async throws {
        guard let player, let library else { throw ResonanceIntentError.runtimeUnavailable }
        let candidates = library.albums.filter { player.isLocalAudiobook($0) }
        guard !candidates.isEmpty else {
            throw ResonanceIntentError.notFound("I couldn't find a marked audiobook in MeiKyo.")
        }

        let candidateKeys = Set(candidates.map { PlayerController.audiobookAlbumKey(albumArtist: $0.artist, album: $0.title) })
        let bookmark = player.audiobookBookmarks
            .filter { candidateKeys.contains($0.albumKey) }
            .max { $0.createdAt < $1.createdAt }

        if let bookmark,
           let album = candidates.first(where: {
               PlayerController.audiobookAlbumKey(albumArtist: $0.artist, album: $0.title) == bookmark.albumKey
           })
        {
            player.resumeAudiobookAlbum(album.tracks, albumArtist: album.artist, album: album.title)
            return
        }

        let album = candidates[0]
        player.resumeAudiobookAlbum(album.tracks, albumArtist: album.artist, album: album.title)
    }
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.song)
struct MeiKyoSongEntity: Identifiable, Sendable {
    static let defaultQuery = MeiKyoSongQuery()

    let id: String
    @Property(title: "Title")
    var title: String
    @Property(title: "Artist")
    var artistName: String
    @Property(title: "Album")
    var albumTitle: String?
    @Property(title: "Artist entities")
    var artists: [MeiKyoArtistEntity]
    @Property(title: "Album entity")
    var album: MeiKyoAlbumEntity?
    @Property(title: "Composer")
    var composerName: String?
    @Property(title: "Composers")
    var composers: [MeiKyoArtistEntity]
    @Property(title: "Recording code")
    var internationalStandardRecordingCode: String?

    init(id: String, title: String, artistName: String, albumTitle: String?, album: MeiKyoAlbumEntity? = nil) {
        self.id = id
        self.title = title
        self.artistName = artistName
        self.albumTitle = albumTitle
        self.artists = [MeiKyoArtistEntity(id: "artist:\(artistName.resonanceIntentQuery)", name: artistName)]
        self.album = album
        self.composerName = nil
        self.composers = []
        self.internationalStandardRecordingCode = nil
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(artistName)")
    }
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.artist)
struct MeiKyoArtistEntity: Identifiable, Sendable {
    static let defaultQuery = MeiKyoArtistQuery()
    let id: String
    @Property(title: "Name") var name: String

    init(id: String, name: String) { self.id = id; self.name = name }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

@available(iOS 27.0, *)
struct MeiKyoArtistQuery: EntityQuery {
    func entities(for identifiers: [MeiKyoArtistEntity.ID]) async throws -> [MeiKyoArtistEntity] {
        identifiers.map { MeiKyoArtistEntity(id: $0, name: String($0.dropFirst("artist:".count))) }
    }
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.album)
struct MeiKyoAlbumEntity: Identifiable, Sendable {
    static let defaultQuery = MeiKyoAlbumQuery()
    let id: String
    @Property(title: "Title") var title: String
    @Property(title: "Artist") var artistName: String
    @Property(title: "Artists") var artists: [MeiKyoArtistEntity]
    @Property(title: "Product code") var universalProductCode: String?

    init(id: String, title: String, artistName: String) {
        self.id = id
        self.title = title
        self.artistName = artistName
        self.artists = [MeiKyoArtistEntity(id: "artist:\(artistName.resonanceIntentQuery)", name: artistName)]
        self.universalProductCode = nil
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)", subtitle: "\(artistName)") }
}

@available(iOS 27.0, *)
struct MeiKyoAlbumQuery: EntityQuery {
    func entities(for identifiers: [MeiKyoAlbumEntity.ID]) async throws -> [MeiKyoAlbumEntity] { [] }
}

@available(iOS 27.0, *)
struct MeiKyoSongQuery: EntityStringQuery, IntentValueQuery {
    func entities(for identifiers: [MeiKyoSongEntity.ID]) async throws -> [MeiKyoSongEntity] {
        await MainActor.run {
            identifiers.compactMap { ResonanceAppIntentRuntime.shared.resolveSong(identifier: $0) }
        }
    }

    func entities(matching string: String) async throws -> [MeiKyoSongEntity] {
        await MainActor.run {
            ResonanceAppIntentRuntime.shared.searchSongs(matching: string)
        }
    }

    func values(for input: AudioSearch) async throws -> [MeiKyoSongEntity] {
        try Task.checkCancellation()
        switch input.criteria {
        case .searchQuery(let query):
            return await MainActor.run {
                ResonanceAppIntentRuntime.shared.searchSongs(matching: query)
            }
        case .unspecified:
            return await MainActor.run {
                ResonanceAppIntentRuntime.shared.searchSongs(matching: nil, isUnspecified: true)
            }
        case .url:
            return []
        @unknown default:
            return []
        }
    }
}

@available(iOS 27.0, *)
@UnionValue
enum MeiKyoAudioItem {
    case song(MeiKyoSongEntity)
}

@available(iOS 27.0, *)
@AppEnum(schema: .audio.playbackAttributes)
enum MeiKyoPlaybackAttribute: String {
    case shuffle
    case `repeat`

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .shuffle: "Shuffle",
        .`repeat`: "Repeat"
    ]
}

@available(iOS 27.0, *)
@AppEnum(schema: .audio.queueInsertionLocation)
enum MeiKyoQueueInsertionLocation: String {
    case next
    case tail

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .next: "Play Next",
        .tail: "Play Last"
    ]
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.warmupAudioQueueResult)
struct MeiKyoWarmupQueueResult: TransientAppEntity, Sendable {
    var id: String = UUID().uuidString
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "MeiKyo queue preparation")

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "Prepared MeiKyo queue")
    }

    init() {}
}

@available(iOS 27.0, *)
@AppIntent(schema: .audio.playAudio)
struct MeiKyoPlayAudioIntent: AudioPlaybackIntent {
    var audioEntity: MeiKyoAudioItem
    var playbackAttributes: Set<MeiKyoPlaybackAttribute>
    var warmupAudioQueueResult: MeiKyoWarmupQueueResult?
    var queueLocation: MeiKyoQueueInsertionLocation?

    func perform() async throws -> some IntentResult {
        switch audioEntity {
        case .song(let song):
            try await ResonanceAppIntentRuntime.shared.playSong(
                identifier: song.id,
                attributes: playbackAttributes,
                queueLocation: queueLocation
            )
        }
        return .result()
    }
}

private enum ResonanceIntentError: LocalizedError {
    case runtimeUnavailable
    case notFound(String)

    var errorDescription: String? {
        switch self {
        case .runtimeUnavailable:
            return "MeiKyo is still starting. Please try again."
        case .notFound(let message):
            return message
        }
    }
}

private extension String {
    var resonanceIntentQuery: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct ResonanceMediaEntity: AppEntity, Identifiable, Sendable {
    let id: String
    @Property(title: "Name")
    var title: String

    init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "MeiKyo media")
    static let defaultQuery = ResonanceMediaEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }
}

struct ResonanceMediaEntityQuery: EntityQuery, EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [ResonanceMediaEntity] {
        identifiers.map { ResonanceMediaEntity(id: $0, title: $0) }
    }

    func suggestedEntities() async throws -> [ResonanceMediaEntity] {
        []
    }

    func entities(matching string: String) async throws -> [ResonanceMediaEntity] {
        let value = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return [] }
        return [ResonanceMediaEntity(id: value, title: value)]
    }
}

struct ResonancePlaySongIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Song"
    static let description = IntentDescription("Play a song in MeiKyo.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Song")
    var song: ResonanceMediaEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await ResonanceAppIntentRuntime.shared.playSong(named: song.title)
        return .result(dialog: "Playing \(song.title) in MeiKyo.")
    }
}

struct ResonancePlayAlbumIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Album"
    static let description = IntentDescription("Play an album in MeiKyo.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Album")
    var album: ResonanceMediaEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await ResonanceAppIntentRuntime.shared.playAlbum(named: album.title)
        return .result(dialog: "Playing \(album.title) in MeiKyo.")
    }
}

struct ResonancePlayArtistIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Artist"
    static let description = IntentDescription("Play an artist in MeiKyo.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Artist")
    var artist: ResonanceMediaEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await ResonanceAppIntentRuntime.shared.playArtist(named: artist.title)
        return .result(dialog: "Playing \(artist.title) in MeiKyo.")
    }
}

struct ResonanceResumeAudiobookIntent: AppIntent {
    static let title: LocalizedStringResource = "Resume Audiobook"
    static let description = IntentDescription("Resume the most recently bookmarked audiobook in MeiKyo.")
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await ResonanceAppIntentRuntime.shared.resumeAudiobook()
        return .result(dialog: "Resuming your audiobook in MeiKyo.")
    }
}

struct ResonanceAppShortcuts: AppShortcutsProvider {
    nonisolated(unsafe) static let appShortcuts: [AppShortcut] = [
            AppShortcut(
                intent: ResonancePlaySongIntent(),
                phrases: ["Play \(\.$song) in \(.applicationName)"],
                shortTitle: "Play Song",
                systemImageName: "play.fill"
            ),
            AppShortcut(
                intent: ResonancePlayAlbumIntent(),
                phrases: ["Play \(\.$album) in \(.applicationName)"],
                shortTitle: "Play Album",
                systemImageName: "square.stack.fill"
            ),
            AppShortcut(
                intent: ResonancePlayArtistIntent(),
                phrases: ["Play \(\.$artist) in \(.applicationName)"],
                shortTitle: "Play Artist",
                systemImageName: "person.fill"
            ),
            AppShortcut(
                intent: ResonanceResumeAudiobookIntent(),
                phrases: ["Resume my audiobook in \(.applicationName)"],
                shortTitle: "Resume Audiobook",
                systemImageName: "bookmark.fill"
            )
        ]
}
