import AVFoundation
import Darwin
import Foundation
import GoogleCast
import UniformTypeIdentifiers

@MainActor
final class GoogleCastPlaybackService: NSObject, ObservableObject {
  static let receiverApplicationID = kGCKDefaultMediaReceiverApplicationID
  static let shared = GoogleCastPlaybackService()

  @Published private(set) var isConnected = false
  @Published private(set) var deviceName: String?
  @Published private(set) var failureMessage: String?
  private(set) var currentPosition = 0.0
  private(set) var currentDuration = 0.0
  private(set) var remoteIsPlaying = false
  private(set) var volume = 1.0

  var onSessionStarted: (() -> Void)?
  var onSessionEnded: (() -> Void)?
  var onTrackFinished: (() -> Void)?
  var onPlaybackStatusChanged: ((_ position: Double, _ duration: Double, _ playing: Bool) -> Void)?

  private let localFileServer = CastLocalFileServer()
  private var completionSentForCurrentMedia = false
  private var hasObservedActivePlaybackForCurrentMedia = false
  private var isConfigured = false
  private var remoteClient: GCKRemoteMediaClient? {
    GCKCastContext.sharedInstance().sessionManager.currentCastSession?.remoteMediaClient
  }

  private override init() {
    super.init()
  }

  static func initializeSDK() {
    let criteria = GCKDiscoveryCriteria(applicationID: receiverApplicationID)
    let options = GCKCastOptions(discoveryCriteria: criteria)
    // Keep optional Cast discovery diagnostics separate from local logging.
    options.disableAnalyticsLogging = true
    options.startDiscoveryAfterFirstTapOnCastButton = true
    GCKCastContext.setSharedInstanceWith(options)
    GCKCastContext.sharedInstance().useDefaultExpandedMediaControls = true
  }

  func configure() {
    guard !isConfigured else { return }
    isConfigured = true
    GCKCastContext.sharedInstance().sessionManager.add(self)
    refreshSessionState()
  }

  func load(_ track: Track, startTime: Double, autoplay: Bool) throws {
    guard let remoteClient else { throw GoogleCastError.noActiveReceiver }
    guard var sourceURL = track.fileURL else { throw GoogleCastError.missingTrackURL }
    if sourceURL.extraServer {
      guard sourceURL.scheme == "meikyo-nav", let route = ServerRoutes.shared.lookup(sourceURL),
            let resolved = try route.request().url else { throw GoogleCastError.missingTrackURL }
      sourceURL = resolved
    }
    completionSentForCurrentMedia = false
    hasObservedActivePlaybackForCurrentMedia = false

    let mediaURL: URL
    if sourceURL.isFileURL {
      mediaURL = try localFileServer.start(fileURL: sourceURL)
    } else {
      localFileServer.stop()
      mediaURL = sourceURL
    }

    let metadata = GCKMediaMetadata(metadataType: .musicTrack)
    metadata.setString(track.title, forKey: kGCKMetadataKeyTitle)
    metadata.setString(track.artist, forKey: kGCKMetadataKeyArtist)
    metadata.setString(track.album, forKey: kGCKMetadataKeyAlbumTitle)

    let mediaBuilder = GCKMediaInformationBuilder(contentURL: mediaURL)
    mediaBuilder.streamType = .buffered
    mediaBuilder.contentType = Self.mimeType(for: sourceURL)
    mediaBuilder.metadata = metadata
    let requestBuilder = GCKMediaLoadRequestDataBuilder()
    requestBuilder.mediaInformation = mediaBuilder.build()
    requestBuilder.autoplay = NSNumber(value: autoplay)
    requestBuilder.startTime = max(0, startTime)
    remoteClient.loadMedia(with: requestBuilder.build())
    failureMessage = nil
    ResonanceDiagnostics.shared.recordDeferred(
      "cast.media.load.requested",
      details: ["source": sourceURL.isFileURL ? "local" : "remote", "autoplay": String(autoplay)]
    )
  }

