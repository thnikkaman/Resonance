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
  private var scanTimer: Timer?
  private var batteryPollTimer: Timer?
  private var batteryQueryTimeoutTimer: Timer?
  private var routeObserver: NSObjectProtocol?
  private var batteryObserver: NSObjectProtocol?
  private var deviceFoundObserver: NSObjectProtocol?
  private var standardBatteryBridge: BluetoothLEBatteryBridge?
  private var isRunning = false
  private var didLogVendorMatch = false
  private var didLogEmptyVendorScan = false
  private var nextVendorScanContinuation = Date.distantPast
  private var batteryQueryInFlight = false
  private var unqualifiedEarbudSide = 0
  private var nextVendorConnectionAttempt = Date.distantPast
  private var vendorConnectionDisabledForRoute = false

  func start() {
    guard !isRunning else { return }
    isRunning = true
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
        guard let self else { return }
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
      Task { @MainActor in self?.handleDiscoveredEntity(entity) }
    }
    standardBatteryBridge = BluetoothLEBatteryBridge { [weak self] name, level in
      guard let self, self.isRunning else { return }
      self.deviceName = name
      if self.isEarbudAccessory || self.isLikelyEarbudAccessory(name) {
        self.isEarbudAccessory = true
        self.headphoneLevel = nil
        self.assignUnqualifiedEarbudBattery(level)
      } else {
        self.headphoneLevel = level
      }
    }
    refreshRoute()
  }

  func stop() {
    guard isRunning else { return }
    isRunning = false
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
      activeEntity.mCmdManager.mTwsManager.cmdHeadsetAdvEnable(false)
      bluetooth.disconnectEntity(activeEntity) { _ in }
    }
    bluetooth = nil
    activeEntity = nil
    routeName = ""
    routeEDRAddress = ""
    routeAliases = []
    activeDeviceUUID = nil
    connectingDeviceUUID = nil
    if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
    if let batteryObserver { NotificationCenter.default.removeObserver(batteryObserver) }
    if let deviceFoundObserver { NotificationCenter.default.removeObserver(deviceFoundObserver) }
    routeObserver = nil
    batteryObserver = nil
    deviceFoundObserver = nil
    clearReadings()
  }

  private func refreshRoute() {
    guard isRunning else { return }
    let bluetoothOutput = AVAudioSession.sharedInstance().currentRoute.outputs.first {
      $0.portType == .bluetoothA2DP || $0.portType == .bluetoothHFP || $0.portType == .bluetoothLE
    }
    guard let bluetoothOutput else {
      stopSearchingAndDisconnect()
      return
    }
    let newRouteName = bluetoothOutput.portName
    guard newRouteName != routeName else { return }
    stopSearchingAndDisconnect()
    routeName = newRouteName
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
    standardBatteryBridge?.start(routeName: newRouteName)

    // The vendor SDK's connection callback can abort if an unrelated
    // Bluetooth headset connects without the JieLi metadata it expects.
    // Keep CoreBluetooth's standard Battery Service fallback available for
    // other headsets, and only start JieLi scanning for likely earbud routes.
    let vendorRouteName = edrInfo["NAME"] as? String ?? ""
    guard isLikelyEarbudAccessory(newRouteName) || isLikelyEarbudAccessory(vendorRouteName) else {
      vendorConnectionDisabledForRoute = true
      ResonanceDiagnostics.shared.recordDeferred("battery.vendor.scan.skipped", details: [
        "reason": "route_not_supported_earbud"
      ])
      return
    }

    let manager = JL_BLEMultiple()
    // Configure the RCSP service before scanning. We perform our own
    // active-output matching, so the SDK's optional name filter stays off.
    manager.jl_BLE_SERVICE = "AE00"
    manager.jl_BLE_RCSP_W = "AE01"
    manager.jl_BLE_RCSP_R = "AE02"
    manager.ble_FILTER_ENABLE = false
    manager.authEnable = false
    manager.ble_TIMEOUT = 10
    manager.bleDeviceTypeArr = [
      NSNumber(value: 0), NSNumber(value: 1), NSNumber(value: 2),
      NSNumber(value: 3), NSNumber(value: 4)
    ]
    bluetooth = manager
    manager.scanStart()
    didLogVendorMatch = false
    didLogEmptyVendorScan = false
    nextVendorScanContinuation = Date.distantPast
    nextVendorConnectionAttempt = Date.distantPast
    ResonanceDiagnostics.shared.recordDeferred("battery.vendor.scan.started")
    let managerBox = BluetoothManagerBox(manager)
    scanTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
      guard let self else { return }
      MainActor.assumeIsolated {
        guard self.isRunning else { return }
        self.findMatchingDevice(using: managerBox.manager)
      }
    }
  }

  private func findMatchingDevice(using manager: JL_BLEMultiple) {
    let devices = manager.blePeripheralArr.compactMap { $0 as? JL_EntityM }
    guard let device = devices.first(where: matchesCurrentOutput) else {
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
    handleDiscoveredEntity(device)
  }

  private func handleDiscoveredEntity(_ device: JL_EntityM?) {
    guard isRunning, let device, matchesCurrentOutput(device) else { return }
    if !didLogVendorMatch {
      didLogVendorMatch = true
      ResonanceDiagnostics.shared.recordDeferred("battery.vendor.route_match", details: [
        "scene": String(device.mScene),
        "type": String(device.mType.rawValue)
      ])
    }
    activeDeviceUUID = device.mUUID
    let left = Self.numericLevel(NSNumber(value: device.mPower_L))
    let right = Self.numericLevel(NSNumber(value: device.mPower_R))
    let chargingCase = Self.numericLevel(NSNumber(value: device.mPower_C))
    // Multi-component battery values identify the TWS meter even when JieLi
    // reports its charging-case entity as the route-matched device type.
    isEarbudAccessory = device.mType.rawValue == 1 || left != nil || right != nil || chargingCase != nil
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

    guard isEarbudAccessory, !vendorConnectionDisabledForRoute,
          activeEntity == nil, connectingDeviceUUID != device.mUUID,
          (device.mScene == 0 || device.mScene == 2), Date() >= nextVendorConnectionAttempt,
          let bluetooth else { return }
    connectingDeviceUUID = device.mUUID
    nextVendorConnectionAttempt = Date().addingTimeInterval(10)
    ResonanceDiagnostics.shared.recordDeferred("battery.vendor.connect.started", details: [
      "scene": String(device.mScene),
      "type": String(device.mType.rawValue)
    ])
    bluetooth.connectEntity(device) { [weak self] status in
      Task { @MainActor in
        guard let self, self.isRunning else { return }
        guard status.rawValue == 8 else {
          ResonanceDiagnostics.shared.recordDeferred("battery.vendor.connect_status", details: ["status": String(status.rawValue)])
          self.connectingDeviceUUID = nil
          self.nextVendorConnectionAttempt = Date().addingTimeInterval(10)
          return
        }
        self.activeEntity = device
        self.activeDeviceUUID = device.mUUID
        self.connectingDeviceUUID = nil
        ResonanceDiagnostics.shared.recordDeferred("battery.vendor.connected")
        device.mCmdManager.mTwsManager.cmdHeadsetAdvEnable(true)
        self.requestBattery(for: device)
        self.startBatteryPolling(for: device)
      }
    }
  }

  private func matchesCurrentOutput(_ candidate: JL_EntityM) -> Bool {
    let details = outputMatchDetails(for: candidate)
    if details.address { return true }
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

  private func startBatteryPolling(for entity: JL_EntityM) {
    batteryPollTimer?.invalidate()
    batteryPollTimer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.isRunning, self.activeEntity?.mUUID == entity.mUUID else { return }
        self.requestBattery(for: entity)
      }
    }
  }

  private func requestBattery(for entity: JL_EntityM) {
    guard !batteryQueryInFlight else { return }
    batteryQueryInFlight = true
    ResonanceDiagnostics.shared.recordDeferred("battery.vendor.query.started")
    batteryQueryTimeoutTimer?.invalidate()
    batteryQueryTimeoutTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.batteryQueryInFlight else { return }
        self.batteryQueryInFlight = false
        ResonanceDiagnostics.shared.recordDeferred("battery.vendor.query.timeout")
        self.fallBackToAdvertisementUpdates()
      }
    }
    let tws = entity.mCmdManager.mTwsManager
    tws.cmdHeadsetGetAdvFlag(.getElectricity) { [weak self] values in
      let deviceID = String(entity.mUUID)
      guard let values = values as? [String: Any] else {
        Task { @MainActor in
          self?.batteryQueryInFlight = false
          self?.batteryQueryTimeoutTimer?.invalidate()
          self?.batteryQueryTimeoutTimer = nil
          ResonanceDiagnostics.shared.recordDeferred("battery.vendor.response.invalid")
          self?.fallBackToAdvertisementUpdates()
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
        self?.batteryQueryInFlight = false
        self?.batteryQueryTimeoutTimer?.invalidate()
        self?.batteryQueryTimeoutTimer = nil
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

  private func fallBackToAdvertisementUpdates() {
    batteryPollTimer?.invalidate()
    batteryPollTimer = nil
    batteryQueryTimeoutTimer?.invalidate()
    batteryQueryTimeoutTimer = nil
    batteryQueryInFlight = false
    connectingDeviceUUID = nil
    activeDeviceUUID = nil
    vendorConnectionDisabledForRoute = true
    nextVendorScanContinuation = Date.distantPast
    if let activeEntity, let bluetooth {
      activeEntity.mCmdManager.mTwsManager.cmdHeadsetAdvEnable(false)
      bluetooth.disconnectEntity(activeEntity) { _ in }
    }
    activeEntity = nil
    bluetooth?.scanStart()
    ResonanceDiagnostics.shared.recordDeferred("battery.vendor.query.fallback_to_advertisements")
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
    guard let expectedID = activeDeviceUUID ?? activeEntity?.mUUID else {
      ResonanceDiagnostics.shared.recordDeferred("battery.vendor.reading.dropped", details: ["reason": "no_active_device"])
      return
    }
    guard deviceID == expectedID else {
      ResonanceDiagnostics.shared.recordDeferred("battery.vendor.reading.dropped", details: ["reason": "device_mismatch"])
      return
    }
    if let leftCharging { self.leftCharging = leftCharging }
    if let rightCharging { self.rightCharging = rightCharging }
    if let caseCharging { self.caseCharging = caseCharging }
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

  private func stopSearchingAndDisconnect() {
    scanTimer?.invalidate()
    scanTimer = nil
    batteryPollTimer?.invalidate()
    batteryPollTimer = nil
    batteryQueryTimeoutTimer?.invalidate()
    batteryQueryTimeoutTimer = nil
    bluetooth?.scanStop()
    standardBatteryBridge?.stop()
    if let activeEntity, let bluetooth {
      activeEntity.mCmdManager.mTwsManager.cmdHeadsetAdvEnable(false)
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
    clearReadings()
  }

  private func clearReadings() {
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
  private let jblService = CBUUID(string: "65786365-6c70-6f69-6e74-2e636f6d0000")
  private let jblNotify = CBUUID(string: "65786365-6c70-6f69-6e74-2e636f6d0001")
  private let jblWrite = CBUUID(string: "65786365-6c70-6f69-6e74-2e636f6d0002")

  init(onBattery: @escaping (String, Int) -> Void) {
    self.onBattery = onBattery
    super.init()
  }

  func start(routeName: String) {
    self.routeName = routeName
    if central == nil {
      central = CBCentralManager(delegate: self, queue: .main)
    } else {
      scanWhenReady()
    }
  }

  func stop() {
    guard let central else { return }
    central.stopScan()
    for peripheral in connected.values {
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
    scanWhenReady()
  }

  private func scanWhenReady() {
    guard let central, central.state == .poweredOn, !routeName.isEmpty else { return }
    let batteryService = CBUUID(string: "180F")
    for peripheral in central.retrieveConnectedPeripherals(withServices: [batteryService]) {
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
    if normalizedName(advertisedName) == normalizedName(routeName) {
      ResonanceDiagnostics.shared.recordDeferred("battery.ble.advertisement.matched", details: [
        "name": advertisedName,
        "connectable": (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.stringValue ?? "unknown"
      ])
    }
    connect(peripheral, advertisedName: advertisedName)
  }

  private func connect(_ peripheral: CBPeripheral, advertisedName: String) {
    let routeKey = normalizedName(routeName)
    let deviceKey = normalizedName(advertisedName)
    guard !routeKey.isEmpty,
          deviceKey.count >= 4,
          deviceKey == routeKey || deviceKey.contains(routeKey) || routeKey.contains(deviceKey),
          seen.insert(peripheral.identifier).inserted
    else { return }
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.match_found")
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.connect.requested", details: [
      "name": advertisedName,
      "peripheral": peripheral.identifier.uuidString
    ])
    pendingConnections[peripheral.identifier] = peripheral
    central?.connect(peripheral)
    connectionTimeouts[peripheral.identifier]?.invalidate()
    let peripheralID = peripheral.identifier
    connectionTimeouts[peripheralID] = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, let pending = self.pendingConnections[peripheralID], self.connected[peripheralID] == nil else { return }
        ResonanceDiagnostics.shared.recordDeferred("battery.ble.connect.timeout", details: [
          "name": pending.name ?? advertisedName,
          "peripheral": peripheralID.uuidString
        ])
        self.central?.cancelPeripheralConnection(pending)
        self.pendingConnections.removeValue(forKey: peripheralID)
        self.seen.remove(peripheralID)
        self.connectionTimeouts.removeValue(forKey: peripheralID)
      }
    }
  }

  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    connectionTimeouts.removeValue(forKey: peripheral.identifier)?.invalidate()
    pendingConnections.removeValue(forKey: peripheral.identifier)
    connected[peripheral.identifier] = peripheral
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.connected", details: ["name": peripheral.name ?? routeName])
    peripheral.delegate = self
    // JBL Live-series headphones expose battery state through JBL's
    // proprietary Excelpoint GATT service, not necessarily 0x180F.
    peripheral.discoverServices(nil)
  }

  func centralManager(
    _ central: CBCentralManager,
    didFailToConnect peripheral: CBPeripheral,
    error: Error?
  ) {
    connectionTimeouts.removeValue(forKey: peripheral.identifier)?.invalidate()
    pendingConnections.removeValue(forKey: peripheral.identifier)
    let code = (error as? NSError)?.code ?? 0
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.connect.failed", details: ["code": String(code)])
    seen.remove(peripheral.identifier)
  }

  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    guard error == nil else {
      ResonanceDiagnostics.shared.recordDeferred("battery.ble.service_discovery.failed")
      return
    }
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.services.discovered", details: [
      "name": peripheral.name ?? routeName,
      "services": (peripheral.services ?? []).map { $0.uuid.uuidString }.joined(separator: ",")
    ])
    for service in peripheral.services ?? [] {
      if service.uuid == CBUUID(string: "180F") {
        ResonanceDiagnostics.shared.recordDeferred("battery.ble.service.found")
        peripheral.discoverCharacteristics([CBUUID(string: "2A19")], for: service)
      } else if service.uuid == jblService {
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
      ResonanceDiagnostics.shared.recordDeferred("battery.ble.characteristic.found")
      peripheral.readValue(for: characteristic)
      if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
        peripheral.setNotifyValue(true, for: characteristic)
      }
    }
    if service.uuid == jblService {
      let notify = service.characteristics?.first(where: { $0.uuid == jblNotify })
      let write = service.characteristics?.first(where: { $0.uuid == jblWrite })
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
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.notify.state", details: [
      "uuid": characteristic.uuid.uuidString,
      "enabled": characteristic.isNotifying ? "true" : "false",
      "error": error.map { String(describing: $0) } ?? "none"
    ])
    guard characteristic.uuid == jblNotify, error == nil,
          let write = peripheral.services?.first(where: { $0.uuid == jblService })?.characteristics?.first(where: { $0.uuid == jblWrite }) else {
      if error != nil { ResonanceDiagnostics.shared.recordDeferred("battery.jbl.notify.enable_failed") }
      return
    }
    // The notification subscription must be active before requesting data.
    // Enable status updates, then query the battery TLV fields.
    let writeType: CBCharacteristicWriteType = write.properties.contains(.write) ? .withResponse : .withoutResponse
    peripheral.writeValue(Data([0xAA, 0x9B, 0x02, 0x01, 0x01]), for: write, type: writeType)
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
    guard error == nil, let data = characteristic.value else {
      if error != nil { ResonanceDiagnostics.shared.recordDeferred("battery.ble.read.failed") }
      return
    }
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.value.received", details: [
      "uuid": characteristic.uuid.uuidString,
      "length": String(data.count),
      "hex": data.prefix(32).map { String(format: "%02X", $0) }.joined(separator: " ")
    ])
    if characteristic.uuid == CBUUID(string: "2A19"), let value = data.first, value <= 100 {
      ResonanceDiagnostics.shared.recordDeferred("battery.ble.reading")
      onBattery(peripheral.name ?? routeName, Int(value))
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
        onBattery(peripheral.name ?? routeName, level)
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
        onBattery(peripheral.name ?? routeName, level)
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
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.write.completed", details: [
      "uuid": characteristic.uuid.uuidString,
      "error": error.map { String(describing: $0) } ?? "none"
    ])
  }

  func centralManager(
    _ central: CBCentralManager,
    didDisconnectPeripheral peripheral: CBPeripheral,
    error: Error?
  ) {
    connectionTimeouts.removeValue(forKey: peripheral.identifier)?.invalidate()
    pendingConnections.removeValue(forKey: peripheral.identifier)
    connected.removeValue(forKey: peripheral.identifier)
    seen.remove(peripheral.identifier)
    ResonanceDiagnostics.shared.recordDeferred("battery.ble.disconnected", details: [
      "name": peripheral.name ?? routeName,
      "error": error.map { String(describing: $0) } ?? "none"
    ])
    scanWhenReady()
  }

  private func normalizedName(_ value: String) -> String {
    value.lowercased()
      .replacingOccurrences(of: "bluetooth", with: "")
      .replacingOccurrences(of: "ble", with: "")
      .filter(\.isLetter)
  }
}
