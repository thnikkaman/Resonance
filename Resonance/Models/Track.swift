import Foundation
import SwiftUI

struct RemoteArtworkSource: Hashable, Sendable {
    let url: URL?
    let base64: String?

    var cacheKey: String {
        if let url { return url.absoluteString }
        if let base64 {
            return "base64:\(base64.prefix(32)):\(base64.hashValue)"
        }
        return "empty"
    }
}

enum ReplayGainMode: String {
    case off, track, album
}

struct ReplayGainTags: Codable, Hashable, Sendable {
    var trackGain: Double?
    var albumGain: Double?
    var trackPeak: Double?
    var albumPeak: Double?

    func decibels(for mode: ReplayGainMode) -> Float {
        guard mode != .off else { return 0 }
        let album = mode == .album && albumGain?.isFinite == true
        guard let gain = album ? albumGain : trackGain, gain.isFinite else { return 0 }
        // Never boost without known headroom. Album mode prefers a common peak.
        let peak = album ? albumPeak ?? trackPeak : trackPeak
        let limit = peak.flatMap { $0.isFinite && $0 > 0 ? -20 * log10($0) : nil } ?? 0
        return Float(max(-60, min(12, gain, limit)))
    }
}

// A malformed optional gain value must never invalidate an album response.
extension ReplayGainTags {
    init(from decoder: Decoder) throws {
        self.init()
        guard let fields = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        func number(_ key: CodingKeys) -> Double? {
            if let value = try? fields.decode(Double.self, forKey: key), value.isFinite { return value }
            if let text = try? fields.decode(String.self, forKey: key),
               let value = Double(text), value.isFinite { return value }
            return nil
        }
        trackGain = number(.trackGain)
        albumGain = number(.albumGain)
        trackPeak = number(.trackPeak)
        albumPeak = number(.albumPeak)
    }
}

struct Track: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var title: String
    var artist: String
    var albumArtist: String
    var album: String
    var trackNumber: Int
    var discNumber: Int
    var releaseYear: Int
    var genre: String?
    var duration: Double
    var fileURL: URL?
    var artworkData: Data?
    var artworkIsEmbedded: Bool
    var dateAdded: Date
    var sourceByteSize: Int64
    // Signed URLs and inline remote art belong only to the live playback queue.
    // Cached local libraries resolve tags lazily, so an upgrade requires no rescan.
    var replayGain: ReplayGainTags? = nil
    var replayGainSourceID: String? = nil
    var serverFLAC = false
    var remoteArtworkSource: RemoteArtworkSource? = nil

    private enum CodingKeys: String, CodingKey {
        case id, title, artist, albumArtist, album, trackNumber, discNumber, releaseYear
        case genre, duration, fileURL, artworkData, artworkIsEmbedded, dateAdded, sourceByteSize
    }

    init(
        id: UUID = UUID(), title: String, artist: String, albumArtist: String = "",
        album: String, trackNumber: Int = 0, discNumber: Int = 1,
        releaseYear: Int = 0, genre: String? = nil, duration: Double = 0, fileURL: URL? = nil,
        artworkData: Data? = nil, artworkIsEmbedded: Bool = false,
        dateAdded: Date = Date(), sourceByteSize: Int64 = 0,
        replayGain: ReplayGainTags? = nil, replayGainSourceID: String? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.albumArtist = Self.resolvedAlbumArtist(albumArtist, artist: artist)
        self.album = album
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.releaseYear = releaseYear
        self.genre = genre?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.duration = duration
        self.fileURL = fileURL
        self.artworkData = artworkData
        self.artworkIsEmbedded = artworkIsEmbedded
        self.dateAdded = dateAdded
        self.sourceByteSize = sourceByteSize
        self.replayGain = replayGain
        self.replayGainSourceID = replayGainSourceID
    }

    nonisolated static func resolvedAlbumArtist(_ value: String?, artist: String) -> String {
        guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, name.caseInsensitiveCompare("Unknown Artist") != .orderedSame else {
            return artist
        }
        return name
    }

    var isRemote: Bool {
        guard let scheme = fileURL?.scheme?.lowercased() else { return false }
        return ["https","meikyo-offline","meikyo-nav","meikyo-plex","meikyo-jellyfin","meikyo-smb","meikyo-dav"].contains(scheme)
    }

}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

