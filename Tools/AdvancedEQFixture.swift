// macOS offline tests. Run from the repository root with
// swiftc -O -parse-as-library Resonance/Services/PlaybackEqualizer.swift Tools/AdvancedEQFixture.swift -o /tmp/meikyo-eq && /tmp/meikyo-eq
import AVFoundation
import Foundation

struct ResonanceDiagnostics {
  static let shared = ResonanceDiagnostics()
  func recordDeferred(_ event: String, details: [String: String]) {}
}

@main struct EQChecks {
  static func buffer(_ rate: Double, _ channels: Int, _ count: Int, interleaved: Bool = false) -> AVAudioPCMBuffer {
    let layout = AVAudioChannelLayout(layoutTag: channels == 6 ? kAudioChannelLayoutTag_MPEG_5_1_A : kAudioChannelLayoutTag_Mono)!
    let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate,
                               interleaved: interleaved, channelLayout: layout)
    let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
    pcm.frameLength = AVAudioFrameCount(count)
    for b in UnsafeMutableAudioBufferListPointer(pcm.mutableAudioBufferList) {
      memset(b.mData!, 0, Int(b.mDataByteSize))
    }
    return pcm
  }

  static func measure(_ profile: ParametricEQ?, _ rate: Int, _ hz: Int, _ target: Double,
                      interleaved: Bool = false, replayDB: Double = 0) {
    let dsp = EQProcessor()
    dsp.update(profile, replayDB: replayDB)
    dsp.prepare(rate: Double(rate), channels: 6)
    let pcm = buffer(Double(rate), 6, rate, interleaved: interleaved)
    let data = pcm.floatChannelData!
    let stride = pcm.stride
    for i in 0..<rate { data[0][stride*i] = Float(0.125*sin(2 * Double.pi * Double(i*hz)/Double(rate))) }
    dsp.process(pcm.mutableAudioBufferList, frames: rate)
    var power = 0.0
    for i in 0..<rate {
      for channel in 1..<6 {
        let sample = interleaved ? data[0][stride*i+channel] : data[channel][i]
        precondition(sample == 0)
      }
      if i >= rate/2 { power += pow(Double(data[0][i*stride]),2) }
    }
    let db = 10*log10(power / (Double(rate)*0.125*0.125/4))
    print(rate, hz, "Hz", db, "dB")
    precondition(abs(db-target) < 0.08)
  }

  static func renderChecks() {
    var p = ParametricEQ()
    measure(nil, 48000, 1000, 0)
    measure(p, 48000, 1000, 0)
    p.bands[5].gain = -6
    measure(p, 48000, 1000, -6)
    measure(p, 44100, 1500, -3.51, interleaved: true)
    p.bands[5].q = 5
    measure(p, 44100, 1500, -0.35)
    p.bands[5].enabled = false
    measure(p, 44100, 1000, 0)
    p.bands[9].gain = 12
    measure(p, 32000, 12000, 0)
    measure(p, 22050, 7000, 0)
    p = ParametricEQ()
    p.preamp = -6
    p.bands[0] = .init(frequency: 300, shape: .low, gain: 6, q: 0.71)
    p.bands[1] = .init(frequency: 3000, shape: .high, gain: -3, q: 0.71)
    measure(p, 48000, 50, 0)
    measure(p, 48000, 1000, -5.98)
    measure(p, 48000, 15000, -9)
    measure(p, 48000, 1000, -8.98, replayDB: -3)
    let preview = p.preview()
    precondition(preview.points.count == 301 && abs(preview.points[170] + 5.98) < 0.08)
    p = ParametricEQ()
    p.preamp = 6
    for i in p.bands.indices { p.bands[i] = .init(frequency: 1000, gain: 6) }
    let boosted = p.preview()
    precondition(boosted.maximum > 65 && boosted.reduction! >= boosted.maximum)
    precondition(ParametricEQ.Preview(points: [], maximum: 0.05).reduction == nil)
    precondition(ParametricEQ.Preview(points: [], maximum: 0.051).reduction == 0.1)
    let decks = [EQProcessor(), EQProcessor()]
    p = ParametricEQ()
    p.preamp = -6
    for dsp in decks {
      dsp.prepare(rate: 48000, channels: 1)
      let pcm = buffer(48000, 1, 64)
      dsp.process(pcm.mutableAudioBufferList, frames: 64)
      dsp.update(p)
    }
    let end = pow(10.0,-6.0/20)
    for down in [true,false] {
      for part in 0..<8 {
        for (i,dsp) in decks.enumerated() {
          let pcm = buffer(48000, 1, 64)
          let data = pcm.floatChannelData![0]
          let input = Double(i+1)/4
          for n in 0..<64 { data[n] = Float(input) }
          dsp.process(pcm.mutableAudioBufferList, frames: 64)
          for n in 0..<64 {
            let t = min(1,Double(64*part+n+1)/480)
            let expected = input * (1 + (end-1)*(down ? t : 1-t))
            precondition(abs(Double(data[n])-expected) < 0.000001)
          }
        }
      }
      for dsp in decks { dsp.update(nil) }
    }
    let dsp = EQProcessor()
    p.bands[0].gain = 12
    dsp.update(p)
    dsp.prepare(rate: 48000, channels: 1)
    let impulse = buffer(48000,1,64)
    impulse.floatChannelData![0][63] = 1
    dsp.process(impulse.mutableAudioBufferList, frames: 64, time: 0)
    let silence = buffer(48000,1,64)
    dsp.process(silence.mutableAudioBufferList, frames: 64, time: 512)
    precondition((0..<64).allSatisfy { silence.floatChannelData![0][$0] == 0 })
    print("PASS preview, isolation, two independent 480-frame ramps, bypass and discontinuity")
  }

  @MainActor static func profileChecks() throws {
    let suite = "AdvancedEQFixture-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let eq = PlaybackEqualizer(defaults: defaults)
    precondition(!eq.isEnabled && eq.mode == .basic && eq.preset == .flat)
    eq.setUserGain(340, at: 1)
    eq.mode = .advanced
    let header = "Preamp: 0 dB\n"
    let line = "Filter 1: ON PK Fc 58 Hz Gain -6.0 dB Q 1.00\n"
    let example = header + line + "Filter 2: OFF PK Fc 97 Hz Gain -6.0 dB Q 1.00\nFilter 3: OFF HSC Fc 6000 Hz Gain -6.0 dB Q 0.71"
    let candidate = try ParametricEQ.parse(Data(example.utf8))
    precondition(candidate.count == 3 && candidate.profile.bands[0].frequency == 58)
    precondition(candidate.profile.bands.dropFirst().allSatisfy { !$0.enabled })
    precondition(candidate.profile.bands[2].shape == .high && candidate.profile.bands[9].frequency == 16000)
    let special = "\u{feff}# comment\r\n\r\npreamp:\t-4.55 db\r\nfilter 10: off LSC fc 40.5 hz gain +1.55 db q .305"
    var imported = try ParametricEQ.parse(Data(special.utf8)).profile
    precondition(imported.preamp == -4.6 && imported.bands[9].frequency == 41)
    precondition(imported.bands[9].gain == 1.6 && imported.bands[9].q == 0.31)
    imported.reset(9)
    precondition(imported.bands[9] == ParametricEQ().bands[9] && !imported.bands[0].enabled && imported.preamp == -4.6)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let exact = example.padding(toLength: 16384, withPad: " ", startingAt: 0)
    try Data(exact.utf8).write(to: url)
    let fromFile = try ParametricEQ.read(url)
    precondition(fromFile.profile == candidate.profile)
    try Data((exact+" ").utf8).write(to: url)
    precondition((try? ParametricEQ.read(url)) == nil)
    precondition((try? ParametricEQ.parse(Data([0xff,0xfe]))) == nil)
    for bad in [header, line, header+header+line, header+line+line, example+"\nunsupported",
                "Preamp: 6.001 dB\n"+line, "Preamp: -24.01 dB\n"+line,
                example.replacingOccurrences(of: "58 Hz", with: "19.999 Hz"),
                example.replacingOccurrences(of: "58 Hz", with: "20000.001 Hz"),
                example.replacingOccurrences(of: "-6.0", with: "NaN"),
                example.replacingOccurrences(of: "-6.0", with: "12.01"),
                example.replacingOccurrences(of: "1.00", with: "10.001"),
                example.replacingOccurrences(of: "1.00", with: "0.299"),
                example.replacingOccurrences(of: "1:", with: "11:"),
                example.replacingOccurrences(of: "PK", with: "HS"),
                example.replacingOccurrences(of: "OFF", with: "MAYBE")] {
      precondition((try? ParametricEQ.parse(Data(bad.utf8))) == nil, bad)
    }
    precondition(eq.profile == ParametricEQ() && !eq.isEnabled)
    eq.replace(imported)
    precondition(eq.configuration.advanced == nil && !eq.isEnabled)
    eq.isEnabled = true
    let saved = PlaybackEqualizer(defaults: defaults)
    precondition(saved.mode == .advanced && saved.configuration.advanced == imported)
    saved.mode = .basic
    precondition(saved.isEnabled && saved.configuration.advanced == nil && saved.preset == .user)
    precondition(saved.userGainsMilliBel[1] == 340 && saved.configuration.basicEnabled)
    precondition(ParametricEQ.frequency(0) == 20 && ParametricEQ.frequency(1) == 20000)
    for (range,step) in [(20.0...20000,1.0),(-12...12,0.1),(0.3...10,0.01),(-24...6,0.1)] {
      var value = range.lowerBound
      for i in 1...Int(((range.upperBound - range.lowerBound)/step).rounded()) {
        value = ParametricEQ.stepped(value + step, range: range, step: step)
        precondition(abs(value - (range.lowerBound + Double(i)*step)) < 1e-9)
      }
      precondition(ParametricEQ.stepped(value + step, range: range, step: step) == range.upperBound)
      precondition(ParametricEQ.stepped(range.lowerBound - step, range: range, step: step) == range.lowerBound)
    }
    print("PASS fine steps, import boundaries, atomic edits, persistence, master and Basic restoration")
  }
  @MainActor static func checkTap() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let pcm = buffer(48000,1,48000)
    for i in 0..<48000 { pcm.floatChannelData![0][i] = 0.25 * sin(Float(i)*Float.pi/24) }
    do {
      let file = try AVAudioFile(forWriting: url, settings: pcm.format.settings)
      try file.write(from: pcm)
    }
    let asset = AVURLAsset(url: url)
    let tracks = try await asset.loadTracks(withMediaType: .audio)
    var profile = ParametricEQ()
    profile.bands[5].gain = -6
    let tap = RemotePlaybackEqualizerTap(EQConfiguration(enabled: true, gains: [], advanced: profile))
    tap.setReplayGain(-3)
    let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: pcm.format.settings)
    output.audioMix = tap.makeAudioMix(trackID: tracks[0].trackID)
    let reader = try AVAssetReader(asset: asset)
    reader.add(output)
    precondition(reader.startReading())
    var power = 0.0, samples = 0
    while let block = output.copyNextSampleBuffer() {
      let data = CMSampleBufferGetDataBuffer(block)!
      let bytes = CMBlockBufferGetDataLength(data)
      var floats = [Float](repeating: 0, count: bytes/4)
      let status = floats.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: bytes, destination: $0.baseAddress!) }
      precondition(status == 0)
      for v in floats {
        if samples >= 24000 { power += Double(v)*Double(v) }
        samples += 1
      }
    }
    let db = 10*log10(power/(Double(samples-24000)*0.25*0.25/2))
    print("Audio mix gain",db,samples)
    precondition(abs(db + 9) < 0.08)
    withExtendedLifetime(tap) {}
  }
  @MainActor static func main() async throws {
    try await checkTap()
    try checkEngine()
  }

  @MainActor static func checkEngine() throws {
    try profileChecks()
    renderChecks()
    let engine = AVAudioEngine()
    let source = AVAudioPlayerNode()
    let node = AVAudioUnitEQ(numberOfBands: 1)
    node.bands[0].bypass = true
    let rate = 48000.0
    let format = AVAudioFormat(standardFormatWithSampleRate:rate, channels:2)!
    engine.attach(node)
    engine.attach(source)
    let deck = DeckEqualizer(node)
    engine.connect(source,to:node,format:format)
    engine.connect(node,to:engine.mainMixerNode,format:format)
    var profile = ParametricEQ()
    profile.bands[5].gain = -6
    deck.processor.update(profile)
    deck.processor.prepare(rate:rate,channels:2)
    let secondSource = AVAudioPlayerNode()
    let secondNode = AVAudioUnitEQ(numberOfBands: 1)
    secondNode.bands[0].bypass = true
    let secondDeck = DeckEqualizer(secondNode)
    engine.attach(secondNode)
    engine.attach(secondSource)
    engine.connect(secondSource, to: secondNode, format: format)
    engine.connect(secondNode, to: engine.mainMixerNode, format: format)
    secondDeck.processor.update(profile)
    secondDeck.processor.prepare(rate: rate, channels: 2)
    source.volume = 0.5
    secondSource.volume = 0.5
    try engine.enableManualRenderingMode(.offline,format:format,maximumFrameCount:1024)
    try engine.start()
    let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:48000)!
    buffer.frameLength = 48000
    for i in 0..<48000 { buffer.floatChannelData![0][i] = 0.25 * sin(Float(i)*Float.pi/24) }
    memset(buffer.floatChannelData![1], 0, 48000 * MemoryLayout<Float>.stride)
    source.scheduleBuffer(buffer)
    secondSource.scheduleBuffer(buffer)
    secondSource.play()
    source.play()
    let out = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:1024)!
    var power = 0.0
    for j in 0..<40 {
      let result = try engine.renderOffline(960,to:out)
      precondition(result == .success)
      if j >= 20 {
        for i in 0..<960 { power += pow(Double(out.floatChannelData![0][i]),2) }
      }
    }
    let db = 10*log10(power/(20*960*0.25*0.25/2))
    print("Two-deck engine gain",db)
    withExtendedLifetime((deck,secondDeck)) { engine.stop() }
    precondition(abs(db + 6) < 0.08)
  }
}
