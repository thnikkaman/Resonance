import Foundation
import Combine
import Network
import UIKit
import BackgroundTasks

enum OfflinePin: Codable, Hashable, Sendable {
    case favorites, playlist(UUID), server(String), smart(UUID), mix(PersonalizedMix)
    case artist(String, Bool), album(String)
}

struct OfflineChoices: Codable, Equatable, Sendable {
    var enabled = false
    var wifi = true
    var charging = false
    var limit = 5
    var prune = true
    var pins: [OfflinePin:String] = [:]
    var last: Date?
    var pending = false
    func allows(connected:Bool, onWifi:Bool, powered:Bool) -> Bool {
        enabled && connected && (!wifi || onWifi) && (!charging || powered)
    }
    var budget: Int64 { Int64(limit) * 1_000_000_000 }
}

enum OfflineFailure: Error { case incomplete, full, waiting, unsafe }
enum OfflineBudget {
    static func check(written:Int64, total:Int64, expected:Int64, limit:Int64) throws {
        guard written <= limit, total <= limit else { throw OfflineFailure.full }
        if expected > 0 && (written > expected || (total > 0 && total != expected)) {
            throw OfflineFailure.incomplete
        }
    }
}
enum OfflineStatus {
    case waiting, running, done, failed, full
    var text: String {
        switch self {
        case .waiting: String(localized:"Waiting for network or power")
        case .running: String(localized:"Syncing…")
        case .done: String(localized:"Up to date")
        case .failed: String(localized:"Sync failed. Check the server and selected collections.")
        case .full: String(localized:"Storage limit or free space reached")
        }
    }
}

struct OfflineRecord: Codable, Sendable {
    var track: Track
    let source: String?
    let borrowed: UUID?
    let folder: UUID?
    let leaf: String?
    let bytes: Int64
    let inode: UInt64?

    init(_ item: RemoteTrackItem, scope: String, borrowed: UUID? = nil,
         folder: UUID? = nil, leaf: String? = nil, identity: LocalCopies.Identity? = nil) {
        var t = item.asTrack(artworkData:nil)
        // Persist no signed stream or artwork URLs. Resolve at playback time.
        t.fileURL = URL(string:"meikyo-offline://" + scope + "/" + item.id.uuidString)
        track = t
        source = item.sourceID.flatMap { $0.contains("?") || $0.contains("://") ? nil : $0 }
        self.borrowed = borrowed
        self.folder = folder
        self.leaf = leaf
        bytes = identity?.bytes ?? 0
        inode = identity?.inode
    }
}

struct OfflineCatalog: Sendable {
    var records = [UUID:OfflineRecord]()
    var urls = [UUID:URL]()
    var used: Int64 { urls.keys.reduce(0) { $0 + (records[$1]?.bytes ?? 0) } }
    var songs: [Track] {
        records.values.compactMap { record -> Track? in
            guard urls[record.track.id] != nil else { return nil }
            var t = record.track
            t.replayGainSourceID = record.source
            return t
        }.sorted {
            ($0.artist,$0.album,$0.discNumber,$0.trackNumber,$0.title) <
            ($1.artist,$1.album,$1.discNumber,$1.trackNumber,$1.title)
        }
    }
}

struct OfflineFiles: Sendable {
    let base: URL
    let scope: String
    static let reserve: Int64 = 64 * 1024 * 1024
    var root: URL { base.appendingPathComponent("AutomaticAudio").appendingPathComponent(scope) }
    private var index: URL { root.appendingPathComponent("index.json") }
    private var fm: FileManager { .default }

    func ensureRoot() throws {
        guard scope.count == 64, scope.allSatisfy(\.isHexDigit) else { throw OfflineFailure.unsafe }
        try fm.createDirectory(at:base,withIntermediateDirectories:true)
        for var dir in [root.deletingLastPathComponent(),root] {
            if !fm.fileExists(atPath:dir.path) {
                try fm.createDirectory(at:dir,withIntermediateDirectories:false)
            }
            guard try fm.attributesOfItem(atPath:dir.path)[.type] as? FileAttributeType == .typeDirectory,
                  dir.resolvingSymlinksInPath().deletingLastPathComponent().path == dir.deletingLastPathComponent().resolvingSymlinksInPath().path
            else { throw OfflineFailure.unsafe }
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try dir.setResourceValues(values)
        }
    }