struct Album: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let tracks: [Track]

    var coverOverride: Data? = nil
    var artworkData: Data? { coverOverride ?? tracks.compactMap(\.artworkData).first }
    var artworkIsEmbedded: Bool { coverOverride == nil && (tracks.first(where: { $0.artworkData != nil })?.artworkIsEmbedded ?? true) }
    var isFlacOnly: Bool {
        !tracks.isEmpty && tracks.allSatisfy {
            $0.fileURL?.pathExtension.caseInsensitiveCompare("flac") == .orderedSame
        }
    }
    var releaseYear: Int { tracks.map(\.releaseYear).filter { $0 > 0 }.min() ?? 0 }
    var yearLabel: String { releaseYear > 0 ? String(releaseYear) : "Release date unavailable" }
}

struct UserPlaylist: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var name: String
    var trackIDs: [UUID]
    var createdAt: Date
    var modifiedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        trackIDs: [UUID] = [],
        createdAt: Date = Date(),
        modifiedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.trackIDs = trackIDs
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }
}

struct Artist: Identifiable, Hashable {
    let id: String
    let name: String
    let albums: [Album]
    let usesAlbumArtist: Bool
    let customArtworkData: Data?
    let hasArtworkOverride: Bool
    let hasMetadataOverride: Bool
    let genreSummary: String?

    init(
        id: String,
        name: String,
        albums: [Album],
        usesAlbumArtist: Bool = false,
        customArtworkData: Data? = nil,
        hasArtworkOverride: Bool = false,
        hasMetadataOverride: Bool = false,
        genreSummary: String? = nil
    ) {
        self.id = id
        self.name = name
        self.albums = albums
        self.usesAlbumArtist = usesAlbumArtist
        self.customArtworkData = customArtworkData
        self.hasArtworkOverride = hasArtworkOverride
        self.hasMetadataOverride = hasMetadataOverride
        self.genreSummary = genreSummary
    }

    var artworkData: Data? {
        customArtworkData ?? albums.compactMap(\.artworkData).first
    }

    var artworkIsEmbedded: Bool {
        customArtworkData == nil && !hasArtworkOverride
            ? (albums.first(where: { $0.artworkData != nil })?.artworkIsEmbedded ?? true)
            : false
    }
}

enum LibraryGrouping: String, CaseIterable, Identifiable {
    case artists = "Artists"
    case albumArtists = "Album Artists"
    case albums = "Albums"
    case songs = "Songs"
    case favorites = "Favorites"
    case recentlyAdded = "Recently Added"
    case recentlyPlayed = "Recently Played"
    case audiobooks = "Audiobooks"
    var id: String { rawValue }
}

enum SortDirection: String, CaseIterable, Identifiable {
    case ascending = "Ascending"
    case descending = "Descending"
    var id: String { rawValue }
}

enum LibraryContent: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case music = "Music"
    case audiobooks = "Audiobooks"
    var id: String { rawValue }

    func includes(isAudiobook: Bool) -> Bool {
        switch self {
        case .all: true
        case .music: !isAudiobook
        case .audiobooks: isAudiobook
        }
    }
}

protocol LibrarySortItem: Identifiable where ID: Comparable {
    var title: String { get }
    var artist: String { get }
    var releaseYear: Int { get }
    var browseGenre: LibraryGenre? { get }
    var browseDateAdded: Date? { get }
}

extension Track: LibrarySortItem {
    var browseGenre: LibraryGenre? { LibraryGenre(genre) }
    var browseDateAdded: Date? { dateAdded }
}

extension Album: LibrarySortItem {
    var browseGenre: LibraryGenre? { primaryGenre }
    var browseDateAdded: Date? { tracks.map(\.dateAdded).min() }
}

