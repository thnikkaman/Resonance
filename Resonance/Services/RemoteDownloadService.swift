import Foundation

enum OriginalAudio {
    static func leaf(_ name: String) -> String? {
        guard !name.isEmpty, !name.contains("/"), !name.contains("\\"), !name.contains("\0"),
              MetadataReader.supportedExtensions.contains((name as NSString).pathExtension.lowercased()) else { return nil }
        return name
    }

    static func valid(_ response: HTTPURLResponse, bytes: Int64, catalog: Int64) -> Bool {
        let mime = response.mimeType?.lowercased() ?? ""
        let length = response.expectedContentLength
        return response.statusCode == 200 && response.url?.scheme == "https" && bytes > 0
            && !mime.hasPrefix("text/") && !mime.contains("json") && !mime.contains("xml")
            && (catalog <= 0 || catalog == bytes) && (length <= 0 || length == bytes)
    }

    static func commit(_ source: URL, _ target: URL, consent: LocalCopies.Identity?) throws {
        let fm = FileManager.default
        let parent = target.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let staged = parent.appendingPathComponent(".resonance-" + UUID().uuidString + ".part")
        defer { try? fm.removeItem(at: staged) }
        try Task.checkCancellation()
        guard let original = LocalCopies.Identity(source) else { throw RemoteDownloadError.emptyResponse }
        if source.deletingLastPathComponent() == parent {
            try fm.moveItem(at: source, to: staged)
        } else {
            try fm.copyItem(at: source, to: staged)
        }
        guard LocalCopies.Identity(staged)?.bytes == original.bytes else { throw RemoteDownloadError.fileWriteFailed }
        try Task.checkCancellation()
        if let consent {
            guard LocalCopies.Identity(target) == consent, rename(staged.path, target.path) == 0 else {
                throw RemoteDownloadError.fileWriteFailed
            }
        } else {
            guard renamex_np(staged.path, target.path, UInt32(RENAME_EXCL)) == 0 else { throw RemoteDownloadError.fileWriteFailed }
        }
        try? fm.removeItem(at: source)
    }
}

struct RemoteDownloadProgress: Identifiable, Sendable {
    let id: UUID
    let title: String
    let completed: Int
    let total: Int
    let state: State

    enum State: String, Sendable {
        case queued
        case downloading
        case completed
        case skipped
        case failed
        case cancelled
    }

    var fraction: Double {
        guard total > 0 else { return state == .completed || state == .skipped ? 1 : 0 }
        return min(1, max(0, Double(completed) / Double(total)))
    }
}

/// A narrow progress publisher for the one active transfer. Byte callbacks update
/// this object without invalidating the manager's full queue and every view that
/// observes download lifecycle state.
@MainActor
final class RemoteDownloadLiveProgress: ObservableObject {
    @Published private(set) var snapshot: RemoteDownloadProgress?

    func update(_ snapshot: RemoteDownloadProgress?) {
        self.snapshot = snapshot
    }
}

enum RemoteDownloadError: LocalizedError {
    case invalidURL
    case insecureURL
    case invalidResponse
    case httpStatus(Int)
    case emptyResponse
    case fileWriteFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL: "The remote track has no downloadable stream URL."
        case .insecureURL: "Remote downloads require an HTTPS stream URL."
        case .invalidResponse: "The remote server returned an invalid download response."
        case let .httpStatus(code): "The remote server returned HTTP \(code)."
        case .emptyResponse: "The remote server returned an empty audio file."
        case .fileWriteFailed: "The downloaded audio file could not be saved to the local library."
        }
    }
}

private extension Notification.Name {
    static let resonanceBackgroundDownloadProgress = Notification.Name("Resonance.backgroundDownloadProgress")
    static let resonanceBackgroundDownloadFinished = Notification.Name("Resonance.backgroundDownloadFinished")
    static let resonanceBackgroundDownloadFailed = Notification.Name("Resonance.backgroundDownloadFailed")
}

struct RemoteBackgroundDownloadRecord: Codable, Sendable {
    let taskIdentifier: Int
    let trackID: UUID
    let replacingExisting: Bool
    var inboxFileName: String?
    var suggestedFileName: String?
    var originalSize: Int64?
    var consent: LocalCopies.Identity?
}

struct RemoteBackgroundTaskSnapshot: Sendable {
    let taskIdentifier: Int
    let taskDescription: String?
}