    func available() throws -> Int64 {
        guard let bytes = try fm.attributesOfFileSystem(forPath:root.path)[.systemFreeSize] as? NSNumber else { throw OfflineFailure.full }
        return bytes.int64Value - Self.reserve
    }

    func ownedURL(_ record:OfflineRecord, complete:Bool) -> URL? {
        guard record.borrowed == nil, let folder = record.folder, let name = record.leaf,
              OriginalAudio.leaf(name) != nil, let inode = record.inode else { return nil }
        let dir = root.appendingPathComponent(folder.uuidString)
        let url = dir.appendingPathComponent(name)
        guard url.resolvingSymlinksInPath().path == base.resolvingSymlinksInPath()
            .appendingPathComponent("AutomaticAudio").appendingPathComponent(scope)
            .appendingPathComponent(folder.uuidString).appendingPathComponent(name).path,
              let attributes = try? fm.attributesOfItem(atPath:url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              (attributes[.systemFileNumber] as? NSNumber)?.uint64Value == inode,
              !complete || (record.bytes > 0 && LocalCopies.Identity(url)?.bytes == record.bytes)
        else { return nil }
        return url
    }

    func load(local:[Track]) throws -> OfflineCatalog {
        guard fm.fileExists(atPath:index.path) else { return OfflineCatalog() }
        try ensureRoot()
        let records = try JSONDecoder().decode([UUID:OfflineRecord].self,from:Data(contentsOf:index))
        var result = OfflineCatalog(records:records)
        var paths = [UUID:URL]()
        if records.values.contains(where: { $0.borrowed != nil }) {
            for t in local where t.fileURL?.isFileURL == true { paths[t.id] = t.fileURL }
        }
        for (id,r) in records {
            try Task.checkCancellation()
            guard id == r.track.id, r.track.fileURL?.host == scope else { throw OfflineFailure.unsafe }
            if let borrowed = r.borrowed, let url = paths[borrowed], LocalCopies.Identity(url) != nil {
                result.urls[id] = url
            } else { result.urls[id] = ownedURL(r,complete:true) }
        }
        return result
    }

    private func save(_ catalog:OfflineCatalog) throws {
        try Task.checkCancellation()
        try JSONEncoder().encode(catalog.records).write(to:index,options:.atomic)
    }

    private func retire(_ record:OfflineRecord) {
        guard let url = ownedURL(record,complete:false) else { return }
        // Never recursively delete a directory, even inside the managed root.
        if unlink(url.path) == 0 { _ = rmdir(url.deletingLastPathComponent().path) }
    }

    typealias Transfer = @Sendable (RemoteTrackItem,URL,Int64) async throws -> Void

    func reconcile(_ requested:[RemoteTrackItem], local:[Track], options:OfflineChoices,
                   transfer:Transfer) async throws -> OfflineCatalog {
        try Task.checkCancellation()
        try ensureRoot()
        var catalog = try load(local:local)
        var used = catalog.used
        let desired = Set(requested.map(\.id))
        let copies = OfflineLocalIndex(local)
        var visited = Set<UUID>()
        for item in requested where visited.insert(item.id).inserted {
            try Task.checkCancellation()
            let old = catalog.records[item.id]
            if let old, catalog.urls[item.id] != nil,
               old.borrowed != nil || item.fileSizeBytes <= 0 || old.bytes == item.fileSizeBytes { continue }
            let previous = catalog.urls[item.id] == nil ? 0 : (old?.bytes ?? 0)
            if let t = copies.match(item), let url = t.fileURL {
                catalog.records[item.id] = OfflineRecord(item,scope:scope,borrowed:t.id)
                catalog.urls[item.id] = url
                try save(catalog)
            } else {
                guard let name = item.originalFileName.flatMap(OriginalAudio.leaf) else { throw OfflineFailure.incomplete }
                let remaining = min(options.budget - used + previous,try available())
                guard remaining > 0, item.fileSizeBytes <= remaining else { throw OfflineFailure.full }
                let folder = UUID()
                let dir = root.appendingPathComponent(folder.uuidString)
                try fm.createDirectory(at:dir,withIntermediateDirectories:false)
                let staging = dir.appendingPathComponent(".partial")
                let output = dir.appendingPathComponent(name)
                var published = false, moved = false
                let canonical = dir.resolvingSymlinksInPath()
                defer {
                    if !published && dir.resolvingSymlinksInPath() == canonical {
                        _ = unlink(staging.path)
                        if moved { _ = unlink(output.path) }
                        _ = rmdir(dir.path)
                    }
                }
                try await transfer(item,staging,remaining)
                try Task.checkCancellation()
                guard let stamp = LocalCopies.Identity(staging),
                      item.fileSizeBytes <= 0 || stamp.bytes == item.fileSizeBytes else { throw OfflineFailure.incomplete }
                guard stamp.bytes <= remaining, try available() >= 0 else { throw OfflineFailure.full }
                guard dir.resolvingSymlinksInPath() == canonical else { throw OfflineFailure.unsafe }
                try fm.moveItem(at:staging,to:output)
                moved = true
                catalog.records[item.id] = OfflineRecord(item,scope:scope,folder:folder,leaf:name,identity:stamp)
                catalog.urls[item.id] = output
                try save(catalog)
                published = true
                used += stamp.bytes
            }
            used -= previous
            if let old { retire(old) }
        }
        try Task.checkCancellation()
        if options.prune {
            let obsolete = catalog.records.filter { !desired.contains($0.key) }
            for id in obsolete.keys {
                catalog.records[id] = nil
                catalog.urls[id] = nil
            }
            if !obsolete.isEmpty {
                try save(catalog)
                for old in obsolete.values { retire(old) }
            }
        }
        return catalog
    }
}

struct OfflineLocalIndex {
    var ids = [UUID:Track]()
    var keys = [SongKey:[Track]]()
    init(_ tracks:[Track]) {
        for t in tracks where t.fileURL?.isFileURL == true {
            ids[t.id] = t
            if let key = SongKey(t) { keys[key,default:[]].append(t) }
        }
    }
    func match(_ item:RemoteTrackItem) -> Track? {
        func usable(_ t:Track) -> Bool { t.fileURL.flatMap(LocalCopies.Identity.init) != nil }
        if let t = ids[item.id], usable(t) { return t }
        return SongKey(item).flatMap { key in
            keys[key]?.first { SongKey.compatible($0.trackNumber,item.trackNumber) && usable($0) }
        }
    }
}

struct OfflineProvider: Sendable {
    let subsonic: Bool
    let artist: @Sendable (String,Bool,[RemoteTrackItem]) throws -> [RemoteTrackItem]
    let fetch: @Sendable (OfflinePin) async throws -> [RemoteTrackItem]
    let original: @Sendable (RemoteTrackItem) throws -> URL
}

struct OfflineMembership: Sendable {
    let snapshot: SmartSnapshot
    let definitions: [UUID:SmartList]
    let playlists: [UserPlaylist]
    let provider: OfflineProvider

