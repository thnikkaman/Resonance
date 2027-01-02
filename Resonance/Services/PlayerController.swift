@preconcurrency import AVFoundation
import Foundation
import MediaPlayer
import UIKit

enum RepeatMode: String, CaseIterable, Identifiable {
  case off = "Off"
  case all = "Repeat All"
  case one = "Repeat One"

  var id: String { rawValue }
  var systemImage: String {
    switch self {
    case .off, .all: return "repeat"
    case .one: return "repeat.1"
    }
  }
}

enum SleepTimerOption: String, CaseIterable, Identifiable {
  case off = "Off"
  case fifteenMinutes = "15 Minutes"
  case thirtyMinutes = "30 Minutes"
  case fortyFiveMinutes = "45 Minutes"
  case sixtyMinutes = "60 Minutes"
  case endOfTrack = "End of Track"

  var id: String { rawValue }
  var interval: TimeInterval? {
    switch self {
    case .off, .endOfTrack: return nil
    case .fifteenMinutes: return 15 * 60
    case .thirtyMinutes: return 30 * 60
    case .fortyFiveMinutes: return 45 * 60
    case .sixtyMinutes: return 60 * 60
    }
  }
}

struct PlaybackBookmark: Identifiable, Codable, Hashable, Sendable {
  let id: UUID
  let trackID: UUID
  let time: TimeInterval
  let createdAt: Date

  init(id: UUID = UUID(), trackID: UUID, time: TimeInterval, createdAt: Date = Date()) {
    self.id = id
    self.trackID = trackID
    self.time = time
    self.createdAt = createdAt
  }
}

struct AudiobookPlaybackBookmark: Identifiable, Codable, Hashable, Sendable {
  let id: UUID
  let albumKey: String
  let trackID: UUID
  let time: TimeInterval
  let createdAt: Date

  init(
    id: UUID = UUID(),
    albumKey: String,
    trackID: UUID,
    time: TimeInterval,
    createdAt: Date = Date()
  ) {
    self.id = id
    self.albumKey = albumKey
    self.trackID = trackID
    self.time = time
    self.createdAt = createdAt
  }
}

/// High-frequency playback progress is kept separate from the controller's
/// normal state so catalog and settings views do not invalidate on every timer
/// tick. Only progress-aware views should observe this object.
@MainActor
final class PlaybackProgress: ObservableObject {
  @Published private(set) var elapsed = 0.0

  init(elapsed: Double = 0) {
    self.elapsed = elapsed
  }

  fileprivate func update(elapsed: Double) {
    self.elapsed = elapsed
  }
}

private struct PreparedNowPlayingArtwork: Sendable {
  let imageData: Data
  let boundsSize: CGSize
}

@MainActor
final class PlayerController: NSObject, ObservableObject {
  let progress = PlaybackProgress()
  /// Monotonic playback-start identity used by Now Playing to re-read local
  /// lyric files after a resume or backend restart.
  @Published private(set) var playbackRestartID = 0
  let equalizer = PlaybackEqualizer()
  private let castService = GoogleCastPlaybackService.shared
  private var isCastingPlayback = false
  @Published private(set) var currentTrack: Track? {
    didSet {
      refreshReplayGain()
      if oldValue?.id != currentTrack?.id || oldValue?.remoteArtworkSource != currentTrack?.remoteArtworkSource {
        resolveCurrentCover()
      }
    }
  }
  var localAlbumOverride: (@MainActor (Track) -> Data?)?
  @Published private var localCover: (id: UUID, data: Data)?
  private var currentCoverTask: Task<Void, Never>?
  @Published private var currentCover: (source: RemoteArtworkSource, data: Data)?
  @Published private(set) var nowPlayingPresentationRequest = 0
  @Published private(set) var isPlaying = false
  private(set) var elapsed = 0.0 {
    didSet { progress.update(elapsed: elapsed) }
  }
  @Published private(set) var duration = 0.0
  // Meter values are used for diagnostics and audio-state decisions. Keeping
  // them off PlayerController.objectWillChange prevents every visible track
  // row from rebuilding at the 120 ms playback cadence.
  private(set) var meterLevel = 0.0
  @Published private(set) var queue: [Track] = [] {
    didSet { artworkSourceRevision &+= 1 }
  }
  @Published private(set) var currentQueueIndex = 0 {
    didSet { if radioSeed != nil && oldValue != currentQueueIndex { scheduleRadio() } }
  }
  @Published private(set) var radioSeed: String?
  private(set) var radioSession = UUID()
  private var rotation = RadioPlan(tracks:[],pool:[])
  private var generated = [Bool]()
  private var radioWork: Task<Void,Never>?
  private var radioToken = UUID()

  var radioTransitioning:Bool { overlapIndex != nil && !overlapPromoted }

  func endRadio() {
    guard radioSeed != nil else { return }
    radioWork?.cancel()
    radioWork = nil
    radioToken = UUID()
    radioSession = UUID()
    radioSeed = nil
    rotation = RadioPlan(tracks:[],pool:[])
    generated = []
    sourceQueue = queue
  }

  func startRadio(_ seed:String, plan:RadioPlan, at track:Track, shuffle:Bool = false) {
    guard !plan.tracks.isEmpty else { return }
    shuffleEnabled = shuffle
    play(track,in:plan.tracks)
    radioSession = UUID()
    radioSeed = seed
    rotation = plan
    generated = Array(repeating:true,count:queue.count)
    scheduleRadio()
  }

  func updateRadio(_ plan:RadioPlan, session:UUID) -> Bool {
    guard session == radioSession, radioSeed != nil, queue.indices.contains(currentQueueIndex),
          generated.count == queue.count, overlapIndex == nil || overlapPromoted else { return false }
    let cut = currentQueueIndex + 1
    let manual = queue.indices.dropFirst(cut).filter { !generated[$0] }.map { queue[$0] }
    let blocked = Set(manual.map(\.id) + [queue[currentQueueIndex].id])
    let fresh = plan.tracks.filter { !blocked.contains($0.id) }
    let next = Array(queue.prefix(cut)) + manual + fresh
    generated = Array(generated.prefix(cut)) + Array(repeating:false,count:manual.count)
      + Array(repeating:true,count:fresh.count)
    rotation = plan
    radioSession = UUID()
    queue = next
    sourceQueue = queue
    // Do not call refreshPreloadedTrackAfterQueueChange, which reloads the playing file.
    if activeBackend == .remote { refreshRemotePreloadAfterQueueChange() }
    if activeBackend == .gapless && next.dropFirst(cut).first?.id != preloadedTrackID {
      stagedIndex = nil
      preloadedTrackID = nil
      preloadedTrackTitle = nil
      if let t = next.dropFirst(cut).first, canFade(to:t),
         let url = playbackURL(for:t), url.isFileURL { _ = stageFade(t,url:url,index:cut) }
    }
    updateNowPlaying()
    scheduleRadio(excluding:blocked)
    return true
  }

  private var continuesRadio: Bool {
    UserDefaults.standard.object(forKey:"radio_continuous") as? Bool ?? true
  }

  func scheduleRadio(excluding blocked:Set<UUID> = []) {
    guard radioSeed != nil else { return }
    radioWork?.cancel()
    let token = UUID()
    radioToken = token
    let previous = radioWork
    radioWork = Task { [weak self] in
      await previous?.value
      guard let self, !Task.isCancelled, token == radioToken, generated.count == queue.count else { return }
      if currentQueueIndex > 80 && overlapIndex == nil {
        let n = currentQueueIndex - 80
        queue.removeFirst(n)
        generated.removeFirst(n)
        sourceQueue = queue
        stagedIndex = stagedIndex.map { $0 - n }
        currentQueueIndex = 80
        return
      }
      guard continuesRadio, queue.count - currentQueueIndex <= 6 else { return }
      let recent = Array(queue.suffix(80)), pool = rotation
      let worker = Task.detached(priority:.utility) {
        var copy = pool
        let additions = try copy.refill(recent,excluding:blocked)
        return (copy,additions)
      }
      let output = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
      guard !Task.isCancelled, token == radioToken, continuesRadio, queue.count - currentQueueIndex <= 6,
            let (copy, additions) = output, !additions.isEmpty else { return }
      rotation = copy
      generated.append(contentsOf:Array(repeating:true,count:additions.count))
      queue.append(contentsOf:additions)
      sourceQueue = queue
      updateNowPlaying()
    }
  }

  func playUpcoming(_ offset:Int) {
    let index = currentQueueIndex + offset + 1
    guard queue.indices.contains(index) else { return }
    _ = loadAndPlay(queue[index],at:index)
  }
  @Published var shuffleEnabled = false
  @Published var repeatMode: RepeatMode = .off
  var fetchLocalGain: (@MainActor (URL) async -> ReplayGainTags)?

  func reloadAnalyzedGain() {
    guard replayGainMode != .off else { return }
    followingGain = nil
    prepareFollowingGain()
    if let track = currentTrack, playbackURL(for: track)?.isFileURL == true {
      resolvedGain = nil
      refreshReplayGain()
    }
  }

  var fetchRemoteGain: (@MainActor (Track) async -> ReplayGainTags?)?
  var replayGainMode: ReplayGainMode = .off {
    didSet {
      guard oldValue != replayGainMode else { return }
      refreshReplayGain()
      prepareFollowingGain()
    }
  }
  private var gainLookup: Task<Void, Never>?
  private typealias GainResult = (id: UUID, url: URL?, tags: ReplayGainTags)
  private var resolvedGain: GainResult?
  private var followingGain: GainResult?
  private var followingGainTask: Task<Void, Never>?

  // Match the engine's single preloaded item. Never walk the queue or open a stream here.
  private func prepareFollowingGain() {
    followingGainTask?.cancel()
    followingGainTask = nil
    guard replayGainMode != .off, let id = preloadedTrackID,
          let next = preloadQueueIndex(after: currentQueueIndex), queue.indices.contains(next),
          queue[next].id == id, id != currentTrack?.id, queue[next].replayGain == nil,
          let url = playbackURL(for: queue[next]), url.isFileURL else {
      followingGain = nil
      return
    }
    if followingGain?.id == id && followingGain?.url == url { return }
    followingGain = nil
    let local = fetchLocalGain
    followingGainTask = Task { [weak self] in
      let tags: ReplayGainTags
      if let local { tags = await local(url) }
      else { tags = await MetadataReader().replayGain(at: url) }
      guard !Task.isCancelled, self?.preloadedTrackID == id else { return }
      self?.followingGain = (id, url, tags)
    }
  }
  private var replayDecibels: Float = 0

  private func refreshReplayGain() {
    gainLookup?.cancel()
    gainLookup = nil
    guard let track = currentTrack, replayGainMode != .off, activeBackend != .none else {
      if replayDecibels != 0 { applyReplayGain(0) }
      if currentTrack == nil { resolvedGain = nil }
      return
    }
    if let tags = track.replayGain {
      applyReplayGain(tags.decibels(for: replayGainMode))
      return
    }
    let url = playbackURL(for: track)
    if let ready = followingGain, ready.id == track.id, ready.url == url {
      resolvedGain = ready
      followingGain = nil
    }
    if let cached = resolvedGain, cached.id == track.id, cached.url == url {
      applyReplayGain(cached.tags.decibels(for: replayGainMode))
      return
    }
    applyReplayGain(0)
    let local = fetchLocalGain
    let fetch = fetchRemoteGain
    gainLookup = Task { [weak self] in
      let tags: ReplayGainTags?
      if let url, url.isFileURL {
        if let local { tags = await local(url) }
        else { tags = await MetadataReader().replayGain(at: url) }
      } else {
        tags = await fetch?(track)
      }
      guard !Task.isCancelled, let self, self.currentTrack?.id == track.id,
            self.replayGainMode != .off, let tags else { return }
      self.resolvedGain = (track.id, url, tags)
      self.applyReplayGain(tags.decibels(for: self.replayGainMode))
    }
  }

  private func applyReplayGain(_ db: Float) {
    replayDecibels = db
    if activeBackend == .gapless { gaplessEngine.setReplayGain(db) }
    updatePlaybackVolume()
    ResonanceDiagnostics.shared.recordDeferred("playback.replayGain", details: [
      "mode": replayGainMode.rawValue, "db": String(db), "backend": String(describing: activeBackend)
    ])
  }

  private func updatePlaybackVolume() {
    let clamped = Float(min(max(volume, 0), 1))
    let adjusted = replayDecibels == 0 ? clamped : min(1, clamped * pow(10, replayDecibels / 20))
    switch activeBackend {
    case .gapless: gaplessEngine.volume = clamped
    case .legacy: audioPlayer?.volume = adjusted
    case .remote:
      if let item = activeRemotePlayer?.currentItem, let tap = remoteEqualizerTaps[ObjectIdentifier(item)], tap.prepared {
        tap.setReplayGain(replayDecibels)
        activeRemotePlayer?.volume = clamped
      } else {
        activeRemotePlayer?.volume = adjusted
      }
    case .none: break
    }
  }

  @Published var volume = 1.0 {
    didSet {
      updatePlaybackVolume()
      if isCastingPlayback { castService.setVolume(volume) }
    }
  }
  @Published private(set) var sleepTimerOption: SleepTimerOption = .off
  @Published private(set) var sleepTimerRemaining: TimeInterval = 0
  @Published private(set) var bookmarks: [PlaybackBookmark] = []
  @Published private(set) var audiobookSelection = AudiobookAlbumSelection()
  @Published private(set) var audiobookBookmarks: [AudiobookPlaybackBookmark] = []
  @Published private(set) var playbackRate = 1.0
  @Published private(set) var playbackEngineStatus = "Ready"
  private var audiobookSceneExitBookmarkSaved = false
  @Published private(set) var preloadedTrackTitle: String?
  @Published private(set) var preloadDetail = "No track preloaded"
  @Published private(set) var audioFormatStatus = "Stereo output ready"
  @Published private(set) var downmixRoutingStatus = "Automatic stereo routing"
  @Published private(set) var networkBufferStatus = "No remote stream active"
  @Published private(set) var playbackStartupDiagnostic =
    UserDefaults.standard.string(forKey: "resonance.lastPlaybackStartupStage") ?? "No playback attempt recorded"
  @Published private(set) var playbackRuntimeDiagnostic =
    UserDefaults.standard.string(forKey: "resonance.lastPlaybackRuntimeStage") ?? "No playback runtime stage recorded"

  let smartLists = SmartPlaylistStore()
  var onTrackStarted: (@MainActor (Track) -> Void)?
  var onRuntimeError: (@MainActor (_ source: String, _ message: String) -> Void)?

  private enum ActiveBackend { case none, gapless, legacy, remote }

  private var sourceQueue: [Track] = [] {
    didSet { artworkSourceRevision &+= 1 }
  }
  private var artworkSourceRevision = 0
  private var indexedArtworkSourceRevision = -1
  private var artworkSourcesByAlbum: [String: Track] = [:]
  private var activeBackend: ActiveBackend = .none
  private var audioPlayer: AVAudioPlayer?
  private var audioRouteObserver: NSObjectProtocol?
  private var audioInterruptionObserver: NSObjectProtocol?
  private var audioSessionInactiveObserver: NSObjectProtocol?
  private var audioSessionActiveObserver: NSObjectProtocol?
  private var audioResumptionRecommendationObserver: NSObjectProtocol?
  private var secondaryAudioHintObserver: NSObjectProtocol?
  private var interruptedPlayback: (trackID: UUID, playbackGeneration: Int, controlIntentGeneration: Int)?
  private var interruptionRecoveryTask: Task<Void, Never>?
  private var interruptionRecoveryGeneration = 0
  private var interruptionSystemAllowsResume = false
  private var interruptionBackgroundTask = UIBackgroundTaskIdentifier.invalid
  private var audioRouteRecoveryTask: Task<Void, Never>?
  private var audioRouteRecoveryGeneration = 0
  private var playbackControlIntentGeneration = 0
  private var remotePlayer: AVPlayer?
  private var remoteItemTracks: [ObjectIdentifier: Track] = [:]
  private var remoteEqualizerTaps: [ObjectIdentifier: RemotePlaybackEqualizerTap] = [:]
  private var remotePreloadPlayer: AVPlayer?
  private var remotePreloadItem: AVPlayerItem?
  private var remotePreloadTrack: Track?
  private var remotePreloadReady = false
  private var remotePreloadTask: Task<Void, Never>?
  private var remoteExperimentalSession = false
  private var remoteGaplessPreparationTask: Task<Void, Never>?
  private var remoteGaplessContinuationTask: Task<Void, Never>?
  private var remoteGaplessPreparedURLs: [UUID: URL] = [:]
  private lazy var remoteObserver = RemotePlayerObserver(owner: self)
  private var playbackTimerTask: Task<Void, Never>?
  private var sleepTimerTask: Task<Void, Never>?
  private var lastNowPlayingProgressUpdate = 0.0
  private var pendingPlaybackStart: UUID?
  private var hasRecordedFirstPlaybackTick = false
  private var playbackAnchorDate: Date?
  private var playbackAnchorElapsed = 0.0
  private var playbackGeneration = 0
  private var playbackTimerTickCount = 0
  private var nowPlayingArtworkTask: Task<Void, Never>?
  private var nowPlayingArtworkTrackID: UUID?
  private var cachedNowPlayingArtworkTrackID: UUID?
  private var cachedNowPlayingArtwork: PreparedNowPlayingArtwork?
  private var preloadedTrackID: UUID? {
    didSet { if oldValue != preloadedTrackID && replayGainMode != .off { prepareFollowingGain() } }
  }
  private var remoteSeekInFlight = false
  private var remoteSeekRequestID = 0
  private var pendingRemoteSeekPosition: Double?
  private var remoteClockHoldPosition: Double?
  private var remoteClockHoldStartedAt: Date?
  private var remoteClockHoldWasPlaying = false
  private var remoteEndHandledTrackID: UUID?
  private var lastRemoteBufferStatusPublicationDate = Date.distantPast
  private var engineDurations: [UUID: TimeInterval] = [:]
  private var engineChannelCounts: [UUID: AVAudioChannelCount] = [:]
  private var partialPreloadFrames: [UUID: AVAudioFramePosition] = [:]
  private lazy var audioDelegate = AudioPlayerDelegateProxy(owner: self)
  private lazy var gaplessEngine = makeGaplessEngine()
  private var gaplessDisabledForSession = false

  // A short post-seek hold prevents AVPlayer's transient pre-seek clock from
  // replacing the requested position. Keep it shorter than a timer interval:
  // the actual player clock should resume authority on the next tick.
  private let remoteClockHoldDuration: TimeInterval = 0.15

  private var activeRemotePlayer: AVPlayer? {
    remotePlayer
  }

  private var remoteGaplessExperimentalEnabled: Bool {
    // The older dual-AVPlayer experiment is disabled. Separate AVPlayers do
    // not provide a sample-contiguous timeline and remain only as an explicit
    // fallback implementation detail for future diagnostics.
    false
  }

  private var remoteSampleContiguousExperimentEnabled: Bool {
    crossfadeEnabled || (UserDefaults.standard.object(forKey: "streamingGaplessExperimental") as? Bool ?? true)
  }

  private var remoteGaplessCacheDirectory: URL {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("RemoteGapless", isDirectory: true)
  }

  private func makeGaplessEngine() -> GaplessAudioEngine {
    let engine = GaplessAudioEngine()
    engine.setCompletionHandler { [weak self] trackID, generation in
      Task { @MainActor [weak self] in
        self?.handleGaplessTrackFinished(trackID: trackID, generation: generation)
      }
    }
    engine.volume = Float(min(max(volume, 0), 1))
    return engine
  }

  private func quarantineGaplessEngineAfterMatrixFailure() {
    // Keep the failed engine instance alive but disconnected for the remainder
    // of this process. This avoids resetting or deallocating a partially
    // configured Matrix Mixer while playback falls back to AVAudioPlayer.
    gaplessEngine.setCompletionHandler(nil)
    gaplessEngine.abandonFailedPreparation()
    gaplessDisabledForSession = true
  }

