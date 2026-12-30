import CarPlay
import Combine
import Foundation
import ImageIO
import MediaPlayer
import UIKit

@MainActor
final class CarPlayCoordinator: NSObject, CPInterfaceControllerDelegate, CPSearchTemplateDelegate {
  static let shared = CarPlayCoordinator()

  private enum Source: String { case local, streaming }
  private enum SearchScope {
    case all
    case source(Source)

    var label: String {
      switch self {
      case .all: "all"
      case .source(let source): source.rawValue
      }
    }

    func includes(_ source: Source) -> Bool {
      switch self {
      case .all: true
      case .source(let scopedSource): scopedSource == source
      }
    }
  }

  private enum Selection {
    case openLocalLibrary
    case openStreamingLibrary
    case localArtist(String)
    case localAlbum(artistID: String, albumID: String)
    case localTrack(artistID: String, albumID: String, trackID: UUID)
    case remoteArtist(String)
    case remoteAlbum(artistID: String, albumID: String)
    case remoteTrack(artistID: String, albumID: String, trackID: UUID)
  }

  private struct ArtworkCard {
    let title: String
    let image: UIImage
    let selection: Selection
  }

  private weak var library: LibraryStore?
  private weak var remoteLibrary: RemoteLibraryStore?
  private weak var player: PlayerController?
  private weak var settings: AppSettings?
  private weak var interfaceController: CPInterfaceController?
  private var cancellables = Set<AnyCancellable>()
  private var listRefreshers: [ObjectIdentifier: () -> Void] = [:]
  private var searchScopes: [ObjectIdentifier: SearchScope] = [:]
  private var searchGeneration = 0
  private var artworkLoaders: [ObjectIdentifier: () -> Void] = [:]
  private var remoteArtworkLoadTask: Task<Void, Never>?
  private var remoteArtworkByTrackID: [UUID: Data] = [:]
  private var requestedRemoteArtworkTrackIDs: Set<UUID> = []

  private final class ArtistPageState {
    var offset = 0
    let pageSize: Int

    init(maximumItemCount: Int) {
      pageSize = max(1, min(12, max(3, maximumItemCount) - 2))
    }
  }

  private override init() { super.init() }