    func resolve(_ pins:Set<OfflinePin>, now:Date) async throws -> [RemoteTrackItem] {
        let remote = snapshot.remote
        guard pins.isEmpty || !remote.isEmpty else { throw OfflineFailure.incomplete }
        var byID = [UUID:RemoteTrackItem](), byKey = [SongKey:[RemoteTrackItem]]()
        var albums = [String:[RemoteTrackItem]]()
        for t in remote {
            try Task.checkCancellation()
            byID[t.id] = t
            if let key = SongKey(t) { byKey[key,default:[]].append(t) }
            albums[t.albumKey,default:[]].append(t)
        }
        var union = [UUID:RemoteTrackItem](), selectedAlbums = Set<String>()
        func include(_ items:[RemoteTrackItem]) throws {
            for t in items {
                guard let source = t.sourceID, !source.isEmpty else { throw OfflineFailure.incomplete }
                union[t.id] = byID[t.id] ?? t
            }
        }
        func includeMatches(_ tracks:[Track]) throws {
            for t in tracks {
                if let match = byID[t.id] ?? SongKey(t).flatMap({ key in
                    byKey[key]?.first { SongKey.compatible($0.trackNumber,t.trackNumber) }
                }) { try include([match]) }
            }
        }
        for pin in pins {
            try Task.checkCancellation()
            switch pin {
            case .favorites:
                if provider.subsonic { try include(try await provider.fetch(pin)) }
                else { try include(remote.filter(\.isFavorite)) }
            case .server: try include(try await provider.fetch(pin))
            case .playlist(let id):
                guard let list = playlists.first(where:{ $0.id == id }) else { throw OfflineFailure.incomplete }
                let local = Set(snapshot.local.map(\.id))
                for id in list.trackIDs where !local.contains(id) {
                    guard let t = byID[id] else { throw OfflineFailure.incomplete }
                    try include([t])
                }
            case .smart(let id):
                guard let list = definitions[id], list.source != 1 else { throw OfflineFailure.incomplete }
                try includeMatches(list.evaluate(snapshot.rows(source:list.source),now:now))
            case .mix(let mix):
                if mix.kind == .radio && RadioStation.saved(mix.seedArtist) == nil && !remote.contains(where:{ RadioArtist.key($0.artist) == RadioArtist.key(mix.seedArtist) })
                    && !snapshot.local.contains(where:{ RadioArtist.key($0.artist) == RadioArtist.key(mix.seedArtist) }) {
                    throw OfflineFailure.incomplete
                }
                try includeMatches(mix.select(snapshot,variation:0,now:now))
            case .album(let key): selectedAlbums.insert(key)
            case .artist(let name,let owner):
                let matches = try provider.artist(name,owner,remote)
                guard !matches.isEmpty else { throw OfflineFailure.incomplete }
                for t in matches {
                    if provider.subsonic {
                        guard let id = t.serverAlbumID, !id.isEmpty else { throw OfflineFailure.incomplete }
                        selectedAlbums.insert(id)
                    } else { selectedAlbums.insert(t.albumKey) }
                }
            }
        }
        for key in selectedAlbums.sorted() {
            try Task.checkCancellation()
            if provider.subsonic {
                let fetched = try await provider.fetch(.album(key))
                guard !fetched.isEmpty else { throw OfflineFailure.incomplete }
                try include(fetched)
            } else {
                guard let items = albums[key] else { throw OfflineFailure.incomplete }
                try include(items)
            }
        }
        return union.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }
}

@MainActor
final class OfflineStore: ObservableObject {
    static let refreshID = "com.briangarcia.meikyo.offline.refresh"
    @Published private(set) var choices = OfflineChoices()
    @Published private(set) var catalog = OfflineCatalog()
    @Published private(set) var status: OfflineStatus?
    @Published private(set) var scope = ""
    @Published var confirmation: OfflinePin?
    private var pendingName = ""
    private weak var library: LibraryStore?
    private weak var remote: RemoteLibraryStore?
    private weak var player: PlayerController?
    private weak var settings: AppSettings?
    private var monitor: NWPathMonitor?
    private var power: AnyCancellable?
    private var generation = UUID()
    private var work: Task<Void,Never>?
    private var wake: Task<Void,Never>?
    private var loading: Task<Void,Never>?
    private var retry = 60
    private var ownsPowerMonitor = false
    private var base: URL { FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0] }
    private var files: OfflineFiles { OfflineFiles(base:base,scope:scope) }
    private var defaultsKey: String { "offline.v1." + scope }
    var visible: Bool { choices.enabled || !catalog.records.isEmpty }

