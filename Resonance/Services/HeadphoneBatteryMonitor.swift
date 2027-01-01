import AVFoundation
import Foundation
@preconcurrency import JL_BLEKit
@preconcurrency import CoreBluetooth

private final class BluetoothManagerBox: @unchecked Sendable {
  let manager: JL_BLEMultiple
  init(_ manager: JL_BLEMultiple) { self.manager = manager }
}

@MainActor
final class HeadphoneBatteryMonitor: ObservableObject {
  @Published private(set) var deviceName: String?
  @Published private(set) var headphoneLevel: Int?
  @Published private(set) var leftLevel: Int?
  @Published private(set) var rightLevel: Int?
  @Published private(set) var caseLevel: Int?
  @Published private(set) var isEarbudAccessory = false
  @Published private(set) var leftCharging = false
  @Published private(set) var rightCharging = false
  @Published private(set) var caseCharging = false

  private var bluetooth: JL_BLEMultiple?
  private var activeEntity: JL_EntityM?
  private var activeDeviceUUID: String?
  private var connectingDeviceUUID: String?
  private var routeEDRAddress = ""
  private var routeAliases: [String] = []
  private var routeName = ""
  private var displayedRouteName: String?
  private var scanTimer: Timer?
  private var batteryPollTimer: Timer?
  private var batteryQueryTimeoutTimer: Timer?
  private var displayRouteLossTask: Task<Void, Never>?
  private var routeObserver: NSObjectProtocol?
  private var batteryObserver: NSObjectProtocol?
  private var deviceFoundObserver: NSObjectProtocol?
  private var standardBatteryBridge: BluetoothLEBatteryBridge?
  // A late reply from a dismissed player must not restart polling or
  // cancel a query issued after the player is opened again.
  private var session = 0
  private var isRunning = false
  private var didLogVendorMatch = false
  private var didLogEmptyVendorScan = false
  private var nextVendorScanContinuation = Date.distantPast
  private var batteryQueryInFlight = false
  private var batteryQueryGeneration = 0
  private var unqualifiedEarbudSide = 0
  private var nextVendorConnectionAttempt = Date.distantPast
  private var vendorConnectionDisabledForRoute = false
  private var lastLoggedEntitySnapshots: [String: String] = [:]

  @Published private(set) var isSpeaker = false
  struct SpeakerMeter: Equatable {
    let level: Int
    let charging: Bool
  }
  @Published private(set) var speakerMeter: SpeakerMeter?
  @Published private(set) var linkedSpeakerMeter: SpeakerMeter?
  private func restoreSpeakerFallback() {
    speakerDirectUntil = 0
    linkedSpeakerMeter = nil
    speakerMeter = speakerFallback.map { SpeakerMeter(level: $0, charging: false) }
  }
  private var routeUID = ""
  private var rememberedSpeakerRoutes: [String: String] = [:]
  private var verifiedPopAddresses = Set<String>()
  private var popHistory: Task<[String: String], Never>?
  private var popReconnect: Task<Void, Never>?
  private var routedPopID: UUID?
  private var probingPop = false
  private var probeReports = Set<String>()
  private var speakerStarted = 0.0
  private var flipCache: (uid: String, id: UUID)?
  private var speakerFallback: Int?
  private var speakerDirectUntil = 0.0
  private var speakerScanLimit: Task<Void, Never>?
  private var speakerRouteGeneration = 0

