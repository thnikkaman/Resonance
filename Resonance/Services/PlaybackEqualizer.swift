import Foundation
import Combine
import AVFoundation
import AudioToolbox
import MediaToolbox

enum PlaybackEqualizerPreset: String, CaseIterable, Identifiable {
  case flat = "Flat"
  case bass = "Bass"
  case treble = "Treble"
  case vocal = "Vocal"
  case user = "User"

  var id: String { rawValue }
}

/// Applies the same ten parametric bands to decoded AVPlayer audio. Cast playback
/// is intentionally excluded because its audio is rendered by the receiver.
final class RemotePlaybackEqualizerTap {
  private let state: RemoteEqualizerTapState

  private var config: EQConfiguration
  private var replayDB = 0.0

  private(set) var prepared = false
  var onPreparationChanged: (@MainActor () -> Void)?

  init(_ configuration: EQConfiguration) {
    config = configuration
    state = RemoteEqualizerTapState()
    state.onPreparation = { [weak self] supported in
      Task { @MainActor [weak self] in
        guard let self, self.prepared != supported else { return }
        self.prepared = supported
        self.onPreparationChanged?()
      }
    }
    update(configuration)
  }

  func update(_ configuration: EQConfiguration) {
    config = configuration
    state.dsp.update(config.advanced, basic: config.basicEnabled ? config.gains : [], replayDB: replayDB)
  }

  func setReplayGain(_ db: Float) {
    guard replayDB != Double(db) else { return }
    replayDB = Double(db)
    update(config)
  }

  func reset() { state.dsp.reset() }

  func makeAudioMix(trackID: CMPersistentTrackID) -> AVAudioMix? {
    let retained = Unmanaged.passRetained(state)
    var callbacks = MTAudioProcessingTapCallbacks(
      version: kMTAudioProcessingTapCallbacksVersion_0,
      clientInfo: retained.toOpaque(),
      init: { _, clientInfo, storageOut in
        storageOut.pointee = clientInfo
      },
      finalize: { tap in
        let storage = MTAudioProcessingTapGetStorage(tap)
        Unmanaged<RemoteEqualizerTapState>.fromOpaque(storage).release()
      },
      prepare: { tap, _, format in
        let storage = MTAudioProcessingTapGetStorage(tap)
        Unmanaged<RemoteEqualizerTapState>.fromOpaque(storage).takeUnretainedValue()
          .prepare(sampleRate: format.pointee.mSampleRate, channels: Int(format.pointee.mChannelsPerFrame), format: format.pointee)
      },
      unprepare: { tap in
        Unmanaged<RemoteEqualizerTapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap))
          .takeUnretainedValue().onPreparation?(false)
      },
      process: { tap, requestedFrames, _, buffers, framesOut, flagsOut in
        var sourceFlags = MTAudioProcessingTapFlags()
        var sourceTimeRange = CMTimeRange.invalid
        var sourceFrames: CMItemCount = 0
        let status = MTAudioProcessingTapGetSourceAudio(
          tap, requestedFrames, buffers, &sourceFlags, &sourceTimeRange, &sourceFrames
        )
        framesOut.pointee = sourceFrames
        flagsOut.pointee = sourceFlags
        guard status == noErr, sourceFrames > 0
        else { return }
        let storage = MTAudioProcessingTapGetStorage(tap)
        Unmanaged<RemoteEqualizerTapState>.fromOpaque(storage).takeUnretainedValue()
          .process(buffers: buffers, frameCount: Int(sourceFrames), start: sourceFlags & kMTAudioProcessingTapFlag_StartOfStream != 0)
      }
    )

    var tap: MTAudioProcessingTap?
    let status: OSStatus
    if #available(iOS 27.0, macOS 27.0, *) {
      status = MTAudioProcessingTapCreateWithPreferredFormat(
        kCFAllocatorDefault,
        &callbacks,
        kMTAudioProcessingTapCreationFlag_PostEffects,
        nil,
        &tap
      )
    } else {
      status = MTAudioProcessingTapCreate(
        kCFAllocatorDefault,
        &callbacks,
        kMTAudioProcessingTapCreationFlag_PostEffects,
        &tap
      )
    }
    guard status == noErr, let tap else {
      retained.release()
      return nil
    }
    let input = AVMutableAudioMixInputParameters()
    input.trackID = trackID
    input.audioTapProcessor = tap
    let mix = AVMutableAudioMix()
    mix.inputParameters = [input]
    return mix
  }
}