  func play() { remoteClient?.play() }
  func pause() { remoteClient?.pause() }
  func stop() {
    remoteClient?.stop()
    localFileServer.stop()
    completionSentForCurrentMedia = true
  }
  func seek(to position: Double) {
    guard let remoteClient else { return }
    let options = GCKMediaSeekOptions()
    options.interval = max(0, position)
    options.resumeState = remoteClient.mediaStatus?.playerState == .playing ? .play : .pause
    remoteClient.seek(with: options)
  }
  func setVolume(_ value: Double) {
    let clamped = min(max(value, 0), 1)
    volume = clamped
    remoteClient?.setStreamVolume(Float(clamped))
  }

  private static func mimeType(for url: URL) -> String {
    UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "audio/mpeg"
  }

  private func refreshSessionState() {
    let session = GCKCastContext.sharedInstance().sessionManager.currentCastSession
    isConnected = session != nil
    deviceName = session?.device.friendlyName
    if let receiverVolume = session?.currentDeviceVolume, receiverVolume.isFinite {
      volume = Double(min(max(receiverVolume, 0), 1))
    }
    if let client = session?.remoteMediaClient {
      client.add(self)
      publishStatus(from: client)
    }
  }

  private func publishStatus(from client: GCKRemoteMediaClient) {
    guard let status = client.mediaStatus else { return }
    let position = max(0, client.approximateStreamPosition())
    let mediaDuration = max(0, status.mediaInformation?.streamDuration ?? 0)
    currentPosition = position
    currentDuration = mediaDuration
    remoteIsPlaying = status.playerState == .playing
    onPlaybackStatusChanged?(position, mediaDuration, remoteIsPlaying)
  }
}

extension GoogleCastPlaybackService: @preconcurrency GCKSessionManagerListener {
  func sessionManager(_ sessionManager: GCKSessionManager, didStart session: GCKSession) {
    refreshSessionState()
    ResonanceDiagnostics.shared.recordDeferred("cast.session.started")
    onSessionStarted?()
  }

  func sessionManager(_ sessionManager: GCKSessionManager, didResumeSession session: GCKSession) {
    refreshSessionState()
    ResonanceDiagnostics.shared.recordDeferred("cast.session.resumed")
    onSessionStarted?()
  }

  func sessionManager(_ sessionManager: GCKSessionManager, didEnd session: GCKSession, withError error: Error?) {
    session.remoteMediaClient?.remove(self)
    isConnected = false
    deviceName = nil
    localFileServer.stop()
    failureMessage = error?.localizedDescription
    ResonanceDiagnostics.shared.recordDeferred(
      "cast.session.ended",
      details: ["failed": String(error != nil)]
    )
    onSessionEnded?()
  }

  func sessionManager(
    _ sessionManager: GCKSessionManager,
    didFailToStart session: GCKSession,
    withError error: Error
  ) {
    failureMessage = error.localizedDescription
    ResonanceDiagnostics.shared.recordDeferred("cast.session.start.failed")
  }

  func sessionManager(_ sessionManager: GCKSessionManager, didSuspend session: GCKSession, with reason: GCKConnectionSuspendReason) {
    isConnected = false
    deviceName = session.device.friendlyName
    ResonanceDiagnostics.shared.recordDeferred("cast.session.suspended")
  }

}

extension GoogleCastPlaybackService: @preconcurrency GCKRemoteMediaClientListener {
  func remoteMediaClient(_ client: GCKRemoteMediaClient, didUpdate mediaStatus: GCKMediaStatus?) {
    publishStatus(from: client)
    if mediaStatus?.playerState == .idle,
      mediaStatus?.idleReason == .finished,
      hasObservedActivePlaybackForCurrentMedia,
      !completionSentForCurrentMedia
    {
      completionSentForCurrentMedia = true
      onTrackFinished?()
    } else if mediaStatus?.playerState == .playing || mediaStatus?.playerState == .paused {
      hasObservedActivePlaybackForCurrentMedia = true
    }
  }

  func remoteMediaClient(_ client: GCKRemoteMediaClient, didUpdate mediaMetadata: GCKMediaMetadata?) {
    publishStatus(from: client)
  }
}