    // Restoring enabled accounts can schedule immediately, before a SwiftUI
    // scene exists. Register once per process before restoring any account.
    private static weak var refreshOwner: OfflineStore?
    private static let refreshRegistered = BGTaskScheduler.shared.register(
        forTaskWithIdentifier: refreshID, using: .main
    ) { task in
        let work = Task { @MainActor in
            guard let store = OfflineStore.refreshOwner, !Task.isCancelled else {
                task.setTaskCompleted(success: false)
                return
            }
            await store.background()
            task.setTaskCompleted(success: !Task.isCancelled && store.status != .failed)
        }
        task.expirationHandler = { work.cancel() }
    }

    func configure(_ library:LibraryStore,_ remote:RemoteLibraryStore,_ player:PlayerController,_ settings:AppSettings) {
        self.library = library
        self.remote = remote
        self.player = player
        self.settings = settings
        Self.refreshOwner = self
        let registered = Self.refreshRegistered
        ResonanceDiagnostics.shared.recordDeferredAlways("offline.refresh.registration",
            details:["registered":String(registered)])
        accountChanged()
    }

    func accountChanged() {
        guard let remote, let settings else { return }
        let next = remote.offlineScope(settings)
        guard next != scope else { return }
        stop()
        confirmation = nil
        scope = next
        choices = UserDefaults.standard.data(forKey:defaultsKey).flatMap { try? JSONDecoder().decode(OfflineChoices.self,from:$0) } ?? OfflineChoices()
        catalog = OfflineCatalog()
        status = nil
        if choices.enabled || choices.last != nil || choices.pending { restore() }
        monitorIfNeeded()
    }