  func configure(
    library: LibraryStore,
    remoteLibrary: RemoteLibraryStore,
    player: PlayerController,
    settings: AppSettings
  ) {
    let changedSettings = self.settings !== settings
    self.library = library
    self.remoteLibrary = remoteLibrary
    self.player = player
    self.settings = settings

    guard cancellables.isEmpty else {
      refreshTheme()
      refreshVisibleList()
      return
    }

    library.objectWillChange
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.refreshVisibleList() }
      .store(in: &cancellables)
    remoteLibrary.objectWillChange
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.refreshVisibleList() }
      .store(in: &cancellables)
    settings.objectWillChange
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in
        self?.refreshTheme()
        self?.refreshVisibleList()
      }
      .store(in: &cancellables)

    if changedSettings { refreshTheme() }
  }

  func connect(_ controller: CPInterfaceController) {
    interfaceController = controller
    controller.delegate = self
    if UIApplication.shared.applicationState != .active,
       let settings, settings.privacyPolicyAcknowledged, let library, let remoteLibrary {
      Task { @MainActor in
        await library.refreshForActiveState()
        guard self.interfaceController === controller else { return }
        await remoteLibrary.activateCachedCatalogAndCheckForChanges(using: settings)
        self.refreshVisibleList()
        ResonanceDiagnostics.shared.recordDeferred("carplay.catalog.ready")
      }
    }
    refreshTheme()
    controller.setRootTemplate(makeRootTemplate(), animated: false) { [weak self] succeeded, error in
      ResonanceDiagnostics.shared.recordDeferred(
        "carplay.lifecycle.connected",
        details: [
          "rootInstalled": String(succeeded),
          "error": error.map { String(describing: type(of: $0)) } ?? "none"
        ]
      )
      self?.refreshVisibleList()
    }
  }

  func disconnect(_ controller: CPInterfaceController) {
    guard interfaceController === controller else { return }
    controller.delegate = nil
    interfaceController = nil
    listRefreshers.removeAll()
    artworkLoaders.removeAll()
    cancelRemoteArtworkLoad()
    ResonanceDiagnostics.shared.recordDeferred("carplay.lifecycle.disconnected")
  }

  func templateDidAppear(_ aTemplate: CPTemplate, animated: Bool) {
    if !(aTemplate is CPSearchTemplate) {
      searchGeneration &+= 1
      searchScopes.removeAll()
    }
    if let list = aTemplate as? CPListTemplate {
      let key = ObjectIdentifier(list)
      listRefreshers[key]?()
      artworkLoaders[key]?()
    }
  }

  private func makeRootTemplate() -> CPGridTemplate {
    let local = CPGridButton(
      titleVariants: ["Local Library"],
      image: gridSymbolImage("books.vertical.fill")
    ) { [weak self] _ in
      self?.showArtists(from: .local)
    }
    let streaming = CPGridButton(
      titleVariants: ["Streaming Library"],
      image: gridSymbolImage("antenna.radiowaves.left.and.right")
    ) { [weak self] _ in
      self?.showArtists(from: .streaming)
    }
    let root = CPGridTemplate(title: "MeiKyo", gridButtons: [local, streaming])
    addNavigationButtons(to: root, searchScope: .all)
    return root
  }

  private func showArtists(from source: Source) {
    guard settings?.privacyPolicyAcknowledged == true else {
      showMessage("Open MeiKyo on your iPhone to finish setup.")
      return
    }
    switch source {
    case .local:
      let title = "Local Library"
      let template = CPListTemplate(title: title, sections: [])
      addNavigationButtons(to: template, searchScope: .source(source))
      registerArtistBrowser(template, source: .local)
      push(template)
    case .streaming:
      let title = "Streaming Library"
      let template = CPListTemplate(title: title, sections: [])
      addNavigationButtons(to: template, searchScope: .source(source))
      registerArtistBrowser(template, source: .streaming)
      push(template)
    }
  }

  private func registerArtistBrowser(_ template: CPListTemplate, source: Source) {
    let key = ObjectIdentifier(template)
    let pageState = ArtistPageState(maximumItemCount: CPListTemplate.maximumItemCount)
    listRefreshers[key] = { [weak self, weak template] in
      guard let self, let template else { return }
      var page = self.artistItems(from: source, offset: pageState.offset, limit: pageState.pageSize)
      guard page.totalCount > 0 else {
        let message = source == .local
          ? "No artists in the cached library"
          : (self.remoteLibrary?.isLoading == true ? "Loading cached streaming library" : "No streaming tracks are cached")
        template.updateSections([CPListSection(items: [self.emptyItem(message)])])
        return
      }

      let lastPageOffset = ((page.totalCount - 1) / pageState.pageSize) * pageState.pageSize
      pageState.offset = min(pageState.offset, lastPageOffset)
      if page.items.isEmpty {
        page = self.artistItems(from: source, offset: pageState.offset, limit: pageState.pageSize)
      }
      var visibleItems = page.items
      if pageState.offset > 0 {
        visibleItems.insert(
          self.browsePageItem("Previous Artists (A–Z)", offset: max(0, pageState.offset - pageState.pageSize), pageState: pageState, template: template),
          at: 0
        )
      }
      if pageState.offset + pageState.pageSize < page.totalCount {
        visibleItems.append(
          self.browsePageItem("More Artists (A–Z)", offset: pageState.offset + pageState.pageSize, pageState: pageState, template: template)
        )
      }
      template.updateSections([CPListSection(items: visibleItems)])
    }
    if source == .streaming {
      artworkLoaders[key] = { [weak self, weak template] in
        guard let self, let template else { return }
        let visibleArtists = self.currentRemoteArtists()
          .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
          .dropFirst(pageState.offset)
          .prefix(pageState.pageSize)
        let tracks = visibleArtists.compactMap { $0.albums.first?.tracks.first }
        self.loadRemoteArtwork(for: tracks, in: template)
      }
    }
    listRefreshers[key]?()
  }

  private func artistItems(from source: Source, offset: Int, limit: Int) -> (items: [any CPListTemplateItem], totalCount: Int) {
    switch source {
    case .local:
      guard library != nil else { return ([], 0) }
      let artists = currentLocalArtists().sorted {
        let order = $0.name.localizedStandardCompare($1.name)
        return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
      }
      let cards = artists.dropFirst(offset).prefix(limit).map { artist in
        return ArtworkCard(
          title: artist.name,
          image: artworkImage(artist.artworkData, fallbackSymbol: "music.mic"),
          selection: .localArtist(artist.id)
        )
      }
      return (artworkRows(Array(cards)), artists.count)
    case .streaming:
      guard remoteLibrary != nil, settings != nil else { return ([], 0) }
      let artists = currentRemoteArtists().sorted {
        let order = $0.name.localizedStandardCompare($1.name)
        return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
      }
      let cards = artists.dropFirst(offset).prefix(limit).map { artist in
        let artwork = artist.artworkBase64.flatMap { Data(base64Encoded: $0) }
          ?? artist.albums.first?.tracks.first.flatMap { remoteArtworkByTrackID[$0.id] }
        return ArtworkCard(
          title: artist.name,
          image: artworkImage(artwork, fallbackSymbol: "music.mic"),
          selection: .remoteArtist(artist.id)
        )
      }
      return (artworkRows(Array(cards)), artists.count)
    }
  }

  private func browsePageItem(
    _ title: String,
    offset: Int,
    pageState: ArtistPageState,
    template: CPListTemplate
  ) -> CPListItem {
    let item = CPListItem(text: title, detailText: nil, image: themedImage("textformat.abc"))
    item.handler = { [weak self, weak template] _, completion in
      guard let self, let template else { completion(); return }
      pageState.offset = offset
      self.listRefreshers[ObjectIdentifier(template)]?()
      self.artworkLoaders[ObjectIdentifier(template)]?()
      completion()
    }
    return item
  }

  private func artworkRows(_ cards: [ArtworkCard]) -> [any CPListTemplateItem] {
    guard !cards.isEmpty else { return [emptyItem("No artwork is available")] }
    let rowSize = max(1, min(CPMaximumNumberOfGridImages, 8))
    return stride(from: 0, to: cards.count, by: rowSize).map { start in
      let end = min(start + rowSize, cards.count)
      let rowCards = Array(cards[start..<end])
      let row: CPListImageRowItem
      if #available(iOS 26.0, *) {
        let elements = rowCards.map {
          CPListImageRowItemCardElement(
            image: $0.image,
            showsImageFullHeight: true,
            title: $0.title,
            subtitle: nil,
            tintColor: settings.map { UIColor($0.accentColor) }
          )
        }
        row = CPListImageRowItem(text: nil, cardElements: elements, allowsMultipleLines: false)
      } else if #available(iOS 17.4, *) {
        row = CPListImageRowItem(
          text: "",
          images: rowCards.map(\.image),
          imageTitles: rowCards.map(\.title)
        )
      } else {
        row = CPListImageRowItem(
          text: "",
          images: rowCards.map(\.image)
        )
      }
      row.listImageRowHandler = { [weak self] _, index, completion in
        guard let self, rowCards.indices.contains(index) else { completion(); return }
        self.handleSelection(rowCards[index].selection, completion: completion)
      }
      row.handler = { _, completion in completion() }
      return row
    }
  }

  private func artworkImage(_ data: Data?, fallbackSymbol: String) -> UIImage {
    guard let data,
          let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            [kCGImageSourceCreateThumbnailFromImageAlways: true,
             kCGImageSourceThumbnailMaxPixelSize: 320] as CFDictionary
          ) else {
      return themedImage(fallbackSymbol)
    }
    return UIImage(cgImage: image)
  }

  private func albumArtworkImage(_ data: Data?) -> UIImage {
    guard data != nil else { return UIImage(named: "MeiKyoLogo") ?? themedImage("square.stack.fill") }
    guard let data,
          let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            [kCGImageSourceCreateThumbnailFromImageAlways: true,
             kCGImageSourceThumbnailMaxPixelSize: 320] as CFDictionary
          ) else {
      return UIImage(named: "MeiKyoLogo") ?? themedImage("square.stack.fill")
    }
    return UIImage(cgImage: image)
  }

  private func loadRemoteArtwork(for tracks: [RemoteTrackItem], in template: CPListTemplate) {
    guard let remoteLibrary else { return }
    remoteArtworkLoadTask?.cancel()
    remoteArtworkLoadTask = nil
    requestedRemoteArtworkTrackIDs = Set(remoteArtworkByTrackID.keys)
    let pending = tracks.filter {
      $0.artworkBase64 == nil
        && $0.artworkURL != nil
        && remoteArtworkByTrackID[$0.id] == nil
        && !requestedRemoteArtworkTrackIDs.contains($0.id)
    }
    guard !pending.isEmpty else { return }
    requestedRemoteArtworkTrackIDs.formUnion(pending.map(\.id))
    let boundedTracks = Array(pending.prefix(ArtistPageState(maximumItemCount: CPListTemplate.maximumItemCount).pageSize))
    let key = ObjectIdentifier(template)
    remoteArtworkLoadTask = Task { @MainActor [weak self, weak remoteLibrary, weak template] in
      guard let self, let remoteLibrary, let template else { return }
      await withTaskGroup(of: (UUID, Data?).self) { group in
        var nextIndex = 0
        let initialCount = min(3, boundedTracks.count)
        for _ in 0..<initialCount {
          let track = boundedTracks[nextIndex]
          nextIndex += 1
          group.addTask { (track.id, await remoteLibrary.artworkData(for: track)) }
        }
        while let (trackID, data) = await group.next() {
          guard !Task.isCancelled else { break }
          if let data, data.count <= 2 * 1_048_576 {
            self.remoteArtworkByTrackID[trackID] = data
          } else {
            self.requestedRemoteArtworkTrackIDs.remove(trackID)
          }
          if nextIndex < boundedTracks.count {
            let track = boundedTracks[nextIndex]
            nextIndex += 1
            group.addTask { (track.id, await remoteLibrary.artworkData(for: track)) }
          }
        }
      }
      guard !Task.isCancelled, self.interfaceController?.topTemplate === template else { return }
      ResonanceDiagnostics.shared.recordDeferred(
        "carplay.artwork.loaded",
        details: ["count": String(self.remoteArtworkByTrackID.count), "source": "streaming"]
      )
      self.listRefreshers[key]?()
    }
  }

  private func showLocalAlbums(for artistID: String) {
    guard let artist = currentLocalArtists().first(where: { $0.id == artistID }) else {
      showMessage("This artist is no longer in the active library view")
      return
    }
    let template = CPListTemplate(title: artist.name, sections: [])
    let pageState = ArtistPageState(maximumItemCount: CPListTemplate.maximumItemCount)
    addNavigationButtons(to: template)
    register(template) { [weak self] in
      guard let self, let current = self.currentLocalArtists().first(where: { $0.id == artistID }) else {
        return [self?.emptyItem("No albums are available") ?? CPListItem(text: "No albums are available", detailText: nil, image: nil)]
      }
      return self.localAlbumItems(current, albums: self.sortedAlbums(current.albums), pageState: pageState, template: template)
    }
    push(template)
  }

  private func localAlbumItems(
    _ artist: Artist,
    albums: [Album],
    pageState: ArtistPageState,
    template: CPListTemplate
  ) -> [any CPListTemplateItem] {
    guard !albums.isEmpty else { return [emptyItem("No albums are available")] }
    let pageAlbums = Array(albums.dropFirst(pageState.offset).prefix(pageState.pageSize))
    let cards = pageAlbums.map { album in
      ArtworkCard(
        title: album.title,
        image: albumArtworkImage(album.artworkData),
        selection: .localAlbum(artistID: artist.id, albumID: album.id)
      )
    }
    var items = artworkRows(Array(cards))
    if pageState.offset > 0 {
      items.insert(browsePageItem("Previous Albums", offset: max(0, pageState.offset - pageState.pageSize), pageState: pageState, template: template), at: 0)
    }
    if pageState.offset + pageAlbums.count < albums.count {
      items.append(browsePageItem("More Albums", offset: pageState.offset + pageState.pageSize, pageState: pageState, template: template))
    }
    return items
  }

  private func showLocalTracks(artistID: String, albumID: String) {
    guard let album = currentLocalArtists().first(where: { $0.id == artistID })?.albums.first(where: { $0.id == albumID }) else {
      showMessage("This album is no longer in the active library view")
      return
    }
    let template = CPListTemplate(title: album.title, sections: [])
    addNavigationButtons(to: template)
    register(template) { [weak self] in
      guard let self,
            let current = self.currentLocalArtists().first(where: { $0.id == artistID })?.albums.first(where: { $0.id == albumID })
      else { return [self?.emptyItem("No tracks are available") ?? CPListItem(text: "No tracks are available", detailText: nil, image: nil)] }
      return self.localTrackItems(current, artistID: artistID)
    }
    push(template)
  }

  private func localTrackItems(_ album: Album, artistID: String) -> [CPListItem] {
    album.tracks.prefix(500).map { track in
      makeListItem(
        title: track.title,
        detail: track.artist,
        action: .localTrack(artistID: artistID, albumID: album.id, trackID: track.id),
        artwork: track.artworkData,
        icon: "music.note"
      )
    }.ifEmpty { [emptyItem("No tracks are available")] }
  }

  private func showRemoteAlbums(for artistID: String) {
    guard let artist = currentRemoteArtists().first(where: { $0.id == artistID }) else {
      showMessage("This artist is no longer in the active streaming library")
      return
    }
    let template = CPListTemplate(title: artist.name, sections: [])
    let pageState = ArtistPageState(maximumItemCount: CPListTemplate.maximumItemCount)
    addNavigationButtons(to: template)
    register(template) { [weak self] in
      guard let self, let current = self.currentRemoteArtists().first(where: { $0.id == artistID }) else {
        return [self?.emptyItem("No albums are available") ?? CPListItem(text: "No albums are available", detailText: nil, image: nil)]
      }
      return self.remoteAlbumItems(current, albums: self.sortedAlbums(current.albums), pageState: pageState, template: template)
    }
    let templateKey = ObjectIdentifier(template)
    artworkLoaders[templateKey] = { [weak self, weak template] in
      guard let self, let template,
            let current = self.currentRemoteArtists().first(where: { $0.id == artistID }) else { return }
      let visibleAlbums = self.sortedAlbums(current.albums).dropFirst(pageState.offset).prefix(pageState.pageSize)
      self.loadRemoteArtwork(for: visibleAlbums.compactMap { $0.tracks.first }, in: template)
    }
    push(template)
  }

  private func remoteAlbumItems(
    _ artist: RemoteArtist,
    albums: [RemoteAlbum],
    pageState: ArtistPageState,
    template: CPListTemplate
  ) -> [any CPListTemplateItem] {
    let pageAlbums = Array(albums.dropFirst(pageState.offset).prefix(pageState.pageSize))
    let cards = pageAlbums.map { album in
      ArtworkCard(
        title: album.title,
        image: albumArtworkImage(
          album.artworkBase64.flatMap { Data(base64Encoded: $0) }
            ?? album.tracks.first.flatMap { remoteArtworkByTrackID[$0.id] }
        ),
        selection: .remoteAlbum(artistID: artist.id, albumID: album.id)
      )
    }
    var items = artworkRows(Array(cards))
    if pageState.offset > 0 {
      items.insert(browsePageItem("Previous Albums", offset: max(0, pageState.offset - pageState.pageSize), pageState: pageState, template: template), at: 0)
    }
    if pageState.offset + pageAlbums.count < albums.count {
      items.append(browsePageItem("More Albums", offset: pageState.offset + pageState.pageSize, pageState: pageState, template: template))
    }
    return items
  }

  private func showRemoteTracks(artistID: String, albumID: String) {
    guard let album = currentRemoteArtists().first(where: { $0.id == artistID })?.albums.first(where: { $0.id == albumID }) else {
      showMessage("This album is no longer in the active streaming library")
      return
    }
    let template = CPListTemplate(title: album.title, sections: [])
    addNavigationButtons(to: template)
    register(template) { [weak self] in
      guard let self,
            let current = self.currentRemoteArtists().first(where: { $0.id == artistID })?.albums.first(where: { $0.id == albumID })
      else { return [self?.emptyItem("No tracks are available") ?? CPListItem(text: "No tracks are available", detailText: nil, image: nil)] }
      return self.remoteTrackItems(current, artistID: artistID)
    }
    push(template)
  }

  private func remoteTrackItems(_ album: RemoteAlbum, artistID: String) -> [CPListItem] {
    album.tracks.prefix(500).map { track in
      let item = makeListItem(
        title: track.title,
        detail: track.artist,
        action: .remoteTrack(artistID: artistID, albumID: album.id, trackID: track.id),
        artwork: nil,
        icon: "music.note"
      )
      return item
    }.ifEmpty { [emptyItem("No tracks are available")] }
  }

  private func currentLocalArtists() -> [Artist] {
    guard let library else { return [] }
    return library.grouping == .albumArtists ? library.albumArtists : library.artists
  }

  private func currentRemoteArtists() -> [RemoteArtist] {
    guard let remoteLibrary, let settings else { return [] }
    return remoteLibrary.grouping == .albumArtists
      ? remoteLibrary.albumArtists(groupCompilationArtists: settings.groupCompilationArtists)
      : remoteLibrary.artists(groupCompilationArtists: settings.groupCompilationArtists)
  }

  private func sortedAlbums(_ albums: [Album]) -> [Album] {
    guard let settings else { return albums }
    switch settings.artistAlbumSort {
    case .title:
      return albums.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    case .newest:
      return albums.sorted {
        if $0.releaseYear == $1.releaseYear { return $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return $0.releaseYear > $1.releaseYear
      }
    case .oldest:
      return albums.sorted {
        if $0.releaseYear == $1.releaseYear { return $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        if $0.releaseYear == 0 { return false }
        if $1.releaseYear == 0 { return true }
        return $0.releaseYear < $1.releaseYear
      }
    }
  }

  private func sortedAlbums(_ albums: [RemoteAlbum]) -> [RemoteAlbum] {
    guard let settings else { return albums }
    switch settings.artistAlbumSort {
    case .title:
      return albums.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    case .newest:
      return albums.sorted {
        if $0.releaseYear == $1.releaseYear { return $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return $0.releaseYear > $1.releaseYear
      }
    case .oldest:
      return albums.sorted {
        if $0.releaseYear == $1.releaseYear { return $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        if $0.releaseYear == 0 { return false }
        if $1.releaseYear == 0 { return true }
        return $0.releaseYear < $1.releaseYear
      }
    }
  }

  private func makeListItem(title: String, detail: String?, action: Selection, artwork: Data?, icon: String) -> CPListItem {
    let item = CPListItem(text: title, detailText: detail, image: artworkImage(artwork, fallbackSymbol: icon))
    item.userInfo = action
    item.handler = { [weak self] selected, completion in
      guard let self, let listItem = selected as? CPListItem else { completion(); return }
      self.handleSelection(listItem.userInfo as? Selection, completion: completion)
    }
    return item
  }

  private func emptyItem(_ message: String) -> CPListItem {
    let item = CPListItem(text: message, detailText: nil, image: nil)
    item.isEnabled = false
    return item
  }

  private func register(_ template: CPListTemplate, items: @escaping () -> [any CPListTemplateItem]) {
    let key = ObjectIdentifier(template)
    listRefreshers[key] = { [weak template] in
      guard let template else { return }
      template.updateSections([CPListSection(items: items())])
    }
    listRefreshers[key]?()
  }

  private func push(_ template: CPTemplate) {
    cancelRemoteArtworkLoad()
    interfaceController?.pushTemplate(template, animated: true) { succeeded, error in
      guard !succeeded || error != nil else { return }
      ResonanceDiagnostics.shared.recordDeferred(
        "carplay.navigation.pushFailed",
        details: ["template": String(describing: type(of: template)), "error": error.map { String(describing: type(of: $0)) } ?? "unknown"]
      )
    }
  }

  private func cancelRemoteArtworkLoad() {
    remoteArtworkLoadTask?.cancel()
    remoteArtworkLoadTask = nil
    requestedRemoteArtworkTrackIDs = Set(remoteArtworkByTrackID.keys)
  }

  private func addNavigationButtons(to template: CPTemplate) {
    addNavigationButtons(to: template, searchScope: nil)
  }

  private func addNavigationButtons(to template: CPTemplate, searchScope: SearchScope?) {
    guard let provider = template as? any CPBarButtonProviding else { return }
    let nowPlaying = CPBarButton(image: themedImage("play.fill")) { [weak self] _ in self?.showNowPlaying() }
    provider.trailingNavigationBarButtons = [nowPlaying]
    if let searchScope {
      let search = CPBarButton(image: themedImage("magnifyingglass")) { [weak self] _ in
        self?.showSearch(scope: searchScope)
      }
      provider.leadingNavigationBarButtons = [search]
    }
  }

  private func showSearch(scope: SearchScope) {
    let template = CPSearchTemplate()
    template.delegate = self
    searchScopes[ObjectIdentifier(template)] = scope
    ResonanceDiagnostics.shared.recordDeferred(
      "carplay.search.opened",
      details: ["scope": scope.label]
    )
    push(template)
  }

  func searchTemplate(
    _ searchTemplate: CPSearchTemplate,
    updatedSearchText searchText: String,
    completionHandler: @escaping ([CPListItem]) -> Void
  ) {
    searchGeneration &+= 1
    let generation = searchGeneration
    let scope = searchScopes[ObjectIdentifier(searchTemplate)] ?? .all
    let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { completionHandler([]); return }

    // Defer catalog projection/filtering so CarPlay's delegate callback returns
    // promptly. Results are generation-gated so stale voice text cannot replace
    // the latest query's results.
    Task { @MainActor in
      await Task.yield()
      guard generation == self.searchGeneration,
            self.interfaceController?.topTemplate === searchTemplate else {
        completionHandler([])
        return
      }
      let results = self.searchArtistItems(query: query, scope: scope)
      ResonanceDiagnostics.shared.recordDeferred(
        "carplay.search.results",
        details: ["scope": scope.label, "queryLength": String(query.count), "count": String(results.count)]
      )
      completionHandler(results)
    }
  }

  func searchTemplate(
    _ searchTemplate: CPSearchTemplate,
    selectedResult item: CPListItem,
    completionHandler: @escaping () -> Void
  ) {
    searchScopes.removeValue(forKey: ObjectIdentifier(searchTemplate))
    searchGeneration &+= 1
    guard let interfaceController, interfaceController.topTemplate === searchTemplate else {
      handleSelection(item.userInfo as? Selection, completion: completionHandler)
      return
    }
    interfaceController.popTemplate(animated: false) { [weak self] succeeded, error in
      guard let self else { completionHandler(); return }
      ResonanceDiagnostics.shared.recordDeferred(
        "carplay.search.result.dismissed",
        details: ["success": String(succeeded), "error": error.map { String(describing: type(of: $0)) } ?? "none"]
      )
      self.handleSelection(item.userInfo as? Selection, completion: completionHandler)
    }
  }

  private func searchArtistItems(query: String, scope: SearchScope) -> [CPListItem] {
    var results: [CPListItem] = []
    if scope.includes(.local), library != nil {
      results += currentLocalArtists()
        .filter { $0.name.localizedStandardContains(query) }
        .prefix(CPListTemplate.maximumItemCount)
        .map { artist in
          makeListItem(title: artist.name, detail: "Local · \(artist.albums.count) albums", action: .localArtist(artist.id), artwork: artist.artworkData, icon: "music.mic")
        }
    }
    if scope.includes(.streaming), remoteLibrary != nil {
      let remaining = max(0, CPListTemplate.maximumItemCount - results.count)
      if remaining > 0 {
        results += currentRemoteArtists()
          .filter { $0.name.localizedStandardContains(query) }
          .prefix(remaining)
          .map { artist in
            makeListItem(title: artist.name, detail: "Streaming · \(artist.albums.count) albums", action: .remoteArtist(artist.id), artwork: nil, icon: "music.mic")
          }
      }
    }
    return results
  }

  private func showNowPlaying() {
    guard let interfaceController else { return }
    if interfaceController.topTemplate === CPNowPlayingTemplate.shared { return }
    interfaceController.pushTemplate(CPNowPlayingTemplate.shared, animated: true) { succeeded, error in
      if !succeeded || error != nil {
        ResonanceDiagnostics.shared.recordDeferred(
          "carplay.nowPlaying.pushFailed",
          details: ["error": error.map { String(describing: type(of: $0)) } ?? "unknown"]
        )
      }
    }
  }

  private func handleSelection(_ selection: Selection?, completion: @escaping () -> Void) {
    guard let selection else { completion(); return }
    switch selection {
    case .openLocalLibrary:
      showArtists(from: .local)
      completion()
    case .openStreamingLibrary:
      showArtists(from: .streaming)
      completion()
    case .localArtist(let id):
      logSelection(source: .local, entity: "artist", id: id)
      showLocalAlbums(for: id)
      completion()
    case .localAlbum(let artistID, let albumID):
      logSelection(source: .local, entity: "album", id: albumID)
      showLocalTracks(artistID: artistID, albumID: albumID)
      completion()
    case .localTrack(let artistID, let albumID, let trackID):
      guard let player,
            let album = currentLocalArtists().first(where: { $0.id == artistID })?.albums.first(where: { $0.id == albumID }),
            let track = album.tracks.first(where: { $0.id == trackID }) else { completion(); return }
      logSelection(source: .local, entity: "track", id: trackID.uuidString)
      player.play(track, in: album.tracks)
      showNowPlaying()
      completion()
    case .remoteArtist(let id):
      logSelection(source: .streaming, entity: "artist", id: id)
      showRemoteAlbums(for: id)
      completion()
    case .remoteAlbum(let artistID, let albumID):
      logSelection(source: .streaming, entity: "album", id: albumID)
      showRemoteTracks(artistID: artistID, albumID: albumID)
      completion()
    case .remoteTrack(let artistID, let albumID, let trackID):
      guard let player, let remoteLibrary,
            let album = currentRemoteArtists().first(where: { $0.id == artistID })?.albums.first(where: { $0.id == albumID }),
            let track = album.tracks.first(where: { $0.id == trackID }) else { completion(); return }
      logSelection(source: .streaming, entity: "track", id: trackID.uuidString)
      Task { @MainActor in
        await remoteLibrary.play(track, in: album.tracks, using: player)
        self.showNowPlaying()
        completion()
      }
    }
  }

  private func showMessage(_ message: String) {
    let template = CPListTemplate(title: "Library", sections: [CPListSection(items: [emptyItem(message)])])
    addNavigationButtons(to: template)
    push(template)
  }

  private func logSelection(source: Source, entity: String, id: String) {
    ResonanceDiagnostics.shared.recordDeferred(
      "carplay.selection",
      details: ["source": source.rawValue, "entity": entity, "id": id]
    )
  }

  private func refreshVisibleList() {
    guard let list = interfaceController?.topTemplate as? CPListTemplate else { return }
    listRefreshers[ObjectIdentifier(list)]?()
  }

  private func refreshTheme() {
    guard let settings else { return }
    interfaceController?.prefersDarkUserInterfaceStyle = settings.colorScheme == .dark
  }

  private func themedImage(_ symbol: String) -> UIImage {
    let tint = settings.map { UIColor($0.accentColor) } ?? .systemBlue
    return UIImage(systemName: symbol)?.withTintColor(tint, renderingMode: .alwaysOriginal)
      ?? UIImage(systemName: "music.note")!
  }

  private func gridSymbolImage(_ symbol: String) -> UIImage {
    let configuration = UIImage.SymbolConfiguration(pointSize: 60, weight: .medium)
    return UIImage(systemName: symbol, withConfiguration: configuration)?.withTintColor(
      settings.map { UIColor($0.accentColor) } ?? .systemBlue,
      renderingMode: .alwaysOriginal
    ) ?? themedImage("music.note")
  }
}

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
  func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
    CarPlayCoordinator.shared.connect(interfaceController)
  }

  func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
    CarPlayCoordinator.shared.disconnect(interfaceController)
  }
}

private extension Array where Element == CPListItem {
  func ifEmpty(_ fallback: () -> [CPListItem]) -> [CPListItem] {
    isEmpty ? fallback() : self
  }
}
