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

  init(enabled: Bool, gainsDecibels: [Double]) {
    state = RemoteEqualizerTapState(enabled: enabled, gainsDecibels: gainsDecibels)
  }

  func update(enabled: Bool, gainsDecibels: [Double]) {
    state.update(enabled: enabled, gainsDecibels: gainsDecibels)
  }

  func makeAudioMix() -> AVAudioMix? {
    var callbacks = MTAudioProcessingTapCallbacks(
      version: kMTAudioProcessingTapCallbacksVersion_0,
      clientInfo: Unmanaged.passRetained(state).toOpaque(),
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
          .prepare(sampleRate: format.pointee.mSampleRate, channels: Int(format.pointee.mChannelsPerFrame), flags: format.pointee.mFormatFlags)
      },
      unprepare: { _ in },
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
          .process(buffers: buffers, frameCount: Int(sourceFrames))
      }
    )

    var tap: MTAudioProcessingTap?
    let status: OSStatus
    if #available(iOS 27.0, *) {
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
    guard status == noErr, let tap else { return nil }
    let input = AVMutableAudioMixInputParameters()
    input.trackID = 0 // AVAudioMixInputParametersTrackMixID applies to streaming mix output.
    input.audioTapProcessor = tap
    let mix = AVMutableAudioMix()
    mix.inputParameters = [input]
    return mix
  }
}

private final class RemoteEqualizerTapState {
  private struct Coefficients {
    let b0: Double; let b1: Double; let b2: Double
    let a1: Double; let a2: Double
  }
  private struct Delay { var x1 = 0.0; var x2 = 0.0; var y1 = 0.0; var y2 = 0.0 }

  private let lock = NSLock()
  private var enabled: Bool
  private var gains: [Double]
  private var coefficients: [Coefficients] = []
  private var delays: [[Delay]] = []
  private var sampleRate = 0.0
  private var channelCount = 0
  private var formatFlags: AudioFormatFlags = 0
  private var loggedFirstBuffer = false

  init(enabled: Bool, gainsDecibels: [Double]) {
    self.enabled = enabled
    gains = gainsDecibels
  }

  func update(enabled: Bool, gainsDecibels: [Double]) {
    lock.lock(); defer { lock.unlock() }
    self.enabled = enabled
    gains = gainsDecibels
    rebuildCoefficients()
  }

  func prepare(sampleRate: Double, channels: Int, flags: AudioFormatFlags) {
    lock.lock(); defer { lock.unlock() }
    self.sampleRate = sampleRate
    channelCount = min(max(channels, 1), 8)
    formatFlags = flags
    delays = Array(repeating: Array(repeating: Delay(), count: PlaybackEqualizer.frequencies.count), count: channelCount)
    rebuildCoefficients()
    ResonanceDiagnostics.shared.recordDeferred(
      "playback.equalizer.remoteTap.prepared",
      details: [
        "sampleRate": String(Int(sampleRate)),
        "channels": String(channelCount),
        "floatPCM": String(flags & kAudioFormatFlagIsFloat != 0),
        "nonInterleaved": String(flags & kAudioFormatFlagIsNonInterleaved != 0),
        "enabled": String(enabled)
      ]
    )
  }

  private func rebuildCoefficients() {
    guard sampleRate > 0 else { return }
    coefficients = PlaybackEqualizer.frequencies.enumerated().map { index, hz in
      let frequency = min(Double(hz), sampleRate * 0.475)
      let gain = enabled && gains.indices.contains(index) ? gains[index] : 0
      let amplitude = pow(10, gain / 40)
      let omega = 2 * Double.pi * frequency / sampleRate
      let cosine = cos(omega)
      let alpha = sin(omega) / (2 * 0.70710678)
      let a0 = 1 + alpha / amplitude
      return Coefficients(
        b0: (1 + alpha * amplitude) / a0,
        b1: (-2 * cosine) / a0,
        b2: (1 - alpha * amplitude) / a0,
        a1: (-2 * cosine) / a0,
        a2: (1 - alpha / amplitude) / a0
      )
    }
  }

