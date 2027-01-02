import SwiftUI
import UniformTypeIdentifiers
import GoogleCast

struct NowPlayingView: View {
  @EnvironmentObject private var player: PlayerController
  @EnvironmentObject private var library: LibraryStore
  @EnvironmentObject private var remote: RemoteLibraryStore
  @EnvironmentObject private var settings: AppSettings
  @EnvironmentObject private var lyricsStore: LyricsStore
  @EnvironmentObject private var headphoneBattery: HeadphoneBatteryMonitor
  @Environment(\.scenePhase) private var scenePhase
  @State private var frozenProgress: PlaybackProgress?
  let isCurrentPage: Bool
  @EnvironmentObject private var layeredNavigationState: ResonanceLayerNavigation
  @State private var showingQueue = false
  @State private var showingBookmarks = false
  @State private var showingPlaylistPicker = false
  @State private var showingProjectMFullscreen = false
  @State private var showingLyrics = false
  @State private var showingFullScreenLyrics = false
  @State private var showingLyricsFileImporter = false
  @State private var lyricsImportTrackID: UUID?
  @State private var showingVisualizerSafetyNotice = false
  @State private var visualizerSafetyConfirmed = false
  @AppStorage("resonance.projectmd.photosensitivityAcknowledged") private var photosensitivityAcknowledged = false
  let openLibrary: () -> Void
  let goBack: () -> Void
  let onHorizontalTabSwipeChanged: (CGFloat, CGFloat) -> Void
  let onHorizontalTabSwipeEnded: (CGFloat, CGFloat) -> Void

  init(
    isCurrentPage: Bool = true,
    openLibrary: @escaping () -> Void,
    goBack: (() -> Void)? = nil,
    onHorizontalTabSwipeChanged: @escaping (CGFloat, CGFloat) -> Void = { _, _ in },
    onHorizontalTabSwipeEnded: @escaping (CGFloat, CGFloat) -> Void = { _, _ in }
  ) {
    self.isCurrentPage = isCurrentPage
    self.openLibrary = openLibrary
    self.goBack = goBack ?? openLibrary
    self.onHorizontalTabSwipeChanged = onHorizontalTabSwipeChanged
    self.onHorizontalTabSwipeEnded = onHorizontalTabSwipeEnded
  }

  var body: some View {
    VStack(spacing: 0) {
      VStack(spacing: settings.focusAlbumArt ? 6 : 14) {
        ZStack {
          NowPlayingArtworkPager(
            lyricsDocument: lyricsStore.document,
            showingLyrics: $showingLyrics,
            onDismissLyrics: {
              withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                showingLyrics = false
              }
            },
            onMaximizeLyrics: {
              showingFullScreenLyrics = true
            },
            onTapArtwork: openVisualizer
          )
          .padding(.horizontal, settings.focusAlbumArt ? -16 : 0)
          .zIndex(showingLyrics ? 10 : 0)

        }

        NowPlayingTrackMetadata(
          onHorizontalTabSwipeChanged: onHorizontalTabSwipeChanged,
          onHorizontalTabSwipeEnded: onHorizontalTabSwipeEnded
        )
      }

      TrackScrubber()
        .frame(maxWidth: 320)

      Spacer(minLength: 10)

      NowPlayingTransportControls(showBattery: monitorsHeadphones)
        .anchorPreference(key: PlayerRowBounds.self, value: .bounds) { [.transport: $0] }

      Spacer(minLength: 10)

      NowPlayingSecondaryControls(
        showingBookmarks: $showingBookmarks,
        showingPlaylistPicker: $showingPlaylistPicker
      )
      .anchorPreference(key: PlayerRowBounds.self, value: .bounds) { [.secondary: $0] }

      Spacer(minLength: 10)

      NowPlayingVolumeControls()

      if player.sleepTimerOption != .off {
        Spacer(minLength: 10)
        Text("Sleep timer: \(player.sleepTimerLabel)")
          .font(.caption)
          .foregroundStyle(settings.textAccentColor.opacity(0.72))
      }

      Spacer(minLength: 10)

      NowPlayingLowerControls(
        openLibrary: openLibrary,
        openVisualizer: openVisualizer,
        showingLyrics: $showingLyrics,
        showingLyricsFileImporter: $showingLyricsFileImporter,
        lyricsImportTrackID: $lyricsImportTrackID
      )
    }
    // Leave all spacers identical. The speaker artwork follows the controls
    // without taking part in the stack's allocation of vertical space.
    .backgroundPreferenceValue(PlayerRowBounds.self) { rows in
      if monitorsHeadphones, let upper = rows[.transport], let lower = rows[.secondary] {
        GeometryReader { proxy in
          let transport = proxy[upper]
          let secondary = proxy[lower]
          SpeakerBatteryBackdrop(monitor: headphoneBattery, rowHeight: transport.height)
            .frame(width: proxy.size.width, height: max(0, secondary.minY - transport.maxY))
            .position(x: proxy.size.width / 2, y: (transport.maxY + secondary.minY) / 2)
        }
        .allowsHitTesting(false)
      }
    }
    // Offset pages stay mounted. Keep their last frame without observing
    // the live clock. Full-screen lyrics inherit the app's live feed.
    .environmentObject(updatesPlayerSurface ? player.progress : (frozenProgress ?? player.progress))
    .onChange(of: updatesPlayerSurface, initial: true) { _, visible in
      frozenProgress = visible ? nil : PlaybackProgress(elapsed: player.progress.elapsed)
    }
    .onChange(of: monitorsHeadphones, initial: true) { _, shouldMonitor in
      ResonanceDiagnostics.shared.recordDeferredAlways(
        "battery.monitor.visibility",
        details: [
          "visible": String(isCurrentPage),
          "active": String(scenePhase == .active),
          "allowed": String(shouldMonitor),
          "sheet": String(showingQueue || showingBookmarks || showingPlaylistPicker || showingLyricsFileImporter || showingVisualizerSafetyNotice),
          "fullScreen": String(showingProjectMFullscreen || showingFullScreenLyrics)
        ]
      )
      if shouldMonitor { headphoneBattery.start() } else { headphoneBattery.stop() }
    }
    .padding(.horizontal, 16)
    .padding(.top, settings.focusAlbumArt ? 6 : 16)
    .padding(.bottom, settings.focusAlbumArt ? 6 : 16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background {
      ResonanceThemeBackdrop()
    }
    .navigationTitle("Now Playing")
      .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        ResonanceToolbarTextButton(
          title: "Back",
          systemImage: "chevron.left",
          width: 76,
          action: goBack
        )
      }
      .resonanceHideSharedBackground()
      ToolbarItem(placement: .principal) {
        Button {
          openCurrentAlbum()
        } label: {
          ResonanceHierarchyNavigationLabel(title: "Album")
        }
        .accessibilityLabel("Album, move up")
      }
      ToolbarItem(placement: .topBarTrailing) {
        HStack(spacing: 4) {
          if player.currentTrack != nil {
            ResonanceToolbarIconButton(
              accessibilityLabel: library.playlists.isEmpty ? "Add a playlist" : "Add current track to playlist",
              systemImage: "text.badge.plus"
            ) {
              showingPlaylistPicker = true
            }
          }

          ResonanceToolbarTextButton(
            title: "Queue",
            systemImage: "list.bullet",
            width: 76
          ) {
            showingQueue = true
          }
        }
      }
      .resonanceHideSharedBackground()
    }
    .sheet(isPresented: $showingQueue) {
      PlaybackQueueView()
        .presentationDetents([.medium, .large])
    }
    .sheet(isPresented: $showingBookmarks) {
      PlaybackBookmarksView()
        .presentationDetents([.medium, .large])
    }
    .sheet(isPresented: $showingPlaylistPicker) {
      if let track = player.currentTrack {
        PlaylistPickerSheet(tracks: [track])
          .presentationDetents([.medium, .large])
      }
    }
    .sheet(isPresented: $showingVisualizerSafetyNotice) {
      VisualizerSafetyNotice(
        isConfirmed: $visualizerSafetyConfirmed,
        onContinue: {
          photosensitivityAcknowledged = true
          showingVisualizerSafetyNotice = false
          showingProjectMFullscreen = true
        }
      )
      .presentationDetents([.medium, .large])
      .interactiveDismissDisabled()
    }
    .modifier(
      NowPlayingLyricsImportModifier(
        isPresented: $showingLyricsFileImporter,
        importTrackID: $lyricsImportTrackID
      )
    )
    .fullScreenCover(isPresented: $showingFullScreenLyrics) {
      if let document = lyricsStore.document, document.hasReadableLyrics {
        NowPlayingLyricsBubble(
          document: document,
          onDismiss: {
            showingFullScreenLyrics = false
            showingLyrics = false
          },
          onMaximize: nil,
          onMinimize: {
            showingFullScreenLyrics = false
          },
          isFullScreen: true
        )
        .environmentObject(player)
        .environmentObject(player.progress)
      } else {
        Color.black.ignoresSafeArea()
      }
    }
    .fullScreenCover(isPresented: $showingProjectMFullscreen) {
      ProjectMFullscreenView()
    }
    .task(id: lyricsRequestKey) {
      lyricsStore.load(
        for: player.currentTrack,
        provider: settings.lyricsProviderConfiguration,
        searchLocalSiblingFile: player.isCurrentAudiobook
      )
    }
    .onChange(of: player.currentTrack?.id) { _, _ in
      showingLyrics = false
      showingFullScreenLyrics = false
      lyricsImportTrackID = nil
    }
    .onChange(of: player.playbackRestartID) { _, restartID in
      lyricsStore.reloadForPlayback(
        restartID: restartID,
        track: player.currentTrack,
        provider: settings.lyricsProviderConfiguration,
        searchLocalSiblingFile: player.isCurrentAudiobook
      )
    }
  }

  private var updatesPlayerSurface: Bool {
    isCurrentPage && scenePhase != .background
      && !showingProjectMFullscreen && !showingFullScreenLyrics
  }

  private var monitorsHeadphones: Bool {
    updatesPlayerSurface && scenePhase == .active
      && !showingQueue && !showingBookmarks && !showingPlaylistPicker
      && !showingLyricsFileImporter && !showingVisualizerSafetyNotice
  }

  private var lyricsRequestKey: String {
    let trackID = player.currentTrack?.id.uuidString ?? "none"
    let providerKey = settings.lyricsProviderConfiguration?.cacheKey ?? "none"
    return "\(trackID):\(providerKey):\(player.isCurrentAudiobook)"
  }

  private func openVisualizer() {
    guard player.currentTrack != nil else { return }
    if photosensitivityAcknowledged {
      showingProjectMFullscreen = true
    } else {
      visualizerSafetyConfirmed = false
      showingVisualizerSafetyNotice = true
    }
  }

  private func openCurrentAlbum() {
    guard let track = player.currentTrack else { return }

    if track.isRemote {
      let matching = remote.albums.filter { SongKey.normalized($0.title) == SongKey.normalized(track.album) }
      let owner = SongKey.normalized(track.albumArtist.isEmpty ? track.artist : track.albumArtist)
      let owners = matching.filter { SongKey.normalized($0.artist) == owner }
      let album = matching.first { $0.tracks.contains(where: { $0.id == track.id }) }
        ?? (owners.count == 1 ? owners.first : nil)

      guard let album else {
        ResonanceDiagnostics.shared.recordDeferred(
          "navigation.nowPlayingAlbum.missing",
          details: ["source": "streaming"]
        )
        return
      }

      layeredNavigationState.root = .streaming
      layeredNavigationState.localAlbum = nil
      layeredNavigationState.localArtist = nil
      layeredNavigationState.remoteAlbum = album
      layeredNavigationState.remoteArtist = remote.catalogAlbumArtists.first { artist in
        artist.albums.contains(where: { $0.id == album.id || $0.tracks.contains(where: { $0.id == track.id }) })
      }
    } else {
      guard let album = library.catalogAlbums().first(where: { album in
        album.tracks.contains(where: { $0.id == track.id })
      }) else {
        ResonanceDiagnostics.shared.recordDeferred(
          "navigation.nowPlayingAlbum.missing",
          details: ["source": "library"]
        )
        return
      }

      layeredNavigationState.root = .library
      layeredNavigationState.remoteAlbum = nil
      layeredNavigationState.remoteArtist = nil
      layeredNavigationState.localAlbum = album
      layeredNavigationState.localArtist = library.catalogArtists(useAlbumArtist: true).first { artist in
        artist.albums.contains(where: { $0.tracks.contains(where: { $0.id == track.id }) })
      }
    }

    if layeredNavigationState.playlistVisible {
      layeredNavigationState.localAllAlbumsArtistName = nil
      layeredNavigationState.localAllAlbumsTracks = nil
      layeredNavigationState.remoteAllAlbumsArtistName = nil
      layeredNavigationState.remoteAllAlbumsTracks = nil
      layeredNavigationState.browseStackID = UUID()
      layeredNavigationState.playlistVisible = false
    }
    layeredNavigationState.showAlbum()
  }
}

