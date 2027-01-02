import SwiftUI
import UniformTypeIdentifiers
import UIKit

@MainActor
enum ResonanceGridMetrics {
    static func columnCount(for size: LibraryThumbnailSize) -> Int {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            return size.gridColumnCount
        }
        switch size {
        case .small: return 6
        case .medium: return 5
        case .large: return 4
        }
    }

    // Optional genre lines should extend below the tile, never shift its artwork.
    static var tileColumn: GridItem {
        GridItem(.flexible(), spacing: columnSpacing, alignment: .top)
    }

    static var columnSpacing: CGFloat {
        UIDevice.current.userInterfaceIdiom == .pad ? 4 : 12
    }

    static var rowSpacing: CGFloat {
        UIDevice.current.userInterfaceIdiom == .pad ? 8 : 18
    }
}

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: AppSettings
    @State private var importing = false
    @State private var showingLibraryOptions = false
    let openStreaming: () -> Void
    let openSettings: () -> Void

    init(
        openStreaming: @escaping () -> Void = {},
        openSettings: @escaping () -> Void = {}
    ) {
        self.openStreaming = openStreaming
        self.openSettings = openSettings
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if library.isScanning && library.tracks.isEmpty {
                    ProgressView("Indexing music…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if library.isBootstrapping && library.tracks.isEmpty {
                    ProgressView("Loading cached library…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if library.tracks.isEmpty {
                    ContentUnavailableView {
                        Label("No Local Music", systemImage: "music.note.list")
                    } actions: {
                        Button("Scan Music Folder") {
                            Task { await library.scanSharedMusicFolder(forceMetadataRefresh: false) }
                        }
                    }
                } else {
                    switch library.grouping {
                    case .artists:
                        ArtistCollectionView(artists: library.artists)
                    case .albumArtists:
                        ArtistCollectionView(artists: library.albumArtists)
                    case .albums:
                        AlbumCollectionView(albums: library.albums)
                    case .songs:
                        TrackCollectionView(tracks: library.filteredTracks, sort: library.sort)
                    case .favorites:
                        SmartTrackCollectionView(
                            title: "Favorites",
                            tracks: library.favoriteTracks,
                            systemImage: "heart.fill",
                            emptyDescription: "Favorite tracks from a song menu or the Now Playing screen.",
                            sort: library.sort
                        )
                    case .recentlyAdded:
                        SmartTrackCollectionView(
                            title: "Recently Added",
                            tracks: library.recentlyAddedTracks,
                            systemImage: "clock.badge.plus",
                            emptyDescription: "Newly imported tracks will appear here."
                        )
                    case .recentlyPlayed:
                        SmartTrackCollectionView(
                            title: "Recently Played",
                            tracks: library.recentlyPlayedTracks,
                            systemImage: "clock.arrow.circlepath",
                            emptyDescription: "Tracks appear here after playback begins."
                        )
                    case .audiobooks:
                        SmartTrackCollectionView(
                            title: "Audiobooks",
                            tracks: library.tracks.filter { track in
                                track.genre?.localizedCaseInsensitiveContains("audiobook") == true
                                    || track.genre?.localizedCaseInsensitiveContains("spoken") == true
                            },
                            systemImage: "book.closed.fill",
                            emptyDescription: "Files tagged Audiobook or Spoken Word will appear here after the library refreshes."
                        )
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                if !library.tracks.isEmpty && (library.grouping == .artists || library.grouping == .albumArtists) {
                    Text(
                        library.grouping == .artists
                            ? "Local Library"
                            : "Album Artists"
                    )
                    .font(.title3.weight(.bold))
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .allowsHitTesting(false)
                }
            }
        }
        .navigationTitle(library.grouping == .artists ? "Library" : library.grouping.rawValue)
        .transparentDetailNavigation()
        .toolbarTitleDisplayMode(.inline)
        .background {
            ResonanceThemeBackdrop()
        }
        .resonanceSecondaryToolbarAction(
            title: "Browse Files",
            systemImage: "folder.badge.plus",
            action: { importing = true }
        )
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 4) {
                    ResonanceToolbarIconButton(
                        accessibilityLabel: library.grouping == .albums
                            ? "Album view settings"
                            : library.grouping == .artists || library.grouping == .albumArtists
                                ? "Artist view settings"
                                : "Library view and sort options",
                        systemImage: "slider.horizontal.3"
                    ) {
                        showingLibraryOptions = true
                    }

                    NavigationLink {
                        PlaylistCollectionView()
                    } label: {
                        ResonanceToolbarIconLabel(systemImage: "music.note.list")
                    }
                    .buttonStyle(.plain)
                    .help("Open playlists")
                    .accessibilityLabel("Open playlist manager, \(library.playlists.count) playlists")
                }
                .frame(width: 112, alignment: .leading)
            }
            .resonanceHideSharedBackground()

            ToolbarItem(placement: .principal) {
                Button(action: openStreaming) {
                    ResonanceHierarchyNavigationLabel(
                        title: "Streaming",
                        systemImage: "arrow.right"
                    )
                }
                .buttonStyle(.plain)
                .help("Open Streaming library")
                .accessibilityLabel("Streaming, move right")
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                HStack(spacing: 4) {
                    ResonanceToolbarIconButton(
                        accessibilityLabel: "Scan MeiKyo Music folder",
                        systemImage: "arrow.clockwise"
                    ) {
                        Task { await library.scanSharedMusicFolder(forceMetadataRefresh: false) }
                    }
                    .disabled(library.isScanning)

                    ResonanceToolbarIconButton(
                        accessibilityLabel: "Open Settings",
                        systemImage: "gearshape",
                        action: openSettings
                    )
                }
            }
            .resonanceHideSharedBackground()
        }
        .sheet(isPresented: $showingLibraryOptions) {
            LibraryOptionsSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .fileImporter(
            isPresented: $importing,
            allowedContentTypes: [.audio, .folder],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                Task { await library.importURLs(urls) }
            }
        }
    }
}