private final class RemoteEqualizerTapState {
  let dsp = EQProcessor()
  private var supported = false
  var onPreparation: ((Bool) -> Void)?

  func prepare(sampleRate: Double, channels: Int, format: AudioStreamBasicDescription) {
    supported = format.mFormatID == kAudioFormatLinearPCM && format.mBitsPerChannel == 32
      && format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && channels > 0 && sampleRate > 0
    if supported { dsp.prepare(rate: sampleRate, channels: channels) }
    onPreparation?(supported)
    ResonanceDiagnostics.shared.recordDeferred("playback.equalizer.remoteTap.prepared", details: [
      "sampleRate": String(sampleRate), "channels": String(channels), "floatPCM": String(supported)
    ])
  }

  func process(buffers: UnsafeMutablePointer<AudioBufferList>, frameCount: Int, start: Bool) {
    if supported { dsp.process(buffers, frames: frameCount, discontinuity: start) }
  }
}

struct EQConfiguration: Sendable {
  let enabled: Bool
  let gains: [Double]
  let advanced: ParametricEQ?
  var basicEnabled: Bool { enabled && advanced == nil }
}

@MainActor
final class PlaybackEqualizer: ObservableObject {
  nonisolated static let frequencies = [31, 62, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]
  static let minimumGainMilliBel = -1_500
  static let maximumGainMilliBel = 1_500

  @Published var isEnabled: Bool {
    didSet { defaults.set(isEnabled, forKey: Self.enabledKey); publishConfiguration(immediate: mode == .advanced) }
  }
  @Published var preset: PlaybackEqualizerPreset {
    didSet { defaults.set(preset.rawValue, forKey: Self.presetKey); publishConfiguration() }
  }
  @Published private(set) var userGainsMilliBel: [Int] {
    didSet { defaults.set(userGainsMilliBel, forKey: Self.userGainsKey); publishConfiguration() }
  }

  @Published var mode: EqualizerMode {
    didSet { defaults.set(mode.rawValue, forKey: Self.modeKey); publishConfiguration(immediate: true) }
  }
  @Published private(set) var profile: ParametricEQ {
    didSet {
      if let data = try? JSONEncoder().encode(profile) { defaults.set(data, forKey: Self.profileKey) }
      if mode == .advanced && isEnabled { publishConfiguration(immediate: true) }
    }
  }