private struct VisualizerSafetyNotice: View {
  @Environment(\.dismiss) private var dismiss
  @Binding var isConfirmed: Bool
  let onContinue: () -> Void

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          Label("Photosensitivity and seizure warning", systemImage: "exclamationmark.triangle.fill")
            .font(.title3.weight(.bold))
            .foregroundStyle(.orange)

          Text("Some visualizations contain rapidly flashing lights, high-contrast patterns, pulsing images, or intense motion that may trigger seizures or other adverse reactions in people with photosensitive epilepsy or light sensitivity.")

          Text("If you have a history of photosensitive seizures, do not use the visualizer unless a qualified medical professional has advised that it is safe for you. Stop immediately if you experience discomfort, dizziness, altered vision, nausea, eye or face twitching, confusion, or loss of awareness. MeiKyo is not medical advice.")

          Button {
            isConfirmed.toggle()
          } label: {
            HStack(alignment: .top, spacing: 10) {
              Image(systemName: isConfirmed ? "checkmark.square.fill" : "square")
                .font(.title3)
                .foregroundStyle(isConfirmed ? Color.white : .secondary)
              Text("I have read and understand this warning, and I will stop using the visualizer if I experience symptoms.")
                .multilineTextAlignment(.leading)
            }
          }
          .buttonStyle(.plain)
          .accessibilityLabel("I have read and understand the photosensitivity warning")
          .accessibilityValue(isConfirmed ? "Checked" : "Unchecked")

          Button("Continue", action: onContinue)
            .buttonStyle(.borderedProminent)
            .foregroundStyle(MeiKyoMenuStyle.surface)
            .disabled(!isConfirmed)
            .frame(maxWidth: .infinity)
        }
        .padding(22)
      }
      .modifier(MeiKyoMenuStyle())
      .navigationTitle("Visualizer Safety")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
      }
    }
    .preferredColorScheme(.dark)
  }
}

private struct VolumeSlider: View {
  @Binding var value: Double
  let tint: Color

  private let thumbDiameter: CGFloat = 20
  private let trackHeight: CGFloat = 4