  private func speakerReading(_ level: Int, direct: Bool, charging: Bool = false, source: String = "jieli") {
    guard isRunning, isSpeaker, !routeUID.isEmpty, (0...100).contains(level),
          AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { $0.uid == routeUID }) else { return }
    let now = ProcessInfo.processInfo.systemUptime
    if direct {
      speakerDirectUntil = now + (now - speakerStarted >= 115 ? 35 : 9.5)
    } else {
      speakerFallback = level
      guard now >= speakerDirectUntil else { return }
    }
    let meter = SpeakerMeter(level: level, charging: charging)
    if !direct { linkedSpeakerMeter = nil }
    if speakerMeter != meter {
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.speaker.reading", details: [
        "source": direct ? source : "standard", "level": String(level), "charging": String(charging),
        "elapsedSeconds": String(Int(now - speakerStarted))
      ])
      speakerMeter = meter
    }
  }

  private func scheduleSpeakerPoll() {
    guard isRunning, isSpeaker, batteryPollTimer == nil else { return }
    let elapsed = ProcessInfo.processInfo.systemUptime - speakerStarted
    let interval = SpeakerBatteryPolicy.interval(elapsed)
    batteryPollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] timer in
      MainActor.assumeIsolated {
        guard let self, self.batteryPollTimer === timer, self.isRunning, self.isSpeaker else { return }
        self.batteryPollTimer = nil
        let now = ProcessInfo.processInfo.systemUptime
        if self.speakerDirectUntil > 0 && now >= self.speakerDirectUntil {
          self.restoreSpeakerFallback()
        }
        if let entity = self.activeEntity {
          self.requestBattery(for: entity)
        } else {
          _ = self.standardBatteryBridge?.poll()
        }
        self.scheduleSpeakerPoll()
      }
    }
  }

  private func resetSpeakerSession() {
    probingPop = false
    probeReports.removeAll()
    popReconnect?.cancel()
    popReconnect = nil
    routedPopID = nil
    speakerRouteGeneration &+= 1
    speakerScanLimit?.cancel()
    speakerScanLimit = nil
    routeUID = ""
    speakerFallback = nil
    restoreSpeakerFallback()
  }

  func start() {
    guard !isRunning else { return }
    isRunning = true
    let sessionID = session
    ResonanceDiagnostics.shared.recordDeferred("battery.monitor.started")
    routeObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.routeChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.refreshRoute() }
    }
    batteryObserver = NotificationCenter.default.addObserver(
      forName: NSNotification.Name(rawValue: kJL_MANAGER_HEADSET_ADV),
      object: nil,
      queue: .main
    ) { [weak self] note in
      let info = note.object as? NSDictionary
      let values = info?[kJL_MANAGER_KEY_OBJECT] as? NSDictionary
      let deviceID = info?[kJL_MANAGER_KEY_UUID].map { String(describing: $0) } ?? ""
      let left = Self.numericLevel(values?["POWER_L"])
      let right = Self.numericLevel(values?["POWER_R"])
      let chargingCase = Self.numericLevel(values?["POWER_C"])
      let leftIsCharging = Self.booleanFlag(values?["ISCHARGING_L"])
      let rightIsCharging = Self.booleanFlag(values?["ISCHARGING_R"])
      let caseIsCharging = Self.booleanFlag(values?["ISCHARGING_C"])
      let hasPayload = values != nil
      Task { @MainActor in
        guard let self, self.session == sessionID else { return }
        ResonanceDiagnostics.shared.recordDeferred("battery.vendor.adv_update", details: [
          "payload": hasPayload ? "present" : "missing",
          "left": left.map { String($0) } ?? "missing",
          "right": right.map { String($0) } ?? "missing",
          "case": chargingCase.map { String($0) } ?? "missing",
          "leftCharging": leftIsCharging.map { String($0) } ?? "missing",
          "rightCharging": rightIsCharging.map { String($0) } ?? "missing",
          "caseCharging": caseIsCharging.map { String($0) } ?? "missing"
        ])
        self.applyBatteryLevels(
          deviceID: deviceID,
          left: left,
          right: right,
          caseLevel: chargingCase,
          leftCharging: leftIsCharging,
          rightCharging: rightIsCharging,
          caseCharging: caseIsCharging,
          replaceMissingValues: true
        )
      }
    }
    deviceFoundObserver = NotificationCenter.default.addObserver(
      forName: Notification.Name(rawValue: kJL_BLE_M_FOUND),
      object: nil,
      queue: .main
    ) { [weak self] note in
      let entity = note.object as? JL_EntityM
      Task { @MainActor in
        guard let self, self.session == sessionID else { return }
        self.handleDiscoveredEntity(entity)
      }
    }
    standardBatteryBridge = BluetoothLEBatteryBridge { [weak self] name, level in
      guard let self, self.session == sessionID else { return }
      if self.isSpeaker { self.speakerReading(level, direct: false); return }
      if self.standardBatteryBridge?.canPoll == true { self.startBatteryPolling() }
      if self.deviceName != name { self.deviceName = name }
      if self.isEarbudAccessory || self.isLikelyEarbudAccessory(name) {
        self.isEarbudAccessory = true
        self.headphoneLevel = nil
        self.assignUnqualifiedEarbudBattery(level)
      } else if self.headphoneLevel != level {
        self.headphoneLevel = level
      }
    }
    standardBatteryBridge?.onXtreme = { [weak self] readings in
      guard let self, self.session == sessionID, self.isRunning, self.isSpeaker,
            AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { $0.uid == self.routeUID }) else { return }
      let peer = readings.dropFirst().first.map { SpeakerMeter(level: $0.level, charging: $0.charging) }
      if self.linkedSpeakerMeter != peer { self.linkedSpeakerMeter = peer }
      if let first = readings.first {
        self.speakerReading(first.level, direct: true, charging: first.charging, source: "xtreme")
      } else {
        self.restoreSpeakerFallback()
      }
    }
    standardBatteryBridge?.onSpeakerDisconnect = { [weak self] in
      guard let self, self.session == sessionID, self.isSpeaker else { return }
      self.speakerFallback = nil
      self.restoreSpeakerFallback()
    }
    refreshRoute()
  }

  func stop() {
    guard isRunning else { return }
    ResonanceDiagnostics.shared.recordDeferred("battery.monitor.stopped", details: [
      "preservingAccessoryDisplay": String(isEarbudAccessory),
      "leftKnown": String(leftLevel != nil),
      "rightKnown": String(rightLevel != nil)
    ])
    isRunning = false
    resetSpeakerSession()
    session &+= 1
    batteryQueryInFlight = false
    scanTimer?.invalidate()
    scanTimer = nil
    batteryPollTimer?.invalidate()
    batteryPollTimer = nil
    batteryQueryTimeoutTimer?.invalidate()
    batteryQueryTimeoutTimer = nil
    bluetooth?.scanStop()
    standardBatteryBridge?.stop()
    standardBatteryBridge = nil
    if let activeEntity, let bluetooth {
      if !isSpeaker { activeEntity.mCmdManager.mTwsManager.cmdHeadsetAdvEnable(false) }
      bluetooth.disconnectEntity(activeEntity) { _ in }
    }
    bluetooth = nil
    activeEntity = nil
    routeName = ""
    displayRouteLossTask?.cancel()
    displayRouteLossTask = nil
    routeEDRAddress = ""
    routeAliases = []
    activeDeviceUUID = nil
    connectingDeviceUUID = nil
    lastLoggedEntitySnapshots = [:]
    if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
    if let batteryObserver { NotificationCenter.default.removeObserver(batteryObserver) }
    if let deviceFoundObserver { NotificationCenter.default.removeObserver(deviceFoundObserver) }
    routeObserver = nil
    batteryObserver = nil
    deviceFoundObserver = nil
    // The player may disappear briefly when iOS backgrounds the app or locks
    // the screen. Keep the last accessory identity and readings for the UI.
  }

  private func refreshRoute() {
    guard isRunning else { return }
    let bluetoothOutput = AVAudioSession.sharedInstance().currentRoute.outputs.first {
      $0.portType == .bluetoothA2DP || $0.portType == .bluetoothHFP || $0.portType == .bluetoothLE
    }
    guard let bluetoothOutput else {
      stopSearchingAndDisconnect(clearDisplay: false)
      ResonanceDiagnostics.shared.recordDeferred("battery.route.display_preserved", details: [
        "reason": "temporary-no-bluetooth-output", "graceSeconds": "5",
      ])
      displayRouteLossTask?.cancel()
      displayRouteLossTask = Task { @MainActor [weak self] in
        try? await Task.sleep(for: .seconds(5))
        guard let self, !Task.isCancelled, self.isRunning,
              AVAudioSession.sharedInstance().currentRoute.outputs.allSatisfy({
                $0.portType != .bluetoothA2DP && $0.portType != .bluetoothHFP && $0.portType != .bluetoothLE
              }) else { return }
        ResonanceDiagnostics.shared.recordDeferred("battery.route.display_cleared", details: [
          "reason": "bluetooth-route-absent-for-grace-period"
        ])
        self.displayedRouteName = nil
        self.clearReadings()
        self.displayRouteLossTask = nil
      }
      return
    }
    let newRouteName = bluetoothOutput.portName
    displayRouteLossTask?.cancel()
    displayRouteLossTask = nil
    guard newRouteName != routeName || bluetoothOutput.uid != routeUID else { return }
    let sameAccessory = displayedRouteName == newRouteName && (routeUID.isEmpty || routeUID == bluetoothOutput.uid)
    stopSearchingAndDisconnect(clearDisplay: !sameAccessory)
    speakerStarted = ProcessInfo.processInfo.systemUptime
    routeUID = bluetoothOutput.uid
    routeName = newRouteName
    displayedRouteName = newRouteName
    vendorConnectionDisabledForRoute = false
    let edrInfo = JL_BLEMultiple.outputEdrInfo() as? [String: Any] ?? [:]
    routeEDRAddress = normalizedAddress(edrInfo["ADDRESS"] as? String ?? "")
    routeAliases = [newRouteName, edrInfo["NAME"] as? String ?? ""]
      .map(normalizedName)
      .filter { !$0.isEmpty }
    deviceName = newRouteName
    ResonanceDiagnostics.shared.recordDeferred("battery.route.connected", details: [
      "type": bluetoothOutput.portType.rawValue,
      "hasEDRAddress": routeEDRAddress.isEmpty ? "false" : "true",
      "hasNameAlias": routeAliases.isEmpty ? "false" : "true"
    ])
    // Route labels are user-editable. Verified hardware wins over hints,
    // and an unknown label must never suppress the bounded product check.
    let vendorRouteName = edrInfo["NAME"] as? String ?? ""
    let names = [newRouteName, vendorRouteName]
    let knownHeadphones = names.contains(where: SpeakerBatteryPolicy.isHeadphone)
    let radioHint = !knownHeadphones && SpeakerBatteryPolicy.xtremeRadio(routeEDRAddress)
    let knownPop = verifiedPopAddresses.contains(routeEDRAddress)
    let kind = SpeakerBatteryPolicy.routeKind(names: names, address: routeEDRAddress, verifiedPop: knownPop,
                                              remembered: rememberedSpeakerRoutes[bluetoothOutput.uid])
    ResonanceDiagnostics.shared.recordDeferredAlways("battery.route.classification", details: [
      "kind": kind ?? (knownHeadphones ? "headphones" : "unclassified"),
      "originalSpeakerHint": String(radioHint), "verifiedPop": String(knownPop)
    ])
    let generation = speakerRouteGeneration
    let route = routeUID
    standardBatteryBridge?.flipCache = flipCache
    standardBatteryBridge?.flipAddress = !knownHeadphones && !knownPop && SpeakerBatteryPolicy.validRadio(routeEDRAddress) ? routeEDRAddress : ""
    standardBatteryBridge?.onFlip = { [weak self] meters in
      guard let self, self.isRunning,
            self.speakerRouteGeneration == generation, self.routeUID == route,
            AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { $0.uid == route }) else { return }
      self.flipCache = self.standardBatteryBridge?.flipCache
      guard let first = meters.first else {
        if self.rememberedSpeakerRoutes[route] == "flip7" { self.restoreSpeakerFallback() }
        return
      }
      self.probingPop = false
      self.speakerScanLimit?.cancel()
      self.scanTimer?.invalidate()
      self.bluetooth?.scanStop()
      if !self.isSpeaker {
        self.batteryPollTimer?.invalidate()
        self.batteryPollTimer = nil
      }
      self.isSpeaker = true
      self.isEarbudAccessory = false
      self.rememberedSpeakerRoutes[route] = "flip7"
      self.linkedSpeakerMeter = meters.dropFirst().first.map { SpeakerMeter(level: $0.percent, charging: $0.charging) }
      self.speakerReading(first.percent, direct: true, charging: first.charging, source: "flip7")
      self.scheduleSpeakerPoll()
    }
    if let kind { rememberedSpeakerRoutes[bluetoothOutput.uid] = kind }
    isSpeaker = kind != nil
    if let kind {
      speakerStarted = ProcessInfo.processInfo.systemUptime
      isEarbudAccessory = false
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.speaker.route", details: ["kind": kind])
      scheduleSpeakerPoll()
      if kind != "popParty" {
        standardBatteryBridge?.start(routeName: newRouteName, speaker: true,
                                     checkJBL: kind == "xtreme" && radioHint, alias: vendorRouteName, uid: routeUID)
      }
      limitSpeakerDiscovery(pop: kind == "popParty")
      if kind != "popParty" {
        guard !radioHint, SpeakerBatteryPolicy.validRadio(routeEDRAddress) else { return }
        probingPop = true
      }
    } else {
      if isJieLiAccessory(newRouteName) || isJieLiAccessory(vendorRouteName) {
        standardBatteryBridge?.stop()
      } else {
        standardBatteryBridge?.start(routeName: newRouteName, alias: vendorRouteName, uid: routeUID)
      }
      if isLikelyEarbudAccessory(newRouteName) || isLikelyEarbudAccessory(vendorRouteName) {
        startBatteryPolling()
      } else {
        vendorConnectionDisabledForRoute = true
        // A renamed Pop Party may have no brand or model in either audio alias.
        // Only look for a route-matched speaker, never connect to arbitrary headsets.
        guard SpeakerBatteryPolicy.validRadio(routeEDRAddress) else { return }
        probingPop = true
        limitSpeakerDiscovery(pop: true)
      }
    }

    let manager = JL_BLEMultiple()
    // Configure the RCSP service before scanning. We perform our own
    // active-output matching, so the SDK's optional name filter stays off.
    manager.jl_BLE_SERVICE = "AE00"
    manager.jl_BLE_RCSP_W = "AE01"
    manager.jl_BLE_RCSP_R = "AE02"
    manager.ble_FILTER_ENABLE = false
    // Match Project Watch's RCSP setup. Without RCSP authentication enabled,
    // JieLi can discover the earbuds while every live ADV query times out.
    manager.authEnable = true
    manager.ble_TIMEOUT = 10
    manager.bleDeviceTypeArr = [
      NSNumber(value: 0), NSNumber(value: 1), NSNumber(value: 2),
      NSNumber(value: 3), NSNumber(value: 4)
    ]
    bluetooth = manager
    manager.scanStart()
    if SpeakerBatteryPolicy.validRadio(routeEDRAddress) {
      recoverPop(using: manager)
    }
    didLogVendorMatch = false
    didLogEmptyVendorScan = false
    nextVendorScanContinuation = Date.distantPast
    nextVendorConnectionAttempt = Date.distantPast
    ResonanceDiagnostics.shared.recordDeferred("battery.vendor.scan.started")
    ResonanceDiagnostics.shared.recordDeferred("battery.vendor.scan.configuration", details: [
      "service": manager.jl_BLE_SERVICE,
      "authentication": String(manager.authEnable),
      "deviceTypes": manager.bleDeviceTypeArr?.map(\.stringValue).joined(separator: ",") ?? "default"
    ])
    let managerBox = BluetoothManagerBox(manager)
    scanTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
      guard let self else { return }
      MainActor.assumeIsolated {
        guard self.isRunning else { return }
        self.findMatchingDevice(using: managerBox.manager)
      }
    }
  }

  private func activatePop() {
    probingPop = false
    vendorConnectionDisabledForRoute = false
    standardBatteryBridge?.stop()
    batteryPollTimer?.invalidate()
    batteryPollTimer = nil
    clearReadings()
    deviceName = routeName
    isSpeaker = true
    speakerStarted = ProcessInfo.processInfo.systemUptime
    speakerScanLimit?.cancel()
    limitSpeakerDiscovery(pop: true)
    scheduleSpeakerPoll()
    ResonanceDiagnostics.shared.recordDeferredAlways("battery.speaker.recovered", details: ["kind": "popParty"])
  }

  private func recoverPop(using manager: JL_BLEMultiple) {
    // JieLi caches successful connections in the app's Library directory.
    // Read identity only. A historical percentage must never become a live meter.
    if popHistory == nil {
      popHistory = Task.detached(priority: .utility) {
        guard let url = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
                .appendingPathComponent("BLE_DEVICE_JSON_M.txt"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return SpeakerBatteryPolicy.popHistory(data)
      }
    }
    let generation = speakerRouteGeneration
    popReconnect = Task { @MainActor [weak self, weak manager, popHistory] in
      guard let history = await popHistory?.value, !Task.isCancelled, let self, let manager,
            self.bluetooth === manager, self.speakerRouteGeneration == generation,
            let uuid = history[self.routeEDRAddress] ?? history[self.reversedAddress(self.routeEDRAddress)],
            self.activeEntity == nil, self.connectingDeviceUUID == nil else { return }
      self.routedPopID = UUID(uuidString: uuid)
      self.verifiedPopAddresses.insert(self.routeEDRAddress)
      self.rememberedSpeakerRoutes[self.routeUID] = "popParty"
      if !self.isSpeaker || self.probingPop { self.activatePop() }
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.speaker.history.matched")
      // Give fresh advertisements priority, then reconnect to the verified peripheral
      // even when LabSync or another client prevents a new discovery.
      try? await Task.sleep(for: .milliseconds(1400))
      guard !Task.isCancelled, self.speakerRouteGeneration == generation,
            self.bluetooth === manager, self.activeEntity == nil, self.connectingDeviceUUID == nil,
            AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { $0.uid == self.routeUID }) else { return }
      let central = manager.getCenterManaer()
      guard central.state == .poweredOn else { return }
      let connected = central.retrieveConnectedPeripherals(withServices: [CBUUID(string: "AE00")])
        .contains { $0.identifier.uuidString.caseInsensitiveCompare(uuid) == .orderedSame }
      let entity = manager.makeEntity(withUUID: uuid)
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.speaker.history.lookup", details: [
        "systemConnected": String(connected), "found": String(entity != nil)
      ])
      guard let entity, entity.mUUID.caseInsensitiveCompare(uuid) == .orderedSame else { return }
      self.handleDiscoveredEntity(entity)
    }
  }

  // Use one targeted Core Bluetooth connection request if the vendor SDK times
  // out. iOS can complete the request later without a fresh advertisement callback.
  private func requestPopConnection() {
    guard isRunning, isSpeaker, let id = routedPopID, let bridge = standardBatteryBridge,
          activeEntity == nil, connectingDeviceUUID == nil, bridge.directID != id,
          AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { $0.uid == routeUID }) else { return }
    let generation = speakerRouteGeneration
    bridge.onPopReady = { [weak self] peripheralID in
      guard let self, self.isRunning, self.speakerRouteGeneration == generation,
            self.routedPopID == peripheralID, self.activeEntity == nil,
            self.connectingDeviceUUID == nil, let manager = self.bluetooth,
            let entity = manager.makeEntity(withUUID: peripheralID.uuidString),
            self.outputMatchDetails(for: entity).address,
            AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { $0.uid == self.routeUID }) else { return }
      self.nextVendorConnectionAttempt = Date.distantPast
      self.handleDiscoveredEntity(entity)
    }
    bridge.start(routeName: routeName, speaker: true, directID: id)
  }

  private func limitSpeakerDiscovery(pop: Bool) {
    let newRouteName = routeName
    let generation = speakerRouteGeneration
    speakerScanLimit = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(12))
      guard let self, !Task.isCancelled, self.speakerRouteGeneration == generation else { return }
      if self.probingPop {
        self.probingPop = false
        self.bluetooth?.scanStop()
        self.scanTimer?.invalidate()
        self.scanTimer = nil
        self.bluetooth = nil
        if self.isSpeaker { self.standardBatteryBridge?.finishDiscovery() }
        ResonanceDiagnostics.shared.recordDeferredAlways("battery.speaker.probe.expired", details: [
          "candidateKinds": String(self.probeReports.count)
        ])
        return
      }
      if pop, self.activeEntity == nil {
        self.bluetooth?.scanStop()
        self.scanTimer?.invalidate()
        if self.routedPopID != nil {
          self.requestPopConnection()
        } else {
          self.standardBatteryBridge?.start(routeName: newRouteName, speaker: true)
        }
        try? await Task.sleep(for: .seconds(12))
        guard !Task.isCancelled, self.speakerRouteGeneration == generation else { return }
      }
      self.standardBatteryBridge?.finishDiscovery()
      self.bluetooth?.scanStop()
      self.scanTimer?.invalidate()
      self.scanTimer = nil
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.speaker.discovery", details: [
        "vendorConnected": String(self.activeEntity != nil), "hasLevel": String(self.speakerMeter != nil)
      ])
    }
  }

  private func findMatchingDevice(using manager: JL_BLEMultiple) {
    let devices = manager.blePeripheralArr.compactMap { $0 as? JL_EntityM }
    let matchingDevices = devices.filter(matchesCurrentOutput)
    guard !matchingDevices.isEmpty else {
      if probingPop, Date() >= nextVendorScanContinuation {
        manager.scanContinue()
        nextVendorScanContinuation = Date().addingTimeInterval(7)
      }
      if isSpeaker || probingPop { return }
      if !devices.isEmpty, !didLogVendorMatch {
        didLogVendorMatch = true
        let candidate = devices[0]
        let match = outputMatchDetails(for: candidate)
        ResonanceDiagnostics.shared.recordDeferred("battery.vendor.no_route_match", details: [
          "devices": String(devices.count),
          "candidateType": String(candidate.mType.rawValue),
          "scene": String(candidate.mScene),
          "hasEDR": candidate.mEdr.isEmpty ? "false" : "true",
          "addressMatch": match.address ? "true" : "false",
          "nameMatch": match.name ? "true" : "false"
        ])
      } else if devices.isEmpty, !didLogEmptyVendorScan,
                Date().timeIntervalSince(nextVendorScanContinuation) >= 7 {
        didLogEmptyVendorScan = true
        ResonanceDiagnostics.shared.recordDeferred("battery.vendor.scan.empty")
      }
      if Date() >= nextVendorScanContinuation {
        manager.scanContinue()
        nextVendorScanContinuation = Date().addingTimeInterval(7)
        ResonanceDiagnostics.shared.recordDeferred("battery.vendor.scan.continued")
      }
      return
    }
    let device = matchingDevices.first(where: { $0.mType.rawValue == 1 }) ?? matchingDevices[0]
    if matchingDevices.count > 1 {
      ResonanceDiagnostics.shared.recordDeferred("battery.vendor.route_candidates", details: [
        "count": String(matchingDevices.count),
        "types": matchingDevices.map { String($0.mType.rawValue) }.joined(separator: ","),
        "selectedType": String(device.mType.rawValue)
      ])
    }
    handleDiscoveredEntity(device)
  }

  private func handleDiscoveredEntity(_ device: JL_EntityM?) {
    guard isRunning, bluetooth != nil, let device, matchesCurrentOutput(device) else { return }
    let matchedPop = SpeakerBatteryPolicy.matchesPop(product: device.mPID, type: Int(device.mType.rawValue),
      addressMatches: outputMatchDetails(for: device).address, address: routeEDRAddress)
    if matchedPop, (!isSpeaker || probingPop), activeEntity == nil, connectingDeviceUUID == nil,
       AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { $0.uid == routeUID }) {
      activatePop()
    }
    if !didLogVendorMatch {
      didLogVendorMatch = true
      ResonanceDiagnostics.shared.recordDeferred("battery.vendor.route_match", details: [
        "scene": String(device.mScene),
        "type": String(device.mType.rawValue)
      ])
    }
    if isSpeaker {
      guard activeEntity == nil, connectingDeviceUUID == nil, Date() >= nextVendorConnectionAttempt else { return }
      let verified = SpeakerBatteryPolicy.popProduct(device.mPID)
      if matchedPop {
        if !verifiedPopAddresses.contains(routeEDRAddress) { popHistory = nil }
        routedPopID = UUID(uuidString: device.mUUID)
        verifiedPopAddresses.insert(routeEDRAddress)
        verifiedPopAddresses.insert(reversedAddress(routeEDRAddress))
        rememberedSpeakerRoutes[routeUID] = "popParty"
      }
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.speaker.vendorMatch", details: ["productVerified": String(verified)])
      guard verified else { nextVendorConnectionAttempt = Date().addingTimeInterval(10); return }
    }
    activeDeviceUUID = device.mUUID
    let left = Self.numericLevel(NSNumber(value: device.mPower_L))
    let right = Self.numericLevel(NSNumber(value: device.mPower_R))
    let chargingCase = Self.numericLevel(NSNumber(value: device.mPower_C))
    let snapshot = [
      left.map(String.init) ?? "?",
      right.map(String.init) ?? "?",
      chargingCase.map(String.init) ?? "?",
      String(device.isCharging_L), String(device.isCharging_R), String(device.isCharging_C)
    ].joined(separator: ",")
    if lastLoggedEntitySnapshots[device.mUUID] != snapshot {
      lastLoggedEntitySnapshots[device.mUUID] = snapshot
      ResonanceDiagnostics.shared.recordDeferred("battery.vendor.entity_snapshot", details: [
        "type": String(device.mType.rawValue),
        "scene": String(device.mScene),
        "left": left.map(String.init) ?? "missing",
        "right": right.map(String.init) ?? "missing",
        "case": chargingCase.map(String.init) ?? "missing",
        "chargingLeft": String(device.isCharging_L),
        "chargingRight": String(device.isCharging_R),
        "chargingCase": String(device.isCharging_C)
      ])
    }
    // Multi-component battery values identify the TWS meter even when JieLi
    // reports its charging-case entity as the route-matched device type.
    isEarbudAccessory = !isSpeaker && (device.mType.rawValue == 1 || left != nil || right != nil || chargingCase != nil)
    applyBatteryLevels(
      deviceID: device.mUUID,
      left: left,
      right: right,
      caseLevel: chargingCase,
      leftCharging: device.isCharging_L,
      rightCharging: device.isCharging_R,
      caseCharging: device.isCharging_C,
      replaceMissingValues: true
    )

    guard isSpeaker || isEarbudAccessory, !vendorConnectionDisabledForRoute,
          activeEntity == nil, connectingDeviceUUID != device.mUUID,
          (isSpeaker || device.mScene == 0 || device.mScene == 2), Date() >= nextVendorConnectionAttempt,
          let bluetooth else { return }
    connectingDeviceUUID = device.mUUID
    nextVendorConnectionAttempt = Date().addingTimeInterval(10)
    ResonanceDiagnostics.shared.recordDeferred("battery.vendor.connect.started", details: [
      "scene": String(device.mScene),
      "type": String(device.mType.rawValue)
    ])
    let sessionID = session
    let generation = speakerRouteGeneration
    bluetooth.connectEntity(device) { [weak self, device] status in
      Task { @MainActor in
        guard let self, self.session == sessionID, self.speakerRouteGeneration == generation else { return }
        if status.rawValue == 2 { return }
        guard status.rawValue == 8 else {
          ResonanceDiagnostics.shared.recordDeferred("battery.vendor.connect_status", details: ["status": String(status.rawValue)])
          self.connectingDeviceUUID = nil
          self.nextVendorConnectionAttempt = Date().addingTimeInterval(10)
          if self.isSpeaker, status.rawValue == 4 || status.rawValue == 1 {
            self.requestPopConnection()
          }
          return
        }
        self.activeEntity = device
        self.activeDeviceUUID = device.mUUID
        self.connectingDeviceUUID = nil
        ResonanceDiagnostics.shared.recordDeferred("battery.vendor.connected")
        if !self.isSpeaker { device.mCmdManager.mTwsManager.cmdHeadsetAdvEnable(true) }
        else {
          bluetooth.scanStop()
          self.scanTimer?.invalidate()
          self.scanTimer = nil
          self.standardBatteryBridge?.stop()
        }
        self.startBatteryPolling()
        Task { @MainActor [weak self, weak device] in
          try? await Task.sleep(for: .milliseconds(350))
          guard let self, let device, self.session == sessionID,
                self.activeEntity?.mUUID == device.mUUID else { return }
          self.requestBattery(for: device)
        }
      }
    }
  }

  private func matchesCurrentOutput(_ candidate: JL_EntityM) -> Bool {
    let details = outputMatchDetails(for: candidate)
    if probingPop {
      let product = candidate.mPID
      let validProduct = product.count <= 8 && product.allSatisfy { $0.isHexDigit || $0 == "x" }
      let ble = normalizedAddress(candidate.mBleAddr)
      let bleMatches = ble == routeEDRAddress || reversedAddress(ble) == routeEDRAddress
      let code = (details.address || bleMatches) && validProduct ? product : "other"
      let key = "\(candidate.mType.rawValue)-\(details.address)-\(bleMatches)-\(code)-\(SpeakerBatteryPolicy.popProduct(product))"
      if probeReports.count < 8, probeReports.insert(key).inserted {
        ResonanceDiagnostics.shared.recordDeferredAlways("battery.speaker.probe.candidate", details: [
          "type": String(candidate.mType.rawValue), "product": code,
          "pop": String(SpeakerBatteryPolicy.popProduct(product)), "addressMatch": String(details.address),
          "bleMatch": String(bleMatches), "hasAddress": String(!candidate.mEdr.isEmpty),
          "linked": String(candidate.isEdrLinked)
        ])
      }
      return SpeakerBatteryPolicy.matchesPop(product: candidate.mPID, type: Int(candidate.mType.rawValue),
        addressMatches: details.address, address: routeEDRAddress)
    }
    if details.address { return true }
    if isSpeaker {
      let names = [candidate.mItem, candidate.mPeripheral.name ?? ""].map(normalizedName)
      return (routeEDRAddress.isEmpty || candidate.mEdr.isEmpty) && names.contains(where: routeAliases.contains)
    }
    return details.name
  }

  private func outputMatchDetails(for candidate: JL_EntityM) -> (address: Bool, name: Bool) {
    let candidateAddress = normalizedAddress(candidate.mEdr)
    let directAddressMatch = !routeEDRAddress.isEmpty && candidateAddress == routeEDRAddress
    let reversedAddressMatch = !routeEDRAddress.isEmpty && reversedAddress(candidateAddress) == routeEDRAddress
    let candidateNames = [candidate.mItem, candidate.mPeripheral.name ?? ""]
      .map(normalizedName)
      .filter { !$0.isEmpty }
    let nameMatch = candidateNames.contains { candidateKey in
      routeAliases.contains { routeKey in
        candidateKey == routeKey || candidateKey.contains(routeKey) || routeKey.contains(candidateKey)
      }
    }
    return (directAddressMatch || reversedAddressMatch, nameMatch)
  }

  private func reversedAddress(_ value: String) -> String {
    guard value.count == 12 else { return "" }
    return stride(from: 0, to: value.count, by: 2)
      .map { offset in
        let start = value.index(value.startIndex, offsetBy: offset)
        let end = value.index(start, offsetBy: 2)
        return String(value[start..<end])
      }
      .reversed()
      .joined()
  }

  // One timer per player session. Notifications never reset its cadence.
  private func startBatteryPolling() {
    if isSpeaker { scheduleSpeakerPoll(); return }
    guard isRunning, batteryPollTimer == nil else { return }
    batteryPollTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] timer in
      MainActor.assumeIsolated {
        guard let self, self.isRunning, self.batteryPollTimer === timer else {
          timer.invalidate()
          return
        }
        if let entity = self.activeEntity {
          self.requestBattery(for: entity)
        } else {
          _ = self.standardBatteryBridge?.poll()
          if let bluetooth = self.bluetooth {
            bluetooth.scanContinue()
          }
          ResonanceDiagnostics.shared.recordDeferred("battery.poll.tick", details: [
            "vendorConnected": "false"
          ])
        }
      }
    }
  }

  private func requestBattery(for entity: JL_EntityM) {
    guard isRunning, !batteryQueryInFlight else { return }
    if isSpeaker, routedPopID != nil, entity.mPeripheral.state == .disconnected {
      activeEntity = nil
      connectingDeviceUUID = nil
      restoreSpeakerFallback()
      requestPopConnection()
      return
    }
    let sessionID = session
    batteryQueryGeneration &+= 1
    let queryID = batteryQueryGeneration
    batteryQueryInFlight = true
    if isSpeaker {
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.speaker.query", details: [
        "elapsedSeconds": String(Int(ProcessInfo.processInfo.systemUptime - speakerStarted))
      ])
    }
    ResonanceDiagnostics.shared.recordDeferred("battery.vendor.query.started", details: [
      "query": String(queryID), "flags": "all"
    ])
    batteryQueryTimeoutTimer?.invalidate()
    batteryQueryTimeoutTimer = Timer.scheduledTimer(withTimeInterval: isSpeaker ? 4.5 : 4, repeats: false) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.session == sessionID, self.batteryQueryInFlight,
              self.batteryQueryGeneration == queryID else { return }
        self.batteryQueryInFlight = false
        if self.isSpeaker {
          self.restoreSpeakerFallback()
          ResonanceDiagnostics.shared.recordDeferredAlways("battery.speaker.timeout")
        }
        ResonanceDiagnostics.shared.recordDeferred("battery.vendor.query.timeout", details: [
          "query": String(queryID), "pollingContinues": "true"
        ])
      }
    }
    let tws = entity.mCmdManager.mTwsManager
    // Project Watch requests the complete ADV info mask (0xffffffff). Some
    // JieLi TWS firmware does not answer the narrower electricity-only flag.
    tws.cmdHeadsetGetAdvFlag(.all) { [weak self] values in
      let deviceID = String(entity.mUUID)
      guard let values = values as? [String: Any] else {
        Task { @MainActor in
          guard self?.session == sessionID, self?.batteryQueryInFlight == true,
                self?.batteryQueryGeneration == queryID else { return }
          self?.batteryQueryInFlight = false
          self?.batteryQueryTimeoutTimer?.invalidate()
          self?.batteryQueryTimeoutTimer = nil
          ResonanceDiagnostics.shared.recordDeferred("battery.vendor.response.invalid")
        }
        return
      }
      let left = Self.numericLevel(values["POWER_L"])
      let right = Self.numericLevel(values["POWER_R"])
      let chargingCase = Self.numericLevel(values["POWER_C"])
      let leftIsCharging = Self.booleanFlag(values["ISCHARGING_L"])
      let rightIsCharging = Self.booleanFlag(values["ISCHARGING_R"])
      let caseIsCharging = Self.booleanFlag(values["ISCHARGING_C"])
      ResonanceDiagnostics.shared.recordDeferred("battery.vendor.reading", details: [
        "left": left.map { String($0) } ?? "missing",
        "right": right.map { String($0) } ?? "missing",
        "case": chargingCase.map { String($0) } ?? "missing",
        "leftCharging": leftIsCharging.map { String($0) } ?? "missing",
        "rightCharging": rightIsCharging.map { String($0) } ?? "missing",
        "caseCharging": caseIsCharging.map { String($0) } ?? "missing"
      ])
      Task { @MainActor in
        guard self?.session == sessionID, self?.batteryQueryInFlight == true,
              self?.batteryQueryGeneration == queryID else { return }
        self?.batteryQueryInFlight = false
        self?.batteryQueryTimeoutTimer?.invalidate()
        self?.batteryQueryTimeoutTimer = nil
        if self?.isSpeaker == true {
          guard self?.activeEntity?.mUUID == deviceID, let left else { return }
          self?.speakerReading(left, direct: true, charging: leftIsCharging == true)
          return
        }
        self?.applyBatteryLevels(
          deviceID: deviceID,
          left: left,
          right: right,
          caseLevel: chargingCase,
          leftCharging: leftIsCharging,
          rightCharging: rightIsCharging,
          caseCharging: caseIsCharging,
          replaceMissingValues: true
        )
      }
    }
  }

  private func applyBatteryLevels(
    deviceID: String,
    left: Int?,
    right: Int?,
    caseLevel chargingCase: Int?,
    leftCharging: Bool? = nil,
    rightCharging: Bool? = nil,
    caseCharging: Bool? = nil,
    replaceMissingValues: Bool = false
  ) {
    guard !isSpeaker else { return }
    guard let expectedID = activeDeviceUUID ?? activeEntity?.mUUID else {
      ResonanceDiagnostics.shared.recordDeferred("battery.vendor.reading.dropped", details: ["reason": "no_active_device"])
      return
    }
    guard deviceID == expectedID else {
      ResonanceDiagnostics.shared.recordDeferred("battery.vendor.reading.dropped", details: ["reason": "device_mismatch"])
      return
    }
    if replaceMissingValues {
      self.leftCharging = leftCharging ?? false
      self.rightCharging = rightCharging ?? false
      self.caseCharging = caseCharging ?? false
    } else {
      if let leftCharging { self.leftCharging = leftCharging }
      if let rightCharging { self.rightCharging = rightCharging }
      if let caseCharging { self.caseCharging = caseCharging }
    }
    if isEarbudAccessory || right != nil || chargingCase != nil || replaceMissingValues {
      let previous = (leftLevel, rightLevel, caseLevel)
      isEarbudAccessory = true
      headphoneLevel = nil
      if replaceMissingValues {
        leftLevel = left
        rightLevel = right
        caseLevel = chargingCase
        unqualifiedEarbudSide = 0
      } else {
        if let left { leftLevel = left }
        if let right { rightLevel = right }
        if let chargingCase { caseLevel = chargingCase }
      }
      if previous.0 != leftLevel || previous.1 != rightLevel || previous.2 != self.caseLevel {
        ResonanceDiagnostics.shared.recordDeferred("battery.vendor.levels.changed", details: [
          "left": leftLevel.map { String($0) } ?? "missing",
          "right": rightLevel.map { String($0) } ?? "missing",
          "case": self.caseLevel.map { String($0) } ?? "missing"
        ])
      }
    } else {
      if let left { headphoneLevel = left }
    }
  }

  private func stopSearchingAndDisconnect(clearDisplay: Bool = true) {
    resetSpeakerSession()
    scanTimer?.invalidate()
    scanTimer = nil
    batteryPollTimer?.invalidate()
    batteryPollTimer = nil
    batteryQueryTimeoutTimer?.invalidate()
    batteryQueryTimeoutTimer = nil
    bluetooth?.scanStop()
    standardBatteryBridge?.stop()
    if let activeEntity, let bluetooth {
      if !isSpeaker { activeEntity.mCmdManager.mTwsManager.cmdHeadsetAdvEnable(false) }
      bluetooth.disconnectEntity(activeEntity) { _ in }
    }
    ResonanceDiagnostics.shared.recordDeferred("battery.route.disconnected")
    bluetooth = nil
    activeEntity = nil
    activeDeviceUUID = nil
    connectingDeviceUUID = nil
    batteryQueryInFlight = false
    routeName = ""
    routeEDRAddress = ""
    routeAliases = []
    if clearDisplay {
      displayedRouteName = nil
      clearReadings()
    }
  }

  private func clearReadings() {
    isSpeaker = false
    deviceName = nil
    headphoneLevel = nil
    leftLevel = nil
    rightLevel = nil
    caseLevel = nil
    isEarbudAccessory = false
    unqualifiedEarbudSide = 0
    leftCharging = false
    rightCharging = false
    caseCharging = false
  }

  nonisolated private static func numericLevel(_ value: Any?) -> Int? {
    guard let number = value as? NSNumber else { return nil }
    let level = number.intValue
    return (0...100).contains(level) ? level : nil
  }

  nonisolated private static func booleanFlag(_ value: Any?) -> Bool? {
    if let number = value as? NSNumber { return number.boolValue }
    if let string = value as? String {
      switch string.lowercased() {
      case "1", "true", "yes": return true
      case "0", "false", "no": return false
      default: return nil
      }
    }
    return nil
  }

  private func assignUnqualifiedEarbudBattery(_ level: Int) {
    if unqualifiedEarbudSide == 0 {
      if (leftLevel ?? -1) <= 0 && (rightLevel ?? -1) <= 0 {
        unqualifiedEarbudSide = 2
      } else if (leftLevel ?? -1) <= 0 {
        unqualifiedEarbudSide = 1
      } else if (rightLevel ?? -1) <= 0 {
        unqualifiedEarbudSide = 2
      } else {
        return
      }
    }
    if unqualifiedEarbudSide == 1 { leftLevel = level }
    else { rightLevel = level }
  }

  private func isLikelyEarbudAccessory(_ name: String) -> Bool {
    let name = name.lowercased()
    return name.contains("jlab") || name.contains("earbud") || name.contains("airpod") || name.contains("go pop")
      || name.contains("buds") || name.contains("tws") || name.contains("go air")
      || name.contains("epic air") || name.contains("jbuds") || name.contains("jbudd")
      || name.contains("jlab earbud")
  }

  private func isJieLiAccessory(_ name: String) -> Bool {
    let name = name.lowercased()
    return name.contains("jlab") || name.contains("go pop") || name.contains("go air")
      || name.contains("epic air") || name.contains("jbuds") || name.contains("jbudd")
  }

  private func normalizedName(_ value: String) -> String {
    value.lowercased()
      .replacingOccurrences(of: "bluetooth", with: "")
      .replacingOccurrences(of: "ble", with: "")
      .filter(\.isLetter)
  }

  private func normalizedAddress(_ value: String) -> String {
    value.uppercased().filter(\.isHexDigit)
  }
}