struct LibraryOptionsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: AppSettings
    @State private var draftGrouping: LibraryGrouping = .artists
    @State private var draftSort: LibrarySort = .title
    @State private var draftSortDirection: SortDirection = .ascending
    @State private var draftContent: LibraryContent = .all
    @State private var draftGenreID: String?
    @State private var draftLayout: AlbumLayout = .grid
    @State private var draftThumbnailSize: LibraryThumbnailSize = .medium
    @State private var draftTextSize: LibraryTextSize = .standard

    var body: some View {
        NavigationStack {
            Form {
                Section("Filters") {
                    LibraryBrowseFilters(content: $draftContent, genreID: $draftGenreID, genres: library.genres)
                    Button {
                        Task { await library.scanSharedMusicFolder(forceMetadataRefresh: true) }
                    } label: {
                        Label(LocalizedStringKey(library.isScanning ? "Refreshing Library…" : "Refresh Genre Tags"), systemImage: "arrow.clockwise")
                    }
                    .disabled(library.isScanning)
                }
                .listRowBackground(MeiKyoMenuStyle.row)

                Section("Browse Library By") {
                    Picker("Library grouping", selection: $draftGrouping) {
                        ForEach(LibraryGrouping.allCases) { grouping in
                            Text(LocalizedStringKey(grouping.rawValue)).tag(grouping)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                .listRowBackground(MeiKyoMenuStyle.row)

                if draftGrouping != .recentlyAdded && draftGrouping != .recentlyPlayed {
                    Section("Sort Order") {
                        if draftGrouping == .albums || draftGrouping == .songs || draftGrouping == .favorites {
                            MeiKyoPicker(
                                "Sort by", selection: $draftSort,
                                options: LibrarySort.allCases.map { ($0.rawValue, $0) }
                            )
                        }
                        Picker("Sort direction", selection: $draftSortDirection) {
                            ForEach(SortDirection.allCases) { direction in
                                Label(
                                    LocalizedStringKey(direction.rawValue),
                                    systemImage: direction == .ascending ? "arrow.up" : "arrow.down"
                                )
                                .tag(direction)
                            }
                        }
                        .pickerStyle(.segmented)
                        .tint(.teal)
                    }
                    .listRowBackground(MeiKyoMenuStyle.row)
                }

                Section("View Style") {
                    Picker("Library view style", selection: $draftLayout) {
                        ForEach(AlbumLayout.allCases) { layout in
                            Text(LocalizedStringKey(layout.displayName)).tag(layout)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                .listRowBackground(MeiKyoMenuStyle.row)

                Section("View Options") {
                    MeiKyoPicker(
                        "Artwork size", selection: $draftThumbnailSize,
                        options: LibraryThumbnailSize.allCases.map { ($0.rawValue, $0) }
                    )
                    MeiKyoPicker(
                        "Text size", selection: $draftTextSize,
                        options: LibraryTextSize.allCases.map { ($0.rawValue, $0) }
                    )
                }
                .listRowBackground(MeiKyoMenuStyle.row)
            }
            .modifier(MeiKyoMenuStyle())
            .navigationTitle("Library Options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        library.grouping = draftGrouping
                        library.sort = draftSort
                        library.sortDirection = draftSortDirection
                        library.content = draftContent
                        library.genreID = draftGenreID
                        settings.albumLayout = draftLayout
                        settings.libraryThumbnailSize = draftThumbnailSize
                        settings.libraryTextSize = draftTextSize
                        dismiss()
                    }
                }
            }
            .onAppear {
                draftGrouping = library.grouping
                draftSort = library.sort
                draftSortDirection = library.sortDirection
                draftContent = library.content
                draftGenreID = library.genreID
                draftLayout = settings.albumLayout
                draftThumbnailSize = settings.libraryThumbnailSize
                draftTextSize = settings.libraryTextSize
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct LibraryBrowseFilters: View {
    @Binding var content: LibraryContent
    @Binding var genreID: String?
    let genres: [LibraryGenre]

    var body: some View {
        MeiKyoPicker(
            "Content", selection: $content,
            options: LibraryContent.allCases.map { ($0 == .all ? "Music and Audiobooks" : $0.rawValue, $0) }
        )
        MeiKyoPicker(
            "Genre", selection: $genreID,
            options: [("All Genres", nil)] + genres.map { ($0.name, Optional($0.id)) } + [("Untagged", "")]
        )
    }
}

func libraryAlbumSections<Item: LibrarySortItem>(
    _ albums: [Item], sort: LibrarySort?, ascending: Bool
) -> [ArtistIndexSection<Item>] {
    if sort == .genre {
        let groups = Dictionary(grouping: albums) { $0.browseGenre?.id ?? "" }
        var displayed: Set<String> = []
        return albums.compactMap { album in
            let genre = album.browseGenre
            let id = genre?.id ?? ""
            guard displayed.insert(id).inserted, let items = groups[id] else { return nil }
            return ArtistIndexSection(key: genre?.name ?? "Untagged", items: items)
        }
    }
    if let sort, sort != .title {
        return [ArtistIndexSection(key: "", items: albums)]
    }
    let grouped = Dictionary(grouping: albums) { resonanceArtistIndexKey($0.title) }
    return resonanceArtistIndexOrder(for: Array(grouped.keys), ascending: ascending).compactMap { key in
        grouped[key].map { ArtistIndexSection(key: key, items: $0) }
    }
}

struct ArtistIndexSection<Item: Identifiable> {
    let key: String
    let items: [Item]
}

/// Keeps alphabetized grid content in one continuous grid so a section can
/// end in the middle of a row and the next section can use the remaining
/// cells. Section labels remain attached to the first tile of each section,
/// while their scroll targets continue to work with the alphabet index.
struct ResonanceAlphabetGrid<Item: Identifiable, Tile: View>: View {
    @EnvironmentObject private var settings: AppSettings

    private struct Entry: Identifiable {
        let id: Int
        let item: Item
        let sectionKey: String
        let isFirstInSection: Bool
        let rowNeedsHeaderSpace: Bool
    }

    let sections: [ArtistIndexSection<Item>]
    let columns: [GridItem]
    let sectionIDPrefix: String
    let sectionLabelColor: Color?
    let leadingCellCount: Int
    let leadingContent: AnyView?
    let tileContent: (Item) -> Tile

    init(
        sections: [ArtistIndexSection<Item>],
        columns: [GridItem],
        sectionIDPrefix: String,
        sectionLabelColor: Color? = nil,
        leadingCellCount: Int = 0,
        leadingContent: AnyView? = nil,
        @ViewBuilder tileContent: @escaping (Item) -> Tile
    ) {
        self.sections = sections
        self.columns = columns
        self.sectionIDPrefix = sectionIDPrefix
        self.sectionLabelColor = sectionLabelColor
        self.leadingCellCount = leadingCellCount
        self.leadingContent = leadingContent
        self.tileContent = tileContent
    }

    private var entries: [Entry] {
        let rawEntries = sections.flatMap { section in
            section.items.enumerated().map { offset, item in
                (item, section.key, offset == 0)
            }
        }
        let columnCount = max(columns.count, 1)
        let headerRows = Set(
            rawEntries.enumerated().compactMap { index, entry in
                entry.2 && !entry.1.isEmpty ? (index + leadingCellCount) / columnCount : nil
            }
        )
        return rawEntries.enumerated().map { index, entry in
            Entry(
                id: index,
                item: entry.0,
                sectionKey: entry.1,
                isFirstInSection: entry.2,
                rowNeedsHeaderSpace: headerRows.contains((index + leadingCellCount) / columnCount)
            )
        }
    }

    var body: some View {
        let gridEntries = entries
        LazyVGrid(columns: columns, alignment: .leading, spacing: ResonanceGridMetrics.rowSpacing) {
            if let leadingContent {
                if gridEntries.first?.rowNeedsHeaderSpace == true {
                    VStack(alignment: .leading, spacing: 8) {
                        Color.clear.frame(height: 22)
                        leadingContent
                    }
                } else {
                    leadingContent
                }
            }

            ForEach(gridEntries) { entry in
                VStack(alignment: .leading, spacing: 8) {
                    if entry.rowNeedsHeaderSpace {
                        if entry.isFirstInSection && !entry.sectionKey.isEmpty {
                            Text(entry.sectionKey)
                                .font(.headline)
                                .foregroundStyle(sectionLabelColor ?? settings.textAccentColor)
                                .frame(height: 22, alignment: .leading)
                        } else {
                            Color.clear.frame(height: 22)
                        }
                    }
                    tileContent(entry.item)
                }
                .id(entry.isFirstInSection ? "\(sectionIDPrefix)-\(entry.sectionKey)" : "\(sectionIDPrefix)-item-\(entry.id)")
            }
        }
    }
}

func resonanceArtistIndexKey(_ name: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let first = trimmed.first else { return "#" }
    let folded = String(first).folding(
        options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
        locale: .current
    ).uppercased()
    guard let character = folded.first else { return "#" }
    if character.isNumber { return "0–9" }
    if character >= "A" && character <= "Z" { return String(character) }
    if first.isLetter { return String(first) }
    return "#"
}

func resonanceArtistIndexOrder(for keys: [String], ascending: Bool) -> [String] {
    let romanKeys = Set(Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init))
    let present = Set(keys)
    var order: [String] = []

    if present.contains("0–9") { order.append("0–9") }
    order.append(contentsOf: romanKeys.sorted().filter { present.contains($0) })

    let otherTextKeys = present
        .subtracting(romanKeys)
        .subtracting(["0–9", "#"])
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    order.append(contentsOf: otherTextKeys)

    if present.contains("#") { order.append("#") }
    return ascending ? order : Array(order.reversed())
}

struct AlphabetStripLayout {
    let origin: CGFloat
    let height: CGFloat
    let rowHeight: CGFloat
    let topInset: CGFloat

    init(frame: CGRect, bounds: ClosedRange<CGFloat>?, count: Int) {
        // The library reserves 84 points for its overlaid title and menu rows.
        let top = max(84, (bounds?.lowerBound ?? frame.minY) - frame.minY)
        let bottom = min(frame.maxY - 24, bounds?.upperBound ?? frame.maxY) - frame.minY
        origin = top
        height = max(0, bottom - top)
        let rows = CGFloat(max(1, count))
        let available = max(0, height - 16)
        rowHeight = min(18, available / rows)
        // Keep the original center until the player or header would cover a letter.
        let slack = max(0, available - rows * rowHeight)
        topInset = min(8 + slack, max(8, (frame.height - rows * rowHeight) / 2 - top))
    }
}

struct VerticalArtistIndex: View {
    @Environment(\.alphabetPlayerBounds) private var playerBounds
    @EnvironmentObject private var settings: AppSettings

    let keys: [String]
    let diagnosticSurface: String
    let hitWidth: CGFloat
    let onSelect: (String) -> Void

    init(
        keys: [String],
        diagnosticSurface: String = "artists",
        hitWidth: CGFloat = 32,
        onSelect: @escaping (String) -> Void
    ) {
        self.keys = keys
        self.diagnosticSurface = diagnosticSurface
        self.hitWidth = hitWidth
        self.onSelect = onSelect
    }

    @State private var selectedKey: String?
    @State private var selectedRow = 0
    @State private var gestureKey: String?
    @State private var gestureStarted = false
    @State private var gestureGeneration = 0
    @State private var hideTask: Task<Void, Never>?
    @State private var firstTouchLocation: CGPoint?
    @State private var touchSampleCount = 0

    private let indexColumnWidth: CGFloat = 32
    // Keep the gesture exactly within the visible letter column. A wider
    // container overlaps the first content cells in left-handed mode and
    // steals ordinary browse scrolling near the edge.
    private let bubbleSize: CGFloat = 86

    private var indexAlignment: Alignment {
        settings.leftHandedAlphabet ? .topLeading : .topTrailing
    }

    private var bubbleHorizontalOffset: CGFloat {
        settings.leftHandedAlphabet
            ? bubbleSize + indexColumnWidth + 10
            : -(bubbleSize + indexColumnWidth + 10)
    }

    var body: some View {
        GeometryReader { container in
            let layout = AlphabetStripLayout(
                frame: container.frame(in: .named(BrowseOverlaySpace.page)),
                bounds: playerBounds, count: keys.count
            )
            if layout.rowHeight > 0 {
                strip(layout)
                    .frame(width: hitWidth, height: layout.height)
                    .offset(y: layout.origin)
            }
        }
        .frame(width: hitWidth)
        .frame(maxHeight: .infinity)
    }

    private func strip(_ layout: AlphabetStripLayout) -> some View {
        GeometryReader { geometry in
            let rowHeight = layout.rowHeight
            let topInset = layout.topInset
            let bubbleSize = min(self.bubbleSize, layout.height)

            ZStack(alignment: indexAlignment) {
                VStack(spacing: 0) {
                    ForEach(keys, id: \.self) { key in
                        Text(key)
                            .font(.system(size: min(10, rowHeight * 0.82), weight: .semibold, design: .rounded))
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(settings.textAccentColor)
                            .frame(width: indexColumnWidth, height: rowHeight)
                    }
                }
                .offset(y: topInset)
                .allowsHitTesting(false)

                if let selectedKey {
                    Text(selectedKey)
                        .font(.system(size: 56, weight: .bold, design: .rounded))
                        .foregroundStyle(settings.textAccentColor)
                        .minimumScaleFactor(0.55)
                        .frame(width: bubbleSize, height: bubbleSize)
                        .background {
                            ZStack {
                                Circle()
                                    .fill(.ultraThinMaterial)
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                Color.white.opacity(0.32),
                                                Color.cyan.opacity(0.28),
                                                Color.blue.opacity(0.18)
                                            ],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                Ellipse()
                                    .fill(Color.white.opacity(0.28))
                                    .frame(width: bubbleSize * 0.52, height: bubbleSize * 0.18)
                                    .blur(radius: 4)
                                    .offset(x: -bubbleSize * 0.12, y: -bubbleSize * 0.25)
                            }
                            .clipShape(Circle())
                        }
                        .overlay {
                            Circle()
                                .stroke(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(0.7),
                                            Color.cyan.opacity(0.75),
                                            Color.blue.opacity(0.5)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1.25
                                )
                        }
                        .shadow(color: Color.cyan.opacity(0.28), radius: 8)
                        .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
                        .offset(
                            x: bubbleHorizontalOffset,
                            y: min(layout.height - bubbleSize, max(0,
                                topInset + CGFloat(selectedRow) * rowHeight + (rowHeight - bubbleSize) / 2
                            ))
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: indexAlignment)
            .contentShape(Rectangle())
            // Hit-test only inside the unobstructed index container. The previous build
            // attached the gesture to a positioned VStack, which made y values
            // dependent on the transformed child coordinate space. A high
            // priority gesture keeps the system scroll indicator from claiming
            // touches in this strip.
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if !gestureStarted {
                            gestureGeneration &+= 1
                            gestureStarted = true
                            // A new touch must always start with fresh
                            // selection state. The previous implementation
                            // kept gestureKey until an async yield after
                            // release, which could make the first callback
                            // of a quick follow-up touch look like a stale
                            // continuation.
                            gestureKey = nil
                            firstTouchLocation = value.location
                            touchSampleCount = 0
                            ResonanceDiagnostics.shared.recordDeferred(
                                "alphabet.touch.begin",
                                details: touchDetails(
                                    location: value.location,
                                    geometry: geometry,
                                    phase: "changed"
                                )
                            )
                            ResonanceDiagnostics.shared.recordDeferred(
                                "alphabet.gesture.begin",
                                details: ["surface": diagnosticSurface]
                            )
                        }
                        touchSampleCount += 1
                        selectRow(
                            at: value.location.y,
                            topInset: topInset,
                            rowHeight: rowHeight
                        )
                    }
                    .onEnded { value in
                        let releaseY = value.location.y
                        let endedGeneration = gestureGeneration
                        touchSampleCount += 1
                        ResonanceDiagnostics.shared.recordDeferred(
                            "alphabet.touch.end",
                            details: touchDetails(
                                location: value.location,
                                geometry: geometry,
                                phase: "ended",
                                firstLocation: firstTouchLocation,
                                sampleCount: touchSampleCount
                            )
                        )
                        // Apply the release selection immediately so a
                        // direct tap cannot require a second touch. Reissue
                        // it once after the scroll view has processed the
                        // touch, but only if a newer gesture has not started.
                        // This keeps the first selection reliable without an
                        // older deferred task interfering with the next one.
                        selectRow(
                            at: releaseY,
                            topInset: topInset,
                            rowHeight: rowHeight,
                            repeatSelection: true
                        )
                        let endedSelection = selectedKey ?? "none"
                        gestureStarted = false
                        firstTouchLocation = nil
                        touchSampleCount = 0
                        scheduleBubbleHide()
                        ResonanceDiagnostics.shared.recordDeferred(
                            "alphabet.gesture.end",
                            details: [
                                "surface": diagnosticSurface,
                                "selected": endedSelection
                            ]
                        )
                        Task { @MainActor in
                            await Task.yield()
                            guard endedGeneration == gestureGeneration,
                                  !gestureStarted else { return }
                            selectRow(
                                at: releaseY,
                                topInset: topInset,
                                rowHeight: rowHeight,
                                repeatSelection: true
                            )
                            gestureKey = nil
                            scheduleBubbleHide()
                        }
                    }
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Jump to a letter")
        .accessibilityValue(keys.indices.contains(selectedRow) ? keys[selectedRow] : "")
        .accessibilityAdjustableAction { direction in
            guard !keys.isEmpty else { return }
            let step: Int
            switch direction {
            case .increment: step = 1
            case .decrement: step = -1
            @unknown default: return
            }
            selectedRow = min(keys.count - 1, max(0, selectedRow + step))
            onSelect(keys[selectedRow])
        }
        .accessibilityAction {
            if keys.indices.contains(selectedRow) { onSelect(keys[selectedRow]) }
        }
    }

    private func selectRow(
        at y: CGFloat,
        topInset: CGFloat,
        rowHeight: CGFloat,
        repeatSelection: Bool = false
    ) {
        guard !keys.isEmpty else { return }
        hideTask?.cancel()
        let relativeY = min(
            max(0, y - topInset),
            max(0, rowHeight * CGFloat(keys.count) - 0.001)
        )
        let index = min(keys.count - 1, max(0, Int(floor(relativeY / rowHeight))))
        let key = keys[index]
        selectedRow = index
        selectedKey = key
        let selectionChanged = gestureKey != key
        if selectionChanged {
            gestureKey = key
            ResonanceDiagnostics.shared.recordDeferred(
                "alphabet.selection",
                details: [
                    "surface": diagnosticSurface,
                    "key": key,
                    "index": String(index)
                ]
            )
            UISelectionFeedbackGenerator().selectionChanged()
        }
        if selectionChanged || repeatSelection {
            onSelect(key)
        }
    }

    private func scheduleBubbleHide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(550))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.15)) { selectedKey = nil }
        }
    }

    private func touchDetails(
        location: CGPoint,
        geometry: GeometryProxy,
        phase: String,
        firstLocation: CGPoint? = nil,
        sampleCount: Int? = nil
    ) -> [String: String] {
        var details = [
            "surface": diagnosticSurface,
            "phase": phase,
            "leftHanded": String(settings.leftHandedAlphabet),
            "x": String(format: "%.1f", location.x),
            "y": String(format: "%.1f", location.y),
            "width": String(format: "%.1f", geometry.size.width),
            "height": String(format: "%.1f", geometry.size.height),
            "globalX": String(format: "%.1f", geometry.frame(in: .global).minX + location.x),
            "globalY": String(format: "%.1f", geometry.frame(in: .global).minY + location.y),
            "globalMinX": String(format: "%.1f", geometry.frame(in: .global).minX),
            "globalMaxX": String(format: "%.1f", geometry.frame(in: .global).maxX),
            "hitWidth": String(format: "%.1f", hitWidth),
            "columnWidth": String(format: "%.1f", indexColumnWidth)
        ]
        if let firstLocation {
            details["firstX"] = String(format: "%.1f", firstLocation.x)
            details["firstY"] = String(format: "%.1f", firstLocation.y)
        }
        if let sampleCount {
            details["samples"] = String(sampleCount)
        }
        return details
    }
}

private struct ResonanceArtistSwipeStyle: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.buttonStyle(ResonanceSwipeAwareButtonStyle())
        } else {
            content
        }
    }
}