  func process(buffers: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
    lock.lock(); defer { lock.unlock() }
    if !loggedFirstBuffer {
      loggedFirstBuffer = true
      ResonanceDiagnostics.shared.recordDeferred(
        "playback.equalizer.remoteTap.firstBuffer",
        details: ["frames": String(frameCount), "enabled": String(enabled), "floatPCM": String(formatFlags & kAudioFormatFlagIsFloat != 0)]
      )
    }
    guard enabled, !coefficients.isEmpty, formatFlags & kAudioFormatFlagIsFloat != 0 else { return }
    let list = UnsafeMutableAudioBufferListPointer(buffers)
    guard !list.isEmpty else { return }
    if formatFlags & kAudioFormatFlagIsNonInterleaved != 0 {
      for channel in 0..<min(channelCount, list.count) {
        guard let raw = list[channel].mData else { continue }
        let samples = raw.assumingMemoryBound(to: Float.self)
        for frame in 0..<frameCount {
          samples[frame] = filtered(samples[frame], channel: channel)
        }
      }
    } else {
      guard list.count == 1, let raw = list[0].mData else { return }
      let samples = raw.assumingMemoryBound(to: Float.self)
      let channels = min(channelCount, Int(list[0].mNumberChannels))
      guard channels > 0 else { return }
      for frame in 0..<frameCount {
        for channel in 0..<channels {
          let sampleIndex = frame * channels + channel
          samples[sampleIndex] = filtered(samples[sampleIndex], channel: channel)
        }
      }
    }
  }

  private func filtered(_ sample: Float, channel: Int) -> Float {
    var value = Double(sample)
    for band in coefficients.indices {
      let c = coefficients[band]
      var d = delays[channel][band]
      let output = c.b0 * value + c.b1 * d.x1 + c.b2 * d.x2 - c.a1 * d.y1 - c.a2 * d.y2
      d.x2 = d.x1; d.x1 = value; d.y2 = d.y1; d.y1 = output
      delays[channel][band] = d
      value = output
    }
    return Float(value)
  }
}

@MainActor
final class PlaybackEqualizer: ObservableObject {
  nonisolated static let frequencies = [31, 62, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]
  static let minimumGainMilliBel = -1_500
  static let maximumGainMilliBel = 1_500

  @Published var isEnabled: Bool {
    didSet { defaults.set(isEnabled, forKey: Self.enabledKey); publishConfiguration() }
  }
  @Published var preset: PlaybackEqualizerPreset {
    didSet { defaults.set(preset.rawValue, forKey: Self.presetKey); publishConfiguration() }
  }
  @Published private(set) var userGainsMilliBel: [Int] {
    didSet { defaults.set(userGainsMilliBel, forKey: Self.userGainsKey); publishConfiguration() }
  }

  var onConfigurationChanged: (@MainActor (Bool, [Double]) -> Void)?

  private let defaults: UserDefaults
  private var publishTask: Task<Void, Never>?
  private static let enabledKey = "resonance.equalizer.enabled"
  private static let presetKey = "resonance.equalizer.preset"
  private static let userGainsKey = "resonance.equalizer.userGainsMilliBel"

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    isEnabled = defaults.bool(forKey: Self.enabledKey)
    preset = PlaybackEqualizerPreset(rawValue: defaults.string(forKey: Self.presetKey) ?? "Flat") ?? .flat
    let saved = defaults.array(forKey: Self.userGainsKey) as? [Int] ?? []
    userGainsMilliBel = Self.frequencies.indices.map { index in
      guard saved.indices.contains(index) else { return 0 }
      return min(Self.maximumGainMilliBel, max(Self.minimumGainMilliBel, saved[index]))
    }
  }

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

  private func publishConfiguration() {
    publishTask?.cancel()
    let enabled = isEnabled
    let gains = activeGainsDecibels
    publishTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(150))
      guard !Task.isCancelled else { return }
      self?.onConfigurationChanged?(enabled, gains)
    }
  }
}