/// Fallback for accessories that publish the Bluetooth SIG Battery Service
/// (0x180F / 0x2A19). JieLi devices continue to provide separate earbud/case
/// levels through the vendor SDK above.
@MainActor
private final class BluetoothLEBatteryBridge: NSObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
  private let onBattery: (String, Int) -> Void
  private var central: CBCentralManager?
  private var routeName = ""
  private var connected: [UUID: CBPeripheral] = [:]
  private var pendingConnections: [UUID: CBPeripheral] = [:]
  private var seen = Set<UUID>()
  private var connectionTimeouts: [UUID: Timer] = [:]
  // Select a single responding characteristic, preferring the standard
  // read when a headset supports both protocols.
  private var pollTarget: (peripheral: CBPeripheral, characteristic: CBCharacteristic)?
  var canPoll: Bool { pollTarget != nil }

  private func received(_ level: Int, from peripheral: CBPeripheral, via characteristic: CBCharacteristic) {
    central?.stopScan()
    if characteristic.properties.contains(.read), characteristic.uuid == CBUUID(string: "2A19") {
      pollTarget = (peripheral, characteristic)
    } else if characteristic.uuid == jblNotify, pollTarget == nil,
              let write = characteristic.service?.characteristics?.first(where: { $0.uuid == jblWrite }) {
      pollTarget = (peripheral, write)
    }
    onBattery(peripheral.name ?? routeName, level)
  }

  var flipAddress = ""
  var onFlip: (([Flip7Report.Meter]) -> Void)?
  private var flipDevice: CBPeripheral?
  var flipCache: (uid: String, id: UUID)?
  private var flipEnd = 0.0
  private var flipRX: CBCharacteristic?
  private var flipTX: CBCharacteristic?
  private var flipReport: Flip7Report?
  private var flipTimeout: Task<Void,Never>?
  private var flipBurst: Task<Void,Never>?
  private var flipScan: Task<Void,Never>?
  private var flipRetry = false
  private var flipGeneration = 0

  private func clearFlip(failed: Bool) {
    flipGeneration &+= 1
    flipTimeout?.cancel()
    flipBurst?.cancel()
    flipTimeout = nil
    flipBurst = nil
    flipReport = nil
    flipRX = nil
    flipTX = nil
    if let device = flipDevice {
      let id = device.identifier
      connected[id] = nil
      pendingConnections[id] = nil
      seen.remove(id)
      device.delegate = nil
      central?.cancelPeripheralConnection(device)
    }
    flipDevice = nil
    flipRetry = failed
    if failed { flipCache = nil; onFlip?([]) }
  }

  private func armFlipTimeout(_ milliseconds: Int) {
    flipTimeout?.cancel()
    let generation = flipGeneration
    flipTimeout = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(milliseconds))
      guard !Task.isCancelled, let self, self.flipGeneration == generation else { return }
      self.clearFlip(failed: true)
    }
  }

  private func beginFlip(_ device: CBPeripheral) {
    guard flipDevice == nil, !flipAddress.isEmpty, !speakerUID.isEmpty else { return }
    connectionTimeouts.removeValue(forKey: device.identifier)?.invalidate()
    discoveryRetry?.cancel()
    discoveryRetry = nil
    central?.stopScan()
    flipScan?.cancel()
    flipDevice = device
    flipRetry = false
    flipGeneration &+= 1
    flipEnd = ProcessInfo.processInfo.systemUptime + 4.5
    armFlipTimeout(4500)
    pendingConnections[device.identifier] = device
    central?.connect(device)
  }

  private func sendFlip() {
    guard let device = flipDevice, flipReport == nil, flipRX?.isNotifying == true, let tx = flipTX else { return }
    guard tx.properties.contains(.write) || tx.properties.contains(.writeWithoutResponse) else { clearFlip(failed: true); return }
    flipReport = Flip7Report()
    if flipTimeout == nil { flipEnd = ProcessInfo.processInfo.systemUptime + 4.5 }
    let remaining = Int((flipEnd - ProcessInfo.processInfo.systemUptime) * 1000)
    guard remaining > 0, tx.properties.contains(.write) || device.canSendWriteWithoutResponse else {
      clearFlip(failed: true)
      return
    }
    armFlipTimeout(min(3200,remaining))
    device.writeValue(Data([0xaa,0x11,0]), for: tx, type: tx.properties.contains(.write) ? .withResponse : .withoutResponse)
  }

  private func consumeFlip(_ data: Data) {
    guard flipReport != nil else { return }
    flipReport?.append(data)
    guard flipBurst == nil, flipReport?.meters(flipAddress).isEmpty == false else { return }
    let generation = flipGeneration
    armFlipTimeout(max(1,Int((flipEnd - ProcessInfo.processInfo.systemUptime) * 1000)))
    flipBurst = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(350))
      guard !Task.isCancelled, let self, generation == self.flipGeneration,
            let device = self.flipDevice, let report = self.flipReport else { return }
      let meters = report.meters(self.flipAddress)
      guard !meters.isEmpty else { self.clearFlip(failed: true); return }
      self.flipTimeout?.cancel()
      self.flipBurst = nil
      self.flipTimeout = nil
      self.flipReport = nil
      self.flipCache = (self.speakerUID, device.identifier)
      self.speaker = true
      self.onFlip?(meters)
    }
  }

  func poll() -> Bool {
    if flipDevice != nil { sendFlip(); return true }
    if flipRetry && central?.state == .poweredOn { scanWhenReady(); return true }
    if checkJBL, xtremeTarget != nil { return queryXtreme() }
    guard let target = pollTarget, !routeName.isEmpty,
          target.peripheral.state == .connected,
          connected[target.peripheral.identifier] === target.peripheral else { return false }
    if target.characteristic.uuid == jblWrite {
      requestJBLBattery(target.peripheral, write: target.characteristic)
    } else {
      target.peripheral.readValue(for: target.characteristic)
    }
    return true
  }

  private let jblService = CBUUID(string: "65786365-6c70-6f69-6e74-2e636f6d0000")
  private let jblNotify = CBUUID(string: "65786365-6c70-6f69-6e74-2e636f6d0001")
  private let jblWrite = CBUUID(string: "65786365-6c70-6f69-6e74-2e636f6d0002")

  init(onBattery: @escaping (String, Int) -> Void) {
    self.onBattery = onBattery
    super.init()
  }

  private(set) var directID: UUID?
  var onPopReady: ((UUID) -> Void)?
  var onSpeakerDisconnect: (() -> Void)?
  var onXtreme: (([XtremeBatteryExchange.Reading]) -> Void)?
  private var alias = ""
  private var speakerUID = ""
  // Keep one route-bound match in memory across brief losses of A2DP.
  private var recentMatch: (uid: String, id: UUID, time: TimeInterval)?
  private var discoveryRetry: Task<Void, Never>?
  private var retries = 0

  private func retryDiscovery() {
    guard checkJBL, !routeName.isEmpty, retries < 2, discoveryRetry == nil,
          connected.isEmpty, pendingConnections.isEmpty else { return }
    retries += 1
    let delay = retries == 1 ? 3 : 12
    discoveryRetry = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(delay))
      guard let self, !Task.isCancelled, self.connected.isEmpty, self.pendingConnections.isEmpty else { return }
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.xtreme.retry", details: ["attempt": String(self.retries)])
      self.central?.stopScan()
      self.scanWhenReady()
      try? await Task.sleep(for: .seconds(12))
      guard !Task.isCancelled else { return }
      self.discoveryRetry = nil
      self.finishDiscovery()
    }
  }
  private var xtremeTarget: (device: CBPeripheral, rx: CBCharacteristic, tx: CBCharacteristic)?
  private var exchange = XtremeBatteryExchange()
  private var deadline: Task<Void, Never>?
  private var pendingRead: Task<Void, Never>?
  private var reads = 0

  private func clearQuery() {
    deadline?.cancel()
    deadline = nil
    pendingRead?.cancel()
    pendingRead = nil
    reads = 0
    exchange = XtremeBatteryExchange()
  }

  private func finishQuery(_ result: String) {
    guard deadline != nil else { return }
    let readings = exchange.ordered
    let details = exchange.diagnosticDetails(result: result)
    clearQuery()
    ResonanceDiagnostics.shared.recordDeferredAlways("battery.xtreme.result", details: details)
    onXtreme?(readings)
  }

  private func queryXtreme() -> Bool {
    guard checkJBL, deadline == nil, let target = xtremeTarget,
          connected[target.device.identifier] === target.device, target.device.state == .connected,
          target.tx.properties.contains(.write),
          target.rx.isNotifying || target.rx.properties.contains(.read) else { return false }
    deadline = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .milliseconds(4500))
      if !Task.isCancelled { self?.finishQuery("timeout") }
    }
    // JBL Connect speaker information only. Never enable Live headset status updates here.
    target.device.writeValue(Data([0xaa, 0x11, 0]), for: target.tx, type: .withResponse)
    ResonanceDiagnostics.shared.recordDeferredAlways("battery.xtreme.query", details: [
      "notify": String(target.rx.isNotifying)
    ])
    return true
  }

  // Some original speakers advertise notifications but reject the subscription.
  private func scheduleXtremeRead() {
    guard deadline != nil, let target = xtremeTarget, !target.rx.isNotifying,
          target.rx.properties.contains(.read), reads < 4, pendingRead == nil else { return }
    reads += 1
    pendingRead = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .milliseconds(180))
      guard !Task.isCancelled, let self, let target = self.xtremeTarget,
            self.deadline != nil, target.device.state == .connected else { return }
      self.pendingRead = nil
      target.device.readValue(for: target.rx)
    }
  }

  private var checkJBL = false
  private var speaker = false
  func finishDiscovery() {
    guard discoveryRetry == nil else { return }
    central?.stopScan()
    retryDiscovery()
  }

  func start(routeName: String, speaker: Bool = false, checkJBL: Bool = false, alias: String = "", uid: String = "", directID: UUID? = nil) {
    self.directID = directID
    speakerUID = uid
    self.alias = alias
    self.checkJBL = checkJBL
    self.speaker = speaker
    self.routeName = routeName
    if central == nil {
      central = CBCentralManager(delegate: self, queue: .main)
    } else {
      scanWhenReady()
    }
  }

  func stop() {
    flipScan?.cancel()
    clearFlip(failed: false)
    flipAddress = ""
    onFlip = nil
    directID = nil
    onPopReady = nil
    pollTarget = nil
    clearQuery()
    xtremeTarget = nil
    discoveryRetry?.cancel()
    discoveryRetry = nil
    retries = 0
    speakerUID = ""
    alias = ""
    checkJBL = false
    routeName = ""
    guard let central else { return }
    central.stopScan()
    for peripheral in pendingConnections.values {
      central.cancelPeripheralConnection(peripheral)
    }
    for peripheral in connected.values {
      peripheral.delegate = nil
      central.cancelPeripheralConnection(peripheral)
    }
    connectionTimeouts.values.forEach { $0.invalidate() }
    connectionTimeouts.removeAll()
    pendingConnections.removeAll()
    connected.removeAll()
    seen.removeAll()
    routeName = ""
  }

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.state", details: ["state": String(central.state.rawValue)])
    if central.state != .poweredOn, flipDevice != nil { clearFlip(failed: true) }
    scanWhenReady()
  }

  private func scanWhenReady() {
    guard let central, central.state == .poweredOn, !routeName.isEmpty else { return }
    if let id = directID {
      guard pendingConnections.isEmpty, connected.isEmpty else { return }
      let services = [CBUUID(string: "180F"), CBUUID(string: "AE00")]
      let system = central.retrieveConnectedPeripherals(withServices: services)
      let current = system.first { $0.identifier == id }
      let target = current ?? central.retrievePeripherals(withIdentifiers: [id]).first
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.pop.direct.lookup", details: [
        "systemMatch": String(current != nil), "retrieved": String(target != nil)
      ])
      if let target {
        connect(target, advertisedName: "")
        return
      }
      // Only a fresh matching UUID is eligible if the OS has evicted this record.
    }
    guard flipDevice == nil else { return }
    if !flipAddress.isEmpty && !checkJBL {
      if let cache = flipCache, cache.uid == speakerUID,
         let device = central.retrievePeripherals(withIdentifiers: [cache.id]).first {
        beginFlip(device)
        return
      }
      flipScan?.cancel()
      flipScan = Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(3100))
        if !Task.isCancelled { self?.central?.stopScan() }
      }
    }
    if checkJBL, retries == 0, let match = recentMatch, match.uid == speakerUID,
       ProcessInfo.processInfo.systemUptime - match.time < 120,
       let device = central.retrievePeripherals(withIdentifiers: [match.id]).first {
      recentMatch = nil
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.xtreme.reconnect")
      connect(device, advertisedName: routeName)
    }
    let batteryService = CBUUID(string: "180F")
    for peripheral in central.retrieveConnectedPeripherals(withServices: checkJBL ? [batteryService, jblService] : [batteryService]) {
      connect(peripheral, advertisedName: peripheral.name ?? "")
    }
    central.scanForPeripherals(
      // Many accessories do not include their Battery Service in advertisements.
      // Match the active audio route first, then inspect only that peripheral.
      withServices: nil,
      options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
    )
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.scan.started")
  }

  func centralManager(
    _ central: CBCentralManager,
    didDiscover peripheral: CBPeripheral,
    advertisementData: [String: Any],
    rssi RSSI: NSNumber
  ) {
    let advertisedName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
      ?? peripheral.name ?? ""
    if let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
       Flip7Report.product(data) {
      let name = advertisedName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      guard !name.isEmpty, [routeName,alias].contains(where: { $0.lowercased().hasPrefix(name) }),
            (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue != false else { return }
      beginFlip(peripheral)
      return
    }
    if checkJBL {
      let canConnect = (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue
      if SpeakerBatteryPolicy.matchesXtreme(advertisedName, routes: [routeName, alias]) {
        ResonanceDiagnostics.shared.recordDeferredAlways("battery.xtreme.advertised", details: [
          "connectable": canConnect.map { String($0) } ?? "unknown"
        ])
      }
      guard canConnect != false else { return }
    }
    if normalizedName(advertisedName) == normalizedName(routeName) {
      ResonanceDiagnostics.shared.recordDeferred("battery.ble.advertisement.matched", details: [
        "connectable": (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.stringValue ?? "unknown"
      ])
    }
    connect(peripheral, advertisedName: advertisedName)
  }

  private func connect(_ peripheral: CBPeripheral, advertisedName: String) {
    guard !routeName.isEmpty else { return }
    if speaker {
      guard connected.isEmpty, pendingConnections.isEmpty else { return }
      if let id = directID {
        guard peripheral.identifier == id else { return }
      } else if checkJBL {
        let matches = [advertisedName, peripheral.name ?? ""].contains {
          SpeakerBatteryPolicy.matchesXtreme($0, routes: [routeName, alias])
        }
        guard matches else { return }
        ResonanceDiagnostics.shared.recordDeferredAlways("battery.xtreme.matched")
      } else {
        let key = routeName.lowercased().filter { $0.isLetter || $0.isNumber }
        let candidate = advertisedName.lowercased().filter { $0.isLetter || $0.isNumber }
        guard candidate == key || candidate == key + "le" else { return }
      }
    } else {
      let routeKey = normalizedName(routeName)
      let deviceKey = normalizedName(advertisedName)
      guard !routeKey.isEmpty, deviceKey.count >= 4,
            deviceKey.contains(routeKey) || routeKey.contains(deviceKey) else { return }
    }
    guard seen.insert(peripheral.identifier).inserted else { return }
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.match_found")
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.connect.requested")
    if checkJBL {
      recentMatch = (speakerUID, peripheral.identifier, ProcessInfo.processInfo.systemUptime)
    }
    pendingConnections[peripheral.identifier] = peripheral
    central?.connect(peripheral)
    if directID == peripheral.identifier {
      central?.stopScan()
      // Keep just this request pending until it succeeds or the player leaves.
      // stop() cancels it on route change, backgrounding and dismissal.
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.pop.direct.requested")
      return
    }
    connectionTimeouts[peripheral.identifier]?.invalidate()
    let peripheralID = peripheral.identifier
    connectionTimeouts[peripheralID] = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, let pending = self.pendingConnections[peripheralID], self.connected[peripheralID] == nil else { return }
        ResonanceDiagnostics.shared.recordDeferred("battery.ble.connect.timeout")
        self.central?.cancelPeripheralConnection(pending)
        self.pendingConnections.removeValue(forKey: peripheralID)
        self.seen.remove(peripheralID)
        self.connectionTimeouts.removeValue(forKey: peripheralID)
        self.retryDiscovery()
      }
    }
  }

  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    guard !routeName.isEmpty, pendingConnections[peripheral.identifier] === peripheral else {
      central.cancelPeripheralConnection(peripheral)
      return
    }
    connectionTimeouts.removeValue(forKey: peripheral.identifier)?.invalidate()
    pendingConnections.removeValue(forKey: peripheral.identifier)
    if checkJBL {
      discoveryRetry?.cancel()
      discoveryRetry = nil
      central.stopScan()
    }
    connected[peripheral.identifier] = peripheral
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.connected")
    peripheral.delegate = self
    // JBL Live-series headphones expose battery state through JBL's
    // proprietary Excelpoint GATT service, not necessarily 0x180F.
    if flipDevice === peripheral { peripheral.discoverServices([jblService]); return }
    if directID == peripheral.identifier {
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.pop.direct.connected")
      peripheral.discoverServices([CBUUID(string: "180F"), CBUUID(string: "AE00")])
    } else {
      peripheral.discoverServices(nil)
    }
  }

  func centralManager(
    _ central: CBCentralManager,
    didFailToConnect peripheral: CBPeripheral,
    error: Error?
  ) {
    connectionTimeouts.removeValue(forKey: peripheral.identifier)?.invalidate()
    pendingConnections.removeValue(forKey: peripheral.identifier)
    if flipDevice === peripheral { clearFlip(failed: true); return }
    let code = (error as? NSError)?.code ?? 0
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.connect.failed", details: ["code": String(code)])
    seen.remove(peripheral.identifier)
    retryDiscovery()
  }

  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    guard connected[peripheral.identifier] === peripheral else { return }
    if flipDevice === peripheral {
      guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == jblService }) else { clearFlip(failed: true); return }
      peripheral.discoverCharacteristics([jblNotify,jblWrite], for: service)
      return
    }
    guard error == nil else {
      ResonanceDiagnostics.shared.recordDeferred("battery.ble.service_discovery.failed")
      return
    }
    ResonanceDiagnostics.shared.recordDeferredAlways("battery.ble.services.discovered", details: [
      "services": (peripheral.services ?? []).map { $0.uuid.uuidString }.joined(separator: ",")
    ])
    if directID == peripheral.identifier {
      let services = peripheral.services ?? []
      let vendor = services.contains { $0.uuid == CBUUID(string: "AE00") }
      let standard = services.contains { $0.uuid == CBUUID(string: "180F") }
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.pop.direct.services", details: [
        "standard": String(standard), "vendor": String(vendor)
      ])
      if vendor { onPopReady?(peripheral.identifier) }
    }
    for service in peripheral.services ?? [] {
      if service.uuid == CBUUID(string: "180F") {
        ResonanceDiagnostics.shared.recordDeferred("battery.ble.service.found")
        peripheral.discoverCharacteristics([CBUUID(string: "2A19")], for: service)
      } else if (!speaker || checkJBL) && service.uuid == jblService {
        ResonanceDiagnostics.shared.recordDeferred("battery.jbl.service.found")
        peripheral.discoverCharacteristics([jblNotify, jblWrite], for: service)
      }
    }
    if !(peripheral.services ?? []).contains(where: { $0.uuid == CBUUID(string: "180F") }) {
      ResonanceDiagnostics.shared.recordDeferred("battery.ble.service.unavailable")
    }
  }

  func peripheral(
    _ peripheral: CBPeripheral,
    didDiscoverCharacteristicsFor service: CBService,
    error: Error?
  ) {
    guard connected[peripheral.identifier] === peripheral else { return }
    if flipDevice === peripheral {
      guard error == nil, let rx = service.characteristics?.first(where: { $0.uuid == jblNotify }),
            let tx = service.characteristics?.first(where: { $0.uuid == jblWrite }) else { clearFlip(failed: true); return }
      flipRX = rx
      flipTX = tx
      peripheral.setNotifyValue(true, for: rx)
      return
    }
    guard error == nil else {
      ResonanceDiagnostics.shared.recordDeferred("battery.ble.characteristic_discovery.failed")
      return
    }
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.characteristics.discovered", details: [
      "service": service.uuid.uuidString,
      "characteristics": (service.characteristics ?? []).map {
        "\($0.uuid.uuidString):\($0.properties.rawValue)"
      }.joined(separator: ",")
    ])
    for characteristic in service.characteristics ?? [] where characteristic.uuid == CBUUID(string: "2A19") {
      ResonanceDiagnostics.shared.recordDeferredAlways("battery.ble.characteristic.found", details: ["read": String(characteristic.properties.contains(.read)), "notify": String(characteristic.properties.contains(.notify))])
      if characteristic.properties.contains(.read) {
        if directID == peripheral.identifier { ResonanceDiagnostics.shared.recordDeferredAlways("battery.pop.direct.read") }
        peripheral.readValue(for: characteristic)
      }
      if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
        peripheral.setNotifyValue(true, for: characteristic)
      }
    }
    if (!speaker || checkJBL) && service.uuid == jblService {
      let notify = service.characteristics?.first(where: { $0.uuid == jblNotify })
      let write = service.characteristics?.first(where: { $0.uuid == jblWrite })
      if checkJBL {
        guard let notify, let write, write.properties.contains(.write) else { return }
        xtremeTarget = (peripheral, notify, write)
        if notify.isNotifying || !notify.properties.contains(.notify) {
          _ = queryXtreme()
          return
        }
      }
      if let notify {
        peripheral.setNotifyValue(true, for: notify)
        ResonanceDiagnostics.shared.recordDeferred("battery.jbl.notify.enable_requested")
      }
      if write == nil {
        ResonanceDiagnostics.shared.recordDeferred("battery.jbl.characteristic.unavailable")
      }
    }
    if !(service.characteristics ?? []).contains(where: { $0.uuid == CBUUID(string: "2A19") }) {
      ResonanceDiagnostics.shared.recordDeferred("battery.ble.characteristic.unavailable")
    }
  }

  func peripheral(
    _ peripheral: CBPeripheral,
    didUpdateNotificationStateFor characteristic: CBCharacteristic,
    error: Error?
  ) {
    guard connected[peripheral.identifier] === peripheral else { return }
    if flipDevice === peripheral {
      guard characteristic === flipRX, error == nil, characteristic.isNotifying else { clearFlip(failed: true); return }
      sendFlip()
      return
    }
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.notify.state", details: [
      "uuid": characteristic.uuid.uuidString,
      "enabled": characteristic.isNotifying ? "true" : "false",
      "error": error.map { String(($0 as NSError).code) } ?? "none"
    ])
    if checkJBL, xtremeTarget?.rx === characteristic {
      _ = queryXtreme()
      return
    }
    guard characteristic.uuid == jblNotify, characteristic.isNotifying, error == nil,
          let write = peripheral.services?.first(where: { $0.uuid == jblService })?.characteristics?.first(where: { $0.uuid == jblWrite }) else {
      if error != nil { ResonanceDiagnostics.shared.recordDeferred("battery.jbl.notify.enable_failed") }
      return
    }
    // The notification subscription must be active before requesting data.
    // Enable status updates, then query the battery TLV fields.
    guard !speaker else { return }
    let writeType: CBCharacteristicWriteType = write.properties.contains(.write) ? .withResponse : .withoutResponse
    peripheral.writeValue(Data([0xAA, 0x9B, 0x02, 0x01, 0x01]), for: write, type: writeType)
    requestJBLBattery(peripheral, write: write)
  }

  private func requestJBLBattery(_ peripheral: CBPeripheral, write: CBCharacteristic) {
    guard !speaker else { return }
    let writeType: CBCharacteristicWriteType = write.properties.contains(.write) ? .withResponse : .withoutResponse
    guard writeType == .withResponse || peripheral.canSendWriteWithoutResponse else { return }
    // JBL Excelpoint GATT battery requests use command 0x25. Command 0x06
    // is rejected by Live 770NC with AA EE 02 06 00.
    peripheral.writeValue(Data([0xAA, 0x25, 0x01, 0x00]), for: write, type: writeType)
    ResonanceDiagnostics.shared.recordDeferred("battery.jbl.query.sent")
  }

  func peripheral(
    _ peripheral: CBPeripheral,
    didUpdateValueFor characteristic: CBCharacteristic,
    error: Error?
  ) {
    guard connected[peripheral.identifier] === peripheral else { return }
    if flipDevice === peripheral {
      if characteristic === flipRX, error == nil, let data = characteristic.value { consumeFlip(data) }
      return
    }
    if checkJBL, characteristic.uuid == jblNotify {
      guard deadline != nil, xtremeTarget?.rx === characteristic else { return }
      guard error == nil, let data = characteristic.value else { finishQuery("readError"); return }
      ResonanceDiagnostics.shared.recordDeferred("battery.xtreme.response", details: [
        "length": String(data.count), "info": String(data.starts(with: [0xaa, 0x12]))
      ])
      exchange.receive(data)
      let readings = exchange.ordered
      if readings.count == 2 || readings.first?.linked == false {
        finishQuery("received")
      } else {
        scheduleXtremeRead()
      }
      return
    }
    guard error == nil, let data = characteristic.value else {
      if error != nil { ResonanceDiagnostics.shared.recordDeferred("battery.ble.read.failed") }
      return
    }
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.value.received", details: [
      "uuid": characteristic.uuid.uuidString,
      "length": String(data.count),
    ])
    if characteristic.uuid == CBUUID(string: "2A19"), data.count == 1, let value = data.first, value <= 100 {
      ResonanceDiagnostics.shared.recordDeferred("battery.ble.reading")
      received(Int(value), from: peripheral, via: characteristic)
    } else if characteristic.uuid == jblNotify {
      guard data.count >= 3, data[0] == 0xAA else { return }
      if data[1] == 0x25 {
        // Excelpoint battery response: AA 25 0D 01 00 00 <battery> ...
        guard data.count > 6 else {
          ResonanceDiagnostics.shared.recordDeferred("battery.jbl.frame.without_level")
          return
        }
        let level = Int(data[6] & 0x7F)
        guard level <= 100 else {
          ResonanceDiagnostics.shared.recordDeferred("battery.jbl.frame.without_level")
          return
        }
        ResonanceDiagnostics.shared.recordDeferred("battery.jbl.reading", details: ["level": String(level)])
        received(level, from: peripheral, via: characteristic)
        return
      }
      guard data.count >= 5, data[1] == 0x06 else { return }
      let payloadStart = 4
      var offset = payloadStart + 1 // skip 0x06 info marker
      var levels: [Int] = []
      while offset + 3 <= data.count {
        let field = (Int(data[offset]) << 8) | Int(data[offset + 1])
        let length = Int(data[offset + 2])
        let valueStart = offset + 3
        guard valueStart + length <= data.count else { break }
        if [0x1A, 0x1B, 0x1C].contains(field), length >= 2 {
          let level = Int(data[valueStart + 1])
          if level <= 100 { levels.append(level) }
        }
        offset = valueStart + length
      }
      if let level = levels.first {
        ResonanceDiagnostics.shared.recordDeferred("battery.jbl.reading", details: ["level": String(level)])
        received(level, from: peripheral, via: characteristic)
      } else {
        ResonanceDiagnostics.shared.recordDeferred("battery.jbl.frame.without_level")
      }
    }
  }

  func peripheral(
    _ peripheral: CBPeripheral,
    didWriteValueFor characteristic: CBCharacteristic,
    error: Error?
  ) {
    if flipDevice === peripheral {
      if characteristic === flipTX && error != nil { clearFlip(failed: true) }
      return
    }
    if checkJBL, xtremeTarget?.tx === characteristic, xtremeTarget?.device === peripheral {
      if error == nil { scheduleXtremeRead() } else { finishQuery("writeError") }
    }
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.write.completed", details: [
      "uuid": characteristic.uuid.uuidString,
      "error": error.map { String(($0 as NSError).code) } ?? "none"
    ])
  }

  func centralManager(
    _ central: CBCentralManager,
    didDisconnectPeripheral peripheral: CBPeripheral,
    error: Error?
  ) {
    connectionTimeouts.removeValue(forKey: peripheral.identifier)?.invalidate()
    pendingConnections.removeValue(forKey: peripheral.identifier)
    guard connected[peripheral.identifier] === peripheral else { return }
    if flipDevice === peripheral {
      clearFlip(failed: true)
      return
    }
    if xtremeTarget?.device === peripheral {
      clearQuery()
      xtremeTarget = nil
    }
    if pollTarget?.peripheral === peripheral { pollTarget = nil }
    connected.removeValue(forKey: peripheral.identifier)
    seen.remove(peripheral.identifier)
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.disconnected", details: [
      "error": error.map { String(($0 as NSError).code) } ?? "none"
    ])
    if speaker {
      onSpeakerDisconnect?()
      if directID == peripheral.identifier { scanWhenReady() } else { retryDiscovery() }
    } else { scanWhenReady() }
  }

  private func normalizedName(_ value: String) -> String {
    value.lowercased()
      .replacingOccurrences(of: "bluetooth", with: "")
      .replacingOccurrences(of: "ble", with: "")
      .filter(\.isLetter)
  }
}