  var body: some View {
    GeometryReader { proxy in
      let width = max(proxy.size.width, thumbDiameter)
      let thumbRadius = thumbDiameter / 2
      let usableWidth = max(1, width - thumbDiameter)
      let clampedValue = min(1, max(0, value))
      let thumbCenterX = thumbRadius + usableWidth * clampedValue

      ZStack(alignment: .leading) {
        Capsule()
          .fill(.secondary.opacity(0.28))
          .frame(width: usableWidth, height: trackHeight)
          .offset(x: thumbRadius)

        Capsule()
          .fill(tint)
          .frame(width: max(0, usableWidth * clampedValue), height: trackHeight)
          .offset(x: thumbRadius)

        Circle()
          .fill(tint)
          .frame(width: thumbDiameter, height: thumbDiameter)
          .shadow(radius: 1)
          .offset(x: thumbCenterX - thumbRadius)
      }
      .frame(width: width, height: 32)
      .contentShape(Rectangle())
      .highPriorityGesture(
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
          .onChanged { gesture in
            let x = min(max(0, gesture.location.x - thumbRadius), usableWidth)
            value = min(1, max(0, x / usableWidth))
          }
      )
      .accessibilityElement()
      .accessibilityLabel("Volume")
      .accessibilityValue("\(Int((clampedValue * 100).rounded())) percent")
      .accessibilityAdjustableAction { direction in
        switch direction {
        case .increment: value = min(1, value + 0.05)
        case .decrement: value = max(0, value - 0.05)
        @unknown default: break
        }
      }
    }
    .frame(height: 32)
  }
}

private struct NowPlayingTrackMetadata: View {
  @State private var radio:RadioRequest?
  @EnvironmentObject private var player: PlayerController
  @EnvironmentObject private var settings: AppSettings
  let onHorizontalTabSwipeChanged: (CGFloat, CGFloat) -> Void
  let onHorizontalTabSwipeEnded: (CGFloat, CGFloat) -> Void

  private var secondaryColor: Color {
    settings.textAccentColor.opacity(0.72)
  }

  var body: some View {
    // This is the only tab-navigation hit-test region on Playing. Its clear
    // insets cover the metadata gap while leaving the artwork pager and seek
    // bar outside its bounds.
    VStack(spacing: 0) {
      Color.clear.frame(height: settings.focusAlbumArt ? 3 : 10)

      VStack(spacing: settings.focusAlbumArt ? 2 : 4) {
        Text(player.currentTrack?.title ?? "Nothing Playing")
          .font(.title2.bold())
          .lineLimit(1)
          .foregroundStyle(settings.textAccentColor)
          .contextMenu {
            if let track = player.currentTrack {
              if !player.isCurrentAudiobook && !RadioArtist.isBook(track.genre ?? "") {
                Button { radio = RadioRequest(seed:track.artist) } label: {
                  Label("Start Artist Radio",systemImage:"antenna.radiowaves.left.and.right")
                }
              }
              SmartRating(track:track)
            }
          }
          .modifier(RadioLaunch(request:$radio))
        Text(
          player.currentTrack.map { "\($0.artist) — \($0.album)" }
            ?? "Choose music from your library"
        )
        .foregroundStyle(secondaryColor)
        .lineLimit(1)
        Text(trackLengthText)
          .font(.caption.monospacedDigit())
          .foregroundStyle(secondaryColor)

        if player.currentTrack != nil {
          Label(
            player.preloadedTrackTitle.map { "Gapless ready: \($0)" }
              ?? player.playbackEngineStatus,
            systemImage: player.preloadedTrackTitle == nil ? "waveform" : "waveform.badge.plus"
          )
          .font(.caption2)
          .foregroundStyle(secondaryColor)
          .lineLimit(1)
        }
      }

      Color.clear.frame(height: settings.focusAlbumArt ? 3 : 10)
    }
    .contentShape(Rectangle())
    .highPriorityGesture(
      DragGesture(minimumDistance: 5, coordinateSpace: .global)
        .onChanged { value in
          onHorizontalTabSwipeChanged(value.translation.width, value.translation.height)
        }
        .onEnded { value in
          onHorizontalTabSwipeEnded(value.translation.width, value.translation.height)
        }
    )
  }

  private var trackLengthText: String {
    guard let track = player.currentTrack else { return "Length —" }
    let duration = player.duration > 0 ? player.duration : track.duration
    return "Length \(format(duration))"
  }
}

private struct NowPlayingLyricsImportModifier: ViewModifier {
  @EnvironmentObject private var player: PlayerController
  @EnvironmentObject private var lyricsStore: LyricsStore
  @Binding var isPresented: Bool
  @Binding var importTrackID: UUID?

  func body(content: Content) -> some View {
    content
      .fileImporter(
        isPresented: $isPresented,
        allowedContentTypes: [UTType(filenameExtension: "lrc") ?? .plainText],
        allowsMultipleSelection: false
      ) { result in
        defer { importTrackID = nil }
        guard case .success(let urls) = result,
              let url = urls.first,
              let track = player.currentTrack,
              track.id == importTrackID else { return }
        lyricsStore.importLRC(from: url, for: track)
      }
      .alert(
        "Couldn’t Import Lyrics",
        isPresented: Binding(
          get: { lyricsStore.importErrorMessage != nil },
          set: { isPresented in
            if !isPresented { lyricsStore.dismissImportError() }
          }
        )
      ) {
        Button("OK", role: .cancel) {
          lyricsStore.dismissImportError()
        }
      } message: {
        Text(lyricsStore.importErrorMessage ?? "The lyrics file could not be imported.")
      }
  }
}

private struct NowPlayingLowerControls: View {
  @State private var showingSleepTimer = false
  @EnvironmentObject private var player: PlayerController
  @EnvironmentObject private var settings: AppSettings
  let openLibrary: () -> Void
  let openVisualizer: () -> Void
  @Binding var showingLyrics: Bool
  @Binding var showingLyricsFileImporter: Bool
  @Binding var lyricsImportTrackID: UUID?

  private var secondaryColor: Color {
    settings.textAccentColor.opacity(0.72)
  }

  var body: some View {
      HStack(spacing: 0) {
        Button(action: openLibrary) {
          Image(systemName: "books.vertical")
        }
        .accessibilityLabel("Open library")
        .frame(maxWidth: .infinity)

        NowPlayingLyricsControl(
          showingLyrics: $showingLyrics,
          showingFileImporter: $showingLyricsFileImporter,
          importTrackID: $lyricsImportTrackID
        )
        .frame(maxWidth: .infinity)

        Button(action: openVisualizer) {
          Image("MilkDrop")
            .resizable()
            .scaledToFit()
            .frame(width: 24, height: 24)
        }
        .accessibilityLabel("Open MilkDrop visualizer")
        .disabled(player.currentTrack == nil)
        .frame(maxWidth: .infinity)

        Button {
          showingSleepTimer = true
        } label: {
          Image(systemName: player.sleepTimerOption == .off ? "moon.zzz" : "moon.zzz.fill")
            .foregroundStyle(player.sleepTimerOption == .off ? secondaryColor : settings.accentColor)
        }
        .meiKyoChoices(
          "Sleep Timer", presented: $showingSleepTimer,
          selection: Binding(get: { player.sleepTimerOption }, set: { player.setSleepTimer($0) }),
          options: SleepTimerOption.allCases.map { ($0.rawValue, $0) }
        )
        .accessibilityLabel("Sleep timer: \(player.sleepTimerLabel)")
        .frame(maxWidth: .infinity)

        Button(action: player.stop) {
          Image(systemName: "stop.fill")
        }
        .accessibilityLabel("Stop playback")
        .frame(maxWidth: .infinity)
      }
      .font(.title3)
      .foregroundStyle(secondaryColor)
      .tint(settings.accentColor)
      .frame(maxWidth: 420)
  }
}

private struct NowPlayingVolumeControls: View {
  @EnvironmentObject private var player: PlayerController
  @EnvironmentObject private var settings: AppSettings