private final class ForegroundDownloadSession: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let progress: @Sendable (Int64, Int64) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<(URL, URLResponse), Error>?
    private var task: URLSessionDownloadTask?
    private var session: URLSession?
    private var finished = false

    init(destination: URL, progress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.destination = destination
        self.progress = progress
    }

    func download(from url: URL) async throws -> (URL, URLResponse) {
        try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                lock.withLock {
                    self.continuation = continuation
                    let configuration = URLSessionConfiguration.default
                    configuration.waitsForConnectivity = true
                    configuration.allowsExpensiveNetworkAccess = true
                    configuration.allowsConstrainedNetworkAccess = true
                    let delegateQueue = OperationQueue()
                    delegateQueue.name = "com.example.Resonance.foreground-download"
                    delegateQueue.maxConcurrentOperationCount = 1
                    let session = URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
                    self.session = session
                    let task = session.downloadTask(with: URLRequest(url: url))
                    self.task = task
                    task.resume()
                }
            }
        }, onCancel: {
            self.cancel()
        })
    }

    func cancel() {
        lock.withLock {
            task?.cancel()
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        progress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        do {
            guard let response = downloadTask.response else {
                throw RemoteDownloadError.invalidResponse
            }
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            finish(.success((destination, response)))
        } catch {
            try? FileManager.default.removeItem(at: location)
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        finish(.failure(error))
    }

    private func finish(_ result: Result<(URL, URLResponse), Error>) {
        let continuation: CheckedContinuation<(URL, URLResponse), Error>? = lock.withLock {
            guard !finished else { return nil }
            finished = true
            let continuation = self.continuation
            self.continuation = nil
            task = nil
            session?.invalidateAndCancel()
            session = nil
            return continuation
        }
        guard let continuation else { return }
        continuation.resume(with: result)
    }
}

private struct RemoteBackgroundNotification: Sendable {
    let taskIdentifier: Int
    let trackID: UUID
    let completed: Int64
    let total: Int64
    let inboxFileName: String?
    let suggestedFileName: String?

    init?(notification: Notification) {
        guard let userInfo = notification.userInfo,
              let taskIdentifier = userInfo["taskIdentifier"] as? Int,
              let trackID = UUID(uuidString: userInfo["trackID"] as? String ?? "") else { return nil }
        self.taskIdentifier = taskIdentifier
        self.trackID = trackID
        self.completed = (userInfo["completed"] as? NSNumber)?.int64Value ?? 0
        self.total = (userInfo["total"] as? NSNumber)?.int64Value ?? 0
        self.inboxFileName = userInfo["inboxFileName"] as? String
        self.suggestedFileName = userInfo["suggestedFileName"] as? String
    }
}

final class RemoteBackgroundDownloadSession: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = RemoteBackgroundDownloadSession()
    static let sessionIdentifier = "com.example.ResonancePrototype.remote-downloads.v1"

    private static let recordsKey = "resonance.remoteBackgroundDownloadRecords"
    private static let inboxDirectoryName = "RemoteDownloadInbox"
    private static let progressPublicationInterval: TimeInterval = 0.40

    private let lock = NSLock()
    private let delegateQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.example.ResonancePrototype.remote-downloads.delegate"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.waitsForConnectivity = true
        configuration.allowsExpensiveNetworkAccess = true
        configuration.allowsConstrainedNetworkAccess = true
        return URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
    }()
    private var backgroundEventsCompletionHandler: (() -> Void)?
    private var lastProgressPublicationUptimeByTask: [Int: TimeInterval] = [:]
    private var progressCallbackCountByTask: [Int: Int] = [:]
    private var progressPublicationCountByTask: [Int: Int] = [:]

    override init() {
        super.init()
        ensureInboxDirectory()
        _ = session
    }

    func setBackgroundEventsCompletionHandler(_ handler: @escaping () -> Void) {
        lock.withLock {
            backgroundEventsCompletionHandler = handler
        }
    }

    @discardableResult
    func enqueue(
        trackID: UUID,
        url: URL,
        size: Int64, consent: LocalCopies.Identity?,
        replacingExisting: Bool
    ) -> Int? {
        guard url.scheme?.lowercased() == "https" else {
            return nil
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let task = session.downloadTask(with: request)
        task.taskDescription = trackID.uuidString
        let record = RemoteBackgroundDownloadRecord(
            taskIdentifier: task.taskIdentifier,
            trackID: trackID,
            replacingExisting: replacingExisting,
            inboxFileName: nil,
            suggestedFileName: nil, originalSize: size, consent: consent
        )
        updateRecord(record)
        task.resume()
        return task.taskIdentifier
    }

    func cancel(taskIdentifier: Int) {
        session.getAllTasks { tasks in
            tasks.first(where: { $0.taskIdentifier == taskIdentifier })?.cancel()
        }
    }

    func cancelAll() {
        session.getAllTasks { tasks in
            tasks.forEach { $0.cancel() }
        }
    }

    func records() -> [RemoteBackgroundDownloadRecord] {
        lock.withLock {
            loadRecords()
        }
    }

    func activeTaskSnapshots(completion: @escaping @Sendable ([RemoteBackgroundTaskSnapshot]) -> Void) {
        session.getAllTasks { tasks in
            let snapshots = tasks.map {
                RemoteBackgroundTaskSnapshot(
                    taskIdentifier: $0.taskIdentifier,
                    taskDescription: $0.taskDescription
                )
            }
            completion(snapshots)
        }
    }

    func acknowledge(taskIdentifier: Int) {
        lock.withLock {
            var records = loadRecords()
            records.removeAll { $0.taskIdentifier == taskIdentifier }
            saveRecords(records)
            lastProgressPublicationUptimeByTask.removeValue(forKey: taskIdentifier)
            progressCallbackCountByTask.removeValue(forKey: taskIdentifier)
            progressPublicationCountByTask.removeValue(forKey: taskIdentifier)
        }
    }

    func removeInboxFile(named fileName: String) {
        let url = inboxDirectoryURL().appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: url)
    }

    func urlForInboxFile(named fileName: String) -> URL {
        inboxDirectoryURL().appendingPathComponent(fileName)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        // Fullscreen ProjectM owns the main display path. The download itself
        // must continue, but progress notifications are presentation-only and
        // can enqueue main-actor work often enough to starve CADisplayLink.
        // Completion/failure callbacks remain enabled so queue state and file
        // finalization are not paused.
        guard !ProjectMActivityCoordinator.shared.isActive else { return }
        guard let trackID = UUID(uuidString: downloadTask.taskDescription ?? "") else { return }
        let isFinal = totalBytesExpectedToWrite > 0
            && totalBytesWritten >= totalBytesExpectedToWrite
        guard shouldPublishProgress(
            taskIdentifier: downloadTask.taskIdentifier,
            isFinal: isFinal
        ) else { return }
        NotificationCenter.default.post(
            name: .resonanceBackgroundDownloadProgress,
            object: nil,
            userInfo: [
                "taskIdentifier": downloadTask.taskIdentifier,
                "trackID": trackID.uuidString,
                "completed": totalBytesWritten,
                "total": totalBytesExpectedToWrite
            ]
        )
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let record = record(for: downloadTask.taskIdentifier) else { return }
        guard let http = downloadTask.response as? HTTPURLResponse,
              let size = record.originalSize, let bytes = LocalCopies.Identity(location)?.bytes,
              OriginalAudio.valid(http, bytes: bytes, catalog: size) else {
            try? FileManager.default.removeItem(at: location)
            postFailure(for: record, code: (downloadTask.response as? HTTPURLResponse)?.statusCode ?? -1)
            return
        }
        recordProgressSummary(taskIdentifier: downloadTask.taskIdentifier)

        let extensionName = Self.fileExtension(
            mimeType: downloadTask.response?.mimeType,
            fallback: downloadTask.originalRequest?.url?.pathExtension ?? ""
        )
        let suggestedFileName = downloadTask.response?.suggestedFilename
        let fileName = "\(record.taskIdentifier).\(extensionName)"
        let destination = inboxDirectoryURL().appendingPathComponent(fileName)
        do {
            ensureInboxDirectory()
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            updateRecord(
                RemoteBackgroundDownloadRecord(
                    taskIdentifier: record.taskIdentifier,
                    trackID: record.trackID,
                    replacingExisting: record.replacingExisting,
                    inboxFileName: fileName,
                    suggestedFileName: suggestedFileName, originalSize: record.originalSize, consent: record.consent
                )
            )
            NotificationCenter.default.post(
                name: .resonanceBackgroundDownloadFinished,
                object: nil,
                userInfo: [
                    "taskIdentifier": record.taskIdentifier,
                    "trackID": record.trackID.uuidString,
                    "inboxFileName": fileName,
                    "suggestedFileName": suggestedFileName ?? ""
                ]
            )
        } catch {
            try? FileManager.default.removeItem(at: location)
            postFailure(for: record, code: (error as NSError).code)
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error, let record = record(for: task.taskIdentifier) else { return }
        postFailure(for: record, code: (error as NSError).code)
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let handler = lock.withLock {
            defer { backgroundEventsCompletionHandler = nil }
            return backgroundEventsCompletionHandler
        }
        guard let handler else { return }
        handler()
    }

    private func postFailure(for record: RemoteBackgroundDownloadRecord, code: Int) {
        recordProgressSummary(taskIdentifier: record.taskIdentifier)
        NotificationCenter.default.post(
            name: .resonanceBackgroundDownloadFailed,
            object: nil,
            userInfo: [
                "taskIdentifier": record.taskIdentifier,
                "trackID": record.trackID.uuidString,
                "errorCode": code
            ]
        )
    }

    private func record(for taskIdentifier: Int) -> RemoteBackgroundDownloadRecord? {
        lock.withLock {
            loadRecords().first { $0.taskIdentifier == taskIdentifier }
        }
    }

    private func shouldPublishProgress(taskIdentifier: Int, isFinal: Bool) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        return lock.withLock {
            progressCallbackCountByTask[taskIdentifier, default: 0] += 1
            let previous = lastProgressPublicationUptimeByTask[taskIdentifier] ?? -.infinity
            guard isFinal || now - previous >= Self.progressPublicationInterval else { return false }
            lastProgressPublicationUptimeByTask[taskIdentifier] = now
            progressPublicationCountByTask[taskIdentifier, default: 0] += 1
            return true
        }
    }

    private func recordProgressSummary(taskIdentifier: Int) {
        let counts = lock.withLock {
            let counts = (
                callbacks: progressCallbackCountByTask.removeValue(forKey: taskIdentifier) ?? 0,
                publications: progressPublicationCountByTask.removeValue(forKey: taskIdentifier) ?? 0
            )
            lastProgressPublicationUptimeByTask.removeValue(forKey: taskIdentifier)
            return counts
        }
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "download.background_progress.summary",
            details: [
                "callbacks": String(counts.callbacks),
                "publications": String(counts.publications)
            ]
        )
    }

    private func updateRecord(_ record: RemoteBackgroundDownloadRecord) {
        lock.withLock {
            var records = loadRecords()
            records.removeAll { $0.taskIdentifier == record.taskIdentifier }
            records.append(record)
            saveRecords(records)
        }
    }

    private func loadRecords() -> [RemoteBackgroundDownloadRecord] {
        guard let data = UserDefaults.standard.data(forKey: Self.recordsKey),
              let records = try? JSONDecoder().decode([RemoteBackgroundDownloadRecord].self, from: data)
        else { return [] }
        return records
    }

    private func saveRecords(_ records: [RemoteBackgroundDownloadRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        UserDefaults.standard.set(data, forKey: Self.recordsKey)
    }

    private func inboxDirectoryURL() -> URL {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]
        return applicationSupport.appendingPathComponent(Self.inboxDirectoryName, isDirectory: true)
    }

    private func ensureInboxDirectory() {
        try? FileManager.default.createDirectory(
            at: inboxDirectoryURL(),
            withIntermediateDirectories: true
        )
    }

    private static func fileExtension(mimeType: String?, fallback: String) -> String {
        let mapped: String
        switch mimeType?.lowercased() {
        case "audio/flac", "audio/x-flac": mapped = "flac"
        case "audio/mpeg", "audio/mp3": mapped = "mp3"
        case "audio/mp4", "audio/x-m4a": mapped = "m4a"
        case "audio/aac": mapped = "aac"
        case "audio/wav", "audio/x-wav": mapped = "wav"
        case "audio/aiff", "audio/x-aiff": mapped = "aiff"
        case "audio/ogg", "audio/opus": mapped = "ogg"
        default: mapped = ""
        }
        let candidate = mapped.isEmpty ? fallback.lowercased() : mapped
        return MetadataReader.supportedExtensions.contains(candidate) ? candidate : "mp3"
    }
}

@MainActor
final class RemoteDownloadManager: ObservableObject {
    let offline = OfflineStore()
    private static let persistedQueueIDsKey = "resonance.remoteDownloadQueueIDs"
    private static let completedNoticeKey = "resonance.remoteDownloadCompletedNotice"
    private static let experimentalBackgroundDownloadsKey = "experimentalBackgroundDownloads"

    @Published private(set) var isDownloading = false
    private(set) var currentTitle = ""
    @Published private(set) var completedCount = 0
    @Published private(set) var totalCount = 0
    private(set) var currentCompletedBytes: Int64 = 0
    private(set) var currentTotalBytes: Int64 = 0
    @Published private(set) var lastMessage = ""
    @Published private(set) var itemProgress: [UUID: RemoteDownloadProgress] = [:]
    @Published private(set) var downloadQueue: [RemoteDownloadProgress] = []
    @Published private(set) var pendingReplacementCount = 0
    @Published private(set) var pendingReplacementDescription = ""
    @Published private(set) var completedDownloadNotice: String?
    let liveProgress = RemoteDownloadLiveProgress()

    var hasPersistedQueue: Bool {
        !persistedQueueIDs().isEmpty
    }

    private struct DownloadResult: Sendable {
        let bytes: Int64
        let skipped: Bool
        let destination: URL
    }

    private var downloadTask: Task<Void, Never>?
    private var activeWorker: Task<DownloadResult, Error>?
    private var activeTrackID: UUID?
    private var individuallyCancelledTrackIDs: Set<UUID> = []
    private var requeueRequests: [UUID: RemoteTrackItem] = [:]
    private var activeTracksByID: [UUID: RemoteTrackItem] = [:]
    private var pendingTracks: [RemoteTrackItem] = []
    private var pendingNewTracks: [RemoteTrackItem] = []
    private var artworkByAlbumKey: [String: Data] = [:]
    private let serverAlbumArtwork = NSCache<NSString, NSData>()
    private weak var pendingLibrary: LibraryStore?
    private let backgroundSession = RemoteBackgroundDownloadSession.shared
    private var backgroundObservers: [NSObjectProtocol] = []
    private var backgroundTaskIdentifiers: [UUID: Int] = [:]
    private var backgroundTrackIDsByTask: [Int: UUID] = [:]
    private var backgroundReplacingExisting: [UUID: Bool] = [:]
    private var backgroundFinalizing: Set<UUID> = []
    private var deferredLibraryRefreshes: [(
        library: LibraryStore,
        url: URL,
        parsedTrack: Track?,
        catalogTrack: Track?
    )] = []
    private let libraryRefreshBatchSize = 24