enum SpeakerBatteryPolicy {
  static func interval(_ elapsed: Double) -> TimeInterval { elapsed < 120 ? 5 : 30 }

  // Route evidence chooses artwork only. Battery levels require a separate
  // successful read, even if this radio family was recognized previously.
  static func routeKind(names: [String], address: String, verifiedPop: Bool = false, remembered: String?) -> String? {
    if verifiedPop { return "popParty" }
    if names.contains(where: isHeadphone) { return nil }
    if let named = names.compactMap(kind).first { return named }
    if xtremeRadio(address) { return "xtreme" }
    return remembered
  }

  static func validRadio(_ address: String) -> Bool {
    address.count == 12 && address.allSatisfy(\.isHexDigit)
      && address != "000000000000" && address.uppercased() != "FFFFFFFFFFFF"
  }

  static func popHistory(_ data: Data) -> [String: String] {
    struct Record: Decodable {
      struct Identity: Decodable {
        let EDR: String
        let PID: String
        let TYPE: Int
      }
      let UUID: String
      let INFO: Identity
    }
    guard let records = try? JSONDecoder().decode([Record].self, from: data) else { return [:] }
    var result = [String: String]()
    for record in records {
      let info = record.INFO
      let address = info.EDR.uppercased()
      guard validRadio(address), info.TYPE == 2, popProduct(info.PID),
            UUID(uuidString: record.UUID) != nil else { continue }
      result[address] = record.UUID
    }
    return result
  }