    func restore() {
        loading?.cancel()
        let disk = files, local = library?.tracks ?? []
        loading = Task {
            let result = await Task.detached(priority:.utility) { try? disk.load(local:local) }.value
            guard !Task.isCancelled, disk.scope == scope else { return }
            if let result { catalog = result }
            else { status = .failed }
        }
    }

    func active() {
        accountChanged()
        if !catalog.records.isEmpty && !choices.enabled { restore() }
        guard choices.enabled else { return }
        if catalog.records.isEmpty || catalog.records.count != catalog.urls.count { restore() }
        catchUp()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(choices) { UserDefaults.standard.set(data,forKey:defaultsKey) }
    }

    func update(_ change:(inout OfflineChoices)->Void) {
        var next = choices
        change(&next)
        guard next != choices else { return }
        next.pending = true
        choices = next
        persist()
        retry = 60
        stop()
        status = nil
        if !choices.enabled { restore() }
        monitorIfNeeded()
    }

    func toggle(_ pin:OfflinePin,name:String) {
        if choices.pins[pin] != nil { update { $0.pins.removeValue(forKey:pin) } }
        else if !choices.enabled { pendingName = name; confirmation = pin }
        else { update { $0.pins[pin] = name } }
    }

    func enablePin() {
        guard let pin = confirmation else { return }
        update { $0.enabled = true; $0.pins[pin] = pendingName }
        confirmation = nil
    }

    func localURL(_ track:Track) -> URL? {
        guard track.isRemote, let url = catalog.urls[track.id] else { return nil }
        if track.fileURL?.scheme == "meikyo-offline" {
            guard track.fileURL?.host == scope else { return nil }
        } else if remote?.smartScope != scope { return nil }
        guard let record = catalog.records[track.id] else { return nil }
        if record.borrowed != nil { return LocalCopies.Identity(url) == nil ? nil : url }
        return files.ownedURL(record,complete:true)
    }