enum LibrarySort: String, CaseIterable, Identifiable, Sendable {
    case title = "Title"
    case artist = "Artist"
    case genre = "Genre"
    case releaseYear = "Release Year"
    case dateAdded = "Date Added"
    var id: String { rawValue }

    func ordered<Item: LibrarySortItem>(_ items: [Item], direction: SortDirection) -> [Item] {
        switch self {
        case .title:
            ordered(items, direction: direction, title: \.title, key: { $0.title }, compare: Self.compareText)
        case .artist:
            ordered(items, direction: direction, title: \.title, key: { $0.artist }, compare: Self.compareText)
        case .genre:
            ordered(items, direction: direction, title: \.title, key: { $0.browseGenre?.id }, compare: Self.compareText)
        case .releaseYear:
            ordered(items, direction: direction, title: \.title, key: { $0.releaseYear > 0 ? $0.releaseYear : nil }, compare: Self.compareValues)
        case .dateAdded:
            ordered(items, direction: direction, title: \.title, key: \.browseDateAdded, compare: Self.compareValues)
        }
    }

    func detail<Item: LibrarySortItem>(for item: Item) -> String? {
        switch self {
        case .genre: item.browseGenre?.name ?? "Untagged"
        case .releaseYear: item.releaseYear > 0 ? String(item.releaseYear) : "Unknown year"
        case .dateAdded: item.browseDateAdded?.formatted(date: .abbreviated, time: .omitted) ?? "Unknown date"
        case .title, .artist: nil
        }
    }

    private func ordered<Item: Identifiable, Key>(
        _ items: [Item], direction: SortDirection, title: KeyPath<Item, String>,
        key: (Item) -> Key?, compare: (Key, Key) -> ComparisonResult
    ) -> [Item] where Item.ID: Comparable {
        let forward: ComparisonResult = direction == .ascending ? .orderedAscending : .orderedDescending
        return items.map { (item: $0, key: key($0)) }.sorted { lhs, rhs in
            switch (lhs.key, rhs.key) {
            case let (left?, right?):
                let order = compare(left, right)
                if order != .orderedSame { return order == forward }
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): break
            }
            let titleOrder = Self.compareText(lhs.item[keyPath: title], rhs.item[keyPath: title])
            if titleOrder != .orderedSame { return titleOrder == forward }
            return lhs.item.id < rhs.item.id
        }.map(\.item)
    }

    private static func compareText(_ lhs: String, _ rhs: String) -> ComparisonResult {
        lhs.localizedStandardCompare(rhs)
    }

    private static func compareValues<Value: Comparable>(_ lhs: Value, _ rhs: Value) -> ComparisonResult {
        if lhs == rhs { return .orderedSame }
        return lhs < rhs ? .orderedAscending : .orderedDescending
    }
}

struct LibraryGenre: Identifiable, Equatable {
    let id: String
    let name: String

    init?(_ tag: String?) {
        guard let name = tag?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        self.name = name
        id = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    var isAudiobook: Bool {
        ["audiobook", "audiobooks", "audio book", "audio books", "audio-book", "audio-books"].contains(id)
    }

    static func summary<S: Sequence>(_ genres: S) -> String? where S.Element == LibraryGenre {
        var namesByID: [String: String] = [:]
        for genre in genres {
            namesByID[genre.id] = min(namesByID[genre.id] ?? genre.name, genre.name)
        }
        guard !namesByID.isEmpty else { return nil }
        return namesByID.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .joined(separator: " • ")
    }
}

extension Album {
    var primaryGenre: LibraryGenre? {
        tracks.lazy.compactMap { LibraryGenre($0.genre) }.first
    }
}

struct AudiobookAlbumSelection: Equatable {
    var marked: Set<String> = []
    var tagged: Set<String> = []
    var excluded: Set<String> = []
    var remoteTagged: Set<String> = []
    var remoteExcluded: Set<String> = []