  static func popProduct(_ id: String) -> Bool {
    let product = id.lowercased().replacingOccurrences(of: "0x", with: "")
    return Int(product, radix: 16) == 37 || product == "37"
  }

  static func matchesPop(product: String, type: Int, addressMatches: Bool, address: String) -> Bool {
    type == 2 && addressMatches && validRadio(address) && popProduct(product)
  }

  static func matchesXtreme(_ candidate: String, routes: [String]) -> Bool {
    func key(_ value: String) -> String {
      value.lowercased().filter { $0.isLetter || $0.isNumber }
    }
    let name = key(candidate)
    guard !name.isEmpty, !isHeadphone(candidate) else { return false }
    return routes.contains { route in
      let base = key(route)
      guard !base.isEmpty else { return false }
      if name == base { return true }
      return ["le", "ble", "bt", "bluetooth"].contains {
        name == $0 + base || name == base + $0 || base == $0 + name || base == name + $0
      }
    }
  }

  static func xtremeRadio(_ address: String) -> Bool {
    let digits = address.uppercased().filter(\.isHexDigit)
    return digits.count == 12 && (digits.hasPrefix("B8D50B") || digits.hasSuffix("0BD5B8"))
  }

  static func isHeadphone(_ name: String) -> Bool {
    let key = name.lowercased().filter { $0.isLetter || $0.isNumber }
    return ["headphone", "headset", "earbud", "jbuds", "gopop", "airpod",
            "jbllive", "jbltune", "jbltour", "jblwave", "jblquantum", "jblendurance"].contains(where: key.contains)
  }