    init() {
        serverAlbumArtwork.totalCostLimit = 16 * 1024 * 1024
        completedDownloadNotice = UserDefaults.standard.string(forKey: Self.completedNoticeKey)
        let center = NotificationCenter.default
        backgroundObservers = [
            center.addObserver(
                forName: .resonanceBackgroundDownloadProgress,
                object: nil,
                queue: .main
            ) { [weak self] note in
                guard let event = RemoteBackgroundNotification(notification: note) else { return }
                Task { @MainActor [weak self, event] in
                    self?.handleBackgroundProgress(event)
                }
            },
            center.addObserver(
                forName: .resonanceBackgroundDownloadFinished,
                object: nil,
                queue: .main
            ) { [weak self] note in
                guard let event = RemoteBackgroundNotification(notification: note) else { return }
                Task { @MainActor [weak self, event] in
                    self?.handleBackgroundFinished(event)
                }
            },
            center.addObserver(
                forName: .resonanceBackgroundDownloadFailed,
                object: nil,
                queue: .main
            ) { [weak self] note in
                guard let event = RemoteBackgroundNotification(notification: note) else { return }
                Task { @MainActor [weak self, event] in
                    self?.handleBackgroundFailure(event)
                }
            }
        ]
    }

    func rememberArtwork(_ data: Data, for tracks: [RemoteTrackItem]) {
        for albumKey in Set(tracks.map(\.albumKey)) {
            artworkByAlbumKey[albumKey] = data
        }
    }

    func rememberAlbumFallback(_ data: Data, for tracks: [RemoteTrackItem]) {
        for key in Set(tracks.map(\.albumKey)) {
            serverAlbumArtwork.setObject(data as NSData, forKey: key as NSString, cost: data.count)
        }
    }

    private func downloadArtwork(for track: RemoteTrackItem, parsed: Track?, skipped: Bool) async -> Data? {
        guard !skipped, let parsed else { return nil }
        if let override = artworkByAlbumKey[track.albumKey] { return override }
        // Only an explicit user selection may replace a file's own picture.
        guard parsed.artworkData == nil else { return nil }
        let fallback = serverAlbumArtwork.object(forKey: track.albumKey as NSString)
        let cover = await RemoteArtworkDataCache.shared.artwork(for: track)
        return artworkByAlbumKey[track.albumKey] ?? cover ?? (fallback as Data?)
    }