    private func stop() {
        generation = UUID()
        work?.cancel()
        wake?.cancel()
        monitor?.cancel()
        monitor = nil
        power = nil
        if ownsPowerMonitor { UIDevice.current.isBatteryMonitoringEnabled = false; ownsPowerMonitor = false }
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier:Self.refreshID)
    }

    private var eligible: Bool {
        guard let path = monitor?.currentPath else { return false }
        let battery = UIDevice.current.batteryState
        return choices.allows(connected:path.status == .satisfied,onWifi:path.usesInterfaceType(.wifi),
                               powered:battery == .charging || battery == .full)
    }

    private func monitorIfNeeded() {
        guard choices.enabled else { return }
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] _ in Task { @MainActor in self?.conditionsChanged() } }
        if choices.charging {
            ownsPowerMonitor = !UIDevice.current.isBatteryMonitoringEnabled
            UIDevice.current.isBatteryMonitoringEnabled = true
            power = NotificationCenter.default.publisher(for:UIDevice.batteryStateDidChangeNotification)
                .sink { [weak self] _ in Task { @MainActor in self?.conditionsChanged() } }
        }
        monitor.start(queue:DispatchQueue(label:"meikyo.offline.path"))
        catchUp()
    }

    private func conditionsChanged() {
        guard choices.enabled else { return }
        if !eligible {
            if status == .running { cancel() }
            status = .waiting
        } else { catchUp() }
    }

    private func catchUp() {
        guard choices.enabled, status != .running else { return }
        let delay = choices.pending ? 0 : (choices.last ?? .distantPast).addingTimeInterval(21600).timeIntervalSinceNow
        if delay > 0 { schedule(delay) } else { sync() }
    }

    private func schedule(_ seconds:TimeInterval) {
        guard choices.enabled else { return }
        wake?.cancel()
        let delay = min(21600,max(1,seconds))
        if Self.refreshRegistered {
            let request = BGAppRefreshTaskRequest(identifier:Self.refreshID)
            request.earliestBeginDate = Date().addingTimeInterval(delay)
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier:Self.refreshID)
            do { try BGTaskScheduler.shared.submit(request) }
            catch {
                ResonanceDiagnostics.shared.recordDeferredAlways("offline.refresh.unavailable",
                    details:["code":String((error as NSError).code)])
            }
        }
        wake = Task { [weak self] in
            try? await Task.sleep(for:.seconds(delay))
            if !Task.isCancelled { self?.catchUp() }
        }
    }

    func cancel() {
        generation = UUID()
        work?.cancel()
        restore()
        status = .waiting
        schedule(21600)
    }

    func background() async {
        guard choices.enabled, let library, let remote, let settings, settings.privacyPolicyAcknowledged else { return }
        await library.bootstrap()
        await remote.prepareOfflineIndex(settings)
        guard !Task.isCancelled else { return }
        catchUp()
        let current = work
        await withTaskCancellationHandler { await current?.value } onCancel: { current?.cancel() }
    }

    func sync() {
        guard choices.enabled, let settings, settings.privacyPolicyAcknowledged,
              let remote, let player, let library else { return }
        guard eligible, !library.isBootstrapping else { status = .waiting; schedule(300); return }
        guard scope == remote.offlineScope(settings) else { accountChanged(); return }
        let provider:OfflineProvider
        do { provider = try remote.offlineProvider(settings,wifi:choices.wifi) }
        catch { status = .failed; schedule(300); return }
        let lists = player.smartLists
        var definitions = lists.definitions
        for list in SmartList.templates { definitions[list.id] = lists.overrides[list.id] ?? list }
        var snapshot = lists.snapshot(library,remote,player)
        snapshot.remote = remote.primaryTracks
        let membership = OfflineMembership(snapshot:snapshot,definitions:definitions,playlists:library.playlists,provider:provider)
        let options = choices, disk = files, token = UUID(), previous = work
        generation = token
        previous?.cancel()
        wake?.cancel()
        loading?.cancel()
        status = .running
        choices.pending = true
        persist()
        schedule(21600)
        work = Task {
            await previous?.value
            guard generation == token else { return }
            let worker = Task.detached(priority:.utility) {
                guard try disk.ensureSpace() else { throw OfflineFailure.full }
                let songs = try await membership.resolve(Set(options.pins.keys),now:Date())
                try Task.checkCancellation()
                return try await disk.reconcile(songs,local:snapshot.local,options:options) { item,file,budget in
                    try Task.checkCancellation()
                    try await OfflineTransfer.shared.get(provider.original(item),to:file,expected:item.fileSizeBytes,
                                                         limit:budget,wifi:options.wifi)
                }
            }
            let result = await withTaskCancellationHandler { await worker.result } onCancel: { worker.cancel() }
            guard generation == token, disk.scope == remote.offlineScope(settings), choices.enabled else { return }
            switch result {
            case .success(let value) where !Task.isCancelled && eligible:
                loading?.cancel()
                catalog = value
                choices.last = Date()
                choices.pending = false
                persist()
                retry = 60
                status = .done
                schedule(21600)
            default:
                restore()
                if case .failure(OfflineFailure.full) = result { status = .full }
                else { status = eligible && !Task.isCancelled ? .failed : .waiting }
                schedule(TimeInterval(retry))
                retry = min(retry * 2,3600)
            }
        }
    }
}

extension OfflineFiles {
    func ensureSpace() throws -> Bool {
        try ensureRoot()
        return try available() > 0
    }
}