  private var secondaryColor: Color {
    settings.textAccentColor.opacity(0.72)
  }

  var body: some View {
    HStack(spacing: settings.focusAlbumArt ? 4 : 8) {
      Image(systemName: "speaker.fill")
        .font(.caption)
        .foregroundStyle(secondaryColor)
      VolumeSlider(value: $player.volume, tint: settings.accentColor)
      Image(systemName: "speaker.wave.3.fill")
        .font(.caption)
        .foregroundStyle(secondaryColor)
    }
    .frame(maxWidth: 300)
    .tint(settings.accentColor)
  }
}

private struct NowPlayingSecondaryControls: View {
  @EnvironmentObject private var player: PlayerController
  @EnvironmentObject private var settings: AppSettings
  @Binding var showingBookmarks: Bool
  @Binding var showingPlaylistPicker: Bool

  private var secondaryColor: Color {
    settings.textAccentColor.opacity(0.72)
  }

  var body: some View {
    HStack(spacing: 0) {
      Button {
        showingBookmarks = true
      } label: {
        Image(systemName: player.currentTrackBookmarks.isEmpty ? "bookmark" : "bookmark.fill")
          .foregroundStyle(
            player.currentTrackBookmarks.isEmpty ? secondaryColor : settings.accentColor
          )
          .overlay(alignment: .topTrailing) {
            if !player.currentTrackBookmarks.isEmpty {
              Text("\(player.currentTrackBookmarks.count)")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(settings.contrastingAccentTextColor)
                .padding(3)
                .background(settings.accentColor, in: Circle())
                .offset(x: 8, y: -8)
            }
          }
      }
      .disabled(player.currentTrack == nil)
      .accessibilityLabel("Playback bookmarks")
      .frame(maxWidth: .infinity)

      Button(action: player.toggleShuffle) {
        Image(systemName: "shuffle")
          .foregroundStyle(player.shuffleEnabled ? settings.accentColor : secondaryColor)
      }
      .accessibilityLabel(player.shuffleEnabled ? Text("Turn shuffle off") : Text("Turn shuffle on"))
      .frame(maxWidth: .infinity)

      Button(action: player.cycleRepeatMode) {
        Image(systemName: player.repeatMode.systemImage)
          .foregroundStyle(player.repeatMode == .off ? secondaryColor : settings.accentColor)
          .overlay(alignment: .topTrailing) {
            if player.repeatMode == .all {
              Circle()
                .fill(settings.accentColor)
                .frame(width: 5, height: 5)
                .offset(x: 3, y: -3)
            }
          }
      }
      .accessibilityLabel(player.repeatMode.rawValue)
      .frame(maxWidth: .infinity)

      Button {
        showingPlaylistPicker = true
      } label: {
        Image(systemName: "music.note.list")
      }
      .disabled(player.currentTrack == nil)
      .accessibilityLabel("Add current track to playlist")
      .frame(maxWidth: .infinity)

      GoogleCastRoutePicker(tint: secondaryColor)
        .frame(width: 36, height: 36)
        .accessibilityLabel("Choose Google Cast output")
      .frame(maxWidth: .infinity)

      SongHeart(track:player.currentTrack)
        .id(player.currentTrack?.id)
        .frame(maxWidth:.infinity)
    }
    .font(settings.focusAlbumArt ? .body : .title3)
    .frame(maxWidth: 420)
    .padding(.horizontal, settings.focusAlbumArt ? 0 : 4)
  }
}

private struct NowPlayingTransportControls: View {
  @EnvironmentObject private var player: PlayerController
  @EnvironmentObject private var settings: AppSettings
  @EnvironmentObject private var batteryMonitor: HeadphoneBatteryMonitor
  let showBattery: Bool

  var body: some View {
    HStack(spacing: 0) {
      Button(action: player.previous) {
        Image(systemName: "backward.fill")
      }
      .accessibilityLabel("Previous track")
      .frame(maxWidth: .infinity)

      Button {
        player.skip(by: -15)
      } label: {
        Image(systemName: "gobackward.15")
      }
      .accessibilityLabel("Rewind 15 seconds")
      .frame(maxWidth: .infinity)

      Button(action: player.toggle) {
        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
          .font(.system(size: settings.focusAlbumArt ? 34 : 42))
      }
      .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))
      .frame(maxWidth: .infinity)

      Button {
        player.skip(by: 15)
      } label: {
        Image(systemName: "goforward.15")
      }
      .accessibilityLabel("Jump ahead 15 seconds")
      .frame(maxWidth: .infinity)

      Button(action: player.next) {
        Image(systemName: "forward.fill")
      }
      .accessibilityLabel("Next track")
      .frame(maxWidth: .infinity)
    }
    .foregroundStyle(settings.textAccentColor)
    .font(settings.focusAlbumArt ? .title3 : .title2)
    .frame(maxWidth: 420)
    .padding(.horizontal, settings.focusAlbumArt ? 0 : 4)
    .background {
      if showBattery {
        HeadphoneBatteryBackdrop(monitor: batteryMonitor)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
    }
  }
}

private struct NowPlayingLyricsControl: View {
  @EnvironmentObject private var player: PlayerController
  @EnvironmentObject private var lyricsStore: LyricsStore
  @Binding var showingLyrics: Bool
  @Binding var showingFileImporter: Bool
  @Binding var importTrackID: UUID?

  private var hasReadableLyrics: Bool {
    lyricsStore.document?.hasReadableLyrics == true
  }

  private var buttonColor: Color {
    hasReadableLyrics
      ? Color(red: 1.0, green: 0.72, blue: 0.16)
      : Color.gray.opacity(0.55)
  }

  var body: some View {
    Button {
      guard hasReadableLyrics else { return }
      withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
        showingLyrics.toggle()
      }
    } label: {
      Image(systemName: showingLyrics ? "text.quote.fill" : "text.quote")
        .foregroundStyle(buttonColor)
    }
    .disabled(player.currentTrack == nil)
    .accessibilityLabel(hasReadableLyrics ? Text("Show lyrics") : Text("Add or show lyrics"))
    .accessibilityHint(
      hasReadableLyrics
        ? "Tap to display lyrics. Touch and hold to choose an LRC file."
        : "Touch and hold to choose an LRC file for this track."
    )
    .highPriorityGesture(
      LongPressGesture(minimumDuration: 0.65)
        .onEnded { _ in
          guard let track = player.currentTrack else { return }
          withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            showingLyrics = false
          }
          importTrackID = track.id
          showingFileImporter = true
        }
    )
  }
}

private struct NowPlayingLyricsBubble: View {
  @EnvironmentObject private var player: PlayerController
  @EnvironmentObject private var playbackProgress: PlaybackProgress
  let document: LyricsDocument
  let onDismiss: () -> Void
  let onMaximize: (() -> Void)?
  let onMinimize: (() -> Void)?
  let isFullScreen: Bool