    func flushDeferredLibraryRefreshes() {
        guard !deferredLibraryRefreshes.isEmpty else { return }
        guard !ProjectMActivityCoordinator.shared.isActive else {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "download.library_refresh.flush_blocked",
                details: ["reason": "projectm_active", "pendingCount": String(deferredLibraryRefreshes.count)]
            )
            return
        }
        let refreshes = deferredLibraryRefreshes
        deferredLibraryRefreshes.removeAll()
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "download.library_refresh.flush_begin",
            details: ["trackCount": String(refreshes.count), "trigger": "projectm_finished"]
        )
        Task { @MainActor [weak self] in
            guard self != nil else { return }
            await Self.applyLibraryRefreshBatch(refreshes)
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "download.library_refresh.deferred_flush",
                details: ["trackCount": String(refreshes.count)]
            )
        }
    }

    private func refreshLibraryAfterDownload(
        at url: URL,
        remoteTrackID: UUID,
        parsedTrack: Track?,
        catalogTrack: Track,
        library: LibraryStore
    ) async {
        deferredLibraryRefreshes.append((
            library: library,
            url: url,
            parsedTrack: parsedTrack,
            catalogTrack: catalogTrack
        ))
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "download.library_refresh.queued",
            details: [
                "trackID": String(remoteTrackID.uuidString.prefix(8)),
                "extension": url.pathExtension.lowercased(),
                "metadataProvided": String(parsedTrack != nil),
                "pendingCount": String(deferredLibraryRefreshes.count)
            ]
        )
        if ProjectMActivityCoordinator.shared.isActive {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "download.library_refresh.deferred",
                details: ["pendingCount": String(deferredLibraryRefreshes.count)]
            )
            return
        }
        guard deferredLibraryRefreshes.count >= libraryRefreshBatchSize else { return }
        await flushPendingLibraryRefreshes()
    }

    private func flushPendingLibraryRefreshes() async {
        guard !deferredLibraryRefreshes.isEmpty else { return }
        guard !ProjectMActivityCoordinator.shared.isActive else {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "download.library_refresh.flush_blocked",
                details: ["reason": "projectm_active", "pendingCount": String(deferredLibraryRefreshes.count)]
            )
            return
        }
        let refreshes = deferredLibraryRefreshes
        deferredLibraryRefreshes.removeAll()
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "download.library_refresh.flush_begin",
            details: ["trackCount": String(refreshes.count), "trigger": "batch_end_or_threshold"]
        )
        await Self.applyLibraryRefreshBatch(refreshes)
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "download.library_refresh.batch",
            details: ["trackCount": String(refreshes.count)]
        )
    }

    func dismissCompletedDownloadNotice() {
        completedDownloadNotice = nil
        UserDefaults.standard.removeObject(forKey: Self.completedNoticeKey)
    }

    @MainActor
    private static func applyLibraryRefreshBatch(
        _ refreshes: [(library: LibraryStore, url: URL, parsedTrack: Track?, catalogTrack: Track?)]
    ) async {
        guard let firstLibrary = refreshes.first?.library else { return }
        let sameLibrary = refreshes.allSatisfy { $0.library === firstLibrary }
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "download.library_refresh.apply_begin",
            details: [
                "requestedCount": String(refreshes.count),
                "sameLibrary": String(sameLibrary),
                "beforeTrackCount": String(firstLibrary.tracks.count)
            ]
        )
        guard sameLibrary else {
            for refresh in refreshes {
                await refresh.library.refreshDownloadedTrack(
                    at: refresh.url,
                    parsedTrack: refresh.parsedTrack,
                    catalogTrack: refresh.catalogTrack
                )
            }
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "download.library_refresh.apply_end",
                details: ["afterTrackCount": String(firstLibrary.tracks.count), "mode": "per_library"]
            )
            return
        }
        await firstLibrary.refreshDownloadedTracks(
            refreshes.map {
                (url: $0.url, parsedTrack: $0.parsedTrack, catalogTrack: $0.catalogTrack)
            }
        )
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "download.library_refresh.apply_end",
            details: ["afterTrackCount": String(firstLibrary.tracks.count), "mode": "batch"]
        )
    }

    var originalURL: (RemoteTrackItem) -> URL? = { _ in nil }
    private var approved = [UUID:LocalCopies.Identity]()
    private var skips = ""
    private var planning = false
    private var commits = [Int:Task<Bool,Error>]()

    struct Plan: Sendable {
        var tracks = [RemoteTrackItem]()
        var occupied = [UUID:LocalCopies.Identity]()
        var present = 0
        var conflicts = 0
        var notice: String {
            guard present + conflicts > 0 else { return "" }
            return String(format: String(localized: "Already in library · %lld. Filename conflicts skipped · %lld."), Int64(present), Int64(conflicts))
        }
    }

    nonisolated static func plan(_ rows: [RemoteTrackItem], local: [Track], root: URL) -> Plan {
        var index = [SongKey:[Track]]()
        for t in local where t.fileURL?.isFileURL == true {
            if let k = SongKey(t) { index[k, default: []].append(t) }
        }
        var ids = Set<String>(), paths = Set<String>()
        var result = Plan()
        for t in rows {
            guard ids.insert(t.sourceID.flatMap { $0.isEmpty ? nil : $0 } ?? t.id.uuidString).inserted else { continue }
            guard t.originalFileName.flatMap(OriginalAudio.leaf) != nil else { result.conflicts += 1; continue }
            let target = destinationURL(for: t, in: root).standardizedFileURL
            let path = target.path.lowercased()
            let matches = SongKey(t).flatMap { index[$0] } ?? []
            var same: LocalCopies.Identity?
            var elsewhere = false
            for match in matches where SongKey.compatible(t.trackNumber, match.trackNumber) {
                guard let url = match.fileURL?.standardizedFileURL, let identity = LocalCopies.Identity(url) else { continue }
                if url.path.lowercased() == path && LocalCopies.Identity(target) == identity { same = identity }
                else { elsewhere = true; break }
            }
            if elsewhere { result.present += 1; continue }
            guard paths.insert(path).inserted else { result.conflicts += 1; continue }
            if FileManager.default.fileExists(atPath: target.path) {
                guard let same else { result.conflicts += 1; continue }
                result.occupied[t.id] = same
            }
            result.tracks.append(t)
        }
        return result
    }

    func requestDownload(_ selection: [RemoteTrackItem], into library: LibraryStore) {
        let remoteTracks = selection.filter { $0.streamURL.scheme != "meikyo-plex" }
        guard !planning, !isDownloading, pendingTracks.isEmpty, !remoteTracks.isEmpty else { return }
        planning = true
        let local = library.tracks, root = library.sharedMusicFolderURL
        Task {
            let plan = await Task.detached(priority: .utility) { Self.plan(remoteTracks, local: local, root: root) }.value
            planning = false
            guard !isDownloading, root == library.sharedMusicFolderURL else { return }
            approved = plan.occupied
            skips = plan.notice
            guard !plan.tracks.isEmpty else {
                lastMessage = skips
                completedDownloadNotice = skips
                return
            }
            present(plan.tracks, into: library)
        }
    }

    private func present(_ tracks: [RemoteTrackItem], into library: LibraryStore) {
        let duplicates = tracks.filter { approved[$0.id] != nil }
        ResonanceDiagnostics.shared.recordDeferred(
            "download.duplicate_detection",
            details: [
                "trackCount": String(tracks.count),
                "duplicateCount": String(duplicates.count),
                "persistentMusicFolder": String(library.usesPersistentMusicFolder)
            ]
        )
        if !duplicates.isEmpty {
            pendingTracks = duplicates
            pendingNewTracks = tracks.filter { track in
                !duplicates.contains(where: { $0.id == track.id })
            }
            pendingLibrary = library
            pendingReplacementCount = duplicates.count
            let duplicateText = duplicates.count == 1
                ? "One local file with the same name already exists."
                : "\(duplicates.count) local files with the same names already exist."
            let newText = pendingNewTracks.isEmpty
                ? ""
                : " \(pendingNewTracks.count) other download\(pendingNewTracks.count == 1 ? "" : "s") will be available either way."
            pendingReplacementDescription = (skips.isEmpty ? "" : skips + " ") + "\(duplicateText) Replace the existing file\(duplicates.count == 1 ? "" : "s")?\(newText)"
            return
        }

        startDownload(tracks, into: library, replacingExisting: false)
    }

    func confirmReplacement() {
        guard !pendingTracks.isEmpty, let library = pendingLibrary else {
            cancelPendingReplacement()
            return
        }
        let tracks = pendingTracks + pendingNewTracks
        cancelPendingReplacement()
        startDownload(tracks, into: library, replacingExisting: true)
    }

    func keepExistingAndDownloadNew() {
        guard let library = pendingLibrary else {
            cancelPendingReplacement()
            return
        }
        let tracks = pendingNewTracks
        cancelPendingReplacement()
        guard !tracks.isEmpty else {
            lastMessage = "The selected files are already on this device"
            return
        }
        startDownload(tracks, into: library, replacingExisting: false)
    }

    func cancelPendingReplacement() {
        pendingTracks = []
        pendingNewTracks = []
        pendingLibrary = nil
        pendingReplacementCount = 0
        pendingReplacementDescription = ""
    }

    func cancel() {
        guard isDownloading else { return }
        if !backgroundTaskIdentifiers.isEmpty {
            commits.values.forEach { $0.cancel() }
            backgroundSession.cancelAll()
            let cancellable = itemProgress.values.filter {
                $0.state == .queued || $0.state == .downloading
            }
            for progress in cancellable {
                individuallyCancelledTrackIDs.insert(progress.id)
                setProgress(
                    RemoteDownloadProgress(
                        id: progress.id,
                        title: progress.title,
                        completed: progress.completed,
                        total: progress.total,
                        state: .cancelled
                    )
                )
            }
            completedCount = itemProgress.count
            backgroundTaskIdentifiers.removeAll()
            clearPersistedQueue()
            finishBackgroundBatch(message: "Download cancelled")
            ResonanceDiagnostics.shared.recordDeferred("download.cancelAll")
            return
        }
        activeWorker?.cancel()
        downloadTask?.cancel()
        clearPersistedQueue()
        ResonanceDiagnostics.shared.recordDeferred("download.cancelAll")
        lastMessage = "Cancelling download…"
    }

    func cancelDownload(_ id: UUID) {
        guard isDownloading, let current = itemProgress[id] else { return }
        guard current.state == .queued || current.state == .downloading else { return }
        individuallyCancelledTrackIDs.insert(id)
        removePersistedTrack(id)
        if let taskIdentifier = backgroundTaskIdentifiers.removeValue(forKey: id) {
            commits[taskIdentifier]?.cancel()
            backgroundTrackIDsByTask[taskIdentifier] = id
            backgroundSession.cancel(taskIdentifier: taskIdentifier)
            setProgress(
                RemoteDownloadProgress(
                    id: current.id,
                    title: current.title,
                    completed: current.completed,
                    total: current.total,
                    state: .cancelled
                )
            )
            clearLiveProgress(matching: id)
            completedCount += 1
            finishBackgroundBatchIfNeeded()
            return
        }
        if activeTrackID == id {
            activeWorker?.cancel()
        } else {
            setProgress(
                RemoteDownloadProgress(
                    id: current.id,
                    title: current.title,
                    completed: current.completed,
                    total: current.total,
                    state: .cancelled
                )
            )
            completedCount += 1
        }
    }

    func requeueDownload(_ id: UUID) {
        guard isDownloading, let current = itemProgress[id], current.state == .cancelled,
              let track = activeTracksByID[id] else { return }
        individuallyCancelledTrackIDs.remove(id)
        if experimentalBackgroundDownloadsEnabled || !backgroundTaskIdentifiers.isEmpty {
            setProgress(
                RemoteDownloadProgress(
                    id: current.id,
                    title: current.title,
                    completed: 0,
                    total: 0,
                    state: .queued
                )
            )
            completedCount = max(0, completedCount - 1)
            addPersistedTrack(id)
            finishBackgroundBatchIfNeeded()
            return
        }
        requeueRequests[id] = track
        addPersistedTrack(id)
        setProgress(
            RemoteDownloadProgress(
                id: current.id,
                title: current.title,
                completed: 0,
                total: 0,
                state: .queued
            )
        )
        completedCount = max(0, completedCount - 1)
    }

    func resumePersistedDownloads(from remoteTracks: [RemoteTrackItem], into library: LibraryStore) {
        let records = backgroundSession.records()
        let savedIDs = persistedQueueIDs()
        let usesBackground = experimentalBackgroundDownloadsEnabled || !records.isEmpty
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "download.resume.request",
            details: [
                "active": String(isDownloading),
                "background": String(usesBackground),
                "savedCount": String(savedIDs.count),
                "backgroundRecordCount": String(records.count),
                "remoteTrackCount": String(remoteTracks.count)
            ]
        )
        guard !isDownloading, !planning else { return }
        guard !remoteTracks.isEmpty else {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "download.resume.deferred",
                details: ["reason": "remote_catalog_empty", "savedCount": String(savedIDs.count)]
            )
            return
        }
        if usesBackground {
            resumeBackgroundDownloads(from: remoteTracks, into: library)
            return
        }
        guard !savedIDs.isEmpty else { return }
        let byID = Dictionary(uniqueKeysWithValues: remoteTracks.map { ($0.id, $0) })
        let matchedTracks = savedIDs.compactMap { byID[$0] }
        guard !matchedTracks.isEmpty else {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "download.resume.deferred",
                details: [
                    "reason": "no_catalog_id_match",
                    "savedCount": String(savedIDs.count),
                    "remoteTrackCount": String(remoteTracks.count)
                ]
            )
            return
        }
        let plan = Self.plan(matchedTracks, local: library.tracks, root: library.sharedMusicFolderURL)
        skips = plan.notice
        approved = [:]
        let candidates = plan.tracks.filter { plan.occupied[$0.id] == nil }
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "download.resume.selection",
            details: [
                "matchedCount": String(matchedTracks.count),
                "existingDestinationCount": String(matchedTracks.count - candidates.count),
                "candidateCount": String(candidates.count),
                "background": "false"
            ]
        )
        guard !candidates.isEmpty else {
            if !skips.isEmpty { lastMessage = skips; completedDownloadNotice = skips }
            clearPersistedQueue()
            return
        }
        ResonanceDiagnostics.shared.recordDeferred(
            "download.resume",
            details: ["trackCount": String(candidates.count)]
        )
        startDownload(candidates, into: library, replacingExisting: false)
    }

    private func startDownload(
        _ tracks: [RemoteTrackItem],
        into library: LibraryStore,
        replacingExisting: Bool
    ) {
        if experimentalBackgroundDownloadsEnabled {
            startBackgroundDownload(tracks, into: library, replacingExisting: replacingExisting)
            return
        }
        downloadTask?.cancel()
        persistQueue(tracks.map(\.id))
        downloadTask = Task { [weak self] in
            await self?.performDownload(
                tracks,
                into: library,
                replacingExisting: replacingExisting
            )
        }
    }

    private func performDownload(
        _ tracks: [RemoteTrackItem],
        into library: LibraryStore,
        replacingExisting: Bool
    ) async {
        isDownloading = true
        library.beginDisplaySnapshotDeferral()
        completedCount = 0
        totalCount = tracks.count
        clearLiveProgress()
        individuallyCancelledTrackIDs = []
        requeueRequests = [:]
        activeTracksByID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        ResonanceDiagnostics.shared.recordDeferred(
            "download.batch.begin",
            details: ["trackCount": String(tracks.count), "replacingExisting": String(replacingExisting)]
        )
        lastMessage = "Preparing \(tracks.count) download\(tracks.count == 1 ? "" : "s")…"
        let initialQueue = tracks.map {
            RemoteDownloadProgress(id: $0.id, title: $0.title, completed: 0, total: 0, state: .queued)
        }
        itemProgress = Dictionary(uniqueKeysWithValues: initialQueue.map { ($0.id, $0) })
        downloadQueue = initialQueue
        defer {
            isDownloading = false
            clearLiveProgress()
            activeWorker = nil
            activeTrackID = nil
            requeueRequests = [:]
            activeTracksByID = [:]
            downloadTask = nil
            library.endDisplaySnapshotDeferral()
        }

        var pendingTracks = tracks
        while !pendingTracks.isEmpty || !requeueRequests.isEmpty {
            for (_, track) in requeueRequests where !pendingTracks.contains(where: { $0.id == track.id }) {
                pendingTracks.append(track)
            }
            requeueRequests.removeAll()
            guard !pendingTracks.isEmpty else { continue }
            let track = pendingTracks.removeFirst()
            if individuallyCancelledTrackIDs.contains(track.id) {
                if itemProgress[track.id]?.state != .cancelled {
                    setProgress(
                        RemoteDownloadProgress(
                            id: track.id,
                            title: track.title,
                            completed: 0,
                            total: 0,
                            state: .cancelled
                        )
                    )
                    completedCount += 1
                }
                continue
            }
            if Task.isCancelled {
                break
            }
            activeTrackID = track.id
            let expectedBytes = max(0, track.fileSizeBytes)
            setProgress(
                RemoteDownloadProgress(
                    id: track.id,
                    title: track.title,
                    completed: 0,
                    total: Int(min(Int64(Int.max), expectedBytes)),
                    state: .downloading
                )
            )
            publishLiveProgress(
                id: track.id,
                title: track.title,
                completed: 0,
                total: expectedBytes
            )
            let trackStart = CACurrentMediaTime()
            ResonanceDiagnostics.shared.recordDeferred(
                "download.track.begin",
                details: [
                    "index": String(completedCount + 1),
                    "totalCount": String(totalCount),
                    "transport": Self.transportClass(for: track.streamURL)
                ]
            )
            do {
                let progressStream = AsyncStream<DownloadByteProgress>.makeStream(
                    bufferingPolicy: .bufferingNewest(1)
                )
            let destinationRoot = library.sharedMusicFolderURL
            let coordinatedAccess = library.usesPersistentMusicFolder
            guard let original = originalURL(track) else { throw RemoteDownloadError.invalidURL }
            let consent = replacingExisting ? approved[track.id] : nil
            let worker = Task.detached(priority: .utility) {
                    defer { progressStream.continuation.finish() }
                    return try await Self.downloadOne(
                        track, original: original, consent: consent,
                        into: destinationRoot,
                        coordinatedAccess: coordinatedAccess
                    ) { completed, total in
                        progressStream.continuation.yield(DownloadByteProgress(completed: completed, total: total))
                    }
                }
                activeWorker = worker
                await withTaskCancellationHandler(operation: {
                    var lastProgressPublication = Date.distantPast
                    for await progress in progressStream.stream {
                        let now = Date()
                        let isFinal = progress.total > 0 && progress.completed >= progress.total
                        // Keep byte-level progress smooth in the queue without invalidating the
                        // entire streaming catalog on every network callback.
                        guard isFinal || now.timeIntervalSince(lastProgressPublication) >= 0.40 else { continue }
                        lastProgressPublication = now
                        guard !ProjectMActivityCoordinator.shared.isActive else { continue }
                        publishLiveProgress(
                            id: track.id,
                            title: track.title,
                            completed: progress.completed,
                            total: progress.total
                        )
                    }
                }, onCancel: {
                    worker.cancel()
                })
                let result = try await worker.value
                activeWorker = nil
                activeTrackID = nil
                clearLiveProgress(matching: track.id)
                completedCount += 1
                removeProgress(track.id)
                let fileTrack = await Self.parseDownloadedTrack(at: result.destination)
                let artworkData = await downloadArtwork(for: track, parsed: fileTrack, skipped: result.skipped)
                let libraryRefreshStart = CACurrentMediaTime()
                let catalogTrack = track.asDownloadedTrack(
                    at: result.destination,
                    artworkData: fileTrack?.artworkData
                )
                if fileTrack == nil {
                    ResonanceDiagnostics.shared.recordDeferredAlways(
                        "download.library_refresh.metadata_fallback",
                        details: ["track": String(track.id.uuidString.prefix(8))]
                    )
                }
                await refreshLibraryAfterDownload(
                    at: result.destination,
                    remoteTrackID: track.id,
                    parsedTrack: fileTrack,
                    catalogTrack: catalogTrack,
                    library: library
                )
                if let artworkData {
                    library.applyArtworkToApp(for: track.id, data: artworkData)
                }
                removePersistedTrack(track.id)
                ResonanceDiagnostics.shared.recordDeferredAlways(
                    "download.track.completed",
                    details: [
                        "trackID": String(track.id.uuidString.prefix(8)),
                        "completedCount": String(completedCount),
                        "totalCount": String(totalCount),
                        "bytes": String(result.bytes),
                        "metadataParsed": String(fileTrack != nil),
                        "seconds": String(format: "%.2f", CACurrentMediaTime() - trackStart),
                        "bytesPerSecond": String(format: "%.0f", Double(result.bytes) / max(0.001, CACurrentMediaTime() - trackStart)),
                        "libraryRefreshSeconds": String(format: "%.3f", CACurrentMediaTime() - libraryRefreshStart)
                    ]
                )
            } catch is CancellationError {
                activeWorker = nil
                activeTrackID = nil
                setProgress(
                    RemoteDownloadProgress(
                        id: track.id,
                        title: track.title,
                        completed: Int(min(Int64(Int.max), currentCompletedBytes)),
                        total: Int(min(Int64(Int.max), currentTotalBytes)),
                        state: .cancelled
                    )
                )
                clearLiveProgress(matching: track.id)
                completedCount += 1
                removePersistedTrack(track.id)
                if Task.isCancelled { break }
                continue
            } catch {
                activeWorker = nil
                activeTrackID = nil
                completedCount += 1
                setProgress(
                    RemoteDownloadProgress(
                        id: track.id,
                        title: track.title,
                        completed: 0,
                        total: 0,
                        state: .failed
                    )
                )
                clearLiveProgress(matching: track.id)
                lastMessage = "Download failed: \(error.localizedDescription)"
                ResonanceDiagnostics.shared.recordDeferredAlways(
                    "download.track.failed",
                    details: [
                        "completedCount": String(completedCount),
                        "totalCount": String(totalCount),
                        "seconds": String(format: "%.2f", CACurrentMediaTime() - trackStart),
                        "transport": Self.transportClass(for: track.streamURL),
                        "extension": track.fileExtension ?? track.streamURL.pathExtension.lowercased(),
                        "sourceIDPresent": String(track.sourceID?.isEmpty == false),
                        "fileSizeBytes": String(track.fileSizeBytes),
                        "errorType": String(describing: type(of: error)),
                        "error": error.localizedDescription
                    ]
                )
            }
        }

        let succeeded = completedCount - itemProgress.values.filter { $0.state == .failed || $0.state == .cancelled }.count
        await flushPendingLibraryRefreshes()
        if Task.isCancelled || itemProgress.values.contains(where: { $0.state == .cancelled }) {
            lastMessage = "Download cancelled after \(succeeded) track\(succeeded == 1 ? "" : "s")"
        } else {
            lastMessage = succeeded == tracks.count
            ? "Downloaded \(succeeded) track\(succeeded == 1 ? "" : "s") to the local library"
            : "Downloaded \(succeeded) of \(tracks.count) tracks; review failed items"
        }
        if !skips.isEmpty { lastMessage += " " + skips; skips = "" }
        completedDownloadNotice = lastMessage
        UserDefaults.standard.set(lastMessage, forKey: Self.completedNoticeKey)
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "download.batch.end",
            details: ["succeeded": String(succeeded), "totalCount": String(tracks.count), "cancelled": String(Task.isCancelled)]
        )
    }

    private var experimentalBackgroundDownloadsEnabled: Bool {
        UserDefaults.standard.bool(forKey: Self.experimentalBackgroundDownloadsKey)
    }

    private nonisolated static func transportClass(for url: URL) -> String {
        guard let host = url.host?.lowercased() else { return "unknown" }
        if host.hasPrefix("100.") || host.hasSuffix(".ts.net") { return "tailscale" }
        if host == "localhost" || host == "127.0.0.1" || host.hasPrefix("192.168.") || host.hasPrefix("10.") {
            return "lan"
        }
        return "other"
    }

    private nonisolated static func parseDownloadedTrack(at url: URL) async -> Track? {
        await Task.detached(priority: .utility) {
            await MetadataReader().track(from: url)
        }.value
    }

    private func startBackgroundDownload(
        _ tracks: [RemoteTrackItem],
        into library: LibraryStore,
        replacingExisting: Bool
    ) {
        let uniqueTracks = Self.uniqueTracks(tracks)
        prepareBackgroundBatch(uniqueTracks, into: library, replacingExisting: replacingExisting)
        lastMessage = "Starting background download…"
        enqueueNextBackgroundTrackIfNeeded()
        finishBackgroundBatchIfNeeded()
    }

    private func prepareBackgroundBatch(
        _ tracks: [RemoteTrackItem],
        into library: LibraryStore,
        replacingExisting: Bool
    ) {
        isDownloading = true
        library.beginDisplaySnapshotDeferral()
        completedCount = 0
        totalCount = tracks.count
        clearLiveProgress()
        individuallyCancelledTrackIDs = []
        requeueRequests = [:]
        activeTracksByID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        pendingLibrary = library
        backgroundTaskIdentifiers.removeAll()
        backgroundReplacingExisting = Dictionary(
            uniqueKeysWithValues: tracks.map { ($0.id, replacingExisting) }
        )
        backgroundFinalizing.removeAll()
        let initialQueue = tracks.map {
            RemoteDownloadProgress(id: $0.id, title: $0.title, completed: 0, total: 0, state: .queued)
        }
        itemProgress = Dictionary(uniqueKeysWithValues: initialQueue.map { ($0.id, $0) })
        downloadQueue = initialQueue
        ResonanceDiagnostics.shared.recordDeferred(
            "download.batch.begin",
            details: [
                "trackCount": String(tracks.count),
                "replacingExisting": String(replacingExisting),
                "background": "true"
            ]
        )
    }

    private func enqueueBackgroundTrack(_ track: RemoteTrackItem, replacingExisting: Bool) {
        guard let url = originalURL(track), let taskIdentifier = backgroundSession.enqueue(
            trackID: track.id,
            url: url, size: track.fileSizeBytes, consent: replacingExisting ? approved[track.id] : nil,
            replacingExisting: replacingExisting
        ) else {
            completedCount += 1
            setProgress(
                RemoteDownloadProgress(
                    id: track.id,
                    title: track.title,
                    completed: 0,
                    total: 0,
                    state: .failed
                )
            )
            removePersistedTrack(track.id)
            lastMessage = "A background download URL was invalid"
            return
        }
        backgroundTaskIdentifiers[track.id] = taskIdentifier
        backgroundTrackIDsByTask[taskIdentifier] = track.id
        backgroundReplacingExisting[track.id] = replacingExisting
        let expectedBytes = max(0, track.fileSizeBytes)
        setProgress(
            RemoteDownloadProgress(
                id: track.id,
                title: track.title,
                completed: 0,
                total: Int(min(Int64(Int.max), expectedBytes)),
                state: .downloading
            )
        )
        publishLiveProgress(
            id: track.id,
            title: track.title,
            completed: 0,
            total: expectedBytes
        )
    }

    /// Background URLSession can otherwise start every submitted download at once. Keep
    /// exactly one task (or one finalization) active and advance only after it completes.
    private func enqueueNextBackgroundTrackIfNeeded() {
        guard isDownloading,
              backgroundTaskIdentifiers.isEmpty,
              backgroundFinalizing.isEmpty else { return }

        while let next = downloadQueue.first(where: { $0.state == .queued }),
              let track = activeTracksByID[next.id] {
            let replacingExisting = backgroundReplacingExisting[track.id] ?? false
            enqueueBackgroundTrack(track, replacingExisting: replacingExisting)
            if backgroundTaskIdentifiers[track.id] != nil { return }
        }

        if completedCount >= totalCount {
            finishBackgroundBatchIfNeeded()
        }
    }

    private func resumeBackgroundDownloads(from remoteTracks: [RemoteTrackItem], into library: LibraryStore) {
        let savedIDs = persistedQueueIDs()
        let records = backgroundSession.records()
        var orderedIDs: [UUID] = []
        var seenIDs = Set<UUID>()
        for id in savedIDs + records.map(\.trackID) where seenIDs.insert(id).inserted {
            orderedIDs.append(id)
        }
        guard !orderedIDs.isEmpty else {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "download.resume.deferred",
                details: ["reason": "no_saved_ids_or_records", "savedCount": String(savedIDs.count), "backgroundRecordCount": String(records.count)]
            )
            return
        }
        let byID = remoteTracks.reduce(into: [UUID: RemoteTrackItem]()) { result, track in
            result[track.id] = track
        }
        let matchedTracks = orderedIDs.compactMap { byID[$0] }
        guard !matchedTracks.isEmpty else {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "download.resume.deferred",
                details: [
                    "reason": "no_catalog_id_match",
                    "savedCount": String(savedIDs.count),
                    "backgroundRecordCount": String(records.count),
                    "remoteTrackCount": String(remoteTracks.count)
                ]
            )
            return
        }
        let recordIDs = Set(records.map(\.trackID))
        let plan = Self.plan(matchedTracks, local: library.tracks, root: library.sharedMusicFolderURL)
        skips = plan.notice
        approved = [:]
        let candidates = plan.tracks.filter { plan.occupied[$0.id] == nil || recordIDs.contains($0.id) }
        let allowed = Set(candidates.map(\.id))
        for record in records where !allowed.contains(record.trackID) && byID[record.trackID] != nil {
            backgroundSession.cancel(taskIdentifier: record.taskIdentifier)
            backgroundSession.acknowledge(taskIdentifier: record.taskIdentifier)
            if let file = record.inboxFileName { backgroundSession.removeInboxFile(named: file) }
        }
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "download.resume.selection",
            details: [
                "matchedCount": String(matchedTracks.count),
                "candidateCount": String(candidates.count),
                "backgroundRecordCount": String(records.count),
                "recordMatchedCount": String(matchedTracks.filter { recordIDs.contains($0.id) }.count),
                "background": "true"
            ]
        )
        guard !candidates.isEmpty else {
            if !skips.isEmpty { lastMessage = skips; completedDownloadNotice = skips }
            clearPersistedQueue()
            return
        }
        persistQueue(candidates.map(\.id))
        ResonanceDiagnostics.shared.recordDeferred(
            "download.resume",
            details: ["trackCount": String(candidates.count), "background": "true"]
        )
        prepareBackgroundBatch(candidates, into: library, replacingExisting: false)
        backgroundSession.activeTaskSnapshots { [weak self] snapshots in
            let activeIDs = Set(snapshots.map(\.taskIdentifier))
            Task { @MainActor [weak self] in
                self?.continueBackgroundResume(
                    candidates: candidates,
                    records: records,
                    activeTaskIdentifiers: activeIDs
                )
            }
        }
    }

    private func continueBackgroundResume(
        candidates: [RemoteTrackItem],
        records: [RemoteBackgroundDownloadRecord],
        activeTaskIdentifiers: Set<Int>
    ) {
        let tracksByID = candidates.reduce(into: [UUID: RemoteTrackItem]()) { result, track in
            result[track.id] = track
        }
        var recordsByTrackID: [UUID: RemoteBackgroundDownloadRecord] = [:]
        for record in records where tracksByID[record.trackID] != nil {
            recordsByTrackID[record.trackID] = record
        }

        // Older builds may have persisted several URLSession tasks for this batch.
        // Retain the first recoverable task and discard the rest so resume also becomes
        // single-file, rather than merely making newly started batches single-file.
        var retainedRecord: (track: RemoteTrackItem, record: RemoteBackgroundDownloadRecord)?
        for track in candidates {
            guard let record = recordsByTrackID[track.id] else { continue }
            if retainedRecord == nil && record.originalSize != nil {
                retainedRecord = (track, record)
            } else {
                backgroundSession.cancel(taskIdentifier: record.taskIdentifier)
                backgroundSession.acknowledge(taskIdentifier: record.taskIdentifier)
                if let inboxFileName = record.inboxFileName {
                    backgroundSession.removeInboxFile(named: inboxFileName)
                }
            }
        }

        if let retainedRecord {
            let track = retainedRecord.track
            let record = retainedRecord.record
            approved[track.id] = record.consent
            backgroundReplacingExisting[track.id] = record.replacingExisting
            backgroundTrackIDsByTask[record.taskIdentifier] = track.id
            backgroundTaskIdentifiers[track.id] = record.taskIdentifier
            if let inboxFileName = record.inboxFileName {
                beginFinalizingBackgroundTrack(
                    track,
                    taskIdentifier: record.taskIdentifier,
                    inboxURL: backgroundSession.urlForInboxFile(named: inboxFileName),
                    preferredFileName: record.suggestedFileName
                )
            } else if activeTaskIdentifiers.contains(record.taskIdentifier) {
                let expectedBytes = max(0, track.fileSizeBytes)
                setProgress(
                    RemoteDownloadProgress(
                        id: track.id,
                        title: track.title,
                        completed: 0,
                        total: Int(min(Int64(Int.max), expectedBytes)),
                        state: .downloading
                    )
                )
                publishLiveProgress(
                    id: track.id,
                    title: track.title,
                    completed: 0,
                    total: expectedBytes
                )
            } else {
                backgroundSession.acknowledge(taskIdentifier: record.taskIdentifier)
                backgroundTrackIDsByTask.removeValue(forKey: record.taskIdentifier)
                backgroundTaskIdentifiers.removeValue(forKey: track.id)
                enqueueNextBackgroundTrackIfNeeded()
            }
        } else {
            enqueueNextBackgroundTrackIfNeeded()
        }
        lastMessage = "Downloading in the background…"
        finishBackgroundBatchIfNeeded()
    }

    private func handleBackgroundProgress(_ event: RemoteBackgroundNotification) {
        guard !ProjectMActivityCoordinator.shared.isActive else { return }
        guard let track = activeTracksByID[event.trackID] else { return }
        guard backgroundTaskIdentifiers[event.trackID] == event.taskIdentifier else { return }
        publishLiveProgress(
            id: event.trackID,
            title: track.title,
            completed: event.completed,
            total: event.total
        )
    }

    private func handleBackgroundFinished(_ event: RemoteBackgroundNotification) {
        guard let fileName = event.inboxFileName,
              let track = activeTracksByID[event.trackID] else { return }
        guard backgroundTaskIdentifiers[event.trackID] == event.taskIdentifier else {
            backgroundSession.acknowledge(taskIdentifier: event.taskIdentifier)
            backgroundSession.removeInboxFile(named: fileName)
            backgroundTrackIDsByTask.removeValue(forKey: event.taskIdentifier)
            return
        }
        beginFinalizingBackgroundTrack(
            track,
            taskIdentifier: event.taskIdentifier,
            inboxURL: backgroundSession.urlForInboxFile(named: fileName),
            preferredFileName: event.suggestedFileName
        )
    }

    private func beginFinalizingBackgroundTrack(
        _ track: RemoteTrackItem,
        taskIdentifier: Int,
        inboxURL: URL,
        preferredFileName: String?
    ) {
        guard !backgroundFinalizing.contains(track.id) else { return }
        backgroundFinalizing.insert(track.id)
        Task { @MainActor [weak self] in
            await self?.finalizeBackgroundTrack(
                track,
                taskIdentifier: taskIdentifier,
                inboxURL: inboxURL,
                preferredFileName: preferredFileName
            )
        }
    }

    private func finalizeBackgroundTrack(
        _ track: RemoteTrackItem,
        taskIdentifier: Int,
        inboxURL: URL,
        preferredFileName: String?
    ) async {
        guard let library = pendingLibrary else { return }
        let replacingExisting = backgroundReplacingExisting[track.id] ?? false
        let destination = Self.destinationURL(for: track, in: library.sharedMusicFolderURL)
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: inboxURL.path)
            let byteCount = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            guard byteCount > 0, track.fileSizeBytes <= 0 || track.fileSizeBytes == byteCount, backgroundTaskIdentifiers[track.id] == taskIdentifier else { throw RemoteDownloadError.emptyResponse }
            let consent = replacingExisting ? approved[track.id] : nil
            let coordinated = library.usesPersistentMusicFolder
            let worker = Task.detached(priority: .utility) {
                try Self.moveDownloadedFile(from: inboxURL, to: destination, consent: consent, coordinatedAccess: coordinated)
            }
            commits[taskIdentifier] = worker
            defer { commits[taskIdentifier] = nil }
            let skipped = try await worker.value
            if skipped {
                try? FileManager.default.removeItem(at: inboxURL)
            }
            backgroundSession.acknowledge(taskIdentifier: taskIdentifier)
            backgroundSession.removeInboxFile(named: inboxURL.lastPathComponent)
            let fileTrack = await Self.parseDownloadedTrack(at: destination)
            let artworkData = await downloadArtwork(for: track, parsed: fileTrack, skipped: skipped)

            let catalogTrack = track.asDownloadedTrack(
                at: destination,
                artworkData: fileTrack?.artworkData
            )
            if fileTrack == nil {
                ResonanceDiagnostics.shared.recordDeferredAlways(
                    "download.library_refresh.metadata_fallback",
                    details: ["track": String(track.id.uuidString.prefix(8))]
                )
            }
            await refreshLibraryAfterDownload(
                at: destination,
                remoteTrackID: track.id,
                parsedTrack: fileTrack,
                catalogTrack: catalogTrack,
                library: library
            )
            if let artworkData {
                library.applyArtworkToApp(for: track.id, data: artworkData)
            }
            removePersistedTrack(track.id)
            completedCount += 1
            removeProgress(track.id)
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "download.track.completed",
                details: [
                    "trackID": String(track.id.uuidString.prefix(8)),
                    "completedCount": String(completedCount),
                    "totalCount": String(totalCount),
                    "background": "true",
                    "metadataParsed": String(fileTrack != nil),
                    "skipped": String(skipped)
                ]
            )
        } catch {
            backgroundSession.acknowledge(taskIdentifier: taskIdentifier)
            backgroundSession.removeInboxFile(named: inboxURL.lastPathComponent)
            guard backgroundTaskIdentifiers[track.id] == taskIdentifier else { backgroundFinalizing.remove(track.id); return }
            markBackgroundFailure(track.id)
        }
        clearLiveProgress(matching: track.id)
        backgroundFinalizing.remove(track.id)
        backgroundTaskIdentifiers.removeValue(forKey: track.id)
        backgroundTrackIDsByTask.removeValue(forKey: taskIdentifier)
        finishBackgroundBatchIfNeeded()
    }

    private func handleBackgroundFailure(_ event: RemoteBackgroundNotification) {
        guard let currentTask = backgroundTaskIdentifiers[event.trackID], currentTask == event.taskIdentifier else {
            backgroundSession.acknowledge(taskIdentifier: event.taskIdentifier)
            backgroundTrackIDsByTask.removeValue(forKey: event.taskIdentifier)
            return
        }
        backgroundSession.acknowledge(taskIdentifier: event.taskIdentifier)
        backgroundTrackIDsByTask.removeValue(forKey: event.taskIdentifier)
        backgroundTaskIdentifiers.removeValue(forKey: event.trackID)
        if individuallyCancelledTrackIDs.contains(event.trackID) {
            clearLiveProgress(matching: event.trackID)
            finishBackgroundBatchIfNeeded()
            return
        }
        markBackgroundFailure(event.trackID)
        finishBackgroundBatchIfNeeded()
    }

    private func markBackgroundFailure(_ id: UUID) {
        guard let current = itemProgress[id], current.state != .failed,
              current.state != .cancelled else { return }
        completedCount += 1
        setProgress(
            RemoteDownloadProgress(
                id: current.id,
                title: current.title,
                completed: current.completed,
                total: current.total,
                state: .failed
            )
        )
        clearLiveProgress(matching: id)
        lastMessage = "A background download failed; it can be resumed later"
    }

    private func finishBackgroundBatchIfNeeded() {
        guard isDownloading else { return }
        if completedCount < totalCount {
            enqueueNextBackgroundTrackIfNeeded()
            return
        }
        let failed = itemProgress.values.filter { $0.state == .failed }.count
        let cancelled = itemProgress.values.filter { $0.state == .cancelled }.count
        let succeeded = max(0, totalCount - failed - cancelled)
        let message: String
        if cancelled > 0 && failed == 0 {
            message = "Download cancelled after \(succeeded) track\(succeeded == 1 ? "" : "s")"
        } else if failed == 0 {
            message = "Downloaded \(succeeded) track\(succeeded == 1 ? "" : "s") to the local library"
        } else {
            message = "Downloaded \(succeeded) of \(totalCount) tracks; review failed items"
        }
        finishBackgroundBatch(message: message)
    }

    private func finishBackgroundBatch(message: String) {
        guard isDownloading else { return }
        isDownloading = false
        clearLiveProgress()
        activeTrackID = nil
        activeWorker = nil
        downloadTask = nil
        requeueRequests = [:]
        activeTracksByID = [:]
        let libraryToRefresh = pendingLibrary
        pendingLibrary?.endDisplaySnapshotDeferral()
        pendingLibrary = nil
        backgroundTaskIdentifiers.removeAll()
        backgroundReplacingExisting.removeAll()
        backgroundFinalizing.removeAll()
        lastMessage = skips.isEmpty ? message : message + " " + skips
        skips = ""
        completedDownloadNotice = lastMessage
        UserDefaults.standard.set(lastMessage, forKey: Self.completedNoticeKey)
        ResonanceDiagnostics.shared.recordDeferredAlways(
            "download.batch.end",
            details: ["succeeded": String(max(0, totalCount - itemProgress.values.filter { $0.state == .failed || $0.state == .cancelled }.count)), "totalCount": String(totalCount), "background": "true"]
        )
        // Background downloads are indexed as a batch, just like foreground
        // downloads. Without this flush, completed files can remain absent
        // from the live and cached local library until the next full scan.
        guard libraryToRefresh != nil else {
            ResonanceDiagnostics.shared.recordDeferredAlways(
                "download.library_refresh.missing_library",
                details: ["pendingRefreshCount": String(deferredLibraryRefreshes.count)]
            )
            return
        }
        Task { @MainActor [weak self] in
            await self?.flushPendingLibraryRefreshes()
        }
    }

    private func persistedQueueIDs() -> [UUID] {
        var seen = Set<UUID>()
        return (UserDefaults.standard.array(forKey: Self.persistedQueueIDsKey) as? [String] ?? [])
            .compactMap(UUID.init(uuidString:))
            .filter { seen.insert($0).inserted }
    }

    private static func uniqueTracks(_ tracks: [RemoteTrackItem]) -> [RemoteTrackItem] {
        var seen = Set<UUID>()
        return tracks.filter { seen.insert($0.id).inserted }
    }

    private func persistQueue(_ ids: [UUID]) {
        var seen = Set<UUID>()
        let uniqueIDs = ids.filter { seen.insert($0).inserted }
        UserDefaults.standard.set(uniqueIDs.map(\.uuidString), forKey: Self.persistedQueueIDsKey)
    }

    private func addPersistedTrack(_ id: UUID) {
        var ids = persistedQueueIDs()
        if !ids.contains(id) { ids.append(id) }
        persistQueue(ids)
    }

    private func removePersistedTrack(_ id: UUID) {
        persistQueue(persistedQueueIDs().filter { $0 != id })
    }

    private func clearPersistedQueue() {
        UserDefaults.standard.removeObject(forKey: Self.persistedQueueIDsKey)
    }

    private struct DownloadByteProgress: Sendable {
        let completed: Int64
        let total: Int64
    }

    private func publishLiveProgress(
        id: UUID,
        title: String,
        completed: Int64,
        total: Int64,
        state: RemoteDownloadProgress.State = .downloading
    ) {
        let boundedCompleted = max(0, completed)
        let boundedTotal = max(0, total)
        currentTitle = title
        currentCompletedBytes = boundedCompleted
        currentTotalBytes = boundedTotal
        liveProgress.update(
            RemoteDownloadProgress(
                id: id,
                title: title,
                completed: Int(min(Int64(Int.max), boundedCompleted)),
                total: Int(min(Int64(Int.max), boundedTotal)),
                state: state
            )
        )
    }

    private func clearLiveProgress(matching id: UUID? = nil) {
        if let id, liveProgress.snapshot?.id != id { return }
        currentTitle = ""
        currentCompletedBytes = 0
        currentTotalBytes = 0
        liveProgress.update(nil)
    }

    private func setProgress(_ progress: RemoteDownloadProgress) {
        itemProgress[progress.id] = progress
        if let index = downloadQueue.firstIndex(where: { $0.id == progress.id }) {
            let previousState = downloadQueue[index].state
            downloadQueue[index] = progress
            if previousState != progress.state { prioritizeDownloadQueue() }
        } else {
            downloadQueue.append(progress)
            prioritizeDownloadQueue()
        }
    }

    private func removeProgress(_ id: UUID) {
        itemProgress.removeValue(forKey: id)
        downloadQueue.removeAll { $0.id == id }
    }

    private func prioritizeDownloadQueue() {
        downloadQueue.sort { lhs, rhs in
            let lhsActive = lhs.state == .downloading
            let rhsActive = rhs.state == .downloading
            if lhsActive != rhsActive { return lhsActive }
            let lhsQueued = lhs.state == .queued
            let rhsQueued = rhs.state == .queued
            if lhsQueued != rhsQueued { return lhsQueued }
            return false
        }
    }

    private nonisolated static func downloadOne(
        _ track: RemoteTrackItem, original: URL, consent: LocalCopies.Identity?,
        into root: URL,
        coordinatedAccess: Bool,
        progress: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws -> DownloadResult {
        guard let scheme = original.scheme?.lowercased(), scheme == "https" else {
            if original.scheme?.lowercased() == "http" {
                throw RemoteDownloadError.insecureURL
            }
            throw RemoteDownloadError.invalidURL
        }

        let directory = Self.destinationURL(for: track, in: root)
            .deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let temporaryURL = directory.appendingPathComponent(".resonance-\(UUID().uuidString).part")
        defer { try? FileManager.default.removeItem(at: temporaryURL) }
        let transfer = ForegroundDownloadSession(destination: temporaryURL, progress: progress)
        let (downloadedURL, response) = try await transfer.download(from: original)

        do {
            guard let http = response as? HTTPURLResponse else {
                throw RemoteDownloadError.invalidResponse
            }
            guard http.statusCode == 200 else {
                throw RemoteDownloadError.httpStatus(http.statusCode)
            }

            let destination = Self.destinationURL(for: track, in: root)
            let expectedBytes = max(0, max(response.expectedContentLength, track.fileSizeBytes))
            let completedBytes = (try FileManager.default.attributesOfItem(atPath: downloadedURL.path)[.size] as? NSNumber)?.int64Value ?? 0
            guard OriginalAudio.valid(http, bytes: completedBytes, catalog: track.fileSizeBytes) else { throw RemoteDownloadError.emptyResponse }
            progress(completedBytes, expectedBytes)

            let skipped = try Self.moveDownloadedFile(
                from: downloadedURL,
                to: destination,
                consent: consent,
                coordinatedAccess: coordinatedAccess
            )
            if skipped {
                try? FileManager.default.removeItem(at: downloadedURL)
            }
            return DownloadResult(bytes: completedBytes, skipped: skipped, destination: destination)
        } catch {
            try? FileManager.default.removeItem(at: downloadedURL)
            throw error
        }
    }

    private nonisolated static func destinationURL(
        for track: RemoteTrackItem,
        in root: URL
    ) -> URL {
        let artistFolder = Self.safeComponent(track.albumArtist.isEmpty ? track.artist : track.albumArtist)
        let albumFolder = Self.safeComponent(track.album.isEmpty ? "Unknown Album" : track.album)
        let fileName = track.originalFileName.flatMap(OriginalAudio.leaf) ?? ".invalid"
        return root
            .appendingPathComponent(artistFolder, isDirectory: true)
            .appendingPathComponent(albumFolder, isDirectory: true)
            .appendingPathComponent(fileName)
    }

    private nonisolated static func moveDownloadedFile(
        from sourceURL: URL,
        to destinationURL: URL,
        consent: LocalCopies.Identity?,
        coordinatedAccess: Bool
    ) throws -> Bool {
        guard OriginalAudio.leaf(destinationURL.lastPathComponent) != nil else { throw RemoteDownloadError.invalidURL }
        if coordinatedAccess {
            try ExternalFileCoordinator.write(at: destinationURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()) { root in
                let album = destinationURL.deletingLastPathComponent()
                let target = root.appendingPathComponent(album.deletingLastPathComponent().lastPathComponent)
                    .appendingPathComponent(album.lastPathComponent).appendingPathComponent(destinationURL.lastPathComponent)
                try OriginalAudio.commit(sourceURL, target, consent: consent)
            }
        } else { try OriginalAudio.commit(sourceURL, destinationURL, consent: consent) }
        return false
    }

    private nonisolated static func safeComponent(_ value: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r")
        let cleaned = value.unicodeScalars.map { forbidden.contains($0) ? "_" : String($0) }.joined()
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "." || trimmed == ".." ? "Unknown" : String(trimmed.prefix(180))
    }


}


