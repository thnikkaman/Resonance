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

  private enum Selection {
    case localArtist(String)
    case localAlbum(artistID: String, albumID: String)
    case localTrack(artistID: String, albumID: String, trackID: UUID)
    case remoteArtist(String)
    case remoteAlbum(artistID: String, albumID: String)
    case remoteTrack(artistID: String, albumID: String, trackID: UUID)
  }

  private weak var library: LibraryStore?
  private weak var remoteLibrary: RemoteLibraryStore?
  private weak var player: PlayerController?
  private weak var settings: AppSettings?
  private weak var interfaceController: CPInterfaceController?
  private var cancellables = Set<AnyCancellable>()
  private var searchGeneration = 0
  private var listRefreshers: [ObjectIdentifier: () -> Void] = [:]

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
    ResonanceDiagnostics.shared.recordDeferred("carplay.lifecycle.disconnected")
  }

  func templateDidAppear(_ aTemplate: CPTemplate, animated: Bool) {
    if let list = aTemplate as? CPListTemplate {
      listRefreshers[ObjectIdentifier(list)]?()
    }
  }

  func searchTemplate(
    _ searchTemplate: CPSearchTemplate,
    updatedSearchText searchText: String,
    completionHandler: @escaping ([CPListItem]) -> Void
  ) {
    searchGeneration &+= 1
    let generation = searchGeneration
    Task { @MainActor [weak self] in
      await Task.yield()
      guard let self else { completionHandler([]); return }
      let items = self.searchArtistItems(matching: searchText)
      guard generation == self.searchGeneration else { completionHandler([]); return }
      completionHandler(items)
    }
  }

  func searchTemplate(
    _ searchTemplate: CPSearchTemplate,
    selectedResult: CPListItem,
    completionHandler: @escaping () -> Void
  ) {
    handleSelection(selectedResult.userInfo as? Selection, completion: completionHandler)
  }

  private func makeRootTemplate() -> CPGridTemplate {
    let local = makeGridButton(title: "Local Library", symbol: "books.vertical") { [weak self] in
      self?.showArtists(from: .local)
    }
    let streaming = makeGridButton(title: "Streaming Library", symbol: "antenna.radiowaves.left.and.right") { [weak self] in
      self?.showArtists(from: .streaming)
    }
    let root = CPGridTemplate(title: "MeiKyo", gridButtons: [local, streaming])
    addNavigationButtons(to: root)
    return root
  }

  private func makeGridButton(title: String, symbol: String, action: @escaping () -> Void) -> CPGridButton {
    let button = CPGridButton(titleVariants: [title], image: themedImage(symbol)) { _ in action() }
    return button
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
      addNavigationButtons(to: template)
      register(template) { [weak self] in self?.localArtistItems() ?? [] }
      push(template)
    case .streaming:
      let title = "Streaming Library"
      let template = CPListTemplate(title: title, sections: [])
      addNavigationButtons(to: template)
      register(template) { [weak self] in self?.remoteArtistItems() ?? [] }
      push(template)
    }
  }

  private func localArtistItems() -> [CPListItem] {
    guard let library else { return [emptyItem("Library is not ready yet")] }
    let artists = library.grouping == .albumArtists ? library.albumArtists : library.artists
    guard !artists.isEmpty else { return [emptyItem("No artists in the cached library")] }
    return artists.prefix(400).map { artist in
      makeListItem(
        title: artist.name,
        detail: "\(artist.albums.count) albums",
        action: .localArtist(artist.id),
        artwork: artist.artworkData,
        icon: "music.mic"
      )
    }
  }

  private func remoteArtistItems() -> [CPListItem] {
    guard let remoteLibrary, let settings else { return [emptyItem("Streaming library is not ready yet")] }
    let artists = remoteLibrary.grouping == .albumArtists
      ? remoteLibrary.albumArtists(groupCompilationArtists: settings.groupCompilationArtists)
      : remoteLibrary.artists(groupCompilationArtists: settings.groupCompilationArtists)
    guard !artists.isEmpty else {
      return [emptyItem(remoteLibrary.isLoading ? "Loading cached streaming library" : "No streaming tracks are cached")]
    }
    return artists.prefix(400).map { artist in
      let item = makeListItem(
        title: artist.name,
        detail: "\(artist.albums.count) albums",
        action: .remoteArtist(artist.id),
        artwork: nil,
        icon: "music.mic"
      )
      return item
    }
  }

  private func showLocalAlbums(for artistID: String) {
    guard let artist = currentLocalArtists().first(where: { $0.id == artistID }) else {
      showMessage("This artist is no longer in the active library view")
      return
    }
    let template = CPListTemplate(title: artist.name, sections: [])
    addNavigationButtons(to: template)
    register(template) { [weak self] in
      guard let self, let current = self.currentLocalArtists().first(where: { $0.id == artistID }) else {
        return [self?.emptyItem("No albums are available") ?? CPListItem(text: "No albums are available", detailText: nil, image: nil)]
      }
      return self.localAlbumItems(current, albums: self.sortedAlbums(current.albums))
    }
    push(template)
  }

  private func localAlbumItems(_ artist: Artist, albums: [Album]) -> [CPListItem] {
    albums.prefix(400).map { album in
      makeListItem(
        title: album.title,
        detail: album.releaseYear > 0 ? "\(album.releaseYear) • \(album.tracks.count) tracks" : "\(album.tracks.count) tracks",
        action: .localAlbum(artistID: artist.id, albumID: album.id),
        artwork: album.artworkData,
        icon: "square.stack"
      )
    }.ifEmpty { [emptyItem("No albums are available")] }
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
    addNavigationButtons(to: template)
    register(template) { [weak self] in
      guard let self, let current = self.currentRemoteArtists().first(where: { $0.id == artistID }) else {
        return [self?.emptyItem("No albums are available") ?? CPListItem(text: "No albums are available", detailText: nil, image: nil)]
      }
      return self.remoteAlbumItems(current, albums: self.sortedAlbums(current.albums))
    }
    push(template)
  }

  private func remoteAlbumItems(_ artist: RemoteArtist, albums: [RemoteAlbum]) -> [CPListItem] {
    albums.prefix(400).map { album in
      let item = makeListItem(
        title: album.title,
        detail: album.releaseYear > 0 ? "\(album.releaseYear) • \(album.tracks.count) tracks" : "\(album.tracks.count) tracks",
        action: .remoteAlbum(artistID: artist.id, albumID: album.id),
        artwork: nil,
        icon: "square.stack"
      )
      return item
    }.ifEmpty { [emptyItem("No albums are available")] }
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

  private func searchArtistItems(matching text: String) -> [CPListItem] {
    let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return [] }
    var results: [CPListItem] = []
    for artist in currentLocalArtists() where artist.name.localizedCaseInsensitiveContains(query) {
      results.append(makeListItem(
        title: artist.name,
        detail: "Local Library • \(artist.albums.count) albums",
        action: .localArtist(artist.id),
        artwork: artist.artworkData,
        icon: "music.mic"
      ))
      if results.count >= 50 { return results }
    }
    for artist in currentRemoteArtists() where artist.name.localizedCaseInsensitiveContains(query) {
      let item = makeListItem(
        title: artist.name,
        detail: "Streaming Library • \(artist.albums.count) albums",
        action: .remoteArtist(artist.id),
        artwork: nil,
        icon: "music.mic"
      )
      results.append(item)
      if results.count >= 50 { break }
    }
    return results
  }

  private func makeListItem(title: String, detail: String?, action: Selection, artwork: Data?, icon: String) -> CPListItem {
    let item = CPListItem(text: title, detailText: detail, image: themedImage(icon))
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

  private func register(_ template: CPListTemplate, items: @escaping () -> [CPListItem]) {
    let key = ObjectIdentifier(template)
    listRefreshers[key] = { [weak template] in
      guard let template else { return }
      template.updateSections([CPListSection(items: items())])
    }
    listRefreshers[key]?()
  }

  private func push(_ template: CPTemplate) {
    interfaceController?.pushTemplate(template, animated: true) { succeeded, error in
      guard !succeeded || error != nil else { return }
      ResonanceDiagnostics.shared.recordDeferred(
        "carplay.navigation.pushFailed",
        details: ["template": String(describing: type(of: template)), "error": error.map { String(describing: type(of: $0)) } ?? "unknown"]
      )
    }
  }

  private func addNavigationButtons(to template: CPTemplate) {
    guard let provider = template as? any CPBarButtonProviding else { return }
    let search = CPBarButton(image: themedImage("magnifyingglass")) { [weak self] _ in self?.openSearch() }
    let nowPlaying = CPBarButton(image: themedImage("play.fill")) { [weak self] _ in self?.showNowPlaying() }
    provider.trailingNavigationBarButtons = [search, nowPlaying]
  }

  private func openSearch() {
    let search = CPSearchTemplate()
    search.delegate = self
    push(search)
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