  override init() {
    bookmarks = Self.loadBookmarks()
    audiobookSelection = AudiobookAlbumSelection(
      marked: Self.loadAudiobookAlbumKeys(),
      excluded: Set(UserDefaults.standard.stringArray(forKey: "resonance.localAudiobookExclusions") ?? []),
      remoteExcluded: Set(UserDefaults.standard.stringArray(forKey: "resonance.remoteAudiobookExclusions") ?? [])
    )
    audiobookBookmarks = Self.loadAudiobookBookmarks()
    super.init()
    equalizer.onConfigurationChanged = { [weak self] config in
      let enabled = config.enabled, gains = config.gains
      if let self {
        self.gaplessEngine.setEqualizer(config)
        self.remoteEqualizerTaps.values.forEach { $0.update(config) }
      }
      ResonanceDiagnostics.shared.recordDeferred(
        "playback.equalizer.changed",
        details: [
          "enabled": String(enabled),
          "preset": self?.equalizer.preset.rawValue ?? "Unknown",
          "backend": self?.activeBackendLabel ?? "Unknown",
          "maxGainDB": String(format: "%.2f", gains.map { abs($0) }.max() ?? 0)
        ]
      )
    }
    castService.onSessionStarted = { [weak self] in self?.castCurrentTrackIfNeeded() }
    castService.onSessionEnded = { [weak self] in self?.restorePhonePlaybackAfterCast() }
    castService.onTrackFinished = { [weak self] in self?.next() }
    castService.onPlaybackStatusChanged = { [weak self] position, castDuration, playing in
      guard let self, self.isCastingPlayback else { return }
      self.elapsed = position
      if castDuration > 0 { self.duration = castDuration }
      self.isPlaying = playing
      self.playbackAnchorElapsed = position
      self.playbackAnchorDate = playing ? Date() : nil
      self.updateNowPlayingProgress()
    }
    configureSession()
    configureRemoteCommands()
    observeAudioRouteChanges()
    observeAudioInterruptions()
  }

  var upcomingTracks: [Track] {
    guard !queue.isEmpty, currentQueueIndex + 1 < queue.count else { return [] }
    return Array(queue[(currentQueueIndex + 1)...])
  }

  var currentTrackBookmarks: [PlaybackBookmark] {
    guard let currentTrack else { return [] }
    return
      bookmarks
      .filter { $0.trackID == currentTrack.id }
      .sorted { $0.time < $1.time }
  }

  var isCurrentAudiobook: Bool {
    guard let currentTrack else { return false }
    return isAudiobook(currentTrack)
  }

  var currentAudiobookBookmarks: [AudiobookPlaybackBookmark] {
    guard let currentTrack else { return [] }
    return audiobookBookmarks.filter { $0.trackID == currentTrack.id }
  }

  static func audiobookAlbumKey(albumArtist: String, album: String) -> String {
    AudiobookAlbumSelection.key(albumArtist: albumArtist, album: album)
  }

  func audiobookAlbumKey(for track: Track) -> String {
    AudiobookAlbumSelection.key(for: track)
  }

  func updateTaggedAudiobookAlbums(_ keys: Set<String>) {
    guard audiobookSelection.tagged != keys else { return }
    audiobookSelection.tagged = keys
    resetPlaybackRateIfNeeded()
  }

  func updateRemoteTaggedAudiobookAlbums(_ keys: Set<String>) {
    guard audiobookSelection.remoteTagged != keys else { return }
    audiobookSelection.remoteTagged = keys
    resetPlaybackRateIfNeeded()
  }

  func isRemoteAudiobook(_ album: RemoteAlbum) -> Bool {
    remoteAudiobookKeys(for: album).contains { audiobookSelection.contains($0, local: false) }
  }

  func hasRemoteAudiobookOverride(_ album: RemoteAlbum) -> Bool {
    let keys = remoteAudiobookKeys(for: album)
    return !keys.isDisjoint(with: audiobookSelection.marked) || !keys.isDisjoint(with: audiobookSelection.remoteExcluded)
  }

  func toggleRemoteAudiobook(_ album: RemoteAlbum) {
    audiobookSelection.setRemote(!isRemoteAudiobook(album), keys: remoteAudiobookKeys(for: album))
    persistAudiobookAlbumKeys()
    resetPlaybackRateIfNeeded()
  }

  func useRemoteAudiobookTags(_ album: RemoteAlbum) {
    audiobookSelection.useTags(for: remoteAudiobookKeys(for: album), local: false)
    persistAudiobookAlbumKeys()
    resetPlaybackRateIfNeeded()
  }

  private func remoteAudiobookKeys(for album: RemoteAlbum) -> Set<String> {
    Set(album.tracks.map(\.audiobookKey))
      .union([Self.audiobookAlbumKey(albumArtist: album.artist, album: album.title)])
  }

  func isLocalAudiobook(_ album: Album) -> Bool {
    localAudiobookKeys(for: album).contains { audiobookSelection.contains($0, local: true) }
  }

  func hasLocalAudiobookOverride(_ album: Album) -> Bool {
    let keys = localAudiobookKeys(for: album)
    return !keys.isDisjoint(with: audiobookSelection.marked) || !keys.isDisjoint(with: audiobookSelection.excluded)
  }

  func toggleLocalAudiobook(_ album: Album) {
    audiobookSelection.setLocal(!isLocalAudiobook(album), keys: localAudiobookKeys(for: album))
    persistAudiobookAlbumKeys()
    resetPlaybackRateIfNeeded()
  }

  func useLocalAudiobookTags(_ album: Album) {
    audiobookSelection.useTags(for: localAudiobookKeys(for: album))
    persistAudiobookAlbumKeys()
    resetPlaybackRateIfNeeded()
  }

  private func localAudiobookKeys(for album: Album) -> Set<String> {
    Set(album.tracks.map(AudiobookAlbumSelection.key(for:)))
      .union([Self.audiobookAlbumKey(albumArtist: album.artist, album: album.title)])
  }

  private func isAudiobook(_ track: Track) -> Bool {
    track.fileURL?.pathExtension.caseInsensitiveCompare("m4b") == .orderedSame
      || audiobookSelection.contains(audiobookAlbumKey(for: track), local: track.fileURL?.isFileURL == true)
  }

  private func resetPlaybackRateIfNeeded() {
    guard playbackRate != 1, !isCurrentAudiobook else { return }
    playbackRate = 1
    applyPlaybackRate()
  }

  func resumeBookmark(for albumKey: String, tracks: [Track]) -> AudiobookPlaybackBookmark? {
    let trackIDs = Set(tracks.map(\.id))
    return audiobookBookmarks.first { $0.albumKey == albumKey && trackIDs.contains($0.trackID) }
  }

  func playAudiobookBookmark(_ bookmark: AudiobookPlaybackBookmark) {
    guard let target = queue.first(where: { $0.id == bookmark.trackID }),
      isAudiobook(target)
    else { return }
    play(target, in: queue, startTime: bookmark.time)
  }

  func localAudiobookResumeBookmark(in tracks: [Track]) -> AudiobookPlaybackBookmark? {
    audiobookResumeBookmark(in: tracks.filter { $0.fileURL?.isFileURL == true })
  }

  private func audiobookResumeBookmark(in tracks: [Track]) -> AudiobookPlaybackBookmark? {
    let eligibleTracks = tracks.filter { isAudiobook($0) }
    guard !eligibleTracks.isEmpty else { return nil }
    let trackKeys = Dictionary(
      eligibleTracks.map { ($0.id, audiobookAlbumKey(for: $0)) },
      uniquingKeysWith: { first, _ in first }
    )
    return audiobookBookmarks.first { trackKeys[$0.trackID] == $0.albumKey }
  }

  func remoteAudiobookResumeBookmark(in album: RemoteAlbum) -> AudiobookPlaybackBookmark? {
    let trackKeys = Dictionary(
      album.tracks.filter { audiobookSelection.contains($0.audiobookKey, local: false) }
        .map { ($0.id, $0.audiobookKey) },
      uniquingKeysWith: { first, _ in first }
    )
    return audiobookBookmarks.first { trackKeys[$0.trackID] == $0.albumKey }
  }

  func resumeAudiobookAlbum(
    _ tracks: [Track],
    albumArtist: String? = nil,
    album: String? = nil,
    presentsNowPlaying: Bool = true
  ) {
    guard let first = tracks.first else { return }
    let albumKey = Self.audiobookAlbumKey(
      albumArtist: albumArtist ?? first.albumArtist,
      album: album ?? first.album
    )
    let bookmark = audiobookResumeBookmark(in: tracks) ?? (audiobookSelection.marked.contains(albumKey)
      ? resumeBookmark(for: albumKey, tracks: tracks) : nil)
    guard let bookmark, let target = tracks.first(where: { $0.id == bookmark.trackID })
    else {
      play(first, in: tracks, presentsNowPlaying: presentsNowPlaying)
      return
    }
    play(target, in: tracks, startTime: bookmark.time, presentsNowPlaying: presentsNowPlaying)
  }

  func setPlaybackRate(_ rate: Double) {
    guard isCurrentAudiobook else {
      playbackRate = 1
      return
    }
    if isPlaying {
      updateElapsedFromClock()
    }
    playbackRate = min(max(rate, 0.75), 2.0)
    if isPlaying {
      playbackAnchorElapsed = elapsed
      playbackAnchorDate = Date()
    }
    applyPlaybackRate()
  }

  var sleepTimerLabel: String {
    switch sleepTimerOption {
    case .off: return "Off"
    case .endOfTrack: return "End of Track"
    default:
      let remaining = max(0, Int(sleepTimerRemaining.rounded(.up)))
      return String(format: "%d:%02d", remaining / 60, remaining % 60)
    }
  }

  func refreshMissingAlbumCover(_ title: String) {
    guard let track = currentTrack, track.fileURL?.isFileURL == true,
          track.album.caseInsensitiveCompare(title) == .orderedSame,
          artworkData(for: track) == nil else { return }
    resolveCurrentCover()
  }

  func retryMissingCover() {
    guard currentCoverTask == nil, let source = currentTrack?.remoteArtworkSource,
          currentCover?.source != source else { return }
    resolveCurrentCover()
  }

  private func resolveCurrentCover() {
    currentCoverTask?.cancel()
    currentCoverTask = nil
    if localCover != nil { localCover = nil }
    if let track = currentTrack, let query = track.localCoverQuery {
      if currentCover != nil { currentCover = nil }
      guard track.artworkData == nil else { return }
      if let override = localAlbumOverride?(track) {
        localCover = (track.id, override)
        return
      }
      currentCoverTask = Task { [weak self] in
        guard let data = await StreamingArtworkCache.shared.localAlbumArtwork(for: query),
              !Task.isCancelled, let self, self.currentTrack?.id == track.id,
              self.currentTrack?.localCoverQuery == query else { return }
        self.localCover = (track.id, data)
        self.updateNowPlaying()
      }
      return
    }
    guard let track = currentTrack, let source = track.remoteArtworkSource else {
      if currentCover != nil { currentCover = nil }
      return
    }
    guard currentCover?.source != source else { return }
    if let data = RemoteArtworkDataCache.shared.cached(source) {
      currentCover = (source, data)
      return
    }
    currentCoverTask = Task { [weak self] in
      let data = await RemoteArtworkDataCache.shared.artwork(for: source)
      guard !Task.isCancelled, let self, self.currentTrack?.id == track.id,
            self.currentTrack?.remoteArtworkSource == source else { return }
      self.currentCoverTask = nil
      guard let data else { return }
      self.currentCover = (source, data)
      self.updateNowPlaying()
    }
  }

  func artworkData(for track: Track) -> Data? {
    if let currentCover, currentCover.source == track.remoteArtworkSource { return currentCover.data }
    if let source = track.remoteArtworkSource, let hit = RemoteArtworkDataCache.shared.cached(source) { return hit }
    if let localCover, localCover.id == track.id, track.fileURL?.isFileURL == true {
      return track.artworkData ?? localCover.data
    }
    return track.artworkData
  }

  func artworkIsEmbedded(for track: Track) -> Bool {
    track.artworkIsEmbedded || (track.remoteArtworkSource != nil && artworkData(for: track) != nil)
  }

  func play(
    _ track: Track,
    in tracks: [Track],
    startTime: TimeInterval = 0,
    presentsNowPlaying: Bool = true
  ) {
    guard tracks.contains(track) else { return }
    endRadio()
    radioSession = UUID()
    if presentsNowPlaying {
      requestNowPlayingPresentation()
    }
    sourceQueue = tracks

    if shuffleEnabled {
      let remaining = tracks.filter { $0.id != track.id }.shuffled()
      queue = [track] + remaining
      currentQueueIndex = 0
    } else {
      queue = tracks
      currentQueueIndex = tracks.firstIndex(of: track) ?? 0
    }

    _ = loadAndPlay(track, startTime: startTime)
  }

  func shuffleAndPlay(_ tracks: [Track], presentsNowPlaying: Bool = true) {
    let candidates = uniqueTracks(tracks)
    guard let first = candidates.randomElement() else { return }
    shuffleEnabled = true
    play(first, in: candidates, presentsNowPlaying: presentsNowPlaying)
  }

  func requestNowPlayingPresentation() {
    nowPlayingPresentationRequest &+= 1
  }

  func playQueueItem(_ track: Track) {
    guard let targetIndex = queue.firstIndex(of: track) else { return }
    _ = loadAndPlay(track, at: targetIndex)
  }

  /// Inserts tracks immediately after the currently playing item. Existing
  /// occurrences are removed from the upcoming queue first so a quick action
  /// never creates accidental duplicates.
  func playNext(_ tracks: [Track]) {
    let requested = uniqueTracks(tracks).filter { $0.id != currentTrack?.id }
    guard !requested.isEmpty else { return }

    guard currentTrack != nil, !queue.isEmpty else {
      if let first = requested.first { play(first, in: requested) }
      return
    }

    let requestedIDs = Set(requested.map(\.id))
    let played = Array(queue.prefix(currentQueueIndex + 1))
    let remaining = queue.dropFirst(currentQueueIndex + 1).filter { !requestedIDs.contains($0.id) }
    if radioSeed != nil {
      let kept = queue.indices.dropFirst(played.count).filter { !requestedIDs.contains(queue[$0].id) }
      generated = Array(generated.prefix(played.count)) + Array(repeating:false,count:requested.count) + kept.map { generated[$0] }
    }
    queue = played + requested + remaining
    scheduleRadio()

    sourceQueue.removeAll { requestedIDs.contains($0.id) }
    if let currentTrack,
      let sourceIndex = sourceQueue.firstIndex(where: { $0.id == currentTrack.id })
    {
      let insertionIndex = min(sourceIndex + 1, sourceQueue.count)
      sourceQueue.insert(contentsOf: requested, at: insertionIndex)
    } else {
      let existingSourceIDs = Set(sourceQueue.map(\.id))
      sourceQueue.append(contentsOf: requested.filter { !existingSourceIDs.contains($0.id) })
    }
    updateNowPlaying()
    refreshPreloadedTrackAfterQueueChange()
  }

  /// Appends tracks to the end of the playback queue while preserving their
  /// requested order and omitting anything already queued.
  func addToQueue(_ tracks: [Track]) {
    let requested = uniqueTracks(tracks)
    guard !requested.isEmpty else { return }

    guard currentTrack != nil, !queue.isEmpty else {
      if let first = requested.first { play(first, in: requested) }
      return
    }

    let queuedIDs = Set(queue.map(\.id))
    let additions = radioSeed == nil ? requested.filter { !queuedIDs.contains($0.id) } : requested
    guard !additions.isEmpty else { return }
    if radioSeed != nil { generated.append(contentsOf:Array(repeating:false,count:additions.count)) }
    queue.append(contentsOf: additions)
    scheduleRadio()

    let sourceIDs = Set(sourceQueue.map(\.id))
    sourceQueue.append(contentsOf: additions.filter { !sourceIDs.contains($0.id) })
    updateNowPlaying()
    refreshPreloadedTrackAfterQueueChange()
  }

  func play() {
    guard let currentTrack else { return }
    if interruptedPlayback != nil {
      interruptedPlayback = nil
      interruptionSystemAllowsResume = false
      interruptionRecoveryTask?.cancel()
      interruptionRecoveryTask = nil
      interruptionRecoveryGeneration &+= 1
      endInterruptionBackgroundTask(reason: "manual-play")
    }
    if isPlaying {
      let outputIsActuallyPlaying = activeBackend != .gapless
        || (gaplessEngine.isEngineRunning && gaplessEngine.isPlaying)
      guard !outputIsActuallyPlaying else { return }
      ResonanceDiagnostics.shared.record(
        "playback.resume.recovering_stopped_graph",
        details: ["engineRunning": String(gaplessEngine.isEngineRunning), "nodePlaying": String(gaplessEngine.isPlaying)]
      )
      isPlaying = false
    }
    playbackControlIntentGeneration &+= 1
    if isCastingPlayback {
      castService.play()
      isPlaying = true
      playbackAnchorElapsed = elapsed
      playbackAnchorDate = Date()
      startPlaybackTimer()
      updateNowPlaying()
      return
    }
    do {
      try AVAudioSession.sharedInstance().setActive(true)
    } catch {
      ResonanceDiagnostics.shared.recordDeferred(
        "audio.session.resume.failed",
        details: ["error": String(describing: type(of: error)), "backend": activeBackendLabel]
      )
      reportRuntimeError(source: "Audio Session", "Audio session activation failed: \(error.localizedDescription)")
      return
    }
    switch activeBackend {
    case .gapless:
      guard gaplessEngine.isPrepared else {
        _ = loadAndPlay(currentTrack, at: currentQueueIndex, startTime: elapsed, notifyTrackStarted: false)
        return
      }
      do {
        try gaplessEngine.play()
      } catch {
        playbackEngineStatus = "Audio engine could not resume"
        return
      }
    case .legacy:
      audioPlayer?.enableRate = true
      audioPlayer?.rate = Float(playbackRate)
      guard audioPlayer?.play() == true else { return }
    case .remote:
      guard let activeRemotePlayer else { return }
      if remoteGaplessExperimentalEnabled {
        activeRemotePlayer.playImmediately(atRate: Float(playbackRate))
      } else {
        activeRemotePlayer.playImmediately(atRate: Float(playbackRate))
      }
      if remoteClockHoldPosition != nil {
        remoteClockHoldWasPlaying = true
        remoteClockHoldStartedAt = Date()
      }
    case .none:
      return
    }
    playbackAnchorDate = Date()
    playbackAnchorElapsed = elapsed
    isPlaying = true
    markPlaybackRestart()
    applyPlaybackRate()
    startPlaybackTimer()
    updateNowPlaying()
  }

  func pause() {
    playbackControlIntentGeneration &+= 1
    if interruptedPlayback != nil {
      interruptedPlayback = nil
      interruptionSystemAllowsResume = false
      interruptionRecoveryTask?.cancel()
      interruptionRecoveryTask = nil
      interruptionRecoveryGeneration &+= 1
      endInterruptionBackgroundTask(reason: "manual-pause")
    }
    guard isPlaying else { return }
    updateElapsedFromClock()
    saveAudiobookBookmarkIfNeeded()
    if isCastingPlayback {
      castService.pause()
      playbackTimerTask?.cancel()
      playbackTimerTask = nil
      playbackAnchorDate = nil
      playbackAnchorElapsed = elapsed
      isPlaying = false
      updateNowPlaying()
      return
    }
    switch activeBackend {
    case .gapless: gaplessEngine.pause()
    case .legacy: audioPlayer?.pause()
    case .remote: activeRemotePlayer?.pause()
    case .none: break
    }
    playbackTimerTask?.cancel()
    playbackTimerTask = nil
    playbackAnchorDate = nil
    playbackAnchorElapsed = elapsed
    if activeBackend == .remote {
      remoteClockHoldPosition = elapsed
      remoteClockHoldStartedAt = Date()
      remoteClockHoldWasPlaying = false
    }
    isPlaying = false
    updateNowPlaying()
  }

  func prepareForSceneExit() {
    guard isPlaying, !audiobookSceneExitBookmarkSaved else { return }
    updateElapsedFromClock()
    saveAudiobookBookmarkIfNeeded()
    audiobookSceneExitBookmarkSaved = true
  }

  func prepareForSceneActive() {
    audiobookSceneExitBookmarkSaved = false
    guard interruptedPlayback != nil else { return }
    guard resumePlaybackAfterAudioChangeEnabled else {
      self.interruptedPlayback = nil
      interruptionRecoveryTask?.cancel()
      interruptionSystemAllowsResume = false
      ResonanceDiagnostics.shared.recordDeferred(
        "audio.session.interruption.foregroundRecovery",
        details: ["result": "blocked", "reason": "setting-disabled"]
      )
      return
    }
    ResonanceDiagnostics.shared.recordDeferred(
      "audio.session.interruption.foregroundRecovery",
      details: ["result": "scheduled", "reason": "scene-became-active"]
    )
    scheduleInterruptionRecovery(reason: "scene-became-active")
  }