  static func kind(_ name: String) -> String? {
    let key = name.lowercased().filter { $0.isLetter || $0.isNumber }
    if key.contains("popparty") { return "popParty" }
    if isHeadphone(name) { return nil }
    if key.contains("xtreme") { return "xtreme" }
    if ["speaker", "jblflip", "jblcharge", "jblboombox", "jblclip", "jblgo", "jblpartybox",
        "megaboom", "wonderboom"].contains(where: key.contains) { return "speaker" }
    return nil
  }

  static func fill(_ level: Int?) -> Double {
    guard let level, (1...100).contains(level) else { return 0 }
    return level == 100 ? 1 : 0.05 + 0.74 * Double(level) / 100
  }
}

// One JBL Connect speaker-info exchange. Only feed this decoder from a
// verified compatible channel. The Live headset characteristic is unrelated.
struct XtremeBatteryExchange {
  struct Reading: Equatable {
    // Original Xtreme tag 0x44 reports external power independently of level.
    let batteryByte: UInt8
    var level: Int { Int(batteryByte & 0x7f) }
    var charging: Bool { batteryByte & 0x80 != 0 }
    let channel: UInt8?
    let linked: Bool
  }
  private var bytes: [UInt8] = []
  private var records: [UInt8: Reading] = [:]

  mutating func receive(_ chunk: Data) {
    guard chunk.count <= 4096 else { bytes.removeAll(); return }
    bytes.append(contentsOf: chunk)
    while bytes.count >= 3 {
      guard bytes[0] == 0xaa else { bytes.removeFirst(); continue }
      let end = 3 + Int(bytes[2])
      guard bytes.count >= end else { return }
      if bytes[1] == 0x12 { read(Array(bytes[3..<end])) }
      bytes.removeFirst(end)
    }
  }