enum GoogleCastError: LocalizedError {
  case noActiveReceiver
  case missingTrackURL
  case invalidMedia
  case noLocalNetworkAddress
  case localServerUnavailable(String)

  var errorDescription: String? {
    switch self {
    case .noActiveReceiver: "Connect to a Cast device first."
    case .missingTrackURL: "This track has no playable address."
    case .invalidMedia: "Google Cast could not prepare this track."
    case .noLocalNetworkAddress: "No Wi-Fi network address is available to share this local file."
    case .localServerUnavailable(let reason): "Could not make the local track available to Cast: \(reason)"
    }
  }
}

private final class CastLocalFileServer: @unchecked Sendable {
  private let lock = NSLock()
  private let queue = DispatchQueue(label: "com.meikyo.resonance.cast-file-server", qos: .utility)
  private var listenerDescriptor: Int32 = -1
  private var currentFileURL: URL?
  private var activeToken: String?

  func start(fileURL: URL) throws -> URL {
    stop()
    guard FileManager.default.isReadableFile(atPath: fileURL.path) else {
      throw GoogleCastError.localServerUnavailable("The file is not readable")
    }
    guard let address = Self.localIPv4Address() else { throw GoogleCastError.noLocalNetworkAddress }

    let descriptor = Darwin.socket(AF_INET, SOCK_STREAM, 0)
    guard descriptor >= 0 else { throw GoogleCastError.localServerUnavailable("Could not open a network listener") }
    var noSigPipe: Int32 = 1
    setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
    var addressInfo = sockaddr_in()
    addressInfo.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addressInfo.sin_family = sa_family_t(AF_INET)
    addressInfo.sin_port = 0
    addressInfo.sin_addr = in_addr(s_addr: in_addr_t(0))
    let bindResult = withUnsafePointer(to: &addressInfo) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard bindResult == 0, Darwin.listen(descriptor, 8) == 0 else {
      Darwin.close(descriptor)
      throw GoogleCastError.localServerUnavailable("Could not bind the local file listener")
    }
    var actualAddress = sockaddr_in()
    var addressLength = socklen_t(MemoryLayout<sockaddr_in>.size)
    let nameResult = withUnsafeMutablePointer(to: &actualAddress) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.getsockname(descriptor, $0, &addressLength)
      }
    }
    guard nameResult == 0 else {
      Darwin.close(descriptor)
      throw GoogleCastError.localServerUnavailable("Could not read the local listener port")
    }

    let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    lock.lock()
    listenerDescriptor = descriptor
    currentFileURL = fileURL
    activeToken = token
    lock.unlock()
    queue.async { [weak self] in self?.acceptConnections(on: descriptor) }
    return URL(string: "http://\(address):\(UInt16(bigEndian: actualAddress.sin_port))/audio/\(token)")!
  }

  func stop() {
    lock.lock()
    let descriptor = listenerDescriptor
    listenerDescriptor = -1
    currentFileURL = nil
    activeToken = nil
    lock.unlock()
    if descriptor >= 0 {
      Darwin.shutdown(descriptor, SHUT_RDWR)
      Darwin.close(descriptor)
    }
  }

  private func acceptConnections(on descriptor: Int32) {
    while true {
      let client = Darwin.accept(descriptor, nil, nil)
      if client < 0 { return }
      DispatchQueue.global(qos: .utility).async { [weak self] in self?.serve(client) }
    }
  }

  private func serve(_ client: Int32) {
    defer { Darwin.shutdown(client, SHUT_RDWR); Darwin.close(client) }
    guard let request = Self.readRequest(from: client) else { return }
    let pieces = request.firstLine.split(separator: " ")
    guard pieces.count >= 2, pieces[0] == "GET" || pieces[0] == "HEAD" else {
      _ = send("HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", to: client)
      return
    }
    lock.lock()
    let expectedToken = activeToken
    let fileURL = currentFileURL
    lock.unlock()
    guard let expectedToken, request.path == "/audio/\(expectedToken)", let fileURL else {
      _ = send("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", to: client)
      return
    }

    do {
      try ExternalFileCoordinator.read(at: fileURL) { coordinatedURL in
        let attributes = try FileManager.default.attributesOfItem(atPath: coordinatedURL.path)
        let length = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        guard length > 0 else { throw GoogleCastError.localServerUnavailable("The file is empty") }
        let range = Self.parseRange(request.headers["range"], length: length)
        guard let range else {
          _ = send("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(length)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", to: client)
          return
        }
        let (start, end) = range
        let partial = request.headers["range"] != nil
        let contentType = Self.mimeType(for: coordinatedURL)
        let status = partial ? "206 Partial Content" : "200 OK"
        var headers = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(end - start + 1)\r\nAccept-Ranges: bytes\r\nConnection: close\r\n"
        if partial { headers += "Content-Range: bytes \(start)-\(end)/\(length)\r\n" }
        headers += "\r\n"
        guard send(headers, to: client) else { return }
        guard pieces[0] == "GET" else { return }
        let handle = try FileHandle(forReadingFrom: coordinatedURL)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(start))
        var remaining = end - start + 1
        while remaining > 0 {
          let data = try handle.read(upToCount: Int(min(65_536, remaining))) ?? Data()
          guard !data.isEmpty, send(data, to: client) else { return }
          remaining -= Int64(data.count)
        }
      }
    } catch {
      ResonanceDiagnostics.shared.recordDeferred("cast.local_file.request.failed")
    }
  }

  private func send(_ string: String, to descriptor: Int32) -> Bool {
    send(Data(string.utf8), to: descriptor)
  }

  private func send(_ data: Data, to descriptor: Int32) -> Bool {
    data.withUnsafeBytes { buffer in
      guard let baseAddress = buffer.baseAddress else { return true }
      var sent = 0
      while sent < buffer.count {
        let result = Darwin.send(descriptor, baseAddress.advanced(by: sent), buffer.count - sent, 0)
        if result <= 0 { return false }
        sent += result
      }
      return true
    }
  }

  private static func readRequest(from descriptor: Int32) -> (firstLine: String, path: String, headers: [String: String])? {
    var bytes = [UInt8]()
    var chunk = [UInt8](repeating: 0, count: 1)
    while bytes.count < 16_384 {
      guard Darwin.recv(descriptor, &chunk, 1, 0) == 1 else { return nil }
      bytes.append(chunk[0])
      if bytes.count >= 4, Array(bytes.suffix(4)) == [13, 10, 13, 10] { break }
    }
    guard let text = String(bytes: bytes, encoding: .utf8) else { return nil }
    let lines = text.components(separatedBy: "\r\n")
    guard let first = lines.first else { return nil }
    let components = first.split(separator: " ")
    guard components.count >= 2 else { return nil }
    var headers: [String: String] = [:]
    for line in lines.dropFirst() {
      guard let colon = line.firstIndex(of: ":") else { continue }
      headers[String(line[..<colon]).lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }
    return (first, String(components[1]), headers)
  }

  private static func parseRange(_ value: String?, length: Int64) -> (Int64, Int64)? {
    guard let value else { return (0, length - 1) }
    guard value.hasPrefix("bytes=") else { return nil }
    let bounds = value.dropFirst(6).split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
    guard bounds.count == 2, let start = Int64(bounds[0]), start >= 0, start < length else { return nil }
    let requestedEnd = bounds[1].isEmpty ? length - 1 : (Int64(bounds[1]) ?? -1)
    guard requestedEnd >= start else { return nil }
    return (start, min(requestedEnd, length - 1))
  }

  private static func mimeType(for url: URL) -> String {
    UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "audio/mpeg"
  }

  private static func localIPv4Address() -> String? {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0, let first = list else { return nil }
    defer { freeifaddrs(list) }
    var current: UnsafeMutablePointer<ifaddrs>? = first
    while let item = current {
      defer { current = item.pointee.ifa_next }
      guard let address = item.pointee.ifa_addr,
        address.pointee.sa_family == UInt8(AF_INET),
        String(cString: item.pointee.ifa_name).hasPrefix("en")
      else { continue }
      let ipv4 = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
      guard let value = inet_ntoa(ipv4) else { continue }
      return String(cString: value)
    }
    return nil
  }
}