  func toggle() {
    isPlaying ? pause() : play()
  }

  func next() {
    guard !queue.isEmpty else { return }
    if let targetIndex = nextQueueIndex(after: currentQueueIndex) {
      if beginFade(to: targetIndex, manual: true) { return }
      _ = loadAndPlay(queue[targetIndex], at: targetIndex)
    } else {
      stop()
    }
  }

  func previous() {
    if elapsed > 3 && !(crossfadeEnabled && UserDefaults.standard.bool(forKey: "crossfade_on_skip")) {
      seek(to: 0)
      return
    }
    previousTrack()
  }

  /// Moves directly to the preceding queue item. This is used by the Now
  /// Playing swipe gesture, where a right swipe always means previous track.
  func previousTrack() {
    guard !queue.isEmpty else { return }
    let targetIndex = currentQueueIndex - 1
    if queue.indices.contains(targetIndex) {
      if beginFade(to: targetIndex, manual: true) { return }
      _ = loadAndPlay(queue[targetIndex], at: targetIndex)
    } else if repeatMode == .all, let last = queue.last {
      if beginFade(to: queue.count - 1, manual: true) { return }
      _ = loadAndPlay(last, at: queue.count - 1)
    } else {
      seek(to: 0)
    }
  }

  func skip(by interval: TimeInterval) {
    guard currentTrack != nil else { return }
    let basePosition: Double
    if activeBackend == .remote, let pendingRemoteSeekPosition {
      basePosition = pendingRemoteSeekPosition
    } else {
      basePosition = elapsed
    }
    seek(to: basePosition + interval)
  }

  func toggleShuffle() {
    shuffleEnabled.toggle()
    guard let currentTrack else { return }

    if radioSeed != nil {
      if shuffleEnabled {
        let order = Array(queue.indices.prefix(currentQueueIndex + 1)) + queue.indices.dropFirst(currentQueueIndex + 1).shuffled()
        generated = order.map { generated[$0] }
        queue = order.map { queue[$0] }
        sourceQueue = queue
        scheduleRadio()
      }
    } else if shuffleEnabled {
      let alreadyPlayed = Array(queue.prefix(currentQueueIndex + 1))
      let upcoming = Array(queue.dropFirst(currentQueueIndex + 1)).shuffled()
      queue = alreadyPlayed + upcoming
    } else {
      let retainedIDs = Set(queue.map(\.id))
      let restoredQueue = sourceQueue.filter { retainedIDs.contains($0.id) }
      if let restoredIndex = restoredQueue.firstIndex(of: currentTrack) {
        queue = restoredQueue
        currentQueueIndex = restoredIndex
      }
    }
    updateNowPlaying()
    refreshPreloadedTrackAfterQueueChange()
  }

  func cycleRepeatMode() {
    switch repeatMode {
    case .off: repeatMode = .all
    case .all: repeatMode = .one
    case .one: repeatMode = .off
    }
    refreshPreloadedTrackAfterQueueChange()
  }

  func removeUpcoming(atOffsets offsets: IndexSet) {
    let start = currentQueueIndex + 1
    let absoluteIndices = offsets.map { start + $0 }.sorted(by: >)
    let removedIDs = Set(
      absoluteIndices.compactMap { queue.indices.contains($0) ? queue[$0].id : nil })
    for index in absoluteIndices where queue.indices.contains(index) {
      if radioSeed != nil { generated.remove(at:index) }
      queue.remove(at: index)
    }
    scheduleRadio()
    sourceQueue.removeAll { removedIDs.contains($0.id) }
    updateNowPlaying()
    refreshPreloadedTrackAfterQueueChange()
  }

  func moveUpcoming(fromOffsets offsets: IndexSet, toOffset destination: Int) {
    var upcoming = upcomingTracks
    let validOffsets = offsets.filter { upcoming.indices.contains($0) }.sorted()
    guard !validOffsets.isEmpty else { return }

    let movingTracks = validOffsets.map { upcoming[$0] }
    for index in validOffsets.reversed() {
      upcoming.remove(at: index)
    }

    let removedBeforeDestination = validOffsets.filter { $0 < destination }.count
    let adjustedDestination = min(max(0, destination - removedBeforeDestination), upcoming.count)
    upcoming.insert(contentsOf: movingTracks, at: adjustedDestination)
    if radioSeed != nil {
      let cut = currentQueueIndex + 1
      let flags = validOffsets.map { generated[cut+$0] }
      for i in validOffsets.reversed() { generated.remove(at:cut+i) }
      generated.insert(contentsOf:flags,at:cut+adjustedDestination)
      scheduleRadio()
    }

    queue = Array(queue.prefix(currentQueueIndex + 1)) + upcoming
    sourceQueue = queue
    updateNowPlaying()
    refreshPreloadedTrackAfterQueueChange()
  }

  func clearUpcoming() {
    endRadio()
    guard !queue.isEmpty else { return }
    queue = Array(queue.prefix(currentQueueIndex + 1))
    let retainedIDs = Set(queue.map(\.id))
    sourceQueue.removeAll { !retainedIDs.contains($0.id) }
    updateNowPlaying()
    refreshPreloadedTrackAfterQueueChange()
  }

  func addBookmarkAtCurrentPosition() {
    guard let currentTrack, duration > 0 else { return }
    let roundedTime = min(max(0, elapsed.rounded()), max(0, duration - 0.5))
    let alreadyExists = bookmarks.contains {
      $0.trackID == currentTrack.id && abs($0.time - roundedTime) < 2
    }
    guard !alreadyExists else { return }
    bookmarks.append(PlaybackBookmark(trackID: currentTrack.id, time: roundedTime))
    persistBookmarks()
  }

  func seek(to bookmark: PlaybackBookmark) {
    guard bookmark.trackID == currentTrack?.id else { return }
    seek(to: bookmark.time)
  }

  func removeBookmarks(atOffsets offsets: IndexSet) {
    let visible = currentTrackBookmarks
    let ids = Set(offsets.compactMap { visible.indices.contains($0) ? visible[$0].id : nil })
    guard !ids.isEmpty else { return }
    bookmarks.removeAll { ids.contains($0.id) }
    persistBookmarks()
  }

  func removeBookmark(_ bookmark: PlaybackBookmark) {
    bookmarks.removeAll { $0.id == bookmark.id }
    persistBookmarks()
  }

  func setSleepTimer(_ option: SleepTimerOption) {
    sleepTimerTask?.cancel()
    sleepTimerTask = nil
    sleepTimerOption = option
    sleepTimerRemaining = option.interval ?? 0

    guard let interval = option.interval else { return }
    let deadline = Date().addingTimeInterval(interval)
    sleepTimerTask = Task { @MainActor [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled, let self else { return }
        self.sleepTimerRemaining = max(0, deadline.timeIntervalSinceNow)
        if self.sleepTimerRemaining <= 0 {
          self.sleepTimerTask = nil
          self.sleepTimerOption = .off
          self.stop()
          return
        }
      }
    }
  }

  func stop() {
    if currentTrack != nil {
      updateElapsedFromClock()
      saveAudiobookBookmarkIfNeeded()
    }
    playbackGeneration += 1
    if isCastingPlayback { castService.stop() }
    isCastingPlayback = false
    playbackTimerTask?.cancel()
    playbackTimerTask = nil
    remoteGaplessPreparationTask?.cancel()
    remoteGaplessPreparationTask = nil
    remoteGaplessContinuationTask?.cancel()
    remoteGaplessContinuationTask = nil
    sleepTimerTask?.cancel()
    sleepTimerTask = nil
    tearDownActiveBackend()
    activeBackend = .none
    isPlaying = false
    elapsed = 0
    duration = 0
    meterLevel = 0
    currentTrack = nil
    endRadio()
    queue = []
    sourceQueue = []
    currentQueueIndex = 0
    sleepTimerOption = .off
    sleepTimerRemaining = 0
    lastNowPlayingProgressUpdate = 0
    playbackAnchorDate = nil
    playbackAnchorElapsed = 0
    preloadedTrackID = nil
    preloadedTrackTitle = nil
    preloadDetail = "No track preloaded"
    audioFormatStatus = "Stereo output ready"
    downmixRoutingStatus = "Automatic stereo routing"
    networkBufferStatus = "No remote stream active"
    engineDurations.removeAll()
    engineChannelCounts.removeAll()
    partialPreloadFrames.removeAll()
    remoteGaplessPreparedURLs.removeAll()
    purgeRemoteGaplessCache()
    playbackEngineStatus = "Ready"
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
  }