  struct Bank: Codable {
    struct Snapshot: Codable { var name: String?; var profile: ParametricEQ }
    var custom = ParametricEQ()
    var saved: [String: ParametricEQ] = [:]
    var assigned: [String: String] = [:]
    var active: String?
    var automatic = false
    var linked: String?
    var manual: Snapshot?
  }
  private static let bankKey = "resonance.eq.bank.v1"
  @Published private(set) var bank = Bank()
  @Published private(set) var outputName = ""
  @Published private(set) var outputID: String?
  var assignment: String? { outputID.flatMap { bank.assigned[$0] } }
  var names: [String] { bank.saved.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending } }
  private func persistBank() {
    if let data = try? JSONEncoder().encode(bank) { defaults.set(data, forKey: Self.bankKey) }
  }
  func nameForSave(_ raw: String) -> String? {
    let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard (1...160).contains(value.count),
          !["Custom",String(localized: "Custom")].contains(where: { $0.localizedCaseInsensitiveCompare(value) == .orderedSame }) else { return nil }
    return names.first { $0.localizedCaseInsensitiveCompare(value) == .orderedSame } ?? value
  }
  func save(_ value: ParametricEQ, as raw: String, apply: Bool, overwrite: Bool = false) {
    guard value.valid, let name = nameForSave(raw), overwrite || bank.saved[name] == nil else { return }
    bank.saved[name] = value
    if apply { loadProfile(name) } else { persistBank() }
  }
  func loadProfile(_ name: String?) {
    guard let value = name.map({ bank.saved[$0] }) ?? bank.custom else { return }
    bank.active = name
    if profile != value { profile = value }
    persistBank()
  }
  func removeProfile(_ name: String) {
    guard bank.saved.removeValue(forKey: name) != nil else { return }
    bank.assigned = bank.assigned.filter { $0.value != name }
    if bank.manual?.name == name { bank.manual = .init(name: nil, profile: bank.custom) }
    reconcile()
    if bank.active == name { loadProfile(nil) }
    persistBank()
  }
  func setAutomatic(_ on: Bool) { bank.automatic = on; reconcile(); persistBank() }
  func assign(_ name: String?, to id: String) {
    guard outputID == id, name == nil || bank.saved[name!] != nil else { return }
    bank.assigned[id] = name
    reconcile(force: true)
    persistBank()
  }
  func route(_ id: String?, name: String) {
    let id = id?.isEmpty == false ? id : nil
    if outputName != name { outputName = name }
    if outputID != id { outputID = id }
    reconcile()
  }
  private func reconcile(force: Bool = false) {
    if bank.automatic, let id = outputID, let target = assignment, bank.saved[target] != nil {
      guard force || bank.linked != id else { return }
      if bank.manual == nil { bank.manual = .init(name: bank.active, profile: profile) }
      bank.linked = id
      loadProfile(target)
    } else if let manual = bank.manual {
      bank.manual = nil
      bank.linked = nil
      bank.active = manual.name
      profile = manual.profile
      persistBank()
    }
  }

  func replace(_ candidate: ParametricEQ) {
    guard candidate.valid, candidate != profile else { return }
    if bank.active == nil { bank.custom = candidate; persistBank() }
    profile = candidate
  }

  var configuration: EQConfiguration {
    EQConfiguration(enabled: isEnabled, gains: activeGainsDecibels,
                    advanced: isEnabled && mode == .advanced ? profile : nil)
  }

  var onConfigurationChanged: (@MainActor (EQConfiguration) -> Void)?
  private static let modeKey = "resonance.equalizer.mode"
  private static let profileKey = "resonance.equalizer.advanced.v1"

  private let defaults: UserDefaults
  private var publishTask: Task<Void, Never>?
  private static let enabledKey = "resonance.equalizer.enabled"
  private static let presetKey = "resonance.equalizer.preset"
  private static let userGainsKey = "resonance.equalizer.userGainsMilliBel"

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    mode = EqualizerMode(rawValue: defaults.string(forKey: Self.modeKey) ?? "") ?? .basic
    let savedProfile = defaults.data(forKey: Self.profileKey).flatMap { try? JSONDecoder().decode(ParametricEQ.self, from: $0) }
    if let savedProfile, savedProfile.valid { profile = savedProfile } else { profile = ParametricEQ() }
    isEnabled = defaults.bool(forKey: Self.enabledKey)
    preset = PlaybackEqualizerPreset(rawValue: defaults.string(forKey: Self.presetKey) ?? "Flat") ?? .flat
    let saved = defaults.array(forKey: Self.userGainsKey) as? [Int] ?? []
    userGainsMilliBel = Self.frequencies.indices.map { index in
      guard saved.indices.contains(index) else { return 0 }
      return min(Self.maximumGainMilliBel, max(Self.minimumGainMilliBel, saved[index]))
    }
    if let data = defaults.data(forKey: Self.bankKey),
       let restored = try? JSONDecoder().decode(Bank.self, from: data),
       restored.custom.valid, restored.saved.values.allSatisfy({ $0.valid }), restored.manual?.profile.valid != false {
      bank = restored
    } else { bank.custom = profile }
  #if os(iOS)
    readOutput()
    NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in self?.readOutput() }.store(in: &observers)
  #endif
  }
  #if os(iOS)
  private var observers = Set<AnyCancellable>()
  private func readOutput() {
    let port = AVAudioSession.sharedInstance().currentRoute.outputs.first {
      [.bluetoothA2DP, .bluetoothLE, .bluetoothHFP].contains($0.portType)
    }
    route(port?.uid, name: port?.portName ?? "")
  }
  #endif

  var activeGainsDecibels: [Double] {
    let gains: [Int]
    switch preset {
    case .flat: gains = Array(repeating: 0, count: Self.frequencies.count)
    case .bass: gains = [600, 500, 350, 220, 100, 50, 0, 0, 0, 0]
    case .treble: gains = [0, 0, 0, 0, 0, 50, 100, 220, 350, 500]
    case .vocal: gains = [-100, -50, 0, 180, 350, 350, 240, 120, 0, -50]
    case .user: gains = userGainsMilliBel
    }
    // Android stores band levels in millibels: 100 mB equals 1 dB.
    return gains.map { Double($0) / 100 }
  }

  func setUserGain(_ milliBel: Int, at index: Int) {
    guard userGainsMilliBel.indices.contains(index) else { return }
    preset = .user
    var updated = userGainsMilliBel
    updated[index] = min(Self.maximumGainMilliBel, max(Self.minimumGainMilliBel, milliBel))
    userGainsMilliBel = updated
  }

  func select(_ preset: PlaybackEqualizerPreset) {
    self.preset = preset
  }

  private func publishConfiguration(immediate: Bool = false) {
    publishTask?.cancel()
    if immediate { onConfigurationChanged?(configuration); return }
    publishTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(150))
      guard !Task.isCancelled else { return }
      guard let self else { return }
      self.onConfigurationChanged?(self.configuration)
    }
  }
}