    func contains(_ key: String, local: Bool) -> Bool {
        if local { return marked.contains(key) || (tagged.contains(key) && !excluded.contains(key)) }
        return marked.contains(key) || (remoteTagged.contains(key) && !remoteExcluded.contains(key))
    }

    mutating func setLocal(_ isAudiobook: Bool, keys: Set<String>) {
        if isAudiobook {
            marked.formUnion(keys)
            excluded.subtract(keys)
        } else {
            marked.subtract(keys)
            excluded.formUnion(keys)
        }
    }

    mutating func setRemote(_ isAudiobook: Bool, keys: Set<String>) {
        if isAudiobook {
            marked.formUnion(keys)
            remoteExcluded.subtract(keys)
        } else {
            marked.subtract(keys)
            remoteExcluded.formUnion(keys)
        }
    }

    mutating func useTags(for keys: Set<String>, local: Bool = true) {
        marked.subtract(keys)
        if local {
            excluded.subtract(keys)
        } else {
            remoteExcluded.subtract(keys)
        }
    }

    static func key(albumArtist: String, album: String) -> String {
        [albumArtist, album].map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                .lowercased()
        }.joined(separator: "|")
    }

    static func key(for track: Track) -> String {
        key(albumArtist: track.albumArtist, album: track.album)
    }
}

enum AlbumLayout: String, CaseIterable, Identifiable {
    case grid = "Grid"
    case compact = "Compact"
    case large = "Large"
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .grid: "Album Artwork Grid"
        case .compact: "Compact List"
        case .large: "Large List"
        }
    }
}

enum ArtistAlbumLayout: String, CaseIterable, Identifiable {
    case grid = "Grid"
    case list = "List"
    var id: String { rawValue }
}

enum ArtistAlbumSort: String, CaseIterable, Identifiable {
    case title = "Album Title (A–Z)"
    case newest = "Release Date (Newest First)"
    case oldest = "Release Date (Oldest First)"
    var id: String { rawValue }
}

enum LibraryThumbnailSize: String, CaseIterable, Identifiable {
    case small = "Small"
    case medium = "Medium"
    case large = "Large"
    var id: String { rawValue }

    var points: CGFloat {
        switch self {
        case .small: 24
        case .medium: 36
        case .large: 50
        }
    }

    var gridColumnCount: Int {
        switch self {
        case .small: 4
        case .medium: 3
        case .large: 2
        }
    }

    var gridArtworkPoints: CGFloat {
        switch self {
        case .small: 72
        case .medium: 108
        case .large: 156
        }
    }
}

enum LibraryTextSize: String, CaseIterable, Identifiable {
    case compact = "Compact"
    case standard = "Standard"
    case large = "Large"
    var id: String { rawValue }

    var font: Font {
        switch self {
        case .compact: .caption
        case .standard: .subheadline
        case .large: .body
        }
    }
}

struct TrackMetadataOverride: Codable, Sendable {
    var title: String?
    var artist: String?
    var albumArtist: String?
    var album: String?
    var trackNumber: Int?
    var discNumber: Int?
    var releaseYear: Int?
    var artworkData: Data?
    var artworkFileName: String?
    var hasArtworkOverride = false

    func applying(to track: Track) -> Track {
        var updated = track
        if let title, !title.isEmpty { updated.title = title }
        if let artist, !artist.isEmpty { updated.artist = artist }
        if let albumArtist, !albumArtist.isEmpty { updated.albumArtist = Track.resolvedAlbumArtist(albumArtist, artist: updated.artist) }
        if let album, !album.isEmpty { updated.album = album }
        if let trackNumber { updated.trackNumber = max(0, trackNumber) }
        if let discNumber { updated.discNumber = max(1, discNumber) }
        if let releaseYear { updated.releaseYear = max(0, releaseYear) }
        if hasArtworkOverride {
            updated.artworkData = artworkData
            updated.artworkIsEmbedded = false
        }
        return updated
    }
}

struct ArtistMetadataOverride: Codable, Sendable {
    var artworkData: Data?
    var artworkFileName: String?
    var hasArtworkOverride = false
}
