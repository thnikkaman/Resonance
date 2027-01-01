import SwiftUI
import BackgroundTasks
import UIKit

@main
struct ResonanceApp: App {
    @UIApplicationDelegateAdaptor(ResonanceAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var library: LibraryStore
    @StateObject private var player: PlayerController
    @StateObject private var settings: AppSettings
    @StateObject private var remoteLibrary: RemoteLibraryStore
    @StateObject private var remoteDownloads: RemoteDownloadManager
    @StateObject private var errorLog = AppErrorLog()
    @StateObject private var lyricsStore = LyricsStore()
    @StateObject private var accessoryBatteries = AccessoryBatteryStore()
    @StateObject private var headphoneBattery = HeadphoneBatteryMonitor()

    init() {
        let library = LibraryStore()
        _library = StateObject(wrappedValue: library)
        let player = PlayerController()
        _player = StateObject(wrappedValue: player)
        let settings = AppSettings()
        _settings = StateObject(wrappedValue: settings)
        let remoteLibrary = RemoteLibraryStore()
        _remoteLibrary = StateObject(wrappedValue: remoteLibrary)
        let downloads = RemoteDownloadManager()
        downloads.originalURL = { [weak remoteLibrary, weak settings] track in
            guard let settings else { return nil }
            return try? remoteLibrary?.originalURL(for: track, using: settings)
        }
        downloads.offline.configure(library,remoteLibrary,player,settings)
        player.offlineURL = { [weak downloads] in downloads?.offline.localURL($0) }
        _remoteDownloads = StateObject(wrappedValue: downloads)
        player.localAlbumOverride = { [weak library] track in library?.albumCover(track) }
        player.fetchLocalGain = { [weak library] url in
            guard let library else { return ReplayGainTags() }
            return await library.playbackGain(at: url)
        }
        player.fetchRemoteGain = { [weak remoteLibrary, weak settings] track in
            guard let settings else { return nil }
            return await remoteLibrary?.replayGain(for: track, using: settings)
        }
        player.replayGainMode = settings.replayGainMode
        ResonanceAppIntentRuntime.shared.configure(
            library: library, player: player, remoteLibrary: remoteLibrary
        )
        CarPlayCoordinator.shared.configure(
            library: library, remoteLibrary: remoteLibrary, player: player, settings: settings
        )
        UIScrollView.appearance().bounces = false
        UIScrollView.appearance().alwaysBounceVertical = false
        ResonanceDiagnostics.shared.record("app.init")
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .modifier(RatingPresentation())
                .overlay(alignment:.top) { SmartRatingNotice(store:player.smartLists) }
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(player.equalizer)
                .environmentObject(player.smartLists)
                .environmentObject(player.progress)
                .onReceive(NotificationCenter.default.publisher(for: .albumArtworkCached)) { event in
                    if let title = event.object as? String { player.refreshMissingAlbumCover(title) }
                }
                .environmentObject(settings)
                .environmentObject(remoteLibrary)
                .modifier(OfflineConfirmation(store:remoteDownloads.offline))
                .environmentObject(remoteDownloads.offline)
                .environmentObject(remoteDownloads)
                .onChange(of:[settings.streamBackend.rawValue,settings.streamHost,settings.streamPort,
                              settings.streamManifestPath,settings.streamUsername]) { _,_ in
                    remoteDownloads.offline.accountChanged()
                }
                .onChange(of:settings.continuousRadio) { _,_ in player.scheduleRadio() }
                .environmentObject(errorLog)
                .environmentObject(lyricsStore)
                .environmentObject(accessoryBatteries)
                .environmentObject(headphoneBattery)
                .tint(settings.accentColor)
                .preferredColorScheme(settings.colorScheme)
                .onChange(of: settings.replayGainMode) { _, mode in player.replayGainMode = mode }
                .onReceive(library.$taggedAudiobookAlbumKeys) { player.updateTaggedAudiobookAlbums($0) }
                .onReceive(remoteLibrary.$taggedAudiobookAlbumKeys) { player.updateRemoteTaggedAudiobookAlbums($0) }
                .onReceive(player.$audiobookSelection) {
                    library.updateAudiobookSelection($0)
                    remoteLibrary.updateAudiobookSelection($0)
                }
                .onAppear {
                    ResonanceAppIntentRuntime.shared.configure(
                        library: library,
                        player: player,
                        remoteLibrary: remoteLibrary
                    )
                }
                .task(id: "\(String(describing: scenePhase))-\(settings.privacyPolicyAcknowledged)") {
                    guard settings.privacyPolicyAcknowledged else { return }
                    ResonanceDiagnostics.shared.record(
                      "scene.phase.task",
                      details: ["phase": String(describing: scenePhase)]
                    )
                    if scenePhase != .active {
                        player.prepareForSceneExit()
                        return
                    }
                    player.prepareForSceneActive()
                    ResonanceDiagnostics.shared.record("scene.active.refresh.begin")
                    async let localActivation: Void = library.refreshForActiveState()
                    async let remotePreparation: Void = {
                        await remoteLibrary.activateCachedCatalogAndCheckForChanges(using: settings)
                        await remoteLibrary.prewarmBrowseCache(
                            groupCompilationArtists: settings.groupCompilationArtists,
                            grouping: remoteLibrary.grouping
                        )
                    }()
                    await localActivation
                    await remotePreparation
                    remoteDownloads.offline.active()
                    remoteDownloads.resumePersistedDownloads(from: remoteLibrary.tracks, into: library)
                    ResonanceDiagnostics.shared.record("scene.active.refresh.end")
                }
        }
        .backgroundTask(.appRefresh(OfflineStore.refreshID)) { [offline = remoteDownloads.offline] in
            await offline.background()
        }
    }
}

@MainActor
final class ResonanceAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        GoogleCastPlaybackService.initializeSDK()
        GoogleCastPlaybackService.shared.configure()
        ResonanceDiagnostics.shared.recordDeferred("cast.sdk.initialized")
        return true
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        ResonanceOrientationCoordinator.shared.supportedOrientations
    }

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        if identifier == OfflineTransfer.identifier {
            OfflineTransfer.shared.reconnect(completionHandler)
            return
        }
        guard identifier == RemoteBackgroundDownloadSession.sessionIdentifier else { return }
        RemoteBackgroundDownloadSession.shared.setBackgroundEventsCompletionHandler(completionHandler)
    }
}