enum EqualizerMode: String, CaseIterable, Codable { case basic, advanced }

struct ParametricEQ: Codable, Equatable, Sendable {
  enum Shape: String, Codable, CaseIterable, Sendable { case peak = "PK", low = "LSC", high = "HSC" }
  struct Band: Codable, Equatable, Sendable {
    var frequency: Int
    var enabled = true
    var shape = Shape.peak
    var gain = 0.0
    var q = 1.0
    var valid: Bool {
      (20...20000).contains(frequency) && (-12...12).contains(gain) && (0.3...10).contains(q)
    }
  }

  static let centers = [31,63,125,250,500,1000,2000,4000,8000,16000]
  var bands = centers.map { Band(frequency: $0) }
  var preamp = 0.0
  var valid: Bool { bands.count == 10 && bands.allSatisfy(\.valid) && (-24...6).contains(preamp) }

  static func stepped(_ proposed: Double, range: ClosedRange<Double>, step: Double) -> Double {
    let scale = (1 / step).rounded()
    let rounded = (proposed * scale).rounded() / scale
    return min(range.upperBound, max(range.lowerBound, rounded == 0 ? 0 : rounded))
  }

  static func frequency(_ position: Double) -> Int {
    Int((20 * pow(1000, min(1, max(0, position)))).rounded())
  }

  mutating func reset(_ index: Int) { bands[index] = Band(frequency: Self.centers[index]) }

  struct Import: Identifiable, Sendable {
    let id = UUID()
    let profile: ParametricEQ
    let count: Int
  }

  enum Invalid: Error { case profile }
  static let byteLimit = 16 * 1024

  static func read(_ url: URL) throws -> Import {
    let granted = url.startAccessingSecurityScopedResource()
    defer { if granted { url.stopAccessingSecurityScopedResource() } }
    guard url.isFileURL else { throw Invalid.profile }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    let size = try file.seekToEnd()
    guard size > 0, size <= byteLimit else { throw Invalid.profile }
    try file.seek(toOffset: 0)
    guard let data = try file.read(upToCount: Int(size)), data.count == size,
          try file.seekToEnd() == size else { throw Invalid.profile }
    return try parse(data)
  }