  private mutating func read(_ payload: [UInt8]) {
    guard let index = payload.first, index <= 1 else { return }
    var offset = 1
    var model: Int?, battery: UInt8?, channel: UInt8?, linked = false
    while offset < payload.count {
      let tag = payload[offset]
      offset += 1
      guard offset < payload.count else { return }
      let value = payload[offset]
      switch tag {
      case 0xc1: offset += 1 + Int(value)
      case 0x42:
        guard offset + 1 < payload.count else { return }
        model = Int(value) * 256 + Int(payload[offset + 1])
        offset += 2
      case 0x43...0x47:
        if tag == 0x44 { battery = value }
        if tag == 0x45 { linked = value > 0 }
        if tag == 0x46 { channel = value }
        offset += 1
      case 0x48: offset += 6
      default: return
      }
    }
    guard offset == payload.count, model == 0x24, let battery, (battery & 0x7f) <= 100 else { return }
    records[index] = Reading(batteryByte: battery, channel: channel, linked: linked)
  }

  // Bluetooth roles can swap screen positions when stereo channels are assigned.
  func diagnosticDetails(result: String) -> [String: String] {
    let meters = ordered
    var details = [
      "result": result, "count": String(meters.count),
      "linked": String(records[0]?.linked ?? false)
    ]
    if let primary = records[0] {
      details["primaryPercent"] = String(primary.level)
      details["primaryBatteryByte"] = String(format: "0x%02X", primary.batteryByte)
    }
    if let peer = records[1] {
      details["peerPercent"] = String(peer.level)
      details["peerBatteryByte"] = String(format: "0x%02X", peer.batteryByte)
    }
    if meters.count == 2 {
      details["leftMeterPercent"] = String(meters[0].level)
      details["rightMeterPercent"] = String(meters[1].level)
    }
    return details
  }