  func seek(to value: Double) {
    guard let currentTrack else { return }
    let clamped = safeSeekPosition(value, duration: duration)
    if isCastingPlayback {
      castService.seek(to: clamped)
      elapsed = clamped
      playbackAnchorElapsed = clamped
      playbackAnchorDate = isPlaying ? Date() : nil
      updateNowPlayingProgress()
      return
    }
    ResonanceDiagnostics.shared.record(
      "playback.seek.begin",
      details: [
        "backend": activeBackendLabel,
        "position": String(format: "%.3f", clamped),
        "duration": String(format: "%.3f", duration)
      ]
    )

    switch activeBackend {
    case .gapless:
      let wasPlaying = isPlaying
      let succeeded = loadAndPlay(
        currentTrack,
        at: currentQueueIndex,
        startTime: clamped,
        autoPlay: wasPlaying,
        notifyTrackStarted: false
      )
      ResonanceDiagnostics.shared.record(
        "playback.seek.completed",
        details: [
          "backend": "gapless",
          "success": String(succeeded),
          "position": String(format: "%.3f", clamped)
        ]
      )
      if succeeded {
        elapsed = clamped
        playbackAnchorElapsed = clamped
        if !wasPlaying { pause() }
      }
    case .legacy:
      guard let audioPlayer else { return }
      audioPlayer.currentTime = safeSeekPosition(clamped, duration: audioPlayer.duration)
      elapsed = audioPlayer.currentTime
      playbackAnchorElapsed = elapsed
      playbackAnchorDate = isPlaying ? Date() : nil
      updateNowPlayingProgress()
      ResonanceDiagnostics.shared.record(
        "playback.seek.completed",
        details: [
          "backend": "legacy",
          "success": "true",
          "position": String(format: "%.3f", elapsed)
        ]
      )
    case .remote:
      guard let activeRemotePlayer else { return }
      let wasPlaying = isPlaying
      let target = CMTime(seconds: clamped, preferredTimescale: 600)
      remoteSeekRequestID &+= 1
      let requestID = remoteSeekRequestID
      pendingRemoteSeekPosition = clamped
      remoteSeekInFlight = true
      remoteClockHoldPosition = clamped
      remoteClockHoldStartedAt = Date()
      remoteClockHoldWasPlaying = wasPlaying
      elapsed = clamped
      playbackAnchorElapsed = clamped
      playbackAnchorDate = isPlaying ? Date() : nil
      updateNowPlayingProgress()
      let generation = playbackGeneration
      if let item = activeRemotePlayer.currentItem { remoteEqualizerTaps[ObjectIdentifier(item)]?.reset() }
      activeRemotePlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) {
        [weak self, weak activeRemotePlayer] finished in
        Task { @MainActor [weak self, weak activeRemotePlayer] in
          guard let self,
            let activeRemotePlayer,
            self.activeBackend == .remote,
            self.activeRemotePlayer === activeRemotePlayer,
            self.playbackGeneration == generation,
            self.remoteSeekRequestID == requestID
          else { return }

          self.remoteSeekInFlight = false
          self.pendingRemoteSeekPosition = nil
          guard finished else {
            self.clearRemoteClockHold()
            self.updateElapsedFromClock()
            self.resumeRemotePlaybackAfterSeek(
              activeRemotePlayer,
              wasPlaying: wasPlaying
            )
            self.updateNowPlayingProgress()
            ResonanceDiagnostics.shared.recordDeferred(
              "remote.player.seek.completed",
              details: ["finished": String(finished)]
            )
            return
          }

          let actual = activeRemotePlayer.currentTime().seconds
          // AVPlayer can report its pre-seek clock briefly after a successful
          // completion. Prefer the raw clock when it has reached the target;
          // otherwise hold the requested position for one short UI interval.
          let actualIsNearTarget = actual.isFinite && abs(actual - clamped) <= 0.75
          self.elapsed = actualIsNearTarget
            ? self.clampedRemoteElapsed(actual)
            : self.clampedRemoteElapsed(clamped)
          self.playbackAnchorElapsed = self.elapsed
          self.playbackAnchorDate = self.isPlaying ? Date() : nil
          self.remoteClockHoldPosition = self.elapsed
          self.remoteClockHoldStartedAt = Date()
          self.remoteClockHoldWasPlaying = false
          self.resumeRemotePlaybackAfterSeek(
            activeRemotePlayer,
            wasPlaying: wasPlaying
          )
          self.updateNowPlayingProgress()
          ResonanceDiagnostics.shared.recordDeferred(
            "remote.player.seek.completed",
            details: [
              "finished": String(finished),
              "target": String(format: "%.3f", clamped),
              "actual": actual.isFinite ? String(format: "%.3f", actual) : "invalid"
            ]
          )
        }
      }
    case .none:
      break
    }
  }

  private func resumeRemotePlaybackAfterSeek(_ player: AVPlayer, wasPlaying: Bool) {
    guard wasPlaying, isPlaying else { return }
    if remoteExperimentalSession {
      player.playImmediately(atRate: 1)
    } else {
      player.play()
    }
    playbackAnchorElapsed = elapsed
    playbackAnchorDate = Date()
    ResonanceDiagnostics.shared.recordDeferred(
      "remote.player.seek.resume",
      details: [
        "experimental": String(remoteExperimentalSession),
        "timeControlStatus": String(describing: player.timeControlStatus)
      ]
    )
  }

  /// Re-reads the persisted preload settings and rebuilds the future schedule
  /// without changing the selected track or its visible play position.
  func refreshNowPlayingMetadata() {
    let showsArtwork = UserDefaults.standard.object(forKey: "showLockScreenArtwork") == nil
      || UserDefaults.standard.bool(forKey: "showLockScreenArtwork")
    if !showsArtwork {
      nowPlayingArtworkTask?.cancel()
      nowPlayingArtworkTask = nil
      nowPlayingArtworkTrackID = nil
      cachedNowPlayingArtworkTrackID = nil
      cachedNowPlayingArtwork = nil
    }
    updateNowPlaying()
  }

  func refreshPlaybackConfiguration() {
    guard let currentTrack else { return }
    if activeBackend == .remote {
      activeRemotePlayer?.currentItem?.preferredForwardBufferDuration = remoteForwardBufferDuration(for: currentTrack)
      updateRemoteBufferStatus()
      return
    }
    guard activeBackend == .gapless else { return }
    updateElapsedFromClock()
    let wasPlaying = isPlaying
    _ = loadAndPlay(
      currentTrack,
      at: currentQueueIndex,
      startTime: elapsed,
      autoPlay: wasPlaying,
      notifyTrackStarted: false
    )
  }

  func refreshRemoteGaplessConfiguration() {
    guard activeBackend == .remote, let currentTrack else { return }
    updateElapsedFromClock()
    let wasPlaying = isPlaying
    _ = loadAndPlay(
      currentTrack,
      at: currentQueueIndex,
      startTime: elapsed,
      autoPlay: wasPlaying,
      notifyTrackStarted: false
    )
  }

  private func markPlaybackStartupStage(_ stage: String) {
    ResonanceDiagnostics.shared.recordDeferred(
      "playback.startup.stage",
      details: ["stage": stage, "generation": String(playbackGeneration)]
    )
    playbackStartupDiagnostic = stage
    DispatchQueue.global(qos: .utility).async {
      UserDefaults.standard.set(stage, forKey: "resonance.lastPlaybackStartupStage")
    }
  }

  private func markPlaybackRuntimeStage(_ stage: String) {
    ResonanceDiagnostics.shared.recordDeferred(
      "playback.runtime.stage",
      details: ["stage": stage, "generation": String(playbackGeneration)]
    )
    playbackRuntimeDiagnostic = stage
    DispatchQueue.global(qos: .utility).async {
      UserDefaults.standard.set(stage, forKey: "resonance.lastPlaybackRuntimeStage")
    }
  }

  private func reportRuntimeError(source: String = "Playback", _ message: String) {
    let cleaned = message.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleaned.isEmpty else { return }
    onRuntimeError?(source, cleaned)
  }

  private func markPlaybackRestart() {
    playbackRestartID &+= 1
  }

  /// Stops only the backend that is currently active. This avoids lazily
  /// constructing and resetting the local AVAudioEngine for remote playback,
  /// and avoids the redundant double-reset that previously occurred before
  /// every local prepare operation.
  private func tearDownActiveBackend() {
    overlapIndex = nil
    overlapPromoted = false
    stagedIndex = nil
    switch activeBackend {
    case .gapless:
      gaplessEngine.stop(resetEngine: true)
    case .legacy:
      audioPlayer?.delegate = nil
      audioPlayer?.stop()
      audioPlayer = nil
    case .remote:
      remoteObserver.stop()
      remotePreloadTask?.cancel()
      remotePreloadTask = nil
      remotePreloadPlayer?.cancelPendingPrerolls()
      remotePreloadPlayer?.pause()
      remotePreloadPlayer?.replaceCurrentItem(with: nil)
      remotePreloadPlayer = nil
      remotePreloadItem = nil
      remotePreloadTrack = nil
      remotePreloadReady = false
      activeRemotePlayer?.cancelPendingPrerolls()
      activeRemotePlayer?.pause()
      remotePlayer?.replaceCurrentItem(with: nil)
      remotePlayer = nil
      remoteItemTracks.removeAll()
      remoteEqualizerTaps.removeAll()
      remoteExperimentalSession = false
      remoteSeekInFlight = false
      remoteSeekRequestID &+= 1
      pendingRemoteSeekPosition = nil
      remoteEndHandledTrackID = nil
      clearRemoteClockHold()
    case .none:
      break
    }  }

  private func cachedRemotePlaybackURL(for track: Track) -> URL? {
    guard let url = remoteGaplessPreparedURLs[track.id],
      url.isFileURL,
      let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
      let size = attributes[.size] as? NSNumber,
      size.int64Value > 0
    else { return nil }
    return url
  }

  var offlineURL: ((Track) -> URL?)?
  private func playbackURL(for track: Track) -> URL? {
    if let local = offlineURL?(track) { return local }
    if track.fileURL?.scheme == "meikyo-offline" { return nil }
    return cachedRemotePlaybackURL(for: track) ?? track.fileURL
  }

  private func isRemoteURL(_ url: URL) -> Bool {
    let scheme = url.scheme?.lowercased()
    return scheme == "https" || url.extraServer
  }

  private func isSameAlbum(_ lhs: Track, _ rhs: Track) -> Bool {
    lhs.album.caseInsensitiveCompare(rhs.album) == .orderedSame
      && lhs.albumArtist.caseInsensitiveCompare(rhs.albumArtist) == .orderedSame
  }

  private func remoteGaplessCandidate(after index: Int) -> Track? {
    guard remoteSampleContiguousExperimentEnabled,
      let candidateIndex = preloadQueueIndex(after: index),
      queue.indices.contains(index),
      queue.indices.contains(candidateIndex)
    else { return nil }

    let current = queue[index]
    let candidate = queue[candidateIndex]
    guard crossfadeEnabled || isSameAlbum(current, candidate),
      let url = playbackURL(for:candidate),
      isRemoteURL(url), !url.extraServer
    else { return nil }
    return candidate
  }

  private func cacheRemoteTrack(_ track: Track, remoteURL: URL) async throws -> URL {
    try Task.checkCancellation()
    try FileManager.default.createDirectory(
      at: remoteGaplessCacheDirectory,
      withIntermediateDirectories: true
    )
    let destination = remoteGaplessCacheDirectory
      .appendingPathComponent("track-\(track.id.uuidString).audio")
    if let attributes = try? FileManager.default.attributesOfItem(atPath: destination.path),
      let size = attributes[.size] as? NSNumber,
      size.int64Value > 0
    {
      return destination
    }

    let (downloadedURL, response) = try await URLSession.shared.download(from: remoteURL)
    guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
      throw URLError(.badServerResponse)
    }
    try Task.checkCancellation()
    if FileManager.default.fileExists(atPath: destination.path) {
      try FileManager.default.removeItem(at: destination)
    }
    try FileManager.default.moveItem(at: downloadedURL, to: destination)
    return destination
  }

  @discardableResult
  private func beginRemoteSampleContiguousPreparation(
    _ track: Track,
    remoteURL: URL,
    following: Track,
    followingRemoteURL: URL,
    at targetIndex: Int,
    startTime: TimeInterval,
    autoPlay: Bool,
    notifyTrackStarted: Bool,
    generation: Int
  ) -> Bool {
    currentQueueIndex = targetIndex
    currentTrack = track
    duration = max(0, track.duration)
    elapsed = safeSeekPosition(startTime, duration: duration)
    playbackEngineStatus = "Preparing remote album for gapless playback…"
    preloadDetail = "Downloading current and next album tracks"
    networkBufferStatus = "Preparing two remote tracks for one audio timeline…"
    audioFormatStatus = "Waiting for decoded audio format"
    downmixRoutingStatus = "Waiting for decoded audio format"
    isPlaying = false

    remoteGaplessPreparationTask?.cancel()
    remoteGaplessPreparationTask = Task { @MainActor [weak self] in
      guard let self else { return }
      do {
        let currentURL = try await self.cacheRemoteTrack(track, remoteURL: remoteURL)
        if self.crossfadeEnabled {
          try Task.checkCancellation()
          guard self.playbackGeneration == generation else { return }
          self.remoteGaplessPreparedURLs[track.id] = currentURL
          self.remoteGaplessPreparationTask = nil
          _ = self.loadAndPlay(track, at: targetIndex, startTime: startTime, autoPlay: autoPlay,
                               notifyTrackStarted: notifyTrackStarted)
          return
        }
        let followingURL = try await self.cacheRemoteTrack(following, remoteURL: followingRemoteURL)
        try Task.checkCancellation()
        guard self.playbackGeneration == generation else { return }

        self.remoteGaplessPreparedURLs[track.id] = currentURL
        self.remoteGaplessPreparedURLs[following.id] = followingURL
        self.remoteGaplessPreparationTask = nil
        ResonanceDiagnostics.shared.recordDeferred(
          "remote.gapless.cache.ready",
          details: ["trackCount": "2"]
        )
        _ = self.startPreparedRemoteSampleContiguousPlayback(
          track,
          currentURL: currentURL,
          following: following,
          followingURL: followingURL,
          at: targetIndex,
          startTime: startTime,
          autoPlay: autoPlay,
          notifyTrackStarted: notifyTrackStarted,
          generation: generation,
          fallbackRemoteURL: remoteURL
        )
      } catch is CancellationError {
        self.remoteGaplessPreparationTask = nil
      } catch {
        guard self.playbackGeneration == generation else { return }
        self.remoteGaplessPreparationTask = nil
        self.reportRuntimeError("Remote gapless preparation failed: \(error.localizedDescription)")
        self.playbackEngineStatus = "Remote gapless preparation failed — using streaming playback"
        ResonanceDiagnostics.shared.recordDeferred(
          "remote.gapless.cache.failed",
          details: ["reason": error.localizedDescription]
        )
        _ = self.loadWithRemotePlayer(
          track,
          url: remoteURL,
          at: targetIndex,
          startTime: startTime,
          autoPlay: autoPlay,
          notifyTrackStarted: notifyTrackStarted
        )
      }
    }
    return true
  }

  @discardableResult
  private func startPreparedRemoteSampleContiguousPlayback(
    _ track: Track,
    currentURL: URL,
    following: Track,
    followingURL: URL,
    at targetIndex: Int,
    startTime: TimeInterval,
    autoPlay: Bool,
    notifyTrackStarted: Bool,
    generation: Int,
    fallbackRemoteURL: URL
  ) -> Bool {
    guard generation == playbackGeneration else { return false }
    do {
      let currentFile = try AVAudioFile(forReading: currentURL)
      let followingFile = try AVAudioFile(forReading: followingURL)
      let currentFormat = currentFile.processingFormat
      let followingFormat = followingFile.processingFormat
      guard currentFormat.sampleRate == followingFormat.sampleRate,
        currentFormat.channelCount == followingFormat.channelCount
      else {
        throw NSError(
          domain: "Resonance.RemoteGapless",
          code: 1,
          userInfo: [NSLocalizedDescriptionKey: "The adjacent album tracks use different decoded formats."]
        )
      }

      gaplessEngine.setEqualizer(equalizer.configuration)
      let prepared = try gaplessEngine.prepare(
        currentTrackID: track.id,
        currentURL: currentURL,
        startTime: startTime,
        followingTrackID: following.id,
        followingURL: followingURL,
        preloadBudgetBytes: localPreloadBudgetBytes,
        generation: generation
      )
      guard let followingSchedule = prepared.following else {
        throw NSError(
          domain: "Resonance.RemoteGapless",
          code: 2,
          userInfo: [NSLocalizedDescriptionKey: "The next album track could not be scheduled in the shared audio graph."]
        )
      }

      gaplessEngine.volume = Float(min(max(volume, 0), 1))
      activeBackend = .gapless
      if replayGainMode == .off { gaplessEngine.setReplayGain(0) }
      currentQueueIndex = targetIndex
      currentTrack = track
      duration = prepared.current.duration
      engineDurations[track.id] = prepared.current.duration
      engineChannelCounts[track.id] = prepared.current.channelCount
      smartLists.rememberFormat(track, channels: Int(prepared.current.channelCount), rate: prepared.sourceSampleRate)
      engineDurations[following.id] = followingSchedule.duration
      engineChannelCounts[following.id] = followingSchedule.channelCount
      audioFormatStatus = Self.audioFormatDescription(
        sourceChannels: prepared.current.channelCount,
        outputChannels: gaplessEngine.outputChannelCount
      )
      downmixRoutingStatus = gaplessEngine.downmixRoutingDescription
      preloadedTrackID = following.id
      preloadedTrackTitle = following.title
      partialPreloadFrames[following.id] = followingSchedule.remainingStartFrame
      preloadDetail = "Two album tracks decoded and scheduled on one audio timeline"
      playbackEngineStatus = "Remote gapless experiment — shared audio timeline"
      networkBufferStatus = "Current and next album tracks prepared from remote cache"
      elapsed = min(max(0, startTime), max(0, duration - 0.05))
      playbackAnchorElapsed = elapsed
      playbackAnchorDate = autoPlay ? Date() : nil
      isPlaying = autoPlay
      if autoPlay { markPlaybackRestart() }
      if !autoPlay { gaplessEngine.pause() }
      if notifyTrackStarted { pendingPlaybackStart = track.id }
      lastNowPlayingProgressUpdate = 0
      hasRecordedFirstPlaybackTick = false
      ResonanceDiagnostics.shared.record(
        "remote.gapless.prepared",
        details: [
          "sourceChannels": String(prepared.current.channelCount),
          "sourceSampleRate": String(format: "%.0f", prepared.sourceSampleRate),
          "currentFrames": String(prepared.sourceFrameLength),
          "currentDuration": String(format: "%.3f", prepared.current.duration),
          "nextDuration": String(format: "%.3f", followingSchedule.duration)
        ]
      )
      markPlaybackRuntimeStage("Publishing Lock Screen metadata")
      updateNowPlaying()
      markPlaybackRuntimeStage("Lock Screen metadata published; scheduling playback timer")
      startPlaybackTimer()
      markPlaybackStartupStage("Remote sample-contiguous playback started successfully")
      return true
    } catch {
      gaplessEngine.stop(resetEngine: true)
      playbackEngineStatus = "Remote gapless preparation failed — using streaming playback"
      reportRuntimeError("Remote sample-contiguous playback failed: \(error.localizedDescription)")
      ResonanceDiagnostics.shared.recordDeferred(
        "remote.gapless.prepared.failed",
        details: ["reason": error.localizedDescription]
      )
      return loadWithRemotePlayer(
        track,
        url: fallbackRemoteURL,
        at: targetIndex,
        startTime: startTime,
        autoPlay: autoPlay,
        notifyTrackStarted: notifyTrackStarted
      )
    }
  }

  @discardableResult
  private func loadAndPlay(
    _ track: Track,
    at targetIndex: Int? = nil,
    startTime: TimeInterval = 0,
    autoPlay: Bool = true,
    notifyTrackStarted: Bool = true,
    forcePhonePlayback: Bool = false
  ) -> Bool {
    guard let requestedURL = track.fileURL else {
      clearUnplayableTrack()
      return false
    }
    let url = playbackURL(for: track) ?? requestedURL
    if url.isFileURL && !FileManager.default.fileExists(atPath: url.path) {
      clearUnplayableTrack()
      return false
    }
    if (url.extraServer && ServerRoutes.shared.lookup(url) == nil) || (!url.isFileURL && !isRemoteURL(url)) {
      clearUnplayableTrack()
      return false
    }

    let currentOccurrence = radioSeed != nil && queue.indices.contains(currentQueueIndex) && queue[currentQueueIndex].id == track.id
    let resolvedIndex = targetIndex ?? (currentOccurrence ? currentQueueIndex : queue.firstIndex(of: track)) ?? currentQueueIndex
    if castService.isConnected && !forcePhonePlayback && !requestedURL.directOnly {
      return loadTrackOnCast(track, at: resolvedIndex, startTime: startTime, autoplay: autoPlay)
    }
    ResonanceDiagnostics.shared.record(
      "playback.request",
      details: [
        "backend": url.isFileURL ? "local" : "remote",
        "autoPlay": String(autoPlay),
        "queueCount": String(queue.count),
        "startTime": String(format: "%.3f", startTime)
      ]
    )
    markPlaybackStartupStage(url.isFileURL ? "Local request accepted" : "Remote request accepted")
    playbackGeneration += 1
    let generation = playbackGeneration
    remoteGaplessPreparationTask?.cancel()
    remoteGaplessPreparationTask = nil
    remoteGaplessContinuationTask?.cancel()
    remoteGaplessContinuationTask = nil
    playbackTimerTask?.cancel()
    playbackTimerTask = nil
    tearDownActiveBackend()
    markPlaybackStartupStage("Previous playback backend stopped")
    activeBackend = .none
    isPlaying = false
    if !isAudiobook(track) {
      playbackRate = 1
    }
    elapsed = max(0, startTime)
    playbackAnchorElapsed = elapsed
    playbackAnchorDate = nil
    meterLevel = 0
    preloadedTrackID = nil
    preloadedTrackTitle = nil
    engineDurations.removeAll()
    engineChannelCounts.removeAll()
    partialPreloadFrames.removeAll()
    preloadDetail = "No track preloaded"
    audioFormatStatus = "Stereo output ready"
    downmixRoutingStatus = "Automatic stereo routing"
    networkBufferStatus = "No remote stream active"
    lastRemoteBufferStatusPublicationDate = .distantPast
    playbackTimerTickCount = 0
    clearRemoteClockHold()

    if !url.isFileURL {
      if !url.extraServer, remoteSampleContiguousExperimentEnabled,
        let following = remoteGaplessCandidate(after: resolvedIndex),
        let followingURL = following.fileURL, !followingURL.extraServer,
        isRemoteURL(requestedURL)
      {
        markPlaybackStartupStage("Preparing adjacent remote album tracks")
        return beginRemoteSampleContiguousPreparation(
          track,
          remoteURL: requestedURL,
          following: following,
          followingRemoteURL: followingURL,
          at: resolvedIndex,
          startTime: startTime,
          autoPlay: autoPlay,
          notifyTrackStarted: notifyTrackStarted,
          generation: generation
        )
      }
      markPlaybackStartupStage("Creating stable remote player")
      return loadWithRemotePlayer(
        track,
        url: url,
        at: resolvedIndex,
        startTime: startTime,
        autoPlay: autoPlay,
        notifyTrackStarted: notifyTrackStarted
      )
    }

    if gaplessDisabledForSession {
      markPlaybackStartupStage("Using compatibility player after a matrix failure")
      playbackEngineStatus = "Compatibility fallback — gapless disabled until relaunch"
      return loadWithLegacyPlayer(
        track,
        url: url,
        at: resolvedIndex,
        startTime: startTime,
        autoPlay: autoPlay,
        notifyTrackStarted: notifyTrackStarted,
        successfulStartupStage: "Compatibility playback started successfully with gapless disabled"
      )
    }

    let following = crossfadeEnabled ? nil : preloadCandidate(after: resolvedIndex)
    let remoteFollowing = following == nil
      ? remoteGaplessCandidate(after: resolvedIndex)
      : nil
    do {
      markPlaybackStartupStage("Preparing local audio engine")
      let preparationStartedAt = Date()
      gaplessEngine.setEqualizer(equalizer.configuration)
      let prepared = try gaplessEngine.prepare(
        currentTrackID: track.id,
        currentURL: url,
        startTime: startTime,
        followingTrackID: following?.id,
        followingURL: following.flatMap(playbackURL),
        preloadBudgetBytes: localPreloadBudgetBytes,
        generation: generation
      )
      gaplessEngine.volume = Float(min(max(volume, 0), 1))
      activeBackend = .gapless
      if replayGainMode == .off { gaplessEngine.setReplayGain(0) }
      currentQueueIndex = resolvedIndex
      currentTrack = track
      duration = prepared.current.duration
      engineDurations[track.id] = prepared.current.duration
      engineChannelCounts[track.id] = prepared.current.channelCount
      smartLists.rememberFormat(track, channels: Int(prepared.current.channelCount), rate: prepared.sourceSampleRate)
      audioFormatStatus = Self.audioFormatDescription(
        sourceChannels: prepared.current.channelCount,
        outputChannels: gaplessEngine.outputChannelCount
      )
      downmixRoutingStatus = gaplessEngine.downmixRoutingDescription
      ResonanceDiagnostics.shared.record(
        "playback.gapless.prepared",
        details: [
          "sourceChannels": String(prepared.current.channelCount),
          "sourceSampleRate": String(format: "%.0f", prepared.sourceSampleRate),
          "sourceFrames": String(prepared.sourceFrameLength),
          "duration": String(format: "%.3f", prepared.current.duration),
          "graphSampleRate": String(format: "%.0f", prepared.graphSampleRate),
          "outputSampleRate": String(format: "%.0f", prepared.outputSampleRate),
          "preparationMs": String(format: "%.1f", Date().timeIntervalSince(preparationStartedAt) * 1000),
          "engineRunning": String(gaplessEngine.isEngineRunning),
          "playerNodePlaying": String(gaplessEngine.isPlaying),
          "meter": String(format: "%.5f", gaplessEngine.meterLevel)
        ]
      )
      if let following, let followingSchedule = prepared.following {
        preloadedTrackID = following.id
        preloadedTrackTitle = following.title
        engineDurations[following.id] = followingSchedule.duration
        engineChannelCounts[following.id] = followingSchedule.channelCount
        if let remainingFrame = followingSchedule.remainingStartFrame {
          partialPreloadFrames[following.id] = remainingFrame
          preloadDetail = "Opening segment scheduled; remainder streams from disk"
          playbackEngineStatus = "Gapless ready — partial preload"
        } else {
          preloadDetail = "Complete next track scheduled"
          playbackEngineStatus = "Gapless ready"
        }
      } else if following != nil {
        preloadDetail = "The next file could not be opened by the gapless engine"
        playbackEngineStatus = "Next track will load normally"
      } else if remoteFollowing != nil {
        preloadDetail = "Downloading next album track"
        playbackEngineStatus = "Preparing next album track for gapless playback…"
      } else if nextQueueIndex(after: resolvedIndex) != nil {
        preloadDetail = shouldPreloadNextTrack
          ? "Next track will load normally"
          : "Preloading disabled"
        playbackEngineStatus = shouldPreloadNextTrack
          ? "Playing — next track loads normally"
          : "Gapless preload off"
      } else {
        preloadDetail = shouldPreloadNextTrack ? "End of queue" : "Preloading disabled"
        playbackEngineStatus = shouldPreloadNextTrack ? "Playing — end of queue" : "Gapless preload off"
      }
      elapsed = min(max(0, startTime), max(0, duration - 0.05))
      playbackAnchorElapsed = elapsed
      playbackAnchorDate = autoPlay ? Date() : nil
      isPlaying = autoPlay
      if autoPlay { markPlaybackRestart() }
      if !autoPlay { gaplessEngine.pause() }
      if notifyTrackStarted { pendingPlaybackStart = track.id }
      lastNowPlayingProgressUpdate = 0
      hasRecordedFirstPlaybackTick = false
      markPlaybackRuntimeStage("Publishing Lock Screen metadata")
      updateNowPlaying()
      markPlaybackRuntimeStage("Lock Screen metadata published; scheduling playback timer")
      startPlaybackTimer()
      if crossfadeEnabled {
        scheduleTrackAfterCurrentBoundary()
      } else if let remoteFollowing,
        let remoteURL = remoteFollowing.fileURL
      {
        scheduleRemoteTrackAfterCurrentBoundary(remoteFollowing, remoteURL: remoteURL)
      }
      markPlaybackRuntimeStage("Playback timer scheduled")
      markPlaybackStartupStage("Local playback started successfully")
      return true
    } catch {
      let isMatrixFailure: Bool
      if let engineError = error as? GaplessAudioEngine.EngineError,
         case .matrixConfigurationFailed = engineError {
        isMatrixFailure = true
      } else {
        isMatrixFailure = false
      }

      // Never reuse or reset an AVAudioEngine whose graph failed midway
      // through Matrix Mixer configuration. Quarantine it for this process and
      // route local playback through the stable compatibility player.
      if isMatrixFailure {
        quarantineGaplessEngineAfterMatrixFailure()
      } else {
        gaplessEngine.stop(resetEngine: true)
      }
      let failureStage = isMatrixFailure
        ? "Surround matrix failed; opening compatibility player"
        : "Local engine failed; opening compatibility player"
      markPlaybackStartupStage(failureStage)
      reportRuntimeError("Local gapless engine failed: \(error.localizedDescription)")
      playbackEngineStatus = isMatrixFailure
        ? "Compatibility fallback — gapless disabled until relaunch"
        : "Compatibility fallback"
      return loadWithLegacyPlayer(
        track,
        url: url,
        at: resolvedIndex,
        startTime: startTime,
        autoPlay: autoPlay,
        notifyTrackStarted: notifyTrackStarted,
        successfulStartupStage: isMatrixFailure
          ? "Compatibility playback started successfully after matrix failure"
          : "Compatibility playback started successfully"
      )
    }
  }

  private func loadWithLegacyPlayer(
    _ track: Track,
    url: URL,
    at targetIndex: Int,
    startTime: TimeInterval,
    autoPlay: Bool,
    notifyTrackStarted: Bool,
    successfulStartupStage: String = "Compatibility playback started successfully"
  ) -> Bool {
    do {
      let newPlayer = try AVAudioPlayer(contentsOf: url)
      newPlayer.delegate = audioDelegate
      newPlayer.isMeteringEnabled = true
      newPlayer.volume = Float(min(max(volume, 0), 1))
      newPlayer.enableRate = true
      newPlayer.rate = Float(playbackRate)
      newPlayer.prepareToPlay()
      newPlayer.currentTime = safeSeekPosition(startTime, duration: newPlayer.duration)
      if autoPlay, !newPlayer.play() {
        markPlaybackStartupStage("Compatibility player refused to start")
        reportRuntimeError("Compatibility playback could not start the selected local file.")
        clearUnplayableTrack()
        return false
      }
      audioPlayer = newPlayer
      activeBackend = .legacy
      preloadDetail = "Compatibility player does not use rolling preload"
      audioFormatStatus = "System-managed audio output"
      downmixRoutingStatus = "System-managed compatibility routing"
      currentQueueIndex = targetIndex
      currentTrack = track
      duration = newPlayer.duration
      elapsed = newPlayer.currentTime
      playbackAnchorElapsed = elapsed
      playbackAnchorDate = autoPlay ? Date() : nil
      isPlaying = autoPlay
      if autoPlay { markPlaybackRestart() }
      if notifyTrackStarted { pendingPlaybackStart = track.id }
      lastNowPlayingProgressUpdate = 0
      hasRecordedFirstPlaybackTick = false
      markPlaybackRuntimeStage("Publishing Lock Screen metadata")
      updateNowPlaying()
      markPlaybackRuntimeStage("Lock Screen metadata published; scheduling playback timer")
      startPlaybackTimer()
      markPlaybackRuntimeStage("Playback timer scheduled")
      markPlaybackStartupStage(successfulStartupStage)
      return true
    } catch {
      markPlaybackStartupStage("Compatibility playback failed")
      reportRuntimeError("Compatibility playback failed: \(error.localizedDescription)")
      clearUnplayableTrack()
      return false
    }
  }

  private func loadWithRemotePlayer(
    _ track: Track,
    url: URL,
    at targetIndex: Int,
    startTime: TimeInterval,
    autoPlay: Bool,
    notifyTrackStarted: Bool
  ) -> Bool {
    let item = makeRemoteItem(for: track, url: url)
    let experimentalGapless = remoteGaplessExperimentalEnabled
    let nextTrack = experimentalGapless ? remotePreloadCandidate(after: targetIndex) : nil
    let newPlayer = AVPlayer(playerItem: item)
    remotePlayer = newPlayer
    remoteExperimentalSession = experimentalGapless
    // A queued remote item must be allowed to start as soon as its available
    // media begins. Experimental handoff uses a separately prerolling player;
    // the stable single-item path retains AVPlayer's normal stall protection.
    newPlayer.automaticallyWaitsToMinimizeStalling = !experimentalGapless
    newPlayer.volume = Float(min(max(volume, 0), 1))
    remoteItemTracks = [ObjectIdentifier(item): track]
    remoteObserver.observe(item)
    activeBackend = .remote
    currentQueueIndex = targetIndex
    currentTrack = track
    duration = max(0, track.duration)
    elapsed = safeSeekPosition(startTime, duration: duration)
    playbackAnchorElapsed = elapsed
    playbackAnchorDate = autoPlay ? Date() : nil
    isPlaying = autoPlay
    if autoPlay { markPlaybackRestart() }
    newPlayer.rate = autoPlay ? Float(playbackRate) : 0
    preloadedTrackID = nil
    preloadedTrackTitle = nil
    remoteSeekInFlight = false
    remoteSeekRequestID &+= 1
    pendingRemoteSeekPosition = nil
    remoteEndHandledTrackID = nil
    if experimentalGapless, let nextTrack {
      preloadedTrackID = nextTrack.id
      preloadedTrackTitle = nextTrack.title
      preloadDetail = "Experimental remote gapless candidate queued"
    } else if experimentalGapless {
      preloadDetail = "Experimental remote gapless — end of queue"
    } else {
      preloadDetail = "Stable single-item remote playback"
    }
    audioFormatStatus = "Remote stream — system audio output"
    downmixRoutingStatus = "Remote stream uses system channel routing"
    networkBufferStatus = "Connecting to remote stream…"
    playbackEngineStatus = experimentalGapless
      ? "Remote gapless — connecting"
      : "Remote streaming — connecting"
    ResonanceDiagnostics.shared.record(
      "remote.player.queueConfigured",
      details: [
        "experimental": String(experimentalGapless),
        "queuedNext": String(nextTrack != nil)
      ]
    )

    if let nextTrack {
      beginRemotePreload(nextTrack, generation: playbackGeneration)
    }

    if elapsed > 0 {
      newPlayer.seek(to: CMTime(seconds: elapsed, preferredTimescale: 600))
    }
    if autoPlay {
      ResonanceDiagnostics.shared.record("remote.player.play.begin")
      if experimentalGapless {
        newPlayer.playImmediately(atRate: 1)
      } else {
        newPlayer.play()
      }
      ResonanceDiagnostics.shared.record("remote.player.play.end")
    }
    if notifyTrackStarted { pendingPlaybackStart = track.id }
    lastNowPlayingProgressUpdate = 0
    hasRecordedFirstPlaybackTick = false
    markPlaybackRuntimeStage("Publishing Lock Screen metadata")
    updateNowPlaying()
    markPlaybackRuntimeStage("Lock Screen metadata published; scheduling playback timer")
    startPlaybackTimer()
    markPlaybackRuntimeStage("Playback timer scheduled")
    markPlaybackStartupStage("Remote playback started successfully")
    return true
  }

  private func loadTrackOnCast(
    _ track: Track,
    at index: Int,
    startTime: TimeInterval,
    autoplay: Bool
  ) -> Bool {
    guard castService.isConnected, track.fileURL?.directOnly != true else { return false }
    updateElapsedFromClock()
    playbackGeneration += 1
    remoteGaplessPreparationTask?.cancel()
    remoteGaplessContinuationTask?.cancel()
    playbackTimerTask?.cancel()
    playbackTimerTask = nil
    tearDownActiveBackend()
    activeBackend = .none
    isCastingPlayback = true
    currentTrack = track
    currentQueueIndex = index
    duration = track.duration > 0 ? track.duration : duration
    elapsed = max(0, startTime)
    playbackAnchorElapsed = elapsed
    playbackAnchorDate = autoplay ? Date() : nil
    isPlaying = autoplay
    playbackEngineStatus = "Google Cast"
    preloadedTrackID = nil
    preloadedTrackTitle = nil
    preloadDetail = "Playback is handled by the Cast receiver"
    meterLevel = 0
    do {
      try castService.load(track, startTime: elapsed, autoplay: autoplay)
      castService.setVolume(volume)
      startPlaybackTimer()
      updateNowPlaying()
      ResonanceDiagnostics.shared.recordDeferred(
        "cast.playback.started",
        details: ["source": track.isRemote ? "remote" : "local", "queueIndex": String(index)]
      )
      return true
    } catch {
      isCastingPlayback = false
      isPlaying = false
      playbackAnchorDate = nil
      reportRuntimeError(source: "Google Cast", "Google Cast could not start this track. Check the receiver connection and local file access.")
      ResonanceDiagnostics.shared.recordDeferred("cast.playback.load.failed")
      return loadAndPlay(
        track,
        at: index,
        startTime: startTime,
        autoPlay: autoplay,
        notifyTrackStarted: false,
        forcePhonePlayback: true
      )
    }
  }

  private func castCurrentTrackIfNeeded() {
    guard castService.isConnected, let currentTrack, !isCastingPlayback else { return }
    updateElapsedFromClock()
    volume = castService.volume
    let position = elapsed
    let wasPlaying = isPlaying
    _ = loadTrackOnCast(currentTrack, at: currentQueueIndex, startTime: position, autoplay: wasPlaying)
  }

  private func restorePhonePlaybackAfterCast() {
    guard isCastingPlayback, let currentTrack else { return }
    let position = elapsed
    isCastingPlayback = false
    _ = loadAndPlay(
      currentTrack,
      at: currentQueueIndex,
      startTime: position,
      autoPlay: true,
      notifyTrackStarted: false
    )
  }

  private func makeRemoteItem(for track: Track, url: URL) -> AVPlayerItem {
    let asset = AVURLAsset(url: url)
    if url.extraServer { asset.resourceLoader.setDelegate(ServerMediaLoader.shared,queue:ServerMediaLoader.queue) }
    let item = AVPlayerItem(asset: asset)
    item.preferredForwardBufferDuration = remoteForwardBufferDuration(for: track)
    item.canUseNetworkResourcesForLiveStreamingWhilePaused = true
    let tap = RemotePlaybackEqualizerTap(equalizer.configuration)
    let key = ObjectIdentifier(item)
    remoteEqualizerTaps[key] = tap
    tap.onPreparationChanged = { [weak self, weak item] in
      guard let self, let item, self.activeRemotePlayer?.currentItem === item else { return }
      self.updatePlaybackVolume()
    }
    // An output-mix tap may be ignored for file-backed streams. Prefer the
    // actual audio track and reject results from replaced or discarded items.
    Task { @MainActor [weak self, weak item, weak tap] in
      let track = try? await asset.loadTracks(withMediaType: .audio).first
      guard let item, let tap, self?.remoteEqualizerTaps[key] === tap else { return }
      if let track {
        item.audioMix = tap.makeAudioMix(trackID: track.trackID)
      } else if #available(iOS 27.0, *) {
        item.audioMix = tap.makeAudioMix(trackID: 0)
      }
    }
    return item
  }

  private func clearRemotePreload() {
    remotePreloadTask?.cancel()
    remotePreloadTask = nil
    remotePreloadPlayer?.cancelPendingPrerolls()
    remotePreloadPlayer?.pause()
    if let item = remotePreloadItem { remoteEqualizerTaps.removeValue(forKey: ObjectIdentifier(item)) }
    remotePreloadPlayer?.replaceCurrentItem(with: nil)
    remotePreloadPlayer = nil
    remotePreloadItem = nil
    remotePreloadTrack = nil
    remotePreloadReady = false
  }

  private func purgeRemoteGaplessCache() {
    guard let contents = try? FileManager.default.contentsOfDirectory(
      at: remoteGaplessCacheDirectory,
      includingPropertiesForKeys: nil
    ) else { return }
    for url in contents {
      try? FileManager.default.removeItem(at: url)
    }
  }

  /// A queued AVPlayer item can be present before its decoder has been
  /// primed. Keep the next item on a separate silent player and explicitly
  /// preroll it so the boundary handoff can reuse a warmed decoder instead of
  /// starting a cold network item at the exact end of the previous one.
  private func beginRemotePreload(_ track: Track, generation: Int) {
    clearRemotePreload()
    guard remoteExperimentalSession,
      let url = track.fileURL,
      url.scheme?.lowercased() == "http" || isRemoteURL(url)
    else {
      preloadedTrackID = nil
      preloadedTrackTitle = nil
      return
    }

    let item = makeRemoteItem(for: track, url: url)
    let player = AVPlayer(playerItem: item)
    player.automaticallyWaitsToMinimizeStalling = false
    player.volume = 0
    remotePreloadPlayer = player
    remotePreloadItem = item
    remotePreloadTrack = track
    remotePreloadReady = false
    remoteItemTracks[ObjectIdentifier(item)] = track
    preloadedTrackID = track.id
    preloadedTrackTitle = track.title
    preloadDetail = "Experimental remote gapless candidate preloading"

    remotePreloadTask = Task { @MainActor [weak self] in
      for _ in 0..<300 {
        guard !Task.isCancelled,
          let self,
          self.playbackGeneration == generation,
          self.remoteExperimentalSession,
          let preloadPlayer = self.remotePreloadPlayer,
          preloadPlayer === player,
          let preloadItem = self.remotePreloadItem,
          preloadItem === item
        else { return }

        switch preloadItem.status {
        case .readyToPlay:
          preloadPlayer.preroll(atRate: 1) { [weak self, weak preloadPlayer] finished in
            Task { @MainActor [weak self, weak preloadPlayer] in
              guard let self,
                let preloadPlayer,
                self.playbackGeneration == generation,
                self.remotePreloadPlayer === preloadPlayer
              else { return }
              self.remotePreloadReady = finished
              self.preloadDetail = finished
                ? "Experimental remote gapless candidate ready"
                : "Experimental remote gapless candidate buffering"
              ResonanceDiagnostics.shared.recordDeferred(
                "remote.player.preload.ready",
                details: [
                  "finished": String(finished),
                  "likelyToKeepUp": String(preloadItem.isPlaybackLikelyToKeepUp),
                  "loadedSeconds": String(format: "%.3f", self.loadedSeconds(for: preloadItem))
                ]
              )
            }
          }
          return
        case .failed:
          self.preloadDetail = "Experimental remote gapless preload failed"
          ResonanceDiagnostics.shared.recordDeferred(
            "remote.player.preload.failed",
            details: ["reason": preloadItem.error?.localizedDescription ?? "unknown"]
          )
          return
        case .unknown:
          break
        @unknown default:
          break
        }
        try? await Task.sleep(for: .milliseconds(100))
      }

      guard !Task.isCancelled,
        let self,
        self.playbackGeneration == generation,
        self.remoteExperimentalSession,
        self.remotePreloadPlayer === player
      else { return }
      self.preloadDetail = "Experimental remote gapless preload timed out"
      ResonanceDiagnostics.shared.recordDeferred("remote.player.preload.timeout")
    }
  }

  private func loadedSeconds(for item: AVPlayerItem) -> Double {
    item.loadedTimeRanges.compactMap { value in
      let range = value.timeRangeValue
      let end = CMTimeGetSeconds(CMTimeRangeGetEnd(range))
      return end.isFinite ? end : nil
    }.max() ?? 0
  }

  fileprivate func handleRemotePlaybackFinished(_ item: AVPlayerItem) {
    guard activeBackend == .remote,
      let finishedTrack = remoteItemTracks[ObjectIdentifier(item)]
    else { return }
    guard remoteEndHandledTrackID != finishedTrack.id else { return }
    remoteEndHandledTrackID = finishedTrack.id
    ResonanceDiagnostics.shared.record(
      "remote.player.finished",
      details: [
        "generation": String(playbackGeneration),
        "experimental": String(remoteExperimentalSession)
      ]
    )
    if sleepTimerOption == .endOfTrack {
      stop()
    } else if remoteExperimentalSession {
      handleRemoteQueueBoundary(finishedTrack)
    } else if repeatMode == .one, let currentTrack {
      _ = loadAndPlay(currentTrack, at: currentQueueIndex)
    } else {
      next()
    }
  }

  private func handleRemoteQueueBoundary(_ finishedTrack: Track) {
    let finishedIndex = queue.indices.contains(currentQueueIndex) && queue[currentQueueIndex].id == finishedTrack.id
      ? currentQueueIndex : (queue.firstIndex(of:finishedTrack) ?? currentQueueIndex)

    if repeatMode == .one {
      guard let currentItem = activeRemotePlayer?.currentItem else {
        _ = loadAndPlay(finishedTrack, at: finishedIndex)
        return
      }
      currentItem.seek(
        to: .zero,
        toleranceBefore: .zero,
        toleranceAfter: .zero,
        completionHandler: nil
      )
      currentQueueIndex = finishedIndex
      currentTrack = finishedTrack
      elapsed = 0
      playbackAnchorElapsed = 0
      playbackAnchorDate = Date()
      clearRemoteClockHold()
      isPlaying = true
      remoteEndHandledTrackID = nil
      activeRemotePlayer?.playImmediately(atRate: 1)
      pendingPlaybackStart = nil
      onTrackStarted?(finishedTrack)
      updateNowPlaying()
      ResonanceDiagnostics.shared.recordDeferred(
        "remote.player.boundary.end",
        details: ["result": "repeated"]
      )
      return
    }

    guard let targetIndex = nextQueueIndex(after: finishedIndex),
      queue.indices.contains(targetIndex)
    else {
      stop()
      ResonanceDiagnostics.shared.recordDeferred(
        "remote.player.boundary.end",
        details: ["result": "stopped-at-end"]
      )
      return
    }

    let target = queue[targetIndex]
    let targetIsPreloaded = remotePreloadTrack?.id == target.id
    let targetPreloadReady = targetIsPreloaded && remotePreloadReady
    guard targetIsPreloaded,
      let targetPlayer = remotePreloadPlayer,
      let targetItem = remotePreloadItem
    else {
      ResonanceDiagnostics.shared.recordDeferred(
        "remote.player.boundary.end",
        details: [
          "result": "fallback-load",
          "preloadedTarget": String(targetIsPreloaded),
          "preloadReady": String(targetPreloadReady)
        ]
      )
      _ = loadAndPlay(target, at: targetIndex)
      return
    }

    let oldPlayer = remotePlayer
    remotePreloadTask?.cancel()
    remotePreloadTask = nil
    remotePlayer = targetPlayer
    remotePreloadPlayer = nil
    remotePreloadItem = nil
    remotePreloadTrack = nil
    remotePreloadReady = false
    remoteObserver.observe(targetItem)
    oldPlayer?.pause()
    oldPlayer?.cancelPendingPrerolls()
    if let item = oldPlayer?.currentItem { remoteEqualizerTaps.removeValue(forKey: ObjectIdentifier(item)) }
    oldPlayer?.replaceCurrentItem(with: nil)
    targetPlayer.volume = Float(min(max(volume, 0), 1))

    currentQueueIndex = targetIndex
    currentTrack = target
    duration = max(0, target.duration)
    elapsed = 0
    playbackAnchorElapsed = 0
    playbackAnchorDate = Date()
    clearRemoteClockHold()
    isPlaying = true
    remoteEndHandledTrackID = finishedTrack.id
    networkBufferStatus = "Connecting to remote stream…"
    playbackEngineStatus = targetPreloadReady
      ? "Remote gapless — ready"
      : "Remote gapless — buffering"
    // Start the newly current item before callbacks and queue maintenance can
    // do additional main-actor work at the boundary.
    targetPlayer.playImmediately(atRate: 1)
    pendingPlaybackStart = nil
    onTrackStarted?(target)
    refreshRemotePreloadAfterQueueChange()
    updateNowPlaying()
    ResonanceDiagnostics.shared.recordDeferred(
      "remote.player.boundary.end",
      details: [
        "result": "advanced",
        "queueIndex": String(targetIndex),
        "preloadedTarget": String(targetIsPreloaded),
        "preloadReady": String(targetPreloadReady)
      ]
    )
  }

  private func refreshRemotePreloadAfterQueueChange() {
    guard remoteExperimentalSession,
      remoteGaplessExperimentalEnabled,
      remotePlayer?.currentItem != nil,
      currentTrack != nil
    else { return }

    let expected = remotePreloadCandidate(after: currentQueueIndex)
    if expected?.id == preloadedTrackID,
      remotePreloadTrack?.id == expected?.id
    {
      return
    }

    clearRemotePreload()
    preloadedTrackID = nil
    preloadedTrackTitle = nil

    guard let expected, let url = playbackURL(for:expected) else {
      preloadDetail = "Experimental remote gapless — end of queue"
      return
    }

    guard url.scheme?.lowercased() == "http" || isRemoteURL(url) else {
      preloadDetail = "Experimental remote gapless — invalid next URL"
      return
    }
    beginRemotePreload(expected, generation: playbackGeneration)
  }

  private func remoteForwardBufferDuration(for track: Track) -> TimeInterval {
    let budgetBytes = max(10, networkBufferMegabytes) * 1_048_576
    if track.sourceByteSize > 0, track.duration > 0 {
      let bytesPerSecond = Double(track.sourceByteSize) / track.duration
      if bytesPerSecond > 0 {
        return min(max(8, Double(budgetBytes) / bytesPerSecond), max(8, track.duration))
      }
    }
    return min(max(15, Double(networkBufferMegabytes) * 0.75), 300)
  }

  private var networkBufferMegabytes: Int {
    let configured = UserDefaults.standard.double(forKey: "networkBufferMB")
    return Int(configured > 0 ? configured : 128)
  }

  private func updateRemoteBufferStatus() {
    guard activeBackend == .remote,
      let activeRemotePlayer,
      let item = activeRemotePlayer.currentItem
    else { return }
    let itemDuration = item.duration.seconds
    if itemDuration.isFinite, itemDuration > 0, abs(duration - itemDuration) > 0.01 {
      duration = itemDuration
      elapsed = clampedRemoteElapsed(elapsed)
      playbackAnchorElapsed = clampedRemoteElapsed(playbackAnchorElapsed)
    }

    let loadedEnd: Double = item.loadedTimeRanges.compactMap { value in
      let range = value.timeRangeValue
      let end = CMTimeGetSeconds(CMTimeRangeGetEnd(range))
      return end.isFinite ? end : nil
    }.max() ?? elapsed
    let ahead = max(0, loadedEnd - elapsed)

    let approximateMegabytes: Double? = {
      guard let track = currentTrack, track.sourceByteSize > 0, duration > 0 else { return nil }
      return min(Double(track.sourceByteSize), (ahead / duration) * Double(track.sourceByteSize)) / 1_048_576
    }()

    let now = Date()
    let shouldPublishBufferText = now.timeIntervalSince(lastRemoteBufferStatusPublicationDate) >= 0.5

    switch item.status {
    case .failed:
      if playbackEngineStatus != "Remote stream failed" {
        playbackEngineStatus = "Remote stream failed"
      }
      let failureStatus = item.error?.localizedDescription ?? "The remote player reported an error"
      if networkBufferStatus != failureStatus {
        networkBufferStatus = failureStatus
      }
      lastRemoteBufferStatusPublicationDate = now
      reportRuntimeError("Remote playback failed: \(networkBufferStatus)")
      isPlaying = false
    case .readyToPlay:
      let playbackStatus: String
      switch activeRemotePlayer.timeControlStatus {
      case .waitingToPlayAtSpecifiedRate:
        playbackStatus = "Remote streaming — buffering"
      case .playing:
        playbackStatus = "Remote streaming"
      case .paused:
        playbackStatus = isPlaying ? "Remote stream paused while buffering" : "Remote stream paused"
      @unknown default:
        playbackStatus = "Remote streaming"
      }
      if playbackEngineStatus != playbackStatus {
        if activeRemotePlayer.timeControlStatus == .playing { retryMissingCover() }
        playbackEngineStatus = playbackStatus
      }
      if shouldPublishBufferText {
        if let approximateMegabytes {
          networkBufferStatus = String(format: "%.1f MB buffered • %.0f seconds ahead", approximateMegabytes, ahead)
        } else {
          networkBufferStatus = String(format: "%.0f seconds buffered ahead", ahead)
        }
        lastRemoteBufferStatusPublicationDate = now
      }
    case .unknown:
      if playbackEngineStatus != "Remote streaming — connecting" {
        playbackEngineStatus = "Remote streaming — connecting"
      }
      if shouldPublishBufferText {
        networkBufferStatus = "Waiting for the server response…"
        lastRemoteBufferStatusPublicationDate = now
      }
    @unknown default:
      break
    }

    if item.status == .readyToPlay,
      isPlaying,
      !remoteSeekInFlight,
      activeRemotePlayer.timeControlStatus == .paused,
      duration > 0,
      elapsed >= max(0, duration - 0.35)
    {
      ResonanceDiagnostics.shared.record(
        "remote.player.endFallback",
        details: [
          "elapsed": String(format: "%.3f", elapsed),
          "duration": String(format: "%.3f", duration)
        ]
      )
      handleRemotePlaybackFinished(item)
    }
  }

  private static func loadBookmarks() -> [PlaybackBookmark] {
    guard let data = UserDefaults.standard.data(forKey: "resonance.playbackBookmarks"),
      let decoded = try? JSONDecoder().decode([PlaybackBookmark].self, from: data)
    else {
      return []
    }
    return decoded
  }

  private static func loadAudiobookAlbumKeys() -> Set<String> {
    guard let data = UserDefaults.standard.data(forKey: "resonance.audiobookAlbumKeys"),
      let decoded = try? JSONDecoder().decode([String].self, from: data)
    else {
      return []
    }
    return Set(decoded)
  }

  private static func loadAudiobookBookmarks() -> [AudiobookPlaybackBookmark] {
    guard let data = UserDefaults.standard.data(forKey: "resonance.audiobookBookmarks"),
      let decoded = try? JSONDecoder().decode([AudiobookPlaybackBookmark].self, from: data)
    else {
      return []
    }
    return limitAudiobookBookmarksPerAlbum(decoded)
  }

  private static func limitAudiobookBookmarksPerAlbum(
    _ bookmarks: [AudiobookPlaybackBookmark]
  ) -> [AudiobookPlaybackBookmark] {
    let grouped = Dictionary(grouping: bookmarks, by: \.albumKey)
    return grouped.values
      .flatMap { albumBookmarks in
        albumBookmarks.sorted { $0.createdAt > $1.createdAt }.prefix(5)
      }
      .sorted { $0.createdAt > $1.createdAt }
  }

  private func persistBookmarks() {
    if let data = try? JSONEncoder().encode(bookmarks) {
      UserDefaults.standard.set(data, forKey: "resonance.playbackBookmarks")
    }
  }

  private func persistAudiobookAlbumKeys() {
    if let data = try? JSONEncoder().encode(audiobookSelection.marked.sorted()) {
      UserDefaults.standard.set(data, forKey: "resonance.audiobookAlbumKeys")
    }
    UserDefaults.standard.set(audiobookSelection.excluded.sorted(), forKey: "resonance.localAudiobookExclusions")
    UserDefaults.standard.set(audiobookSelection.remoteExcluded.sorted(), forKey: "resonance.remoteAudiobookExclusions")
  }

  private func persistAudiobookBookmarks() {
    if let data = try? JSONEncoder().encode(audiobookBookmarks) {
      UserDefaults.standard.set(data, forKey: "resonance.audiobookBookmarks")
    }
  }

  private func saveAudiobookBookmarkIfNeeded() {
    guard let currentTrack,
      duration > 1,
      isAudiobook(currentTrack)
    else { return }

    let roundedTime = min(max(0, elapsed.rounded()), max(0, duration - 0.5))
    guard roundedTime >= 1, roundedTime < duration - 0.5 else { return }
    let albumKey = audiobookAlbumKey(for: currentTrack)
    audiobookBookmarks.insert(
      AudiobookPlaybackBookmark(
        albumKey: albumKey,
        trackID: currentTrack.id,
        time: roundedTime
      ),
      at: 0
    )
    let albumBookmarks = audiobookBookmarks
      .filter { $0.albumKey == albumKey }
      .sorted { $0.createdAt > $1.createdAt }
    let retainedIDs = Set(albumBookmarks.prefix(5).map(\.id))
    audiobookBookmarks = audiobookBookmarks
      .filter { $0.albumKey != albumKey || retainedIDs.contains($0.id) }
      .sorted { $0.createdAt > $1.createdAt }
    persistAudiobookBookmarks()
  }

  private func applyPlaybackRate() {
    let effectiveRate = isCurrentAudiobook ? Float(playbackRate) : 1
    switch activeBackend {
    case .gapless:
      gaplessEngine.rate = effectiveRate
    case .legacy:
      audioPlayer?.enableRate = true
      audioPlayer?.rate = effectiveRate
    case .remote:
      guard let remotePlayer else { return }
      if isPlaying {
        remotePlayer.playImmediately(atRate: effectiveRate)
      } else {
        remotePlayer.rate = 0
      }
    case .none:
      break
    }
  }

  private func uniqueTracks(_ tracks: [Track]) -> [Track] {
    var seen = Set<UUID>()
    return tracks.filter { seen.insert($0.id).inserted }
  }

  private func artworkSource(for track: Track) -> Track? {
    if indexedArtworkSourceRevision != artworkSourceRevision {
      artworkSourcesByAlbum.removeAll(keepingCapacity: true)
      for candidate in queue + sourceQueue where candidate.artworkData != nil {
        let key = artworkSourceKey(album: candidate.album, albumArtist: candidate.albumArtist)
        if artworkSourcesByAlbum[key] == nil {
          artworkSourcesByAlbum[key] = candidate
        }
      }
      indexedArtworkSourceRevision = artworkSourceRevision
    }
    return artworkSourcesByAlbum[artworkSourceKey(album: track.album, albumArtist: track.albumArtist)]
  }

  private func artworkSourceKey(album: String, albumArtist: String) -> String {
    "\(album.lowercased())\u{1F}\(albumArtist.lowercased())"
  }

  private var crossfadeEnabled: Bool { UserDefaults.standard.bool(forKey: "crossfade_enabled") }
  private var overlapIndex: Int?
  private var stagedIndex: Int?
  private var overlapPromoted = false
  private var fadeSeconds: Double {
    Double(min(15, max(1, UserDefaults.standard.object(forKey: "crossfade_duration") as? Int ?? 5)))
  }

  private func canFade(to track: Track, manual: Bool = false) -> Bool {
    guard crossfadeEnabled, playbackRate == 1, duration.isFinite, duration >= 1,
          let currentTrack, currentTrack.id != track.id,
          !isAudiobook(currentTrack), !isAudiobook(track), repeatMode != .one,
          sleepTimerOption != .endOfTrack else { return false }
    let defaults = UserDefaults.standard
    if manual && !defaults.bool(forKey: "crossfade_on_skip") { return false }
    if !shuffleEnabled, defaults.object(forKey: "crossfade_preserve_albums") as? Bool ?? true,
       isSameAlbum(currentTrack, track), !track.album.isEmpty, currentTrack.trackNumber > 0 {
      if track.discNumber == currentTrack.discNumber && track.trackNumber == currentTrack.trackNumber + 1 { return false }
      if track.discNumber == currentTrack.discNumber + 1 && track.trackNumber == 1 { return false }
    }
    return true
  }

  private func stageFade(_ candidate: Track, url: URL, index: Int) -> Bool {
    guard let staged = try? gaplessEngine.stageOverlap(url: url, trackID: candidate.id, generation: playbackGeneration), staged.duration >= 1 else { return false }
    stagedIndex = index
    engineDurations[candidate.id] = staged.duration
    engineChannelCounts[candidate.id] = staged.channelCount
    preloadedTrackID = candidate.id
    preloadedTrackTitle = candidate.title
    preloadDetail = "Crossfade ready"
    return true
  }

  @discardableResult
  private func beginFade(to index: Int, manual: Bool) -> Bool {
    guard activeBackend == .gapless, isPlaying, overlapIndex == nil,
          queue.indices.contains(index), gaplessEngine.canOverlap else { return false }
    let track = queue[index]
    guard canFade(to: track, manual: manual) else { return false }
    if manual && stagedIndex != index {
      guard let url = playbackURL(for: track), url.isFileURL,
            stageFade(track, url: url, index: index) else { return false }
    }
    guard stagedIndex == index, track.id == preloadedTrackID,
          let length = engineDurations[track.id] else { return false }
    let planned = min(fadeSeconds, duration * 0.45, length * 0.45)
    let remaining = duration - elapsed
    guard (manual || remaining <= planned), remaining > 0.2 else { return false }
    let span = min(planned, remaining)
    let tags = track.replayGain ?? (followingGain?.id == track.id ? followingGain?.tags : nil)
    let gain = tags?.decibels(for: replayGainMode) ?? 0
    let generation = playbackGeneration
    let started = gaplessEngine.beginOverlap(seconds: span, gain: gain) {
      [weak self] finished, position in
      Task { @MainActor [weak self] in
        guard let self, self.playbackGeneration == generation, self.overlapIndex == index else { return }
        self.commitFade(at: index, position: position)
        if finished {
          self.gaplessEngine.endOverlap()
          self.overlapIndex = nil
          self.overlapPromoted = false
          if self.currentQueueIndex > 80 { self.scheduleRadio() }
          self.scheduleTrackAfterCurrentBoundary()
        }
      }
    }
    if started {
      overlapIndex = index
      stagedIndex = nil
      ResonanceDiagnostics.shared.recordDeferred("playback.crossfade.begin", details: ["seconds": String(span)])
    }
    return started
  }

  private func commitFade(at index: Int, position: Double) {
    guard !overlapPromoted, queue.indices.contains(index) else { return }
    overlapPromoted = true
    gaplessEngine.promoteOverlap()
    let track = queue[index]
    currentQueueIndex = index
    currentTrack = track
    duration = engineDurations[track.id] ?? track.duration
    elapsed = position
    playbackAnchorElapsed = elapsed
    playbackAnchorDate = isPlaying ? Date() : nil
    lastNowPlayingProgressUpdate = 0
    preloadedTrackID = nil
    preloadedTrackTitle = nil
    pendingPlaybackStart = nil
    onTrackStarted?(track)
    updateNowPlaying()
  }

  func transitionsChanged() {
    if activeBackend == .remote { refreshRemoteGaplessConfiguration() }
    else { refreshPlaybackConfiguration() }
  }

  private var shouldPreloadNextTrack: Bool {
    if crossfadeEnabled { return true }
    let defaults = UserDefaults.standard
    if defaults.object(forKey: "preloadNextTrack") == nil { return true }
    return defaults.bool(forKey: "preloadNextTrack")
  }

  private var localPreloadBudgetBytes: Int64 {
    let configured = UserDefaults.standard.double(forKey: "localBufferMB")
    let megabytes = configured > 0 ? configured : 64
    return Int64(megabytes * 1_048_576)
  }

  private func nextQueueIndex(after index: Int) -> Int? {
    let next = index + 1
    if queue.indices.contains(next) { return next }
    if repeatMode == .all, !queue.isEmpty { return 0 }
    return nil
  }

  private func preloadQueueIndex(after index: Int) -> Int? {
    if repeatMode == .one, queue.indices.contains(index) { return index }
    return nextQueueIndex(after: index)
  }

  private func preloadCandidate(after index: Int) -> Track? {
    guard shouldPreloadNextTrack,
      let candidateIndex = preloadQueueIndex(after: index),
      queue.indices.contains(candidateIndex)
    else { return nil }
    let candidate = queue[candidateIndex]
    guard let url = playbackURL(for: candidate),
      url.isFileURL,
      FileManager.default.fileExists(atPath: url.path)
    else {
      return nil
    }
    return candidate
  }

  private func remotePreloadCandidate(after index: Int) -> Track? {
    guard remoteGaplessExperimentalEnabled,
      shouldPreloadNextTrack,
      let candidateIndex = preloadQueueIndex(after: index),
      queue.indices.contains(candidateIndex)
    else { return nil }
    let candidate = queue[candidateIndex]
    guard let url = candidate.fileURL,
      url.scheme?.lowercased() == "http" || isRemoteURL(url)
    else { return nil }
    return candidate
  }

  private static func audioFormatDescription(
    sourceChannels: AVAudioChannelCount,
    outputChannels: AVAudioChannelCount
  ) -> String {
    if sourceChannels > outputChannels {
      return "\(sourceChannels)-channel source → stereo downmix"
    }
    if sourceChannels == 1 { return "Mono source → stereo output" }
    return "Stereo output"
  }

  private func safeSeekPosition(_ requested: Double, duration: Double) -> Double {
    guard duration.isFinite, duration > 0 else { return 0 }
    // A user seek must be allowed to reach the real endpoint. Natural remote
    // completion is separately guarded by remoteSeekInFlight and the end
    // fallback, so an artificial endpoint offset only makes the scrubber lie.
    return min(max(0, requested), duration)
  }

  private func clampedRemoteElapsed(_ requested: Double) -> Double {
    guard requested.isFinite else { return max(0, elapsed) }
    guard duration.isFinite, duration > 0 else { return max(0, requested) }
    return min(max(0, requested), duration)
  }

  private func clearRemoteClockHold() {
    remoteClockHoldPosition = nil
    remoteClockHoldStartedAt = nil
    remoteClockHoldWasPlaying = false
  }

  private func updateElapsedFromClock() {
    if isCastingPlayback {
      let position = castService.currentPosition
      if position.isFinite { elapsed = max(0, position) }
      return
    }
    switch activeBackend {
    case .gapless:
      guard isPlaying, let playbackAnchorDate else { return }
      let effectiveRate = isCurrentAudiobook ? playbackRate : 1
      elapsed = min(
        duration,
        playbackAnchorElapsed
          + Date().timeIntervalSince(playbackAnchorDate) * effectiveRate
      )
    case .legacy:
      if let audioPlayer { elapsed = audioPlayer.currentTime }
    case .remote:
      if let holdPosition = remoteClockHoldPosition,
        let holdStartedAt = remoteClockHoldStartedAt
      {
        let holdAge = Date().timeIntervalSince(holdStartedAt)
        if holdAge < remoteClockHoldDuration {
          let heldElapsed = remoteClockHoldWasPlaying
            ? holdPosition + max(0, holdAge)
            : holdPosition
          elapsed = clampedRemoteElapsed(heldElapsed)
          return
        }
        clearRemoteClockHold()
      }
      if let activeRemotePlayer, !remoteSeekInFlight {
        let seconds = activeRemotePlayer.currentTime().seconds
        if seconds.isFinite { elapsed = clampedRemoteElapsed(seconds) }
      }
    case .none:
      break
    }
  }

  private func refreshPreloadedTrackAfterQueueChange() {
    switch activeBackend {
    case .remote:
      refreshRemotePreloadAfterQueueChange()
    case .gapless:
      guard let currentTrack else { return }
      let expected = preloadCandidate(after: currentQueueIndex)?.id
      guard crossfadeEnabled || expected != preloadedTrackID else { return }
      updateElapsedFromClock()
      let wasPlaying = isPlaying
      _ = loadAndPlay(
        currentTrack,
        at: currentQueueIndex,
        startTime: elapsed,
        autoPlay: wasPlaying,
        notifyTrackStarted: false
      )
    case .legacy, .none:
      break
    }
  }

  private func handleGaplessTrackFinished(trackID: UUID, generation: Int) {
    guard generation == playbackGeneration,
      overlapIndex == nil, activeBackend == .gapless,
      currentTrack?.id == trackID
    else { return }

    if sleepTimerOption == .endOfTrack {
      stop()
      return
    }

    let targetIndex: Int?
    if repeatMode == .one {
      targetIndex = currentQueueIndex
    } else {
      targetIndex = nextQueueIndex(after: currentQueueIndex)
    }

    let hasPreloadedTarget = targetIndex.flatMap { index in
      queue.indices.contains(index) ? queue[index].id == preloadedTrackID : nil
    } ?? false
    ResonanceDiagnostics.shared.record(
      "playback.gapless.boundary.begin",
      details: [
        "queueIndex": String(currentQueueIndex),
        "targetAvailable": String(targetIndex != nil),
        "preloadedTarget": String(hasPreloadedTarget),
        "repeatMode": repeatMode.rawValue
      ]
    )

    guard let targetIndex, queue.indices.contains(targetIndex) else {
      stop()
      ResonanceDiagnostics.shared.record(
        "playback.gapless.boundary.end",
        details: ["result": "stopped-at-end"]
      )
      return
    }

    let target = queue[targetIndex]
    guard stagedIndex == nil, preloadedTrackID == target.id else {
      ResonanceDiagnostics.shared.record(
        "playback.gapless.boundary.end",
        details: ["result": "fallback-load"]
      )
      _ = loadAndPlay(target, at: targetIndex)
      return
    }

    currentQueueIndex = targetIndex
    currentTrack = target
    duration = engineDurations[target.id] ?? max(0, target.duration)
    if let channels = engineChannelCounts[target.id] {
      smartLists.rememberFormat(target, channels: Int(channels))
      audioFormatStatus = Self.audioFormatDescription(
        sourceChannels: channels,
        outputChannels: gaplessEngine.outputChannelCount
      )
      downmixRoutingStatus = gaplessEngine.downmixRoutingDescription
    }
    elapsed = 0
    playbackAnchorElapsed = 0
    playbackAnchorDate = isPlaying ? Date() : nil
    lastNowPlayingProgressUpdate = 0
    preloadedTrackID = nil
    preloadedTrackTitle = nil

    if let remainingStartFrame = partialPreloadFrames.removeValue(forKey: target.id),
      let targetURL = playbackURL(for: target)
    {
      do {
        _ = try gaplessEngine.appendRemainder(
          trackID: target.id,
          url: targetURL,
          startingFrame: remainingStartFrame,
          generation: playbackGeneration
        )
        preloadDetail = "Large track is streaming after its preloaded opening segment"
      } catch {
        playbackEngineStatus = "Partial preload continuation failed"
      }
    }

    pendingPlaybackStart = nil
    onTrackStarted?(target)
    scheduleTrackAfterCurrentBoundary()
    updateNowPlaying()
    ResonanceDiagnostics.shared.record(
      "playback.gapless.boundary.end",
      details: ["result": "advanced"]
    )
  }

  private func scheduleTrackAfterCurrentBoundary() {
    guard activeBackend == .gapless else { return }

    if let candidate = preloadCandidate(after: currentQueueIndex),
      let url = playbackURL(for: candidate)
    {
      if canFade(to: candidate), let index = nextQueueIndex(after: currentQueueIndex),
         stageFade(candidate, url: url, index: index) { return }
      scheduleLocalTrackAfterCurrentBoundary(candidate, url: url)
      return
    }

    if remoteSampleContiguousExperimentEnabled,
      let candidate = remoteGaplessCandidate(after: currentQueueIndex),
      let remoteURL = candidate.fileURL
    {
      scheduleRemoteTrackAfterCurrentBoundary(candidate, remoteURL: remoteURL)
      return
    }

    let hasNextTrack = nextQueueIndex(after: currentQueueIndex) != nil
    preloadedTrackID = nil
    preloadedTrackTitle = nil
    preloadDetail = hasNextTrack && shouldPreloadNextTrack
      ? "Next track will load normally"
      : (shouldPreloadNextTrack ? "End of queue" : "Preloading disabled")
    playbackEngineStatus = hasNextTrack && shouldPreloadNextTrack
      ? "Playing — next track loads normally"
      : (shouldPreloadNextTrack ? "Playing — end of queue" : "Gapless preload off")
  }

  private func scheduleLocalTrackAfterCurrentBoundary(_ candidate: Track, url: URL) {
    do {
      let scheduled = try gaplessEngine.appendPreloaded(
        trackID: candidate.id,
        url: url,
        preloadBudgetBytes: localPreloadBudgetBytes,
        generation: playbackGeneration
      )
      engineDurations[candidate.id] = scheduled.duration
      engineChannelCounts[candidate.id] = scheduled.channelCount
      preloadedTrackID = candidate.id
      preloadedTrackTitle = candidate.title
      if let remainingFrame = scheduled.remainingStartFrame {
        partialPreloadFrames[candidate.id] = remainingFrame
        preloadDetail = "Opening segment scheduled; remainder streams from disk"
        playbackEngineStatus = "Gapless ready — partial preload"
        ResonanceDiagnostics.shared.record(
          "playback.gapless.preload",
          details: ["result": "partial"]
        )
      } else {
        partialPreloadFrames[candidate.id] = nil
        preloadDetail = "Complete next track scheduled"
        playbackEngineStatus = "Gapless ready"
        ResonanceDiagnostics.shared.record(
          "playback.gapless.preload",
          details: ["result": "complete"]
        )
      }
    } catch {
      preloadedTrackID = nil
      preloadedTrackTitle = nil
      preloadDetail = "The next file could not be opened by the gapless engine"
      playbackEngineStatus = "Next track will load normally"
      ResonanceDiagnostics.shared.record(
        "playback.gapless.preload",
        details: ["result": "failed"]
      )
    }
  }

  private func scheduleRemoteTrackAfterCurrentBoundary(_ candidate: Track, remoteURL: URL) {
    remoteGaplessContinuationTask?.cancel()
    let generation = playbackGeneration
    preloadDetail = "Downloading next album track"
    playbackEngineStatus = "Preparing next album track for gapless playback…"
    remoteGaplessContinuationTask = Task { @MainActor [weak self] in
      guard let self else { return }
      do {
        let cachedURL = try await self.cacheRemoteTrack(candidate, remoteURL: remoteURL)
        try Task.checkCancellation()
        guard self.playbackGeneration == generation,
          self.activeBackend == .gapless
        else { return }

        self.remoteGaplessPreparedURLs[candidate.id] = cachedURL
        if self.canFade(to: candidate), let index = self.nextQueueIndex(after: self.currentQueueIndex),
           self.stageFade(candidate, url: cachedURL, index: index) {
          self.remoteGaplessContinuationTask = nil
          return
        }
        let scheduled = try self.gaplessEngine.appendPreloaded(
          trackID: candidate.id,
          url: cachedURL,
          preloadBudgetBytes: self.localPreloadBudgetBytes,
          generation: generation
        )
        self.remoteGaplessPreparedURLs[candidate.id] = cachedURL
        self.engineDurations[candidate.id] = scheduled.duration
        self.engineChannelCounts[candidate.id] = scheduled.channelCount
        self.preloadedTrackID = candidate.id
        self.preloadedTrackTitle = candidate.title
        self.remoteGaplessContinuationTask = nil
        if let remainingFrame = scheduled.remainingStartFrame {
          self.partialPreloadFrames[candidate.id] = remainingFrame
          self.preloadDetail = "Opening segment scheduled; remainder streams from disk"
          self.playbackEngineStatus = "Gapless ready — partial preload"
          ResonanceDiagnostics.shared.recordDeferred(
            "remote.gapless.preload",
            details: ["result": "partial"]
          )
        } else {
          self.partialPreloadFrames[candidate.id] = nil
          self.preloadDetail = "Complete next album track scheduled"
          self.playbackEngineStatus = "Gapless ready — album continues"
          ResonanceDiagnostics.shared.recordDeferred(
            "remote.gapless.preload",
            details: ["result": "complete"]
          )
        }
      } catch is CancellationError {
        self.remoteGaplessContinuationTask = nil
      } catch {
        guard self.playbackGeneration == generation else { return }
        self.remoteGaplessContinuationTask = nil
        self.preloadedTrackID = nil
        self.preloadedTrackTitle = nil
        self.preloadDetail = "Next track will load normally"
        self.playbackEngineStatus = "Next track will load normally"
        ResonanceDiagnostics.shared.recordDeferred(
          "remote.gapless.preload",
          details: ["result": "failed"]
        )
      }
    }
  }

  private func clearUnplayableTrack() {
    if !playbackStartupDiagnostic.contains("failed") {
      markPlaybackStartupStage("Playback request rejected as unplayable")
    }
    playbackGeneration += 1
    playbackTimerTask?.cancel()
    playbackTimerTask = nil
    remoteGaplessPreparationTask?.cancel()
    remoteGaplessPreparationTask = nil
    remoteGaplessContinuationTask?.cancel()
    remoteGaplessContinuationTask = nil
    tearDownActiveBackend()
    activeBackend = .none
    currentTrack = nil
    isPlaying = false
    elapsed = 0
    duration = 0
    meterLevel = 0
    playbackAnchorDate = nil
    playbackAnchorElapsed = 0
    preloadedTrackID = nil
    preloadedTrackTitle = nil
    preloadDetail = "No track preloaded"
    audioFormatStatus = "Stereo output ready"
    downmixRoutingStatus = "Automatic stereo routing"
    engineDurations.removeAll()
    engineChannelCounts.removeAll()
    partialPreloadFrames.removeAll()
    networkBufferStatus = "No remote stream active"
    playbackEngineStatus = "Unable to play this file"
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
  }

  private func startPlaybackTimer() {
    playbackTimerTask?.cancel()
    playbackTimerTickCount = 0
    ResonanceDiagnostics.shared.recordDeferred("playback.timer.created")
    playbackTimerTask = Task { @MainActor [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled, let self else { return }
        self.updatePlaybackClockAndMeters()
      }
    }
  }

  private func updatePlaybackClockAndMeters() {
    playbackTimerTickCount += 1
    let shouldLogTick = playbackTimerTickCount <= 3
    if shouldLogTick {
      ResonanceDiagnostics.shared.recordDeferred(
        "playback.timer.tick.begin",
        details: ["tick": String(playbackTimerTickCount)]
      )
    }
    let previousElapsed = elapsed
    updateElapsedFromClock()
    // Loading or buffering alone is not a play. Deck promotions report their own transition.
    if let pendingPlaybackStart, let track = currentTrack, track.id == pendingPlaybackStart,
       isPlaying, elapsed > previousElapsed,
       activeBackend != .remote || activeRemotePlayer?.timeControlStatus == .playing {
      self.pendingPlaybackStart = nil
      onTrackStarted?(track)
    }

    switch activeBackend {
    case .gapless:
      if let stagedIndex { beginFade(to: stagedIndex, manual: false) }
      if shouldLogTick { ResonanceDiagnostics.shared.recordDeferred("playback.timer.gapless.begin") }
      meterLevel = isPlaying ? gaplessEngine.meterLevel : 0.08
      if shouldLogTick {
        ResonanceDiagnostics.shared.recordDeferred(
          "playback.timer.gapless.end",
          details: [
            "meter": String(format: "%.5f", gaplessEngine.meterLevel),
            "engineRunning": String(gaplessEngine.isEngineRunning),
            "playerNodePlaying": String(gaplessEngine.isPlaying)
          ]
        )
      }
    case .legacy:
      if shouldLogTick { ResonanceDiagnostics.shared.recordDeferred("playback.timer.legacy.begin") }
      if let audioPlayer {
        audioPlayer.updateMeters()
        let decibels = audioPlayer.averagePower(forChannel: 0)
        let linear = pow(10.0, Double(decibels) / 20.0)
        meterLevel = audioPlayer.isPlaying ? min(1, max(0.06, linear * 4.5)) : 0.08
      }
      if shouldLogTick { ResonanceDiagnostics.shared.recordDeferred("playback.timer.legacy.end") }
    case .remote:
      if shouldLogTick { ResonanceDiagnostics.shared.recordDeferred("playback.timer.remoteBuffer.begin") }
      updateRemoteBufferStatus()
      if shouldLogTick { ResonanceDiagnostics.shared.recordDeferred("playback.timer.remoteBuffer.end") }
      meterLevel = isPlaying ? 0.24 + (sin(elapsed * 3.7) + 1) * 0.12 : 0.08
    case .none:
      meterLevel = isCastingPlayback ? 0.08 : 0
    }

    if !hasRecordedFirstPlaybackTick {
      hasRecordedFirstPlaybackTick = true
      markPlaybackRuntimeStage("First playback timer tick completed")
    }

    if abs(elapsed - lastNowPlayingProgressUpdate) >= 0.8 {
      lastNowPlayingProgressUpdate = elapsed
      if shouldLogTick { ResonanceDiagnostics.shared.recordDeferred("playback.timer.nowPlayingProgress.begin") }
      updateNowPlayingProgress()
      if shouldLogTick { ResonanceDiagnostics.shared.recordDeferred("playback.timer.nowPlayingProgress.end") }
    }
    if shouldLogTick { ResonanceDiagnostics.shared.recordDeferred("playback.timer.tick.end") }
  }

  fileprivate func handlePlaybackFinished(_ finishedPlayer: AVAudioPlayer, successfully: Bool) {
    guard activeBackend == .legacy, let audioPlayer, finishedPlayer === audioPlayer else { return }

    if sleepTimerOption == .endOfTrack {
      stop()
    } else if repeatMode == .one, let currentTrack {
      _ = loadAndPlay(currentTrack, at: currentQueueIndex)
    } else {
      next()
    }
  }

  fileprivate func handleDecodeError(_ failedPlayer: AVAudioPlayer, error: Error?) {
    guard activeBackend == .legacy, let audioPlayer, failedPlayer === audioPlayer else { return }
    reportRuntimeError("Audio decode failed: \(error?.localizedDescription ?? "Unknown decoder error")")
    clearUnplayableTrack()
  }

  private func configureSession() {
    do {
      try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
      try AVAudioSession.sharedInstance().setActive(true)
    } catch {
      reportRuntimeError(source: "Audio Session", "Audio session setup failed: \(error.localizedDescription)")
    }
  }

  private func observeAudioRouteChanges() {
    audioRouteObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.routeChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] notification in
      let previousRoute = notification.userInfo?[AVAudioSessionRouteChangePreviousRouteKey]
        as? AVAudioSessionRouteDescription
      let reason = (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue
      Task { @MainActor in
        self?.handleAudioRouteChange(previousRoute: previousRoute, reason: reason)
      }
    }
  }

  private func observeAudioInterruptions() {
    let session = AVAudioSession.sharedInstance()
    audioInterruptionObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification,
      object: session,
      queue: .main
    ) { [weak self] notification in
      Task { @MainActor in self?.handleAudioInterruption(notification) }
    }
    if #available(iOS 27.0, *) {
      audioSessionInactiveObserver = NotificationCenter.default.addObserver(
        forName: AVAudioSession.didBecomeInactiveNotification,
        object: session,
        queue: .main
      ) { [weak self] notification in
        guard let context = notification.userInfo?[AVAudioSession.deactivationContextKey]
          as? AVAudioSession.DeactivationContext else {
          ResonanceDiagnostics.shared.recordDeferred("audio.session.lifecycle.inactive", details: [
            "context": "missing"
          ])
          return
        }
        Task { @MainActor in
          switch context.source {
          case .system:
            ResonanceDiagnostics.shared.recordDeferred("audio.session.lifecycle.inactive", details: [
              "source": "system",
              "hasInterruptionContext": String(context.interruptionContext != nil)
            ])
            self?.captureInterruptedPlayback(event: "session-became-inactive")
          case .app:
            ResonanceDiagnostics.shared.recordDeferred("audio.session.lifecycle.inactive", details: [
              "source": "app"
            ])
          @unknown default:
            ResonanceDiagnostics.shared.recordDeferred("audio.session.lifecycle.inactive", details: [
              "source": "unknown"
            ])
          }
        }
      }
      audioSessionActiveObserver = NotificationCenter.default.addObserver(
        forName: AVAudioSession.didBecomeActiveNotification,
        object: session,
        queue: .main
      ) { _ in
        ResonanceDiagnostics.shared.recordDeferred("audio.session.lifecycle.active")
      }
      audioResumptionRecommendationObserver = NotificationCenter.default.addObserver(
        forName: AVAudioSession.resumptionRecommendationNotification,
        object: session,
        queue: .main
      ) { [weak self] notification in
        guard let context = notification.userInfo?[AVAudioSession.resumptionContextKey]
          as? AVAudioSession.ResumptionContext else {
          ResonanceDiagnostics.shared.recordDeferred("audio.session.resumption_recommendation", details: [
            "result": "missing-context"
          ])
          return
        }
        Task { @MainActor in
          switch context.recommendation {
          case .shouldResume:
            ResonanceDiagnostics.shared.recordDeferred("audio.session.resumption_recommendation", details: [
              "recommendation": "should-resume",
              "hasSavedIntent": String(self?.interruptedPlayback != nil)
            ])
            guard let self, self.interruptedPlayback != nil else { return }
            guard self.resumePlaybackAfterAudioChangeEnabled else {
              self.interruptedPlayback = nil
              self.interruptionSystemAllowsResume = false
              self.endInterruptionBackgroundTask(reason: "resume-disabled")
              return
            }
            self.interruptionSystemAllowsResume = true
            self.scheduleInterruptionRecovery(reason: "system-resumption-recommendation")
          case .shouldNotResume:
            ResonanceDiagnostics.shared.recordDeferred("audio.session.resumption_recommendation", details: [
              "recommendation": "should-not-resume",
              "hasSavedIntent": String(self?.interruptedPlayback != nil)
            ])
            guard let self else { return }
            self.interruptedPlayback = nil
            self.interruptionSystemAllowsResume = false
            self.interruptionRecoveryTask?.cancel()
            self.interruptionRecoveryTask = nil
            self.endInterruptionBackgroundTask(reason: "system-recommended-no-resume")
          @unknown default:
            ResonanceDiagnostics.shared.recordDeferred("audio.session.resumption_recommendation", details: [
              "recommendation": "unknown"
            ])
          }
        }
      }
    }
    secondaryAudioHintObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.silenceSecondaryAudioHintNotification,
      object: AVAudioSession.sharedInstance(),
      queue: .main
    ) { [weak self] notification in
      let raw = notification.userInfo?[AVAudioSessionSilenceSecondaryAudioHintTypeKey] as? UInt
      let type = raw.flatMap(AVAudioSession.SilenceSecondaryAudioHintType.init(rawValue:))
      Task { @MainActor in
        guard let self else { return }
        let hint = AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint
        ResonanceDiagnostics.shared.recordDeferred("audio.session.secondary_audio_hint", details: [
          "event": type == .begin ? "begin" : (type == .end ? "end" : "unknown"),
          "silenced": String(hint),
          "hasSavedIntent": String(self.interruptedPlayback != nil)
        ])
        if type == .end { self.scheduleInterruptionRecovery(reason: "secondary-audio-hint-ended") }
      }
    }
  }

  private func handleAudioInterruption(_ notification: Notification) {
    guard let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: rawType) else {
      ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.invalid")
      return
    }

    switch type {
    case .began:
      captureInterruptedPlayback(event: "legacy-interruption-began")
    case .ended:
      let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
      let systemShouldResume = AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume)
      if #available(iOS 27.0, *) {
        ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.legacy_end_ignored", details: [
          "systemShouldResume": String(systemShouldResume),
          "reason": "use-resumption-recommendation"
        ])
        return
      }
      interruptionSystemAllowsResume = systemShouldResume
      let anotherAppOwnsAudio = AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint
      guard let interruptedPlayback else {
        endInterruptionBackgroundTask(reason: "no-saved-playback")
        ResonanceDiagnostics.shared.recordDeferred(
          "audio.session.interruption.ended",
          details: [
            "systemShouldResume": String(systemShouldResume),
            "anotherAppOwnsAudio": String(anotherAppOwnsAudio),
            "resumeEnabled": String(resumePlaybackAfterAudioChangeEnabled),
            "eligible": "false",
            "reason": "no-saved-playback"
          ]
        )
        return
      }
      guard resumePlaybackAfterAudioChangeEnabled else {
        self.interruptedPlayback = nil
        interruptionSystemAllowsResume = false
        endInterruptionBackgroundTask(reason: "resume-disabled")
        ResonanceDiagnostics.shared.recordDeferred(
          "audio.session.interruption.ended",
          details: ["eligible": "false", "reason": "setting-disabled"]
        )
        return
      }
      let eligible = currentTrack?.id == interruptedPlayback.trackID
        && playbackGeneration == interruptedPlayback.playbackGeneration
        && playbackControlIntentGeneration == interruptedPlayback.controlIntentGeneration
      ResonanceDiagnostics.shared.recordDeferred(
        "audio.session.interruption.ended",
        details: [
          "systemShouldResume": String(systemShouldResume),
          "eligible": String(eligible),
          "resumePolicy": eligible ? "saved-playback-intent" : "blocked-by-user-or-track-change",
          "generation": String(playbackGeneration)
        ]
      )
      if eligible {
        scheduleInterruptionRecovery(reason: systemShouldResume ? "interruption-ended-system-resume" : "interruption-ended")
      } else {
        interruptionRecoveryTask?.cancel()
        self.interruptedPlayback = nil
        interruptionSystemAllowsResume = false
        endInterruptionBackgroundTask(reason: "playback-intent-changed")
      }
    @unknown default:
      ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.unknown")
    }
  }

  private func captureInterruptedPlayback(event: String) {
    guard interruptedPlayback == nil else {
      ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.duplicate_begin", details: [
        "event": event, "savedIntent": "true"
      ])
      return
    }
    interruptionRecoveryTask?.cancel()
    interruptionRecoveryTask = nil
    interruptionRecoveryGeneration &+= 1
    interruptionSystemAllowsResume = false
    guard isPlaying, let currentTrack else {
      ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.began", details: [
        "event": event,
        "wasPlaying": "false",
        "resumeEnabled": String(resumePlaybackAfterAudioChangeEnabled)
      ])
      return
    }
    let trackID = currentTrack.id
    let generation = playbackGeneration
    let resumeEnabled = resumePlaybackAfterAudioChangeEnabled
    pause()
    interruptedPlayback = resumeEnabled
      ? (trackID, generation, playbackControlIntentGeneration)
      : nil
    if resumeEnabled {
      beginInterruptionBackgroundTask()
    } else {
      endInterruptionBackgroundTask(reason: "resume-disabled")
    }
    ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.began", details: [
      "event": event,
      "wasPlaying": "true",
      "resumeEnabled": String(resumeEnabled),
      "savedPlaybackIntent": String(resumeEnabled),
      "backend": activeBackendLabel,
      "generation": String(generation),
      "controlIntentGeneration": String(playbackControlIntentGeneration)
    ])
  }

  private func scheduleInterruptionRecovery(reason: String) {
    guard let saved = interruptedPlayback else { return }
    guard resumePlaybackAfterAudioChangeEnabled else {
      interruptedPlayback = nil
      interruptionRecoveryTask?.cancel()
      interruptionSystemAllowsResume = false
      endInterruptionBackgroundTask(reason: "resume-disabled")
      return
    }
    guard currentTrack?.id == saved.trackID,
          playbackGeneration == saved.playbackGeneration,
          playbackControlIntentGeneration == saved.controlIntentGeneration else {
      interruptedPlayback = nil
      interruptionRecoveryTask?.cancel()
      interruptionSystemAllowsResume = false
      endInterruptionBackgroundTask(reason: "playback-intent-changed")
      ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.recovery", details: [
        "result": "discarded", "reason": "playback-intent-changed", "event": reason
      ])
      return
    }
    interruptionRecoveryTask?.cancel()
    interruptionRecoveryGeneration &+= 1
    let recoveryGeneration = interruptionRecoveryGeneration
    ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.recovery", details: [
      "result": "scheduled", "event": reason, "delayMs": "350",
      "anotherAppOwnsAudio": String(AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint),
      "systemAllowsResume": String(interruptionSystemAllowsResume)
    ])
    interruptionRecoveryTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .milliseconds(350))
      guard let self, !Task.isCancelled,
            self.interruptionRecoveryGeneration == recoveryGeneration,
            let currentSaved = self.interruptedPlayback else { return }
      guard self.resumePlaybackAfterAudioChangeEnabled else {
        self.interruptedPlayback = nil
        self.interruptionSystemAllowsResume = false
        self.endInterruptionBackgroundTask(reason: "resume-disabled")
        return
      }
      guard self.currentTrack?.id == currentSaved.trackID,
            self.playbackGeneration == currentSaved.playbackGeneration,
            self.playbackControlIntentGeneration == currentSaved.controlIntentGeneration else {
        self.interruptedPlayback = nil
        self.interruptionSystemAllowsResume = false
        self.endInterruptionBackgroundTask(reason: "playback-intent-changed")
        ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.recovery", details: [
          "result": "discarded", "reason": "playback-intent-changed-after-delay"
        ])
        return
      }
      let session = AVAudioSession.sharedInstance()
      let allowWhileAudioHintIsSet = self.interruptionSystemAllowsResume
      guard !session.secondaryAudioShouldBeSilencedHint || allowWhileAudioHintIsSet else {
        ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.recovery", details: [
          "result": "waiting-for-audio-focus", "event": reason,
          "intentRetained": "true", "hint": "true", "systemAllowsResume": "false"
        ])
        self.interruptionRecoveryTask = nil
        return
      }
      let resumed = self.resumeAfterAudioInterruption(allowWhileAudioHintIsSet: allowWhileAudioHintIsSet)
      if resumed {
        self.interruptedPlayback = nil
        self.interruptionSystemAllowsResume = false
        self.endInterruptionBackgroundTask(reason: "playback-resumed")
        ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.recovery", details: [
          "result": "resumed", "engineRunning": String(self.gaplessEngine.isEngineRunning),
          "playerNodePlaying": String(self.gaplessEngine.isPlaying),
          "systemAllowsResume": String(allowWhileAudioHintIsSet),
          "audioHint": String(session.secondaryAudioShouldBeSilencedHint)
        ])
      } else {
        self.retainInterruptedPlaybackForRetry()
        ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.recovery", details: [
          "result": "deferred", "reason": "session-or-engine-not-ready", "intentRetained": "true"
        ])
      }
      self.interruptionRecoveryTask = nil
    }
  }

  private func resumeAfterAudioInterruption(allowWhileAudioHintIsSet: Bool) -> Bool {
    guard resumePlaybackAfterAudioChangeEnabled,
          (!AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint || allowWhileAudioHintIsSet) else {
      ResonanceDiagnostics.shared.recordDeferred(
        "audio.session.interruption.recovery",
        details: [
          "result": "blocked",
          "resumeEnabled": String(resumePlaybackAfterAudioChangeEnabled),
          "anotherAppOwnsAudio": String(AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint),
          "systemAllowsResume": String(allowWhileAudioHintIsSet)
        ]
      )
      return false
    }
    guard let currentTrack else { return false }
    guard activeBackend == .gapless, !isCastingPlayback else {
      let savedControlIntentGeneration = playbackControlIntentGeneration
      play()
      if !isPlaying {
        playbackControlIntentGeneration = savedControlIntentGeneration
      }
      let engineRunning = activeBackend != .gapless || gaplessEngine.isEngineRunning
      let playerNodePlaying = activeBackend != .gapless || gaplessEngine.isPlaying
      let outputPlaying = isPlaying && engineRunning && playerNodePlaying
      ResonanceDiagnostics.shared.recordDeferred(
        "audio.session.interruption.recovery",
        details: [
          "strategy": "normal-play",
          "backend": activeBackendLabel,
          "isPlaying": String(isPlaying),
          "engineRunning": String(engineRunning),
          "playerNodePlaying": String(playerNodePlaying),
          "outputPlaying": String(outputPlaying),
          "playbackRate": String(playbackRate)
        ]
      )
      return outputPlaying
    }

    let resumePosition = elapsed
    let priorGeneration = playbackGeneration
    ResonanceDiagnostics.shared.recordDeferred(
      "audio.session.interruption.recovery",
      details: [
        "strategy": "rebuild-gapless-graph",
        "stage": "begin",
        "generation": String(priorGeneration),
        "engineRunning": String(gaplessEngine.isEngineRunning),
        "nodePlaying": String(gaplessEngine.isPlaying),
        "resumePosition": String(format: "%.3f", resumePosition)
      ]
    )

    do {
      try AVAudioSession.sharedInstance().setActive(true)
      ResonanceDiagnostics.shared.recordDeferred(
        "audio.session.interruption.recovery",
        details: ["strategy": "rebuild-gapless-graph", "stage": "session-activated"]
      )
    } catch {
      ResonanceDiagnostics.shared.recordDeferred(
        "audio.session.interruption.recovery",
        details: [
          "strategy": "rebuild-gapless-graph",
          "stage": "session-activation-failed",
          "generation": String(priorGeneration),
          "errorType": String(describing: type(of: error))
        ]
      )
      reportRuntimeError(source: "Audio Session", "Audio session activation failed after an interruption: \(error.localizedDescription)")
      return false
    }

    let restored = loadAndPlay(
      currentTrack,
      at: currentQueueIndex,
      startTime: resumePosition,
      notifyTrackStarted: false
    )
    let engineRunning = gaplessEngine.isEngineRunning
    let playerNodePlaying = gaplessEngine.isPlaying
    let outputPlaying = restored && isPlaying && engineRunning && playerNodePlaying
    ResonanceDiagnostics.shared.recordDeferred(
      "audio.session.interruption.recovery",
      details: [
        "strategy": "rebuild-gapless-graph",
        "stage": "complete",
        "generation": String(playbackGeneration),
        "priorGeneration": String(priorGeneration),
        "restored": String(restored),
        "outputPlaying": String(outputPlaying),
        "backend": activeBackendLabel,
        "engineRunning": String(gaplessEngine.isEngineRunning),
        "nodePlaying": String(gaplessEngine.isPlaying),
        "isPlaying": String(isPlaying),
        "resumePosition": String(format: "%.3f", resumePosition)
      ]
    )
    return outputPlaying
  }

  private var resumePlaybackAfterAudioChangeEnabled: Bool {
    UserDefaults.standard.object(forKey: "resumePlaybackAfterAudioChange") as? Bool ?? true
  }

  private func beginInterruptionBackgroundTask() {
    guard interruptionBackgroundTask == .invalid else { return }
    interruptionBackgroundTask = UIApplication.shared.beginBackgroundTask(
      withName: "MeiKyo Audio Interruption Recovery"
    ) { [weak self] in
      Task { @MainActor in
        guard let self else { return }
        self.endInterruptionBackgroundTask(reason: "system-expiration")
      }
    }
    ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.background_task", details: [
      "event": "began",
      "valid": String(interruptionBackgroundTask != .invalid)
    ])
  }

  private func endInterruptionBackgroundTask(reason: String) {
    guard interruptionBackgroundTask != .invalid else { return }
    let task = interruptionBackgroundTask
    interruptionBackgroundTask = .invalid
    UIApplication.shared.endBackgroundTask(task)
    ResonanceDiagnostics.shared.recordDeferred("audio.session.interruption.background_task", details: [
      "event": "ended", "reason": reason
    ])
  }

  private func retainInterruptedPlaybackForRetry() {
    guard let saved = interruptedPlayback,
          currentTrack?.id == saved.trackID,
          playbackControlIntentGeneration == saved.controlIntentGeneration else {
      return
    }
    interruptedPlayback = (saved.trackID, playbackGeneration, saved.controlIntentGeneration)
  }

  private func handleAudioRouteChange(
    previousRoute: AVAudioSessionRouteDescription?,
    reason: UInt?
  ) {
    if interruptedPlayback != nil {
      scheduleInterruptionRecovery(reason: "audio-route-changed")
    }
    let bluetoothPorts: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE]
    let hadBluetoothOutput = previousRoute?.outputs.contains { bluetoothPorts.contains($0.portType) } == true
    let hasBluetoothOutput = AVAudioSession.sharedInstance().currentRoute.outputs.contains {
      bluetoothPorts.contains($0.portType)
    }

    audioRouteRecoveryTask?.cancel()
    audioRouteRecoveryTask = nil
    audioRouteRecoveryGeneration &+= 1

    if !hadBluetoothOutput && hasBluetoothOutput {
      let wasPlaying = isPlaying
      guard wasPlaying, let trackID = currentTrack?.id else {
        ResonanceDiagnostics.shared.recordDeferredAlways(
          "playback.audio_route.bluetooth_added",
          details: ["wasPlaying": String(wasPlaying), "resumed": "false", "reason": String(reason ?? 0)]
        )
        return
      }

      let otherAppOwnsAudio = AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint
      guard resumePlaybackAfterAudioChangeEnabled, !otherAppOwnsAudio else {
        pause()
        ResonanceDiagnostics.shared.recordDeferredAlways(
          "playback.audio_route.bluetooth_recovery.blocked",
          details: [
            "resumeEnabled": String(resumePlaybackAfterAudioChangeEnabled),
            "anotherAppOwnsAudio": String(otherAppOwnsAudio),
            "reason": resumePlaybackAfterAudioChangeEnabled ? "another-app-owns-primary-audio" : "setting-disabled"
          ]
        )
        return
      }

      pause()
      let playbackGeneration = self.playbackGeneration
      let controlIntentGeneration = playbackControlIntentGeneration
      let recoveryGeneration = audioRouteRecoveryGeneration
      ResonanceDiagnostics.shared.recordDeferredAlways(
        "playback.audio_route.bluetooth_recovery.begin",
        details: ["backend": activeBackendLabel, "position": String(format: "%.3f", elapsed)]
      )
      audioRouteRecoveryTask = Task { @MainActor [weak self] in
        var expectedControlIntent = controlIntentGeneration
        for attempt in 1...4 {
          try? await Task.sleep(for: .milliseconds(attempt == 1 ? 700 : 600))
          guard let self,
                !Task.isCancelled,
                self.audioRouteRecoveryGeneration == recoveryGeneration,
                self.playbackGeneration == playbackGeneration,
                self.playbackControlIntentGeneration == expectedControlIntent,
                self.resumePlaybackAfterAudioChangeEnabled,
                !AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint,
                self.currentTrack?.id == trackID,
                AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: {
                  bluetoothPorts.contains($0.portType)
                })
          else { return }

          if attempt == 1 {
            guard !self.isPlaying else { return }
            self.play()
            expectedControlIntent = self.playbackControlIntentGeneration
          } else {
            self.configureSession()
            if !self.isPlaying {
              self.play()
              expectedControlIntent = self.playbackControlIntentGeneration
            } else {
              do {
                switch self.activeBackend {
                case .gapless:
                  try self.gaplessEngine.play()
                case .legacy:
                  self.audioPlayer?.enableRate = true
                  self.audioPlayer?.rate = Float(self.playbackRate)
                  _ = self.audioPlayer?.play()
                case .remote:
                  self.activeRemotePlayer?.playImmediately(atRate: Float(self.playbackRate))
                case .none:
                  return
                }
              } catch {
                ResonanceDiagnostics.shared.recordDeferredAlways(
                  "playback.audio_route.engine_recovery.start_failed",
                  details: ["attempt": String(attempt), "error": error.localizedDescription]
                )
              }
            }
          }

          try? await Task.sleep(for: .milliseconds(250))
          guard !Task.isCancelled,
                self.audioRouteRecoveryGeneration == recoveryGeneration,
                self.playbackGeneration == playbackGeneration,
                self.playbackControlIntentGeneration == expectedControlIntent,
                self.currentTrack?.id == trackID
          else { return }

          let appPlaying = self.isPlaying
          let engineRunning = appPlaying && (self.activeBackend != .gapless || self.gaplessEngine.isEngineRunning)
          let nodePlaying = self.activeBackend != .gapless || self.gaplessEngine.isPlaying
          ResonanceDiagnostics.shared.recordDeferredAlways(
            "playback.audio_route.engine_recovery.attempt",
            details: [
              "attempt": String(attempt),
              "appPlaying": String(appPlaying),
              "engineRunning": String(engineRunning),
              "nodePlaying": String(nodePlaying)
            ]
          )
          if appPlaying && engineRunning && nodePlaying {
            ResonanceDiagnostics.shared.recordDeferredAlways(
              "playback.audio_route.bluetooth_recovery.end",
              details: ["resumed": "true", "attempt": String(attempt)]
            )
            return
          }
        }

        guard let self,
              self.audioRouteRecoveryGeneration == recoveryGeneration,
              self.playbackGeneration == playbackGeneration,
              self.playbackControlIntentGeneration == expectedControlIntent,
              self.currentTrack?.id == trackID,
              self.isPlaying,
              self.activeBackend == .gapless,
              !self.gaplessEngine.isEngineRunning
        else { return }
        ResonanceDiagnostics.shared.recordDeferredAlways("playback.audio_route.engine_recovery.exhausted")
        self.pause()
      }
      return
    }

    if hadBluetoothOutput && !hasBluetoothOutput {
      let wasPlaying = isPlaying
      if wasPlaying { pause() }
      ResonanceDiagnostics.shared.recordDeferredAlways(
        "playback.audio_route.bluetooth_removed",
        details: [
          "wasPlaying": String(wasPlaying),
          "paused": String(wasPlaying),
          "reason": String(reason ?? 0)
        ]
      )
      return
    }

    ResonanceDiagnostics.shared.recordDeferredAlways(
      "playback.audio_route.changed",
      details: [
        "previousBluetooth": String(hadBluetoothOutput),
        "currentBluetooth": String(hasBluetoothOutput),
        "reason": String(reason ?? 0)
      ]
    )
  }

  private func configureRemoteCommands() {
    let commands = MPRemoteCommandCenter.shared()

    commands.playCommand.addTarget { [weak self] _ in
      Task { @MainActor in
        ResonanceDiagnostics.shared.record("playback.remoteCommand", details: ["command": "play"])
        self?.play()
      }
      return .success
    }
    commands.pauseCommand.addTarget { [weak self] _ in
      Task { @MainActor in
        ResonanceDiagnostics.shared.record("playback.remoteCommand", details: ["command": "pause"])
        self?.pause()
      }
      return .success
    }
    commands.togglePlayPauseCommand.addTarget { [weak self] _ in
      Task { @MainActor in
        guard let self else { return }
        ResonanceDiagnostics.shared.record("playback.remoteCommand", details: ["command": "toggle"])
        self.isPlaying ? self.pause() : self.play()
      }
      return .success
    }
    commands.playCommand.isEnabled = true
    commands.pauseCommand.isEnabled = true
    commands.togglePlayPauseCommand.isEnabled = true
    commands.nextTrackCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.next() }
      return .success
    }
    commands.nextTrackCommand.isEnabled = true
    commands.previousTrackCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.previous() }
      return .success
    }
    commands.previousTrackCommand.isEnabled = true

    // Keep the Lock Screen transport focused on track navigation. The in-app
    // 15-second controls still call skip(by:), but advertising skip commands
    // causes iOS to replace the primary previous/next layout with seek buttons.
    commands.skipForwardCommand.isEnabled = false
    commands.skipBackwardCommand.isEnabled = false

    commands.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else {
        return .commandFailed
      }
      Task { @MainActor in self?.seek(to: event.positionTime) }
      return .success
    }
  }

  private func updateNowPlaying() {
    guard let track = currentTrack else { return }
    let showsArtwork = UserDefaults.standard.object(forKey: "showLockScreenArtwork") == nil
      || UserDefaults.standard.bool(forKey: "showLockScreenArtwork")
    ResonanceDiagnostics.shared.recordDeferred(
      "nowPlaying.update.begin",
      details: ["backend": activeBackendLabel, "artworkSetting": String(showsArtwork)]
    )
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: track.title,
      MPMediaItemPropertyArtist: track.artist,
      MPMediaItemPropertyAlbumTitle: track.album,
      MPMediaItemPropertyPlaybackDuration: duration,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
      MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1 : 0,
      MPNowPlayingInfoPropertyPlaybackQueueIndex: currentQueueIndex,
      MPNowPlayingInfoPropertyPlaybackQueueCount: queue.count,
    ]

    if showsArtwork {
      if cachedNowPlayingArtworkTrackID == track.id, let artwork = cachedNowPlayingArtwork {
        info[MPMediaItemPropertyArtwork] = Self.makeNowPlayingArtwork(
          imageData: artwork.imageData,
          boundsSize: artwork.boundsSize
        )
      } else if let data = artworkData(for: track),
                (nowPlayingArtworkTrackID != track.id || cachedNowPlayingArtwork == nil) {
        scheduleNowPlayingArtworkPreparation(data: data, trackID: track.id)
      }
    }
    ResonanceDiagnostics.shared.recordDeferred("nowPlaying.update.publish")
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }

  private func scheduleNowPlayingArtworkPreparation(data: Data, trackID: UUID) {
    nowPlayingArtworkTask?.cancel()
    nowPlayingArtworkTrackID = trackID
    nowPlayingArtworkTask = Task { @MainActor [weak self] in
      let prepared = await Task.detached(priority: .utility) {
        Self.prepareNowPlayingArtwork(data: data)
      }.value
      guard !Task.isCancelled, let self, self.currentTrack?.id == trackID else { return }
      self.nowPlayingArtworkTask = nil
      guard let prepared else {
        self.reportRuntimeError(source: "Lock Screen", "Album artwork could not be decoded for Now Playing.")
        ResonanceDiagnostics.shared.recordDeferred("nowPlaying.artwork.decodeFailed")
        return
      }
      self.cachedNowPlayingArtworkTrackID = trackID
      self.cachedNowPlayingArtwork = prepared
      ResonanceDiagnostics.shared.recordDeferred(
        "nowPlaying.artwork.handlerPrepared",
        details: ["bytes": String(prepared.imageData.count)]
      )
      self.publishNowPlayingArtwork(prepared, for: trackID)
    }
  }

  private func publishNowPlayingArtwork(_ artwork: PreparedNowPlayingArtwork, for trackID: UUID) {
    guard currentTrack?.id == trackID, var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
    info[MPMediaItemPropertyArtwork] = Self.makeNowPlayingArtwork(
      imageData: artwork.imageData,
      boundsSize: artwork.boundsSize
    )
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }

  private func updateNowPlayingProgress() {
    guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else {
      updateNowPlaying()
      return
    }
    info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
    info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1 : 0
    info[MPMediaItemPropertyPlaybackDuration] = duration
    info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = currentQueueIndex
    info[MPNowPlayingInfoPropertyPlaybackQueueCount] = queue.count
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }

  private var activeBackendLabel: String {
    if isCastingPlayback { return "googleCast" }
    switch activeBackend {
    case .none: return "none"
    case .gapless: return "gapless"
    case .legacy: return "legacy"
    case .remote: return "remote"
    }
  }

  private nonisolated static func prepareNowPlayingArtwork(data: Data) -> PreparedNowPlayingArtwork? {
    guard let image = UIImage(data: data)?.resonancePreparedNowPlayingImage(maxDimension: 1024),
      let imageData = image.jpegData(compressionQuality: 0.85)
    else {
      return nil
    }
    return PreparedNowPlayingArtwork(imageData: imageData, boundsSize: image.size)
  }

  private nonisolated static func makeNowPlayingArtwork(
    imageData: Data,
    boundsSize: CGSize
  ) -> MPMediaItemArtwork {
    MPMediaItemArtwork(boundsSize: boundsSize) { _ in
      UIImage(data: imageData) ?? UIImage()
    }
  }
}