// Separate session and staging from the manual download queue. Only the current
// reconciliation may publish a file. A relaunched process discards orphan tasks.
final class OfflineTransfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = OfflineTransfer()
    static let identifier = "com.briangarcia.meikyo.offline.audio"
    private struct Request {
        let file: URL
        let limit: Int64
        let expected: Int64
        let continuation: CheckedContinuation<Void,Error>
    }
    private let lock = NSLock()
    private var pending = [Int:Request]()
    private struct Completion: @unchecked Sendable { let run: () -> Void }
    private var completion: Completion?
    private var session: URLSession!

    private override init() {
        super.init()
        let config = URLSessionConfiguration.background(withIdentifier:Self.identifier)
        config.isDiscretionary = false
        config.timeoutIntervalForResource = 3600
        config.httpMaximumConnectionsPerHost = 1
        session = URLSession(configuration:config,delegate:self,delegateQueue:nil)
        session.getAllTasks { tasks in
            for task in tasks where self.lock.withLock({ self.pending[task.taskIdentifier] == nil }) {
                task.cancel()
            }
        }
    }

    func reconnect(_ handler:@escaping () -> Void) { lock.withLock { completion = Completion(run:handler) } }
    func urlSessionDidFinishEvents(forBackgroundURLSession session:URLSession) {
        let callback = lock.withLock { defer { completion = nil }; return completion }
        DispatchQueue.main.async { callback?.run() }
    }

    func get(_ url:URL,to file:URL,expected:Int64,limit:Int64,wifi:Bool) async throws {
        guard url.scheme?.lowercased() == "https" else { throw OfflineFailure.unsafe }
        var request = URLRequest(url:url)
        request.allowsCellularAccess = !wifi
        request.setValue("identity",forHTTPHeaderField:"Accept-Encoding")
        let task = session.downloadTask(with:request)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation:CheckedContinuation<Void,Error>) in
                lock.withLock {
                    pending[task.taskIdentifier] = Request(file:file,limit:limit,expected:expected,continuation:continuation)
                }
                if Task.isCancelled { task.cancel(); finish(task,CancellationError()) }
                else { task.resume() }
            }
        } onCancel: { task.cancel() }
    }

    private func finish(_ task:URLSessionTask,_ error:Error?) {
        let request = lock.withLock { pending.removeValue(forKey:task.taskIdentifier) }
        if let error { request?.continuation.resume(throwing:error) }
        else { request?.continuation.resume() }
    }

    func urlSession(_ session:URLSession, downloadTask task:URLSessionDownloadTask,
                    didWriteData bytes:Int64,totalBytesWritten written:Int64,totalBytesExpectedToWrite total:Int64) {
        guard let r = lock.withLock({ pending[task.taskIdentifier] }) else { task.cancel(); return }
        do {
            try OfflineBudget.check(written:written,total:total,expected:r.expected,limit:r.limit)
        } catch {
            task.cancel()
            finish(task,error)
        }
    }

    func urlSession(_ session:URLSession,downloadTask task:URLSessionDownloadTask,didFinishDownloadingTo location:URL) {
        guard let r = lock.withLock({ pending[task.taskIdentifier] }) else { return }
        do {
            guard let http = task.response as? HTTPURLResponse, let stamp = LocalCopies.Identity(location),
                  OriginalAudio.valid(http,bytes:stamp.bytes,catalog:r.expected) else { throw OfflineFailure.incomplete }
            if let length = http.value(forHTTPHeaderField:"Content-Length"), Int64(length) != stamp.bytes {
                throw OfflineFailure.incomplete
            }
            guard stamp.bytes <= r.limit else { throw OfflineFailure.full }
            let handle = try FileHandle(forReadingFrom:location)
            defer { try? handle.close() }
            let prefix = try handle.read(upToCount:512) ?? Data()
            let text = String(decoding:prefix,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
            guard !["<","{","["].contains(String(text.prefix(1))),
                  prefix.contains(where:{ $0 < 9 || ($0 > 13 && $0 < 32) }) || String(data:prefix,encoding:.utf8) == nil
            else { throw OfflineFailure.incomplete }
            try FileManager.default.moveItem(at:location,to:r.file)
            finish(task,nil)
        } catch { finish(task,error) }
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?) {
        if let error { finish(task,error) }
    }
}