  private var activeLineID: Int? {
    guard document.hasSyncedLyrics else { return nil }
    // Some audiobook exporters emit a syntactically valid LRC whose timeline
    // covers only a tiny fraction of the audio. Treat that as untimed rather
    // than highlighting the final line as soon as playback passes the bogus
    // endpoint. A normal LRC covers the track and remains fully synchronized.
    if let lastStartTime = document.syncedLines.last?.startTime,
       player.duration > 30,
       lastStartTime < player.duration * 0.25 {
      return nil
    }
    var low = 0
    var high = document.syncedLines.count
    while low < high {
      let middle = (low + high) / 2
      if document.syncedLines[middle].startTime <= playbackProgress.elapsed {
        low = middle + 1
      } else {
        high = middle
      }
    }
    guard low > 0 else { return nil }
    return document.syncedLines[low - 1].id
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Label("Lyrics", systemImage: "text.quote.fill")
          .font(.headline.weight(.bold))
          .foregroundStyle(.white)

        Spacer(minLength: 0)

        if isFullScreen, let onMinimize {
          Button(action: onMinimize) {
            Image(systemName: "arrow.down.right.and.arrow.up.left")
              .font(.caption.weight(.bold))
              .foregroundStyle(.white)
              .frame(width: 28, height: 28)
              .background(Color.white.opacity(0.16), in: Circle())
          }
          .accessibilityLabel("Restore lyrics over album artwork")
        } else if let onMaximize {
          Button(action: onMaximize) {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
              .font(.caption.weight(.bold))
              .foregroundStyle(.white)
              .frame(width: 28, height: 28)
              .background(Color.white.opacity(0.16), in: Circle())
          }
          .accessibilityLabel("Maximize lyrics")
        }

        Button(action: onDismiss) {
          Image(systemName: "xmark")
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(Color.white.opacity(0.16), in: Circle())
        }
        .accessibilityLabel("Close lyrics")
      }

      if document.hasSyncedLyrics {
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
              // Breathing room lets the first and last lines reach the center
              // of the bubble just like lines in the middle of the document.
              Color.clear.frame(height: 86)
              ForEach(document.syncedLines) { line in
                NowPlayingSyncedLyricLine(
                  line: line,
                  isActive: line.id == activeLineID
                )
                  .id(line.id)
              }
              Color.clear.frame(height: 86)
            }
          }
          .scrollIndicators(.hidden)
          .onAppear {
            guard let activeLineID else { return }
            DispatchQueue.main.async {
              proxy.scrollTo(activeLineID, anchor: .center)
            }
          }
          .onChange(of: activeLineID) { _, lineID in
            guard let lineID else { return }
            withAnimation(.easeInOut(duration: 0.28)) {
              proxy.scrollTo(lineID, anchor: .center)
            }
          }
        }
      } else {
        ScrollView {
          Text(document.displayText)
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.9))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
      }
    }
    .padding(14)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background {
      if isFullScreen {
        Color.black.opacity(0.90)
          .ignoresSafeArea()
      } else {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
          .fill(Color.black.opacity(0.90))
      }
    }
    .overlay {
      if !isFullScreen {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
          .stroke(Color.white.opacity(0.24), lineWidth: 1)
      }
    }
    .shadow(
      color: isFullScreen ? .clear : .black.opacity(0.75),
      radius: isFullScreen ? 0 : 12,
      y: isFullScreen ? 0 : 5
    )
  }
}

private struct NowPlayingSyncedLyricLine: View {
  let line: SyncedLyricLine
  let isActive: Bool