  static func parse(_ data: Data) throws -> Import {
    guard data.count <= byteLimit, var text = String(data: data, encoding: .utf8) else { throw Invalid.profile }
    if text.first == "\u{feff}" { text.removeFirst() }
    let decimal = try NSRegularExpression(pattern: #"^[+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)$"#)
    func number(_ token: String, _ range: ClosedRange<Double>, _ scale: Int) throws -> Double {
      let span = NSRange(token.startIndex..., in: token)
      guard token.utf8.count <= 38, decimal.firstMatch(in: token, range: span)?.range == span,
            var value = Decimal(string: token, locale: Locale(identifier: "en_US_POSIX")),
            value >= Decimal(range.lowerBound), value <= Decimal(range.upperBound) else { throw Invalid.profile }
      var result = Decimal()
      NSDecimalRound(&result, &value, scale, .plain)
      return NSDecimalNumber(decimal: result).doubleValue
    }
    var profile = ParametricEQ()
    for index in profile.bands.indices { profile.bands[index].enabled = false }
    var preamp: Double?
    var seen = Set<Int>()
    for line in text.split(whereSeparator: \.isNewline) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
      let pieces = trimmed.uppercased().split(separator: ":", omittingEmptySubsequences: false)
      guard pieces.count == 2 else { throw Invalid.profile }
      let head = pieces[0].split(whereSeparator: \.isWhitespace)
      let fields = pieces[1].split(whereSeparator: \.isWhitespace).map(String.init)
      if head == ["PREAMP"] {
        guard preamp == nil, fields.count == 2, fields[1] == "DB" else { throw Invalid.profile }
        preamp = try number(fields[0], -24...6, 1)
      } else {
        guard head.count == 2, head[0] == "FILTER", head[1].allSatisfy(\.isNumber),
              let slot = Int(head[1]), (1...10).contains(slot), seen.insert(slot).inserted,
              fields.count == 10, ["ON","OFF"].contains(fields[0]),
              let shape = Shape(rawValue: fields[1]), fields[2] == "FC", fields[4] == "HZ",
              fields[5] == "GAIN", fields[7] == "DB", fields[8] == "Q" else { throw Invalid.profile }
        profile.bands[slot-1] = try Band(frequency: Int(number(fields[3], 20...20000, 0)),
          enabled: fields[0] == "ON", shape: shape, gain: number(fields[6], -12...12, 1),
          q: number(fields[9], 0.3...10, 2))
      }
    }
    guard let preamp, !seen.isEmpty else { throw Invalid.profile }
    profile.preamp = preamp
    return Import(profile: profile, count: seen.count)
  }

  func coefficients(rate: Double) -> [EQSection] {
    bands.compactMap { EQSection($0, rate: rate) }
  }

  struct Preview {
    let points: [Double]
    let maximum: Double
    var reduction: Double? { maximum > 0.05 ? ceil(maximum * 10) / 10 : nil }
  }

  func preview() -> Preview {
    let sections = coefficients(rate: 48000)
    let points = (0...300).map { i -> Double in
      let w = 2 * Double.pi * 20 * pow(1000, Double(i) / 300) / 48000
      let x = cos(w), y = sin(w)
      return sections.reduce(preamp) { $0 + $1.response(x: x, y: y) }
    }
    return Preview(points: points, maximum: points.max() ?? preamp)
  }
}

// Normalized cookbook sections shared by preview and both PCM paths.
struct EQSection: Sendable {
  let b0, b1, b2, a1, a2: Double

  init?(_ band: ParametricEQ.Band, rate: Double) {
    let f = Double(band.frequency)
    guard band.enabled, band.gain != 0, f > 0, f < rate * 0.5 else { return nil }
    let a = pow(10.0, band.gain / 40)
    let w = 2 * Double.pi * f / rate
    let c = cos(w), alpha = sin(w) / (2 * band.q)
    let p = a + 1, m = a - 1, s = 2 * sqrt(a) * alpha
    let d: Double
    switch band.shape {
    case .peak:
      d = 1 + alpha/a
      b0 = (1 + alpha*a)/d
      b1 = -2*c/d
      b2 = (1 - alpha*a)/d
      a1 = b1
      a2 = (1 - alpha/a)/d
    case .low:
      d = p + m*c + s
      b0 = a*(p - m*c + s)/d
      b1 = 2*a*(m - p*c)/d
      b2 = a*(p - m*c - s)/d
      a1 = -2*(m + p*c)/d
      a2 = (p + m*c - s)/d
    case .high:
      d = p - m*c + s
      b0 = a*(p + m*c + s)/d
      b1 = -2*a*(m + p*c)/d
      b2 = a*(p + m*c - s)/d
      a1 = 2*(m - p*c)/d
      a2 = (p - m*c - s)/d
    }
  }