  var ordered: [Reading] {
    guard let primary = records[0] else { return [] }
    guard primary.linked, let peer = records[1] else { return [primary] }
    return primary.channel == 2 && peer.channel == 1 ? [peer, primary] : [primary, peer]
  }
}

// Flip 7 status frames are scoped to a single AA 11 request.
struct Flip7Report {
  struct Meter: Codable, Equatable { let percent: Int; let charging: Bool }
  private var model = false
  private var address = ""
  private var levels = [Int: Meter]()
  private var sides = [Int: UInt8]()
  static func product(_ data: Data) -> Bool {
    data.count >= 5 && data.starts(with: [0x57,0,7,0x21])
  }
  mutating func append(_ data: Data) {
    guard (6...11).contains(data.count) else { return }
    let b = Array(data)
    guard b[0] == 0xaa, b[1] == 0x12, Int(b[2]) == b.count-3, b[3] <= 1 else { return }
    let index = Int(b[3])
    switch (b[4], b.count) {
    case (0x42,7) where index == 0: model = b[5] == 0x21 && b[6] == 7
    case (0x48,11) where index == 0: address = b.dropFirst(5).map { String(format: "%02X",$0) }.joined()
    case (0x44,6):
      let percent = Int(b[5] & 127)
      levels[index] = percent <= 100 ? Meter(percent: percent, charging: b[5] >= 128) : nil
    case (0x46,6): sides[index] = b[5]
    default: break
    }
  }
  func meters(_ route: String) -> [Meter] {
    guard model, address.count == 12, address == route.uppercased().filter(\.isHexDigit), let main = levels[0] else { return [] }
    guard let peer = levels[1] else { return [main] }
    if sides[0] == 1 && sides[1] == 2 { return [main,peer] }
    if sides[0] == 2 && sides[1] == 1 { return [peer,main] }
    return [main]
  }
}