  var body: some View {
    let lyricText = line.text.isEmpty ? " " : line.text
    Text(lyricText)
      .font(.subheadline.weight(isActive ? .bold : .regular))
      .foregroundStyle(
        isActive
          ? Color(red: 1.0, green: 0.72, blue: 0.16)
          : Color.white.opacity(0.86)
      )
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct NowPlayingArtworkPager: View {
  @EnvironmentObject private var gestureCoordinator: ResonanceGestureCoordinator
  @EnvironmentObject private var player: PlayerController
  @EnvironmentObject private var settings: AppSettings
  @State private var dragOffset: CGFloat = 0
  @State private var isCompletingTransition = false
  @State private var transitionToken = UUID()
  let lyricsDocument: LyricsDocument?
  @Binding var showingLyrics: Bool
  let onDismissLyrics: () -> Void
  let onMaximizeLyrics: () -> Void
  let onTapArtwork: () -> Void

  init(
    lyricsDocument: LyricsDocument?,
    showingLyrics: Binding<Bool>,
    onDismissLyrics: @escaping () -> Void,
    onMaximizeLyrics: @escaping () -> Void,
    onTapArtwork: @escaping () -> Void = {}
  ) {
    self.lyricsDocument = lyricsDocument
    self._showingLyrics = showingLyrics
    self.onDismissLyrics = onDismissLyrics
    self.onMaximizeLyrics = onMaximizeLyrics
    self.onTapArtwork = onTapArtwork
  }

  private var currentTrack: Track? {
    guard player.queue.indices.contains(player.currentQueueIndex) else { return player.currentTrack }
    return player.queue[player.currentQueueIndex]
  }

  private var previousTrack: Track? {
    let index = player.currentQueueIndex - 1
    if player.queue.indices.contains(index) { return player.queue[index] }
    if player.repeatMode == .all { return player.queue.last }
    return nil
  }

  private var nextTrack: Track? {
    let index = player.currentQueueIndex + 1
    if player.queue.indices.contains(index) { return player.queue[index] }
    if player.repeatMode == .all { return player.queue.first }
    return nil
  }

  var body: some View {
    GeometryReader { proxy in
      let pageWidth = max(1, proxy.size.width)
      let artworkHeight = settings.focusAlbumArt ? min(pageWidth, 520) : 260
      let panelWidth = min(max(pageWidth - 24, 1), 360)
      ZStack(alignment: .leading) {
        HStack(spacing: 0) {
          artworkPage(previousTrack, pageWidth: pageWidth, pageHeight: artworkHeight)
            .accessibilityHidden(true)
          artworkPage(currentTrack, pageWidth: pageWidth, pageHeight: artworkHeight, isCurrent: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(currentTrack?.album ?? "") artwork"))
            .accessibilityAction(named: Text("Previous track")) {
              if previousTrack != nil && !isCompletingTransition { player.previousTrack() }
            }
            .accessibilityAction(named: Text("Next track")) {
              if nextTrack != nil && !isCompletingTransition { player.next() }
            }
          artworkPage(nextTrack, pageWidth: pageWidth, pageHeight: artworkHeight)
            .accessibilityHidden(true)
        }
        .frame(width: pageWidth * 3, alignment: .leading)
        .offset(x: -pageWidth + dragOffset)
      }
      .frame(width: pageWidth, height: artworkHeight, alignment: .leading)
      .overlay(alignment: .center) {
        if showingLyrics, let lyricsDocument, lyricsDocument.hasReadableLyrics {
          NowPlayingLyricsBubble(
            document: lyricsDocument,
            onDismiss: onDismissLyrics,
            onMaximize: onMaximizeLyrics,
            onMinimize: nil,
            isFullScreen: false
          )
          .frame(width: panelWidth, height: 232)
          .transition(
            .asymmetric(
              insertion: .scale(scale: 0.82, anchor: .center).combined(with: .opacity),
              removal: .scale(scale: 0.96, anchor: .center).combined(with: .opacity)
            )
          )
          .zIndex(20)
        }
      }
      .contentShape(Rectangle())
      .clipped()
      .gesture(
        DragGesture(minimumDistance: 8, coordinateSpace: .local)
          .onChanged { value in
            guard !isCompletingTransition else { return }
            guard abs(value.translation.width) > abs(value.translation.height) + 4 else { return }
            guard gestureCoordinator.claimPlayerSwipe(.horizontal) else { return }
            let hasDestination = value.translation.width < 0 ? nextTrack != nil : previousTrack != nil
            dragOffset = hasDestination ? value.translation.width : value.translation.width * 0.18
          }
          .onEnded { value in
            defer { gestureCoordinator.releasePlayerSwipe(.horizontal) }
            guard !isCompletingTransition,
                  gestureCoordinator.activePlayerSwipeAxis == .horizontal else {
              withAnimation(.interactiveSpring(response: 0.24, dampingFraction: 0.9)) { dragOffset = 0 }
              return
            }
            let projected = value.predictedEndTranslation.width
            let threshold = pageWidth * 0.20
            let moveToNext = nextTrack != nil && min(value.translation.width, projected) < -threshold
            let moveToPrevious = previousTrack != nil && max(value.translation.width, projected) > threshold

            if moveToNext {
              completeTransition(toOffset: -pageWidth) { player.next() }
            } else if moveToPrevious {
              completeTransition(toOffset: pageWidth) { player.previousTrack() }
            } else {
              withAnimation(.interactiveSpring(response: 0.24, dampingFraction: 0.9)) {
                dragOffset = 0
              }
            }
          }
      )
      .accessibilityElement(children: .contain)


    }
    .frame(height: settings.focusAlbumArt ? min(UIScreen.main.bounds.width, 520) : 260)
  }

  @ViewBuilder
  private func artworkPage(_ track: Track?, pageWidth: CGFloat, pageHeight: CGFloat, isCurrent: Bool = false) -> some View {
    HStack {
      Spacer(minLength: 0)
      CachedPagerArtwork(
        source: isCurrent ? nil : track?.remoteArtworkSource,
        fallback: isCurrent ? nil : track?.localCoverQuery,
        data: track.flatMap { player.artworkData(for: $0) },
        embedded: track.map { player.artworkIsEmbedded(for: $0) } ?? true,
        size: settings.focusAlbumArt ? min(pageWidth, pageHeight) : 252
      )
      .onAppear { if isCurrent { player.retryMissingCover() } }
      .shadow(radius: 18, y: 8)
      .accessibilityLabel(track.map { "\($0.album) artwork" } ?? "No adjacent track")
      Spacer(minLength: 0)
    }
    .frame(width: pageWidth, height: pageHeight)
    .simultaneousGesture(
      TapGesture().onEnded {
        if isCurrent { onTapArtwork() }
      }
    )
  }

  private func completeTransition(toOffset: CGFloat, action: @escaping () -> Void) {
    isCompletingTransition = true
    let token = UUID()
    transitionToken = token
    withAnimation(
      .interactiveSpring(response: 0.25, dampingFraction: 0.92),
      completionCriteria: .logicallyComplete
    ) {
      dragOffset = toOffset
    } completion: {
      guard transitionToken == token else { return }
      action()
      var transaction = Transaction()
      transaction.disablesAnimations = true
      withTransaction(transaction) {
        dragOffset = 0
        isCompletingTransition = false
      }
    }
  }
}

struct CachedPagerArtwork: View {
  let source: RemoteArtworkSource?
  let fallback: StreamingArtworkTrackQuery?
  @State private var preview: (source: RemoteArtworkSource, data: Data)?
  let data: Data?
  let embedded: Bool
  let size: CGFloat

  var body: some View {
    let cover = data ?? (preview?.source == source ? preview?.data : nil)
    ArtworkView(data: cover, embedded: embedded || (source != nil && cover != nil), size: size,
                fallbackTrack: fallback, cacheOnly: true)
      .frame(width: size, height: size)
      .task(id: source) {
        guard let source, data == nil else { return }
        guard let bytes = await RemoteArtworkDataCache.shared.artwork(for: source),
              !Task.isCancelled else { return }
        preview = (source, bytes)
      }
  }
}

private struct TrackScrubber: View {
  @EnvironmentObject private var player: PlayerController
  @EnvironmentObject private var playbackProgress: PlaybackProgress
  @EnvironmentObject private var settings: AppSettings
  @State private var previewTime: Double?
  @State private var fingerX: CGFloat = 0

  private var effectiveDuration: Double {
    let controllerDuration = player.duration
    guard !controllerDuration.isFinite || controllerDuration <= 0 else {
      return controllerDuration
    }
    return max(0, player.currentTrack?.duration ?? 0)
  }

  private var displayedTime: Double {
    let raw = previewTime ?? playbackProgress.elapsed
    guard effectiveDuration.isFinite, effectiveDuration > 0 else { return max(0, raw) }
    return min(max(0, raw), effectiveDuration)
  }
  private var isScrubbing: Bool { previewTime != nil }

  var body: some View {
    VStack(spacing: 8) {
      GeometryReader { proxy in
        let width = max(proxy.size.width, 1)
        let duration = max(effectiveDuration, 1)
        let ratio = min(max(displayedTime / duration, 0), 1)
        let thumbX = width * ratio
        let bubbleWidth: CGFloat = 66
        let bubbleX = min(max(0, fingerX - bubbleWidth / 2), max(0, width - bubbleWidth))

        ZStack(alignment: .topLeading) {
          if isScrubbing {
            Text(formatScrubTime(displayedTime))
              .font(.caption2.monospacedDigit().weight(.semibold))
              .foregroundStyle(settings.contrastingAccentTextColor)
              .frame(width: bubbleWidth)
              .padding(.vertical, 5)
              .background(settings.accentColor, in: Capsule())
              .offset(x: bubbleX, y: 0)
          }

          Capsule()
            .fill(.secondary.opacity(0.28))
            .frame(height: 4)
            .offset(y: settings.focusAlbumArt ? 8 : 34)

          Capsule()
            .fill(settings.accentColor)
            .frame(width: max(4, thumbX), height: 4)
            .offset(y: settings.focusAlbumArt ? 8 : 34)

          Circle()
            .fill(settings.accentColor)
            .frame(width: isScrubbing ? 22 : 16, height: isScrubbing ? 22 : 16)
            .shadow(radius: isScrubbing ? 3 : 1)
            .offset(
              x: min(
                max(0, thumbX - (isScrubbing ? 11 : 8)),
                width - (isScrubbing ? 22 : 16)
              ),
              y: settings.focusAlbumArt
                ? (isScrubbing ? -1 : 2)
                : (isScrubbing ? 25 : 28)
            )
            .animation(.easeOut(duration: 0.12), value: isScrubbing)
        }
        .frame(width: width, height: 50)
        .contentShape(Rectangle())
        .highPriorityGesture(
          DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
              guard player.currentTrack != nil else { return }
              fingerX = min(max(0, value.location.x), width)
              let normalized = min(max(fingerX / max(1, width), 0), 1)
              previewTime = normalized * duration
            }
            .onEnded { _ in
              guard let previewTime else { return }
              player.seek(to: previewTime)
              self.previewTime = nil
            }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Track position")
        .accessibilityValue(formatScrubTime(displayedTime))
        .accessibilityAdjustableAction { direction in
          switch direction {
          case .increment: player.skip(by: 15)
          case .decrement: player.skip(by: -15)
          @unknown default: break
          }
        }
      }
      .frame(height: settings.focusAlbumArt ? 40 : 50)

      HStack {
        Text(format(displayedTime))
        Spacer()
        Text("−\(formatRemainingTime(effectiveDuration - displayedTime))")
      }
      .font(.caption.monospacedDigit())
      .foregroundStyle(.secondary)
      .padding(.horizontal, 2)
    }
    .opacity(player.currentTrack == nil ? 0.45 : 1)
  }

  private func formatScrubTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    return String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
  }

  private func formatRemainingTime(_ seconds: Double) -> String {
    guard seconds.isFinite else { return "—:—" }
    return formatScrubTime(max(0, seconds))
  }
}

private struct PlaybackBookmarksView: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var player: PlayerController

  private var currentAudiobookPositions: [AudiobookPlaybackBookmark] {
    guard let currentTrack = player.currentTrack, player.isCurrentAudiobook else { return [] }
    let albumKey = player.audiobookAlbumKey(for: currentTrack)
    return player.audiobookBookmarks.filter { $0.albumKey == albumKey }
  }

  private func audiobookTitle(_ albumKey: String) -> String {
    let parts = albumKey.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
    guard parts.count == 2 else { return albumKey }
    return "\(parts[1]) — \(parts[0])"
  }

  var body: some View {
    NavigationStack {
      List {
        Section(
          content: {
            Button {
              player.addBookmarkAtCurrentPosition()
            } label: {
              Label("Bookmark Current Position", systemImage: "bookmark.badge.plus")
            }
            .disabled(player.currentTrack == nil)
          },
          header: { EmptyView() },
          footer: {
            Text(
              "Bookmarks are saved for this track and remain available after restarting MeiKyo.")
          }
        )
        .listRowBackground(MeiKyoMenuStyle.row)

        if !currentAudiobookPositions.isEmpty {
          Section("Recent Audiobook Positions") {
            ForEach(currentAudiobookPositions) { bookmark in
              Button {
                player.playAudiobookBookmark(bookmark)
                dismiss()
              } label: {
                HStack {
                  Image(systemName: "book.closed.fill")
                  VStack(alignment: .leading, spacing: 2) {
                    Text(format(bookmark.time))
                      .font(.headline.monospacedDigit())
                    Text(audiobookTitle(bookmark.albumKey))
                      .font(.caption)
                      .lineLimit(1)
                      .foregroundStyle(.secondary)
                    if let track = player.queue.first(where: { $0.id == bookmark.trackID }) {
                      Text(track.title)
                        .font(.caption2)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                    }
                  }
                  Spacer()
                  Image(systemName: "arrow.right.circle")
                    .foregroundStyle(.secondary)
                }
              }
              .buttonStyle(.plain)
              .disabled(!player.queue.contains { $0.id == bookmark.trackID })
            }
          }
          .listRowBackground(MeiKyoMenuStyle.row)
        }

        Section("Saved Positions") {
          if player.currentTrackBookmarks.isEmpty {
            ContentUnavailableView(
              "No Bookmarks",
              systemImage: "bookmark",
              description: Text("Add a bookmark to return to an exact point in this track.")
            )
          } else {
            ForEach(player.currentTrackBookmarks) { bookmark in
              Button {
                player.seek(to: bookmark)
                dismiss()
              } label: {
                HStack {
                  Image(systemName: "bookmark.fill")
                  VStack(alignment: .leading, spacing: 2) {
                    Text(format(bookmark.time))
                      .font(.headline.monospacedDigit())
                    Text(bookmark.createdAt.formatted(date: .abbreviated, time: .shortened))
                      .font(.caption)
                      .foregroundStyle(.secondary)
                  }
                  Spacer()
                  Image(systemName: "arrow.right.circle")
                    .foregroundStyle(.secondary)
                }
              }
              .buttonStyle(.plain)
            }
            .onDelete(perform: player.removeBookmarks)
          }
        }
        .listRowBackground(MeiKyoMenuStyle.row)

      }
      .modifier(MeiKyoMenuStyle())
      .navigationTitle("Playback Bookmarks")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
    .preferredColorScheme(.dark)
  }
}

struct PlaybackQueueView: View {
  @State private var radio:RadioRequest?
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var player: PlayerController

  var body: some View {
    NavigationStack {
      List {
        if let seed = player.radioSeed {
          HStack {
            Button("Edit Radio") { radio = RadioRequest(seed:seed,edit:true,session:player.radioSession) }
            Spacer()
            Button("End Radio") { player.endRadio() }
          }.buttonStyle(.bordered).listRowBackground(MeiKyoMenuStyle.row)
        }
        if let current = player.currentTrack {
          Section("Now Playing") {
            queueRow(current, isCurrent: true)
          }
          .listRowBackground(MeiKyoMenuStyle.row)
        }

        Section("Up Next") {
          if player.upcomingTracks.isEmpty {
            ContentUnavailableView(
              "Queue Is Empty",
              systemImage: "text.line.last.and.arrowtriangle.forward",
              description: Text("Choose an album or song to create a new playback queue.")
            )
          } else {
            ForEach(Array(player.upcomingTracks.enumerated()),id:\.offset) { offset, track in
              Button {
                player.playUpcoming(offset)
              } label: {
                queueRow(track, isCurrent: false)
              }
              .buttonStyle(.plain)
            }
            .onDelete(perform: player.removeUpcoming)
            .onMove(perform: player.moveUpcoming)

            Button(role: .destructive) {
              player.clearUpcoming()
            } label: {
              Label("Clear Upcoming Tracks", systemImage: "trash")
            }
          }
        }
        .listRowBackground(MeiKyoMenuStyle.row)
      }
      .modifier(MeiKyoMenuStyle())
      .modifier(RadioLaunch(request:$radio))
      .navigationTitle(player.radioSeed.map(radioTitle) ?? String(localized:"Playback Queue"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          if !player.upcomingTracks.isEmpty {
            EditButton()
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
    .preferredColorScheme(.dark)
  }

  private func queueRow(_ track: Track, isCurrent: Bool) -> some View {
    HStack(spacing: 10) {
      CachedPagerArtwork(
        source: isCurrent ? nil : track.remoteArtworkSource,
        fallback: isCurrent ? nil : track.localCoverQuery,
        data: player.artworkData(for: track),
        embedded: player.artworkIsEmbedded(for: track),
        size: 44
      ).overlay { ServerRing(track:track,radius:10) }
      if isCurrent {
        PlayingTrackVisualizer(track: track)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(track.title)
          .font(.subheadline.weight(isCurrent ? .semibold : .regular))
          .lineLimit(1)
        Text("\(track.artist) — \(track.album)")
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Spacer()
      if isCurrent {
        Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "pause.fill")
          .foregroundStyle(.tint)
      }
    }
    .contentShape(Rectangle())
  }
}

struct MiniPlayerView: View {
  @EnvironmentObject private var settings: AppSettings
  @EnvironmentObject private var player: PlayerController
  let dock: MiniPlayerDock
  let openNowPlaying: () -> Void
  let onDock: (MiniPlayerDock) -> Void

  var body: some View {
    HStack(spacing: 10) {
      Button(action: openNowPlaying) {
        HStack(spacing: 10) {
          if let track = player.currentTrack {
            ArtworkView(
              data: player.artworkData(for: track),
              embedded: player.artworkIsEmbedded(for: track),
              size: 42
            )
            PlayingTrackVisualizer(track: track)
          }
          VStack(alignment: .leading, spacing: 2) {
            Text(player.currentTrack?.title ?? "")
              .font(.subheadline.weight(.semibold))
              .lineLimit(1)
            Text(player.currentTrack?.artist ?? "")
              .font(.caption)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
        }
      }
      .buttonStyle(.plain)

      Spacer(minLength: 10)

      HStack(spacing: 20) {
        Button {
          onDock(dock == .top ? .bottom : .top)
        } label: {
          Image(systemName: dock == .top ? "arrow.down" : "arrow.up")
            .frame(width: 30, height: 36)
        }
        .accessibilityLabel(dock == .top ? Text("Move mini player to bottom") : Text("Move mini player to top"))

        Button(action: player.previous) {
          Image(systemName: "backward.fill")
            .frame(width: 30, height: 36)
        }
        .accessibilityLabel("Previous track")

        Button(action: player.toggle) {
          Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
            .frame(width: 34, height: 36)
        }
        .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))

        Button(action: player.next) {
          Image(systemName: "forward.fill")
            .frame(width: 30, height: 36)
        }
        .accessibilityLabel("Next track")
      }
      .font(.title3)
      .buttonStyle(.plain)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background {
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .fill(.ultraThinMaterial)
        .overlay {
          RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(settings.themeSurfaceGradient.opacity(0.28))
        }
    }
    .overlay {
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .stroke(settings.textAccentColor, lineWidth: 1)
    }
    .shadow(radius: 5, y: 2)
  }
}

private enum PlayerRowBounds: PreferenceKey {
  enum Row { case transport, secondary }
  static var defaultValue: [Row: Anchor<CGRect>] { [:] }
  static func reduce(value: inout [Row: Anchor<CGRect>], nextValue: () -> [Row: Anchor<CGRect>]) {
    value.merge(nextValue(), uniquingKeysWith: { _, new in new })
  }
}

private struct SpeakerBatteryBackdrop: View {
  @ObservedObject var monitor: HeadphoneBatteryMonitor
  let rowHeight: CGFloat

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var phase
  var body: some View {
    if monitor.isSpeaker {
      if phase == .active && !reduceMotion && (monitor.speakerMeter?.charging == true || monitor.linkedSpeakerMeter?.charging == true) {
        TimelineView(.animation(minimumInterval: 0.05)) { context in
          meters(0.64 + 0.36 * cos(.pi * context.date.timeIntervalSinceReferenceDate))
        }
      } else { meters(1) }
    }
  }
  private func meters(_ opacity: Double) -> some View {
      GeometryReader { proxy in
        let singleHeight = 2.4 * min(0.56 * rowHeight, proxy.size.width / 6)
        let paired = monitor.linkedSpeakerMeter != nil
        let height = paired ? min(singleHeight, proxy.size.width / 6) : singleHeight
        HStack(spacing: 0) {
          meter(monitor.speakerMeter, name: paired ? nil : monitor.deviceName, height: height, pulse: opacity)
          if let linked = monitor.linkedSpeakerMeter {
            Color.clear.frame(width: proxy.size.width / 3)
            meter(linked, name: nil, height: height, pulse: opacity)
          }
        }
        .frame(width: proxy.size.width, height: proxy.size.height)
        .accessibilityElement(children: .contain)
      }
      .frame(maxWidth: 420)
      .allowsHitTesting(false)
  }

  private func meter(_ reading: HeadphoneBatteryMonitor.SpeakerMeter?, name: String?, height: CGFloat, pulse: Double) -> some View {
    let level = reading?.level
    let charging = reading?.charging == true
    let value = level.map { String(format: String(localized: "Speaker battery %lld%%"), Int64($0)) }
      ?? String(localized: "Speaker battery level unavailable")
    let prefix = name.map { $0 + " · " } ?? ""
    return BatterySilhouette(image: "BatterySpeaker", level: level, pulse: charging ? pulse : 1)
      .frame(width: height * 2, height: height)
      .opacity(0.3)
      .overlay {
        if charging { BatteryChargingBolt(size: min(18, height * 0.3)) }
      }
      .frame(maxWidth: .infinity)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: prefix + value + (charging ? ", " + String(localized: "Charging") : "")))
  }
}

private struct BatteryChargingBolt: View {
  let size: CGFloat

  var body: some View {
    Image(systemName: "bolt.fill")
      .font(.system(size: size, weight: .bold))
      .foregroundStyle(.yellow)
      .shadow(color: .black, radius: 1)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

private struct HeadphoneBatteryBackdrop: View {
  @ObservedObject var monitor: HeadphoneBatteryMonitor

  var body: some View {
    if monitor.deviceName != nil && !monitor.isSpeaker {
      let leftPresent = monitor.leftLevel.map { $0 > 0 } ?? true
      let rightPresent = monitor.rightLevel.map { $0 > 0 } ?? true
      if !monitor.isEarbudAccessory {
        BatterySilhouette(image: "BatteryHeadset", level: monitor.headphoneLevel)
          .frame(width: 592, height: 216)
          .opacity(0.3)
      } else if monitor.isEarbudAccessory {
        let caseImage = !leftPresent ? "BatteryCaseLeft"
          : (!rightPresent ? "BatteryCaseRight" : "BatteryCase")
        let storedMask = !leftPresent ? "BatteryCaseLeftStoredMask"
          : (!rightPresent ? "BatteryCaseRightStoredMask" : nil)
        HStack(spacing: 0) {
          if leftPresent {
            BatterySilhouette(image: "BatteryEarbudLeft", level: monitor.leftLevel)
              .frame(width: 128, height: 104)
              .opacity(0.3)
              .overlay(alignment: .top) {
                if monitor.leftCharging { BatteryChargingBolt(size: 15).padding(.top, 8) }
              }
          } else {
            Color.clear.frame(width: 128, height: 104)
          }

          BatterySilhouette(
            image: caseImage,
            level: monitor.caseLevel,
            storedMasks: storedMask.map { [$0] } ?? []
          )
          .frame(width: 148, height: 104)
          .opacity(0.3)
          .overlay(alignment: .bottom) {
            if monitor.caseCharging, monitor.caseLevel != nil {
              BatteryChargingBolt(size: 15).padding(.bottom, 8)
            }
          }

          if rightPresent {
            BatterySilhouette(image: "BatteryEarbudRight", level: monitor.rightLevel)
              .frame(width: 128, height: 104)
              .opacity(0.3)
              .overlay(alignment: .top) {
                if monitor.rightCharging { BatteryChargingBolt(size: 15).padding(.top, 8) }
              }
          } else {
            Color.clear.frame(width: 128, height: 104)
          }
        }
        .frame(maxWidth: 440)
        .frame(height: 108)
      }
    }
  }
}

private struct BatterySilhouette: View {
  // Cache the white grille mask once. The original bitmap draws the outlines.
  private static let speakerMask: UIImage? = {
    guard let image = UIImage(named: "BatterySpeaker")?.cgImage else { return nil }
    let width = image.width, height = image.height
    guard let context = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
          let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    for i in stride(from: 0, to: width * height * 4, by: 4) {
      let threshold = 220 * Int(bytes[i + 3])
      if Int(min(bytes[i], bytes[i + 1], bytes[i + 2])) * 255 <= threshold {
        bytes[i] = 0
        bytes[i + 1] = 0
        bytes[i + 2] = 0
        bytes[i + 3] = 0
      }
    }
    return context.makeImage().map { UIImage(cgImage: $0) }
  }()

  let image: String
  let level: Int?
  var pulse = 1.0
  var storedMasks: [String] = []

  var body: some View {
    GeometryReader { geometry in
      ZStack(alignment: .bottom) {
        Image(image)
          .resizable()
          .scaledToFit()

        if let level {
          let fraction = image == "BatterySpeaker" ? SpeakerBatteryPolicy.fill(level) : Double(level) / 100
          let fillHeight = geometry.size.height * CGFloat(fraction)
          Rectangle()
            .fill(Color(red: 0, green: 1, blue: 0))
            .opacity(pulse)
            // Keep the battery mask in the icon's full coordinate space,
            // then crop it from the bottom. Masking a short rectangle directly
            // scales the source art into that short area (the nested-case bug).
            .frame(width: geometry.size.width, height: geometry.size.height)
            .mask {
              if image == "BatterySpeaker", let mask = Self.speakerMask {
                Image(uiImage: mask).resizable().scaledToFit()
              } else {
                Image(image)
                  .resizable()
                  .scaledToFit()
                  .frame(width: geometry.size.width, height: geometry.size.height)
                  .luminanceToAlpha()
              }
            }
            .mask(alignment: .bottom) {
              Rectangle()
                .frame(width: geometry.size.width, height: fillHeight)
            }
        }

        // Project Watch draws the stored-bud bitmap directly over the battery
        // fill. Keep its white pixels and alpha independent of the case level.
        ForEach(storedMasks, id: \.self) { maskName in
          Image(maskName)
            .resizable()
            .scaledToFit()
        }

      }
      .frame(width: geometry.size.width, height: geometry.size.height)
    }
  }
}


private struct GoogleCastRoutePicker: UIViewRepresentable {
  let tint: Color

  func makeUIView(context: Context) -> GCKUICastButton {
    let button = GCKUICastButton(frame: CGRect(x: 0, y: 0, width: 36, height: 36))
    button.tintColor = UIColor(tint)
    return button
  }

  func updateUIView(_ button: GCKUICastButton, context: Context) {
    button.tintColor = UIColor(tint)
  }
}