  func response(x: Double, y: Double) -> Double {
    func power(_ a: Double, _ b: Double, _ c: Double) -> Double {
      let re = (a+c)*x + b, im = (a-c)*y
      return re*re + im*im
    }
    return 10 * log10(power(b0,b1,b2) / power(1,a1,a2))
  }
}

// Each render endpoint owns its delay lines. Control-thread changes are published
// once per buffer, never through a blocking lock on the render thread.
final class EQProcessor: @unchecked Sendable {
  private struct Plan: Equatable {
    var bands: [ParametricEQ.Band] = []
    var decibels = 0.0
    func compile(_ rate: Double) -> Kernel {
      Kernel(filters: bands.compactMap { EQSection($0, rate: rate) },
             scale: pow(10, decibels / 20))
    }
  }

  private struct Kernel {
    var filters: [EQSection] = []
    var scale = 1.0
    var bypass: Bool { filters.isEmpty && scale == 1 }
  }

  private final class Bank {
    struct Delay { var a = 0.0, b = 0.0 }
    var kernel = Kernel()
    var memory: [Delay] = []

    func prepare(_ channels: Int) { memory = Array(repeating: Delay(), count: channels * 10) }
    func clear() {
      for i in memory.indices { memory[i] = Delay() }
    }
    @inline(__always) func apply(_ value: Double, _ channel: Int) -> Double {
      var x = value * kernel.scale
      let base = channel * 10
      for i in kernel.filters.indices {
        let c = kernel.filters[i]
        let index = base+i
        let y = c.b0*x + memory[index].a
        memory[index].a = c.b1*x - c.a1*y + memory[index].b
        memory[index].b = c.b2*x - c.a2*y
        x = y
      }
      return x
    }
  }

  private let lock = NSLock()
  private var plan = Plan()
  private var rate = 0.0
  private var pending: Kernel?
  private var resetPending = false
  private var current = Bank(), next = Bank()
  private var length = 1, remaining = 0
  private var channels = 0
  private var started = false
  private var expectedTime: Double?

  func update(_ profile: ParametricEQ?, basic: [Double] = [], replayDB: Double = 0) {
    var new = Plan()
    if let profile {
      new.bands = profile.bands
      new.decibels = profile.preamp
    } else if !basic.isEmpty {
      new.bands = zip(PlaybackEqualizer.frequencies, basic).map {
        ParametricEQ.Band(frequency: $0.0, gain: $0.1, q: 0.70710678)
      }
    }
    new.decibels += replayDB
    lock.lock()
    defer { lock.unlock() }
    guard new != plan else { return }
    plan = new
    if rate > 0 { pending = plan.compile(rate) }
  }

  // Called only while the engine is stopped or by the AVPlayer prepare callback.
  func prepare(rate: Double, channels: Int) {
    lock.lock()
    defer { lock.unlock() }
    self.rate = rate
    self.channels = channels
    current.prepare(channels)
    next.prepare(channels)
    current.kernel = plan.compile(rate)
    length = max(1, Int((rate * 0.010).rounded()))
    remaining = 0
    started = false
    pending = nil
    resetPending = false
    expectedTime = nil
  }

  func reset() {
    lock.lock()
    resetPending = true
    lock.unlock()
  }

  func process(_ buffers: UnsafeMutablePointer<AudioBufferList>, frames: Int,
               time: Double? = nil, discontinuity: Bool = false) {
    guard frames > 0, channels > 0 else { return }
    var flush = discontinuity
    if let time {
      if let expectedTime, abs(time - expectedTime) > 0.5 { flush = true }
      expectedTime = time + Double(frames)
    }
    if lock.try() {
      flush = flush || resetPending
      resetPending = false
      if let kernel = pending, remaining == 0 || flush {
        pending = nil
        if started && !flush {
          next.kernel = kernel
          next.clear()
          remaining = length
        } else {
          current.kernel = kernel
          remaining = 0
        }
      }
      lock.unlock()
    }
    if flush {
      if remaining > 0 { swap(&current, &next) }
      current.clear()
      remaining = 0
    }
    started = true
    guard !current.kernel.bypass || remaining > 0 else { return }
    let list = UnsafeMutableAudioBufferListPointer(buffers)
    var base = 0
    for buffer in list {
      let stride = Int(buffer.mNumberChannels)
      guard stride > 0, base + stride <= channels,
            Int(buffer.mDataByteSize) >= frames * stride * MemoryLayout<Float>.stride,
            let raw = buffer.mData else { return }
      let samples = raw.assumingMemoryBound(to: Float.self)
      for frame in 0..<frames {
        let ramp = frame < remaining
        let t = ramp ? Double(length - remaining + frame + 1) / Double(length) : 1
        for lane in 0..<stride {
          let i = frame * stride + lane
          let x = Double(samples[i])
          let channel = base + lane
          if remaining == 0 {
            samples[i] = Float(current.apply(x,channel))
          } else {
            let b = next.apply(x,channel)
            if ramp {
              let a = current.apply(x,channel)
              samples[i] = Float(a + (b-a)*t)
            } else {
              samples[i] = Float(b)
            }
          }
        }
      }
      base += stride
    }
    if remaining > 0 {
      remaining = max(0, remaining-frames)
      if remaining == 0 { swap(&current, &next) }
    }
  }
}