struct ArtistCollectionView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var gestureCoordinator: ResonanceGestureCoordinator
    @EnvironmentObject private var layeredNavigation: ResonanceLayerNavigation
    @State private var artistToRemove: Artist?
    @State private var artistToEdit: Artist?
    @State private var presentedArtist: Artist?
    @State private var cachedIndexedSections: [ArtistIndexSection<Artist>] = []
    let artists: [Artist]

    private var gridColumns: [GridItem] {
        Array(
            repeating: ResonanceGridMetrics.tileColumn,
            count: ResonanceGridMetrics.columnCount(for: settings.libraryThumbnailSize)
        )
    }

    private var indexedSections: [ArtistIndexSection<Artist>] {
        cachedIndexedSections
    }

    private var indexedSectionsKey: String {
        let identity = artists.map { "\($0.id)|\($0.name)" }.joined(separator: ";")
        return "\(library.browseRevision)|\(library.sortDirection.rawValue)|\(identity)"
    }

    private func makeIndexedSections() -> [ArtistIndexSection<Artist>] {
        let grouped = Dictionary(grouping: artists) { resonanceArtistIndexKey($0.name) }
        let preferredOrder = resonanceArtistIndexOrder(
            for: Array(grouped.keys),
            ascending: library.sortDirection == .ascending
        )
        return preferredOrder.compactMap { key in
            guard let values = grouped[key], !values.isEmpty else { return nil }
            let sorted = values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return ArtistIndexSection(
                key: key,
                items: library.sortDirection == .ascending ? sorted : Array(sorted.reversed())
            )
        }
    }

    private func openArtist(_ artist: Artist) {
        guard !gestureCoordinator.isHorizontalSwipeSuppressed else { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            layeredNavigation.localArtist = artist
            layeredNavigation.layer = .artist
        }
    }

    @ViewBuilder
    private func artistCell(_ artist: Artist) -> some View {
        if horizontalSizeClass == .regular {
            NavigationLink {
                ArtistDetailView(artist: artist)
            } label: {
                ArtistTile(artist: artist)
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
        } else {
            Button {
                openArtist(artist)
            } label: {
                ArtistTile(artist: artist)
            }
            .buttonStyle(.plain)
            .modifier(ResonanceArtistSwipeStyle(enabled: true))
        }
    }

    @ViewBuilder
    private func artistListCell(_ artist: Artist) -> some View {
        if horizontalSizeClass == .regular {
            NavigationLink {
                ArtistDetailView(artist: artist)
            } label: {
                ArtistListRow(artist: artist, large: settings.albumLayout == .large)
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
        } else {
            Button {
                openArtist(artist)
            } label: {
                ArtistListRow(artist: artist, large: settings.albumLayout == .large)
            }
            .modifier(ResonanceArtistSwipeStyle(enabled: true))
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: settings.leftHandedAlphabet ? .leading : .trailing) {
                Group {
                    switch settings.albumLayout {
                    case .grid:
                        ScrollView {
                            ResonanceAlphabetGrid(
                                sections: indexedSections,
                                columns: gridColumns,
                                sectionIDPrefix: "artist-section"
                            ) { artist in
                                artistCell(artist)
                                .contextMenu {
                                    Button { artistToEdit = artist } label: {
                                        Label("Edit Artist Metadata", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) { artistToRemove = artist } label: {
                                        Label("Remove Artist from Library", systemImage: "trash")
                                    }
                                }
                            }
                            .padding(.leading, settings.leftHandedAlphabet ? 40 : 16)
                            .padding(.trailing, settings.leftHandedAlphabet ? 16 : 40)
                            .padding(.top, 84)
                            .padding(.bottom)
                        }
                        .resonanceBrowseBottomClearance()

                    case .compact, .large:
                        List {
                            ForEach(indexedSections, id: \.key) { section in
                                Section {
                                    ForEach(section.items) { artist in
                                        artistListCell(artist)
                                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                            Button(role: .destructive) { artistToRemove = artist } label: {
                                                Label("Remove Artist", systemImage: "trash")
                                            }
                                            Button { artistToEdit = artist } label: {
                                                Label("Edit Artist", systemImage: "pencil")
                                            }
                                            .tint(.accentColor)
                                        }
                                        .contextMenu {
                                            Button { artistToEdit = artist } label: {
                                                Label("Edit Artist Metadata", systemImage: "pencil")
                                            }
                                            Button(role: .destructive) { artistToRemove = artist } label: {
                                                Label("Remove Artist from Library", systemImage: "trash")
                                            }
                                        }
                                        .listRowInsets(
                                            EdgeInsets(
                                                top: settings.albumLayout == .compact ? 2 : 8,
                                                leading: settings.leftHandedAlphabet ? 40 : 16,
                                                bottom: settings.albumLayout == .compact ? 2 : 8,
                                                trailing: settings.leftHandedAlphabet ? 16 : 40
                                            )
                                        )
                                        .listRowBackground(Color.clear)
                                    }
                                } header: {
                                    Text(section.key)
                                        .foregroundStyle(settings.textAccentColor)
                                }
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .id("artist-section-\(section.key)")
                            }
                        }
                        .listStyle(.plain)
                        .listRowBackground(Color.clear)
                        .scrollContentBackground(.hidden)
                        .safeAreaPadding(.top, 84)
                        .resonanceBrowseBottomClearance()
                    }
                }

                if indexedSections.count > 1 {
                    VerticalArtistIndex(keys: indexedSections.map(\.key)) { key in
                        proxy.scrollTo("artist-section-\(key)", anchor: .top)
                    }
                    .padding(.leading, settings.leftHandedAlphabet ? 1 : 0)
                    .padding(.trailing, settings.leftHandedAlphabet ? 0 : 1)
                    .padding(.vertical, 4)
                }
            }
        }
        .task(id: indexedSectionsKey) {
            cachedIndexedSections = makeIndexedSections()
        }
        .alert(
            "Remove artist?",
            isPresented: Binding(
                get: { artistToRemove != nil },
                set: { if !$0 { artistToRemove = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) { artistToRemove = nil }
            Button("Remove from Library") {
                if let artist = artistToRemove {
                    Task { await library.removeArtist(artist, deletingFiles: false) }
                }
                artistToRemove = nil
            }
            Button("Delete from Device", role: .destructive) {
                if let artist = artistToRemove {
                    Task { await library.removeArtist(artist, deletingFiles: true) }
                }
                artistToRemove = nil
            }
        } message: {
            Text("Remove from Library keeps the audio files on your device but hides them from MeiKyo. Delete from Device removes the files permanently.")
        }
        .sheet(item: $artistToEdit) { artist in
            ArtistMetadataEditorSheet(artist: artist)
        }
        .fullScreenCover(item: $presentedArtist) { artist in
            NavigationStack {
                ArtistDetailView(artist: artist)
            }
        }
    }
}

private struct LibraryArtistArtwork: View {
    let artist: Artist
    let size: CGFloat

    var body: some View {
        if let data = artist.artworkData {
            ArtworkView(data: data, embedded: artist.artworkIsEmbedded, size: size, showWarningBorder: false)
        } else {
            InheritedArtistArtwork(albums: artist.albums, size: size)
                .id(artist.albums.map(\.id))
        }
    }
}

private struct InheritedArtistArtwork: View {
    let albums: [Album]
    let size: CGFloat
    @State private var cover: Data?

    var body: some View {
        ArtworkView(data: cover, embedded: false, size: size, showWarningBorder: false)
            .task {
                // Listen before checking the cache so a cover arriving on the
                // artist or album screen can also fill the underlying library.
                let updates = NotificationCenter.default.notifications(named: .albumArtworkCached)
                    .compactMap { $0.object as? String }
                let cache = StreamingArtworkCache.shared
                let initial = await cache.inheritedArtistCover(from: albums)
                guard !Task.isCancelled else { return }
                cover = initial
                guard initial == nil else { return }
                for await title in updates {
                    guard albums.contains(where: { $0.title.caseInsensitiveCompare(title) == .orderedSame }) else { continue }
                    // The title only signals a change. Resolve the actual
                    // image by artist and album, just like the artist hero.
                    let updated = await cache.inheritedArtistCover(from: albums)
                    guard !Task.isCancelled else { return }
                    if let updated { cover = updated; return }
                }
            }
    }
}

private struct ArtistTile: View {
    @EnvironmentObject private var settings: AppSettings
    let artist: Artist

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LibraryArtistArtwork(
                artist: artist,
                size: settings.libraryThumbnailSize.gridArtworkPoints
            )
            .frame(maxWidth: .infinity)

            HStack(spacing: 5) {
                ScrollableArtistName(
                    artist.name,
                    font: settings.libraryTextSize.font.weight(.semibold)
                )
                if artist.hasMetadataOverride {
                    Image(systemName: "pencil.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.tint)
                }
            }
            Text("\(artist.albums.count) album\(artist.albums.count == 1 ? "" : "s")")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            ArtistGenreLabel(summary: artist.genreSummary)
        }
    }
}

private struct ArtistListRow: View {
    @EnvironmentObject private var settings: AppSettings
    let artist: Artist
    let large: Bool

    var body: some View {
        HStack(spacing: large ? 12 : 7) {
            LibraryArtistArtwork(
                artist: artist,
                size: large ? max(76, settings.libraryThumbnailSize.points * 2) : settings.libraryThumbnailSize.points
            )
            VStack(alignment: .leading, spacing: large ? 4 : 1) {
                HStack(spacing: 5) {
                    ScrollableArtistName(
                        artist.name,
                        font: settings.libraryTextSize.font.weight(.semibold)
                    )
                    if artist.hasMetadataOverride {
                        Image(systemName: "pencil.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.tint)
                    }
                }
                Text("\(artist.albums.count) album\(artist.albums.count == 1 ? "" : "s")")
                    .font(large ? .subheadline : .caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                ArtistGenreLabel(summary: artist.genreSummary)
            }
        }
    }
}

struct ArtistGenreLabel: View {
    let summary: String?

    var body: some View {
        if let summary {
            Text(summary)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

private struct ScrollableArtistName: View {
    let name: String
    let font: Font

    init(_ name: String, font: Font) {
        self.name = name
        self.font = font
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Text(name)
                .font(font)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .scrollIndicators(.hidden)
        .accessibilityLabel(name)
    }
}

struct ArtistAlbumLayoutToggle: View {
    @EnvironmentObject private var settings: AppSettings

    var streaming = false
    private var current: ArtistAlbumLayout { streaming ? settings.streamingArtistLayout : settings.artistAlbumLayout }
    private var grid: Bool { (streaming ? settings.streamingLayout : settings.albumLayout) == .grid }
    var body: some View {
        HStack(spacing: 4) {
            layoutButton(.grid, systemImage: "square.grid.2x2")
            layoutButton(.list, systemImage: "list.bullet")
        }
        .padding(3)
        .background(.ultraThinMaterial.opacity(0.32), in: Capsule())
        .overlay {
            Capsule()
                .stroke(settings.accentColor.opacity(0.22), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Album view")
    }

    private func layoutButton(_ layout: ArtistAlbumLayout, systemImage: String) -> some View {
        Button {
            var transaction = Transaction()
            transaction.animation = nil
            withTransaction(transaction) {
                if streaming { settings.streamingArtistLayout = layout } else { settings.artistAlbumLayout = layout }
            }
        } label: {
            Label(LocalizedStringKey(layout.rawValue), systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .foregroundStyle(
            (layout == .grid && current == .grid && grid)
                || (layout == .list && (current != .grid || !grid))
                ? settings.accentColor
                : settings.themeSecondaryColor
        )
    }
}

struct ArtistDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.resonanceLayeredNavigationActive) private var layeredNavigation
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var gestureCoordinator: ResonanceGestureCoordinator
    @EnvironmentObject private var layeredNavigationState: ResonanceLayerNavigation
    @State private var artistToEdit: Artist?
    @State private var albumToEdit: Album?
    @State private var albumToRemove: Album?
    @State private var showingLibraryOptions = false
    @State private var showingPlaylistPicker = false
    @State private var presentedAlbum: Album?
    @State private var showingAllAlbums = false
    @State private var cachedLiveArtist: Artist?
    @State private var inheritedCover: Data?
    @State private var refreshGeneration = 0
    @State private var coverGeneration = 0
    let artist: Artist

    private var liveArtist: Artist { cachedLiveArtist ?? artist }

    private var artistCover: Data? { liveArtist.artworkData ?? inheritedCover }

    private var liveArtistKey: String {
        "\(artist.id)|\(library.browseRevision)"
    }

    private var sortedAlbums: [Album] {
        switch settings.artistAlbumSort {
        case .title:
            return liveArtist.albums.sorted {
                $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
        case .newest:
            return liveArtist.albums.sorted {
                if $0.releaseYear == $1.releaseYear {
                    return $0.title.localizedStandardCompare($1.title) == .orderedAscending
                }
                return $0.releaseYear > $1.releaseYear
            }
        case .oldest:
            return liveArtist.albums.sorted {
                if $0.releaseYear == $1.releaseYear {
                    return $0.title.localizedStandardCompare($1.title) == .orderedAscending
                }
                if $0.releaseYear == 0 { return false }
                if $1.releaseYear == 0 { return true }
                return $0.releaseYear < $1.releaseYear
            }
        }
    }

    private var allTracks: [Track] {
        liveArtist.albums.flatMap(\.tracks).sorted { lhs, rhs in
            let albumComparison = lhs.album.localizedStandardCompare(rhs.album)
            if albumComparison != .orderedSame { return albumComparison == .orderedAscending }
            if lhs.discNumber != rhs.discNumber { return lhs.discNumber < rhs.discNumber }
            if lhs.trackNumber != rhs.trackNumber { return lhs.trackNumber < rhs.trackNumber }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    private var indexedAlbumSections: [ArtistIndexSection<Album>] {
        let grouped = Dictionary(grouping: sortedAlbums) { resonanceArtistIndexKey($0.title) }
        let order = resonanceArtistIndexOrder(
            for: Array(grouped.keys),
            ascending: true
        )
        return order.compactMap { key in
            guard let values = grouped[key], !values.isEmpty else { return nil }
            return ArtistIndexSection(key: key, items: values)
        }
    }

    private var gridColumns: [GridItem] {
        Array(
            repeating: ResonanceGridMetrics.tileColumn,
            count: ResonanceGridMetrics.columnCount(for: settings.libraryThumbnailSize)
        )
    }

    private var artistHeader: some View {
        VStack(spacing: 0) {
            ResonanceDetailHeroHeader(
                title: liveArtist.name,
                showsMetadataOverride: liveArtist.hasMetadataOverride,
                reservesTopMiniPlayerClearance: true
            ) {
                VStack(spacing: 4) {
                    if settings.focusAlbumArt {
                        ArtworkView(data: artistCover, embedded: liveArtist.artworkIsEmbedded, size: 360, showWarningBorder: false)
                        .resonanceHeroArtworkSwipe()
                        .contextMenu {
                            Button { artistToEdit = liveArtist } label: {
                                Label("Edit Artist Metadata", systemImage: "pencil")
                            }
                            Divider()
                            Button {
                                if let first = allTracks.first { player.play(first, in: allTracks) }
                            } label: {
                                Label("Play Artist", systemImage: "play.fill")
                            }
                            Button {
                                player.shuffleAndPlay(allTracks)
                            } label: {
                                Label("Shuffle Artist", systemImage: "shuffle")
                            }
                        }
                            .aspectRatio(1, contentMode: .fit)
                            .frame(maxWidth: .infinity)
                        HStack(spacing: 6) {
                            ResonanceHeroActionButton(title: "Play", systemImage: "play.fill", tint: settings.accentColor, prominent: true) {
                                if let first = allTracks.first { player.play(first, in: allTracks) }
                            }
                            ResonanceHeroActionButton(title: "Shuffle", systemImage: "shuffle", tint: settings.accentColor, prominent: false) {
                                player.shuffleAndPlay(allTracks)
                            }
                            ArtistRadioButton(seed:liveArtist.name)
                            ResonanceHeroActionButton(title: "Add to Queue", systemImage: "text.append", tint: settings.accentColor, prominent: false) {
                                player.addToQueue(allTracks)
                            }
                        }
                    } else {
                    HStack(alignment: .center, spacing: 16) {
                        VStack(spacing: 6) {
                            ResonanceHeroActionButton(title: "Play", systemImage: "play.fill", tint: settings.accentColor, prominent: true) {
                                if let first = allTracks.first { player.play(first, in: allTracks) }
                            }
                            ResonanceHeroActionButton(title: "Shuffle", systemImage: "shuffle", tint: settings.accentColor, prominent: false) {
                                player.shuffleAndPlay(allTracks)
                            }
                        }

                        ArtworkView(
                            data: artistCover,
                            embedded: liveArtist.artworkIsEmbedded,
                            size: 158,
                            showWarningBorder: false
                        )
                        .resonanceHeroArtworkSwipe()
                        .contextMenu {
                            Button { artistToEdit = liveArtist } label: {
                                Label("Edit Artist Metadata", systemImage: "pencil")
                            }
                            Divider()
                            Button {
                                if let first = allTracks.first { player.play(first, in: allTracks) }
                            } label: {
                                Label("Play Artist", systemImage: "play.fill")
                            }
                            Button {
                                player.shuffleAndPlay(allTracks)
                            } label: {
                                Label("Shuffle Artist", systemImage: "shuffle")
                            }
                        }

                        VStack(spacing: 6) {
                            ArtistRadioButton(seed:liveArtist.name)
                            ResonanceHeroActionButton(title: "Add to Queue", systemImage: "text.append", tint: settings.accentColor, prominent: false) {
                                player.addToQueue(allTracks)
                            }
                        }
                    }
                    }
                }
                .contentShape(Rectangle())
                .resonanceHeroSurface()

            }

            VStack(spacing: 2) {
                MeiKyoPicker(
                    "Album sort", selection: $settings.artistAlbumSort,
                    options: ArtistAlbumSort.allCases.map { ($0.rawValue, $0) }, compact: true
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                ArtistAlbumLayoutToggle()
            }
            .padding(.horizontal)
            .padding(.vertical, 1)
            .background {
                ResonanceThemeSurfaceBackdrop()
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ZStack(alignment: settings.leftHandedAlphabet ? .leading : .trailing) {
                    Group {
                        if settings.artistAlbumLayout == .grid && settings.albumLayout == .grid {
                            ScrollView {
                                artistHeader
                                    .padding(settings.leftHandedAlphabet ? .leading : .trailing, 36)

                                ResonanceAlphabetGrid(
                                    sections: indexedAlbumSections,
                                    columns: gridColumns,
                                    sectionIDPrefix: "artist-album-section",
                                    leadingCellCount: 1,
                                    leadingContent: AnyView(
                                        Button {
                                            guard !gestureCoordinator.isHorizontalSwipeSuppressed else { return }
                                            if layeredNavigation {
                                                withAnimation(.easeInOut(duration: 0.35)) {
                                                    layeredNavigationState.showLocalAllAlbums(
                                                        artistName: liveArtist.name,
                                                        tracks: allTracks
                                                    )
                                                }
                                            } else {
                                                showingAllAlbums = true
                                            }
                                        } label: {
                                            AllAlbumsTile(artist: liveArtist, cover: artistCover)
                                        }
                                        .buttonStyle(.plain)
                                        .buttonStyle(ResonanceSwipeAwareButtonStyle())
                                    )
                                ) { album in
                                    Button {
                                        guard !gestureCoordinator.isHorizontalSwipeSuppressed else { return }
                                        layeredNavigationState.showLocalAlbum(album)
                                    } label: {
                                        AlbumTile(album: album, refreshGeneration: refreshGeneration)
                                    }
                                    .buttonStyle(.plain)
                                    .buttonStyle(ResonanceSwipeAwareButtonStyle())
                                    .contextMenu {
                                        Button { albumToEdit = album } label: {
                                            Label("Edit Album Metadata", systemImage: "pencil")
                                        }
                                        LocalAudiobookAlbumActions(album: album)
                                        Divider()
                                        Button { albumToRemove = album } label: {
                                            Label("Remove or Delete Album", systemImage: "trash")
                                        }
                                    }
                                }
                                .padding(.leading, settings.leftHandedAlphabet ? 40 : 16)
                                .padding(.trailing, settings.leftHandedAlphabet ? 16 : 40)
                                .padding(.bottom)
                            }
                            .resonanceBrowseBottomClearance()
                            .background {
                                ResonanceThemeSurfaceBackdrop()
                            }
                        } else {
                            List {
                                artistHeader
                                    .resonanceDetailHeaderRow()

                                Button {
                                    guard !gestureCoordinator.isHorizontalSwipeSuppressed else { return }
                                    if layeredNavigation {
                                        withAnimation(.easeInOut(duration: 0.35)) {
                                            layeredNavigationState.showLocalAllAlbums(
                                                artistName: liveArtist.name,
                                                tracks: allTracks
                                            )
                                        }
                                    } else {
                                        showingAllAlbums = true
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        PlaceholderArtwork(
                                            symbol: "square.stack.3d.up.fill",
                                            size: settings.albumLayout == .compact ? 42 : settings.albumLayout == .large ? 76 : 58
                                        )
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("All Albums").font(.headline)
                                            Text("\(allTracks.count) tracks, grouped by album")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .buttonStyle(ResonanceSwipeAwareButtonStyle())
                                .listRowBackground(Color.clear)

                                ForEach(indexedAlbumSections, id: \.key) { section in
                                    Section {
                                        ForEach(section.items) { album in
                                            Button {
                                                guard !gestureCoordinator.isHorizontalSwipeSuppressed else { return }
                                                layeredNavigationState.showLocalAlbum(album)
                                            } label: {
                                                HStack(spacing: 12) {
                                                    ArtworkView(
                                                        data: album.artworkData,
                                                        embedded: album.artworkIsEmbedded,
                                                        size: settings.albumLayout == .compact ? 42 : settings.albumLayout == .large ? 76 : 58,
                                                        borderColor: settings.flacAlert && album.isFlacOnly ? Color(red: 0.95, green: 0.7, blue: 0.1) : nil,
                                                        fallbackTrack: album.tracks.first?.localCoverQuery, cacheOnly: true
                                                    )
                                                    .id(refreshGeneration)
                                                    VStack(alignment: .leading, spacing: settings.albumLayout == .compact ? 1 : 3) {
                                                        Text(album.title).font(settings.libraryTextSize.font.weight(.semibold)).lineLimit(1)
                                                        Text(album.yearLabel)
                                                            .font(.caption)
                                                            .foregroundStyle(.secondary)
                                                    }
                                                }
                                            }
                                            .buttonStyle(ResonanceSwipeAwareButtonStyle())
                                            .listRowBackground(Color.clear)
                                            .contextMenu {
                                                Button { albumToEdit = album } label: {
                                                    Label("Edit Album Metadata", systemImage: "pencil")
                                                }
                                                LocalAudiobookAlbumActions(album: album)
                                                Divider()
                                                Button { albumToRemove = album } label: {
                                                    Label("Remove or Delete Album", systemImage: "trash")
                                                }
                                            }
                                        }
                                    } header: {
                                        Text(section.key)
                                            .foregroundStyle(settings.textAccentColor)
                                    }
                                    .id("artist-album-section-\(section.key)")
                                }
                            }
                            .listStyle(.plain)
                            .listRowBackground(Color.clear)
                            .scrollContentBackground(.hidden)
                            .safeAreaPadding(.leading, settings.leftHandedAlphabet ? 36 : 0)
                            .safeAreaPadding(.trailing, settings.leftHandedAlphabet ? 0 : 36)
                            .resonanceBrowseBottomClearance()
                            .background(Color.clear)
                        }
                    }

                    if indexedAlbumSections.count > 1 {
                        VerticalArtistIndex(
                            keys: indexedAlbumSections.map(\.key),
                            diagnosticSurface: "library-artist-albums"
                        ) { key in
                            withAnimation(.easeInOut(duration: 0.2)) {
                                proxy.scrollTo("artist-album-section-\(key)", anchor: .top)
                            }
                        }
                        .zIndex(2)
                        .padding(.leading, settings.leftHandedAlphabet ? 1 : 0)
                        .padding(.trailing, settings.leftHandedAlphabet ? 0 : 1)
                        .padding(.vertical, 4)
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .task(id: liveArtistKey) {
            cachedLiveArtist = library.refreshedArtist(artist)
            inheritedCover = nil
            coverGeneration &+= 1
        }
        .task(id: coverGeneration) {
            guard let snapshot = cachedLiveArtist else { return }
            guard snapshot.artworkData == nil else { inheritedCover = nil; return }
            let cover = await StreamingArtworkCache.shared.inheritedArtistCover(from: snapshot.albums)
            guard !Task.isCancelled else { return }
            inheritedCover = cover
        }
        .onReceive(NotificationCenter.default.publisher(for: .albumArtworkCached)) { event in
            guard let title = event.object as? String, artistCover == nil,
                  liveArtist.albums.contains(where: { $0.title.caseInsensitiveCompare(title) == .orderedSame }) else { return }
            coverGeneration &+= 1
        }
        .background {
            // This destination owns the page backdrop so the theme remains
            // visible when an artist is pushed from the library list.
            ResonanceThemeBackdrop()
        }
        .navigationBarTitleDisplayMode(.inline)
        .transparentDetailNavigation()
        .resonanceDetailTabNavigation(artworkOnly: true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if !layeredNavigation {
                    Button { dismiss() } label: {
                        Label("Back", systemImage: "chevron.left")
                    }
                }
            }
            .resonanceHideSharedBackground()
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 4) {
                    ResonanceToolbarIconButton(
                        accessibilityLabel: "Artist view settings",
                        systemImage: "slider.horizontal.3"
                    ) {
                        showingLibraryOptions = true
                    }

                    NavigationLink {
                        PlaylistCollectionView()
                    } label: {
                        ResonanceToolbarIconLabel(systemImage: "music.note.list")
                    }
                    .buttonStyle(.plain)
                    .help("Open playlists")
                    .accessibilityLabel("Open playlist manager, \(library.playlists.count) playlists")
                }
            }
            .resonanceHideSharedBackground()
            ToolbarItem(placement: .principal) {
                Button {
                    if layeredNavigation {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            layeredNavigationState.showRoot()
                        }
                    } else {
                        dismiss()
                    }
                } label: {
                    ResonanceHierarchyNavigationLabel(title: "Library")
                }
                .accessibilityLabel("Library, move up")
            }
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 4) {
                    ResonanceToolbarIconButton(
                        accessibilityLabel: String(localized: "Refresh artist"),
                        systemImage: "arrow.clockwise"
                    ) {
                        cachedLiveArtist = library.refreshArtistModule(liveArtist)
                        refreshGeneration &+= 1
                        coverGeneration &+= 1
                    }
                    .symbolEffect(.bounce, value: refreshGeneration)

                    ResonanceToolbarIconButton(
                        accessibilityLabel: library.playlists.isEmpty ? "Add a playlist" : "Add artist to playlist",
                        systemImage: "text.badge.plus"
                    ) {
                        showingPlaylistPicker = true
                    }

                    ResonanceToolbarIconButton(
                        accessibilityLabel: "Open Settings",
                        systemImage: "gearshape"
                    ) {
                        layeredNavigationState.showSettings()
                    }
                }
            }
            .resonanceHideSharedBackground()
        }
        .sheet(isPresented: $showingLibraryOptions) {
            LibraryOptionsSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingPlaylistPicker) {
            PlaylistPickerSheet(tracks: allTracks)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $artistToEdit) { artist in
            ArtistMetadataEditorSheet(artist: artist)
        }
        .sheet(item: $albumToEdit) { album in
            AlbumMetadataEditorSheet(album: album)
        }
        .confirmationDialog(
            "Remove \(albumToRemove?.title ?? "album")?",
            isPresented: Binding(
                get: { albumToRemove != nil },
                set: { if !$0 { albumToRemove = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove from Library") {
                if let albumToRemove {
                    Task { await library.removeTracks(albumToRemove.tracks, deletingFiles: false) }
                }
                albumToRemove = nil
            }
            Button("Delete from Device", role: .destructive) {
                if let albumToRemove {
                    Task { await library.removeTracks(albumToRemove.tracks, deletingFiles: true) }
                }
                albumToRemove = nil
            }
            Button("Cancel", role: .cancel) { albumToRemove = nil }
        } message: {
            Text("Remove from Library keeps the audio files on your device. Delete from Device permanently removes them.")
        }
        .fullScreenCover(item: $presentedAlbum) { album in
            NavigationStack {
                AlbumDetailView(album: album)
            }
        }
        .fullScreenCover(isPresented: $showingAllAlbums) {
            NavigationStack {
                AllAlbumsTrackListView(artistName: liveArtist.name, tracks: allTracks)
            }
        }
        .resonanceTabSwipeObserver()
    }
}

private struct AllAlbumsTile: View {
    @EnvironmentObject private var settings: AppSettings
    let artist: Artist
    let cover: Data?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                ArtworkView(
                    data: cover,
                    embedded: artist.artworkIsEmbedded,
                    size: settings.libraryThumbnailSize.gridArtworkPoints,
                    showWarningBorder: false
                )
                Color.black.opacity(0.28)
                    .frame(
                        width: settings.libraryThumbnailSize.gridArtworkPoints,
                        height: settings.libraryThumbnailSize.gridArtworkPoints
                    )
                    .clipShape(RoundedRectangle(cornerRadius: max(8, settings.libraryThumbnailSize.gridArtworkPoints * 0.08)))
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.title2)
                    .foregroundStyle(.white)
            }
            Text("All Albums")
                .font(settings.libraryTextSize.font.weight(.semibold))
                .lineLimit(1)
            Text("\(artist.albums.flatMap(\.tracks).count) tracks")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

struct AlbumCollectionView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var gestureCoordinator: ResonanceGestureCoordinator
    @EnvironmentObject private var layeredNavigation: ResonanceLayerNavigation
    @State private var albumToEdit: Album?
    @State private var albumToRemove: Album?
    @State private var presentedAlbum: Album?
    @State private var cachedIndexedSections: [ArtistIndexSection<Album>] = []
    let albums: [Album]

    private var columns: [GridItem] {
        Array(
            repeating: ResonanceGridMetrics.tileColumn,
            count: ResonanceGridMetrics.columnCount(for: settings.libraryThumbnailSize)
        )
    }

    private var indexedSections: [ArtistIndexSection<Album>] {
        cachedIndexedSections
    }

    private var indexedSectionsKey: String {
        let identity = albums.map { "\($0.id)|\($0.title)" }.joined(separator: ";")
        return "\(library.browseRevision)|\(library.sort.rawValue)|\(library.sortDirection.rawValue)|\(identity)"
    }

    @ViewBuilder
    private func albumRow(_ album: Album) -> some View {
        Button {
            guard !gestureCoordinator.isHorizontalSwipeSuppressed else { return }
            layeredNavigation.localAlbum = album
            layeredNavigation.layer = .album
        } label: {
            if settings.albumLayout == .compact {
                HStack(spacing: 7) {
                    ArtworkView(
                        data: album.artworkData,
                        embedded: album.artworkIsEmbedded,
                        size: settings.libraryThumbnailSize.points,
                        borderColor: settings.flacAlert && album.isFlacOnly ? Color(red: 0.95, green: 0.7, blue: 0.1) : nil,
                        fallbackTrack: album.tracks.first?.localCoverQuery, cacheOnly: true
                    )
                    Text(album.title)
                        .font(settings.libraryTextSize.font.weight(.medium))
                        .lineLimit(1)
                    Text("— \(album.artist)")
                        .font(settings.libraryTextSize.font)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.vertical, 0)
            } else {
                HStack(spacing: 12) {
                    ArtworkView(
                        data: album.artworkData,
                        embedded: album.artworkIsEmbedded,
                        size: max(76, settings.libraryThumbnailSize.points * 2),
                        borderColor: settings.flacAlert && album.isFlacOnly ? Color(red: 0.95, green: 0.7, blue: 0.1) : nil,
                        fallbackTrack: album.tracks.first?.localCoverQuery, cacheOnly: true
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(album.title).font(settings.libraryTextSize.font.weight(.semibold))
                        Text(album.artist).foregroundStyle(.secondary)
                        Text(album.yearLabel).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .buttonStyle(ResonanceSwipeAwareButtonStyle())
        .contextMenu {
            Button { albumToEdit = album } label: {
                Label("Edit Album Metadata", systemImage: "pencil")
            }
            LocalAudiobookAlbumActions(album: album)
            Divider()
            Button { albumToRemove = album } label: {
                Label("Remove or Delete Album", systemImage: "trash")
            }
        }
        .listRowInsets(
            EdgeInsets(
                top: settings.albumLayout == .compact ? 2 : 8,
                leading: settings.leftHandedAlphabet ? 40 : 16,
                bottom: settings.albumLayout == .compact ? 2 : 8,
                trailing: settings.leftHandedAlphabet ? 16 : 40
            )
        )
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: settings.leftHandedAlphabet ? .leading : .trailing) {
                Group {
            if settings.albumLayout == .grid {
                ScrollView {
                    ResonanceAlphabetGrid(
                        sections: indexedSections,
                        columns: columns,
                        sectionIDPrefix: "album-section"
                    ) { album in
                        Button {
                            guard !gestureCoordinator.isHorizontalSwipeSuppressed else { return }
                            layeredNavigation.localAlbum = album
                            layeredNavigation.layer = .album
                        } label: {
                            AlbumTile(album: album)
                        }
                        .buttonStyle(.plain)
                        .buttonStyle(ResonanceSwipeAwareButtonStyle())
                        .contextMenu {
                            Button { albumToEdit = album } label: {
                                Label("Edit Album Metadata", systemImage: "pencil")
                            }
                            LocalAudiobookAlbumActions(album: album)
                            Divider()
                            Button { albumToRemove = album } label: {
                                Label("Remove or Delete Album", systemImage: "trash")
                            }
                        }
                    }
                    .padding(.leading, settings.leftHandedAlphabet ? 40 : 16)
                    .padding(.trailing, settings.leftHandedAlphabet ? 16 : 40)
                    .padding(.top, 84)
                    .padding(.bottom)
                }
                .resonanceBrowseBottomClearance()
            } else {
                List {
                    ForEach(indexedSections, id: \.key) { section in
                        Section {
                            ForEach(section.items) { album in
                                albumRow(album)
                            }
                        } header: {
                            if !section.key.isEmpty {
                                Text(section.key)
                                    .foregroundStyle(settings.textAccentColor)
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .id("album-section-\(section.key)")
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .safeAreaPadding(.top, 84)
                .resonanceBrowseBottomClearance()
            }
                }

                if library.sort == .title && indexedSections.count > 1 {
                    VerticalArtistIndex(
                        keys: indexedSections.map(\.key),
                        diagnosticSurface: "albums"
                    ) { key in
                        proxy.scrollTo("album-section-\(key)", anchor: .top)
                    }
                    .padding(.leading, settings.leftHandedAlphabet ? 1 : 0)
                    .padding(.trailing, settings.leftHandedAlphabet ? 0 : 1)
                    .padding(.vertical, 4)
                }
            }
        }
        .task(id: indexedSectionsKey) {
            cachedIndexedSections = libraryAlbumSections(albums, sort: library.sort, ascending: library.sortDirection == .ascending)
        }
        .sheet(item: $albumToEdit) { album in
            AlbumMetadataEditorSheet(album: album)
        }
        .confirmationDialog(
            "Remove \(albumToRemove?.title ?? "album")?",
            isPresented: Binding(
                get: { albumToRemove != nil },
                set: { if !$0 { albumToRemove = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove from Library") {
                if let albumToRemove {
                    Task { await library.removeTracks(albumToRemove.tracks, deletingFiles: false) }
                }
                albumToRemove = nil
            }
            Button("Delete from Device", role: .destructive) {
                if let albumToRemove {
                    Task { await library.removeTracks(albumToRemove.tracks, deletingFiles: true) }
                }
                albumToRemove = nil
            }
            Button("Cancel", role: .cancel) { albumToRemove = nil }
        } message: {
            Text("Remove from Library keeps the audio files on your device. Delete from Device permanently removes them.")
        }
        .fullScreenCover(item: $presentedAlbum) { album in
            NavigationStack {
                AlbumDetailView(album: album)
            }
        }
    }
}

struct AlbumTile: View {
    @EnvironmentObject private var settings: AppSettings
    let album: Album
    var refreshGeneration = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkView(
                data: album.artworkData,
                embedded: album.artworkIsEmbedded,
                size: settings.libraryThumbnailSize.gridArtworkPoints,
                borderColor: settings.flacAlert && album.isFlacOnly ? Color(red: 0.95, green: 0.7, blue: 0.1) : nil,
                fallbackTrack: album.tracks.first?.localCoverQuery, cacheOnly: true
            )
            .id(refreshGeneration)
            .frame(maxWidth: .infinity)
            Text(album.title)
                .font(settings.libraryTextSize.font.weight(.semibold))
                .lineLimit(1)
            Text(album.releaseYear > 0 ? "\(album.artist) • \(album.releaseYear)" : album.artist)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

struct TrackCollectionView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var player: PlayerController
    let tracks: [Track]
    var sort: LibrarySort = .title

    private var columns: [GridItem] {
        Array(
            repeating: ResonanceGridMetrics.tileColumn,
            count: max(2, ResonanceGridMetrics.columnCount(for: settings.libraryThumbnailSize) - 1)
        )
    }

    var body: some View {
        Group {
            if settings.albumLayout == .grid {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: ResonanceGridMetrics.rowSpacing) {
                        ForEach(tracks) { track in
                            Button { player.play(track, in: tracks) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ArtworkView(
                                        data: track.artworkData,
                                        embedded: track.artworkIsEmbedded,
                                        size: settings.libraryThumbnailSize.gridArtworkPoints,
                                        fallbackTrack: StreamingArtworkTrackQuery(
                                            artist: track.artist,
                                            albumArtist: track.albumArtist,
                                            album: track.album,
                                            title: track.title
                                        )
                                    )
                                    HStack(spacing: 5) {
                                        PlayingTrackVisualizer(track: track)
                                        Text(track.title)
                                            .font(settings.libraryTextSize.font.weight(.semibold))
                                            .lineLimit(1)
                                    }
                                    Text([track.artist, track.album, sort.detail(for: track)].compactMap { $0 }.joined(separator: " • "))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                            .trackLibraryActions(track)
                        }
                    }
                    .padding()
                }
                .resonanceBrowseBottomClearance()
            } else {
                List(tracks) { track in
                    Button { player.play(track, in: tracks) } label: {
                        TrackListRow(
                            track: track,
                            showsArtwork: true,
                            large: settings.albumLayout == .large,
                            showsAlbum: true,
                            sortDetail: sort.detail(for: track)
                        )
                    }
                    .buttonStyle(.plain)
                    .trackLibraryActions(track)
                    .listRowInsets(
                        EdgeInsets(
                            top: settings.albumLayout == .compact ? 2 : 7,
                            leading: 16,
                            bottom: settings.albumLayout == .compact ? 2 : 7,
                            trailing: 16
                        )
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .resonanceBrowseBottomClearance()
            }
        }
    }
}
