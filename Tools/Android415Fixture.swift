import Foundation
struct ResonanceDiagnostics {
  static let shared = ResonanceDiagnostics()
  func recordDeferred(_ event: String, details: [String: String]) {}
}

@main struct Android415Checks {
  @MainActor static func main() async throws {
    struct Case: Decodable {
      let route: String
      let notifications: [String]
      let expectedLeftToRight: [Flip7Report.Meter]
    }
    let tests = try JSONDecoder().decode([Case].self, from: Data(contentsOf: URL(fileURLWithPath: "Docs/FLIP7-CASES.json")))
    for test in tests {
      var report = Flip7Report()
      for hex in test.notifications {
        let bytes = Array(hex)
        report.append(Data(stride(from: 0, to: bytes.count, by: 2).map { UInt8(String(bytes[$0...$0+1]), radix: 16)! }))
      }
      precondition(report.meters(test.route) == test.expectedLeftToRight)
    }
    print("PASS Flip 7", tests.count)
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let eq = PlaybackEqualizer(defaults: defaults)
    var custom = ParametricEQ()
    custom.bands[0].frequency = 58
    eq.replace(custom)
    for id in ["A","B"] {
      var profile = ParametricEQ()
      profile.preamp = id == "A" ? -3 : -5
      eq.save(profile, as: id, apply: false)
      eq.route(id, name: "same")
      eq.assign(id, to: id)
    }
    eq.save(custom, as: " b ", apply: true)
    precondition(eq.profile == custom && eq.names == ["A","B"] && eq.nameForSave("Custom") == nil)
    eq.setAutomatic(true)
    precondition(eq.profile.preamp == -5)
    eq.route("A", name: "same")
    precondition(eq.profile.preamp == -3)
    var edited = eq.profile
    edited.preamp = -2
    eq.replace(edited)
    eq.route("A", name: "renamed")
    precondition(eq.profile == edited)
    let restored = PlaybackEqualizer(defaults: defaults)
    restored.route("B", name: "same")
    precondition(restored.profile.preamp == -5)
    restored.route("C", name: "same")
    precondition(restored.profile == custom)
    restored.route("A", name: "same")
    restored.removeProfile("A")
    precondition(restored.assignment == nil && restored.profile == custom && !restored.isEnabled)
    restored.loadProfile("B")
    precondition(restored.profile.preamp == -5)
    restored.loadProfile(nil)
    precondition(restored.profile == custom)
    let models = AutoEqCatalog.index(try String(contentsOfFile: "Resonance/Resources/AutoEq/index.txt", encoding: .utf8))
    precondition(models.count == 6033)
    print("PASS profiles and assignments", models.count)
    if CommandLine.arguments.contains("--online") {
      for (key, db) in [("jbllive770nc",-3.5),("jbllive770ncancon",-3.9),("jbllive770ncpassive",-6.1)] {
        let result = try await AutoEqCatalog.fetch(models.first { $0.key == key }!)
        precondition(abs(result.preamp - db) < 0.001)
        print("PASS",key,db)
      }
    }
  }
}