// Render notifications run synchronously before the next graph node consumes the PCM.
final class DeckEqualizer {
  let processor = EQProcessor()
  private let node: AVAudioUnitEQ
  private let callback: AURenderCallback = { context, flags, time, _, frames, buffers in
    guard flags.pointee.contains(.unitRenderAction_PostRender),
          !flags.pointee.contains(.unitRenderAction_PostRenderError), let buffers else { return noErr }
    let dsp = Unmanaged<EQProcessor>.fromOpaque(context).takeUnretainedValue()
    let stamp = time.pointee
    dsp.process(buffers, frames: Int(frames),
                time: stamp.mFlags.contains(.sampleTimeValid) ? stamp.mSampleTime : nil)
    return noErr
  }
  init(_ node: AVAudioUnitEQ) {
    self.node = node
    let status = AudioUnitAddRenderNotify(node.audioUnit, callback, Unmanaged.passUnretained(processor).toOpaque())
    if status != noErr { ResonanceDiagnostics.shared.recordDeferred("playback.eq.attach.failed", details: ["status": String(status)]) }
  }
  deinit {
    AudioUnitRemoveRenderNotify(node.audioUnit, callback, Unmanaged.passUnretained(processor).toOpaque())
  }
}

enum AutoEqCatalog {
  struct Model: Identifiable, Sendable {
    let id: String
    let name: String
    let key: String
  }
  static func normalized(_ name: String) -> String {
    String(name.lowercased().filter { $0.isLetter || $0.isNumber })
  }
  static func resource(_ name: String) -> String {
    guard let url = Bundle.main.url(forResource: name, withExtension: "txt", subdirectory: "AutoEq") else { return "" }
    return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
  }
  static func index(_ text: String) -> [Model] {
    text.split(whereSeparator: \.isNewline).compactMap { path in
      guard let last = path.split(separator: "/").last else { return nil }
      let name = String(last)
      return Model(id: String(path), name: name, key: normalized(name))
    }
  }
  static func fetch(_ model: Model) async throws -> ParametricEQ {
    let base = "https://raw.githubusercontent.com/jaakkopasanen/AutoEq/7ae0f56d53074872b028649617a22bbb4232feb7/results/"
    let parts = model.id.components(separatedBy: "/") + [model.name + " ParametricEQ.txt"]
    guard parts.allSatisfy({ !$0.isEmpty && $0 != ".." && $0 != "." }) else { throw ParametricEQ.Invalid.profile }
    let path = parts.compactMap { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) }.joined(separator: "/")
    guard let url = URL(string: base + path) else { throw ParametricEQ.Invalid.profile }
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForResource = 20
    config.timeoutIntervalForRequest = 10
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    let (bytes, response) = try await session.bytes(from: url)
    guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https",
          response.expectedContentLength <= ParametricEQ.byteLimit else { throw ParametricEQ.Invalid.profile }
    var data = Data()
    for try await byte in bytes {
      guard data.count < ParametricEQ.byteLimit else { throw ParametricEQ.Invalid.profile }
      data.append(byte)
    }
    try Task.checkCancellation()
    return try ParametricEQ.parse(data).profile
  }
}