private final class AudioPlayerDelegateProxy: NSObject, AVAudioPlayerDelegate {
  weak var owner: PlayerController?

  init(owner: PlayerController) {
    self.owner = owner
  }

  func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    Task { @MainActor [weak owner] in
      owner?.handlePlaybackFinished(player, successfully: flag)
    }
  }

  func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
    Task { @MainActor [weak owner] in
      owner?.handleDecodeError(player, error: error)
    }
  }
}

private final class RemotePlayerObserver: @unchecked Sendable {
  weak var owner: PlayerController?
  private var tokens: [NSObjectProtocol] = []

  init(owner: PlayerController) {
    self.owner = owner
  }

  func observe(_ item: AVPlayerItem) {
    observe([item])
  }

  func observe(_ items: [AVPlayerItem]) {
    stop()
    tokens = items.map { item in
      NotificationCenter.default.addObserver(
        forName: .AVPlayerItemDidPlayToEndTime,
        object: item,
        queue: .main
      ) { [weak self, weak item] _ in
        guard let item else { return }
        let owner = self?.owner
        Task { @MainActor [weak owner] in
          owner?.handleRemotePlaybackFinished(item)
        }
      }
    }
  }

  func stop() {
    for token in tokens {
      NotificationCenter.default.removeObserver(token)
    }
    tokens.removeAll()
  }

  deinit { stop() }
}

extension UIImage {
  fileprivate func resonancePreparedNowPlayingImage(maxDimension: CGFloat) -> UIImage {
    let largestDimension = max(size.width, size.height)
    guard largestDimension > maxDimension, largestDimension > 0 else { return self }
    let scale = maxDimension / largestDimension
    let targetSize = CGSize(
      width: max(1, size.width * scale),
      height: max(1, size.height * scale)
    )
    let renderer = UIGraphicsImageRenderer(size: targetSize)
    return renderer.image { _ in
      draw(in: CGRect(origin: .zero, size: targetSize))
    }
  }
}
