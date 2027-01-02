import Foundation
import CryptoKit
import AVFoundation
import UniformTypeIdentifiers

enum ServerColor {
    static let swatches = ["#12CABA","#FA8645","#579FFF","#D88AFF","#FF5974","#A4DB49","#FFD441"]
    static func valid(_ value:String) -> String? {
        let digits = value.hasPrefix("#") ? String(value.dropFirst()) : value
        guard digits.utf8.count == 6, digits.allSatisfy({ $0.isHexDigit }) else { return nil }
        return "#" + digits.uppercased()
    }
    static func initial(_ group:String) -> String {
        if group == "primary" { return swatches[0] }
        let hash = group.utf16.reduce(Int32(0)) { ($0 &* 31) &+ Int32($1) }
        return swatches[1 + (Int(hash) % 6 + 6) % 6]
    }
}

enum ServerFailure: Error { case invalid, duplicate, noLibrary, expired, browser }
struct MusicServer: Codable, Identifiable, Hashable, Sendable {
    let endpoint:URL
    let account:String
    var machine:String?
    var section:String?
    var name:String?
    var library:String?
    var plex:Bool { machine != nil }
    var id:String { Self.digest([machine ?? endpoint.absoluteString, section ?? "", account, plex ? "plex":"nav"]) }
    var group:String { machine.map { Self.digest(["plex",$0]) } ?? id }
    var title:String {
        if plex { return "Plex · \(name ?? "") · \(library ?? "")" }
        return "Navidrome · \(endpoint.absoluteString) · \(account)"
    }
    var credential:String { "server.v1."+id }
    static func digest(_ parts:[String]) -> String {
        SHA256.hash(data:Data(parts.map { "\($0.utf8.count):"+$0 }.joined().utf8)).map { String(format:"%02x",$0) }.joined()
    }
    static func nav(_ host:String,port:String,path:String,user:String) throws -> Self {
        let address = host.trimmingCharacters(in:.whitespacesAndNewlines)
        let username = user.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !username.isEmpty, !address.isEmpty,
              var c = URLComponents(string:address.contains("://") ? address : "https://"+address),
              c.scheme?.lowercased() == "https", let h = c.host, !h.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil else { throw ServerFailure.invalid }
        c.scheme = "https"
        c.host = h.lowercased()
        if !port.isEmpty {
            guard let number = Int(port), (1...65535).contains(number) else { throw ServerFailure.invalid }
            c.port = number
        }
        if let n = c.port, !(1...65535).contains(n) { throw ServerFailure.invalid }
        if c.port == 443 { c.port = nil }
        let api = path.trimmingCharacters(in:.whitespacesAndNewlines)
        let parts = (api.isEmpty ? "/rest" : api).split(separator:"/")
        var base = c.path.split(separator:"/")
        if !base.suffix(parts.count).elementsEqual(parts) { base += parts }
        guard !base.contains(".."), !base.contains("."), !api.contains("?"), !api.contains("#") else { throw ServerFailure.invalid }
        c.path = "/" + base.joined(separator:"/")
        guard let url = c.url else { throw ServerFailure.invalid }
        return Self(endpoint:url,account:username)
    }
}

struct ServerSong: Codable, Sendable {
    var track: RemoteTrackItem
    let key:String
    let album:String
    let media:String?
    let cover:String?
    init(_ track:RemoteTrackItem, server:MusicServer, key:String, album:String, media:String? = nil, cover:String? = nil) throws {
        guard !key.isEmpty else { throw ServerFailure.invalid }
        let prefix = server.id + ":"
        let scoped = prefix+"track:"+key
        let uuid = RemoteLibraryStore.stableUUID(for:scoped)
        var t = track
        t.id = uuid
        t.sourceID = scoped
        t.serverAlbumID = prefix+"album:"+(album.isEmpty ? "single:"+key : album)
        let scheme = server.plex ? "meikyo-plex" : "meikyo-nav"
        guard let route = URL(string:"\(scheme)://\(server.id)/\(server.group)/\(uuid.uuidString)") else { throw ServerFailure.invalid }
        t.streamURL = route
        t.artworkURL = cover.map { route.deletingLastPathComponent().appendingPathComponent("art-"+MusicServer.digest([$0])) }
        self.track = t
        self.key = key
        self.album = album
        self.media = media
        self.cover = cover
    }
}

struct ServerSnapshot: Codable, Sendable {
    let server:MusicServer
    var songs:[ServerSong]
    static func file(_ id:String) -> URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("server-"+id+".json")
    }
    func write(_ bytes:Data) throws {
        let url = Self.file(server.id)
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try bytes.write(to:url,options:.atomic)
    }
    static func read(_ server:MusicServer) -> Self? {
        guard let data = try? Data(contentsOf:file(server.id)),
              let value = try? JSONDecoder().decode(Self.self,from:data), value.server.id == server.id else { return nil }
        return value
    }
}

extension URL {
    var extraServer:Bool { scheme == "meikyo-plex" || scheme == "meikyo-nav" }
    var serverGroup:String { extraServer && pathComponents.count > 1 ? pathComponents[1] : "primary" }
}

final class ServerTransport:NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = ServerTransport()
    static let session:URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 25
        return URLSession(configuration:config,delegate:shared,delegateQueue:nil)
    }()
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(nil)
    }
    struct HTTPFailure: Error { let status:Int }
    static func accepts(_ status:Int, for request:URLRequest) -> Bool {
        status == 200 || (status == 201 && request.httpMethod == "POST" &&
            request.url?.scheme == "https" && request.url?.host == "plex.tv" &&
            request.url?.path == "/api/v2/pins")
    }
    static func data(_ request:URLRequest) async throws -> Data {
        let (data,response) = try await session.data(for:request)
        guard let http = response as? HTTPURLResponse else { throw ServerFailure.invalid }
        guard accepts(http.statusCode,for:request) else { throw HTTPFailure(status:http.statusCode) }
        return data
    }
}

struct PlexAPI: Sendable {
    static let client:String = {
        let defaults = UserDefaults.standard
        if let value = defaults.string(forKey:"plex.client") { return value }
        let value = UUID().uuidString
        defaults.set(value,forKey:"plex.client")
        return value
    }()
    static let cloud = URL(string:"https://plex.tv")!
    static func request(_ endpoint:URL, _ path:String, token:String? = nil, query:[URLQueryItem] = []) throws -> URLRequest {
        guard endpoint.scheme == "https",endpoint.host != nil,endpoint.user == nil,endpoint.password == nil,
              endpoint.query == nil,endpoint.fragment == nil, path.hasPrefix("/"),!path.contains("//"),
              !path.contains(".."), !path.contains("\\"), !path.contains("?"), !path.contains("#"),
              !path.contains("%"), var c = URLComponents(url:endpoint,resolvingAgainstBaseURL:false) else { throw ServerFailure.invalid }
        c.path = path
        if !query.isEmpty { c.queryItems = query }
        guard let url = c.url else { throw ServerFailure.invalid }
        var request = URLRequest(url:url)
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        request.setValue("MeiKyo",forHTTPHeaderField:"X-Plex-Product")
        request.setValue(client,forHTTPHeaderField:"X-Plex-Client-Identifier")
        request.setValue("iOS",forHTTPHeaderField:"X-Plex-Platform")
        if let token { request.setValue(token,forHTTPHeaderField:"X-Plex-Token") }
        return request
    }
    static func read<T:Decodable>(_ req:URLRequest) async throws -> T {
        try JSONDecoder().decode(T.self,from:await ServerTransport.data(req))
    }
    struct Pin:Decodable,Sendable {
        let id:Int
        let code:String
        let authToken:String?
        var browser:URL? {
            var c = URLComponents(string:"https://app.plex.tv/auth")
            var q = URLComponents()
            q.queryItems = [.init(name:"clientID",value:client),.init(name:"code",value:code),
                            .init(name:"context[device][product]",value:"MeiKyo")]
            c?.percentEncodedFragment = "?" + (q.percentEncodedQuery ?? "")
            return c?.url
        }
    }
    struct Resource:Decodable,Sendable,Identifiable {
        struct Connection:Decodable,Sendable { let uri:URL; let local:Bool? }
        let name:String
        let clientIdentifier:String
        let provides:String
        let accessToken:String?
        let connections:[Connection]
        var id:String { clientIdentifier }
    }
    struct Account:Decodable { let id:Int }
    struct Library:Decodable,Sendable,Identifiable {
        let key:String
        let title:String
        let type:String
        var id:String { key }
    }
    struct Envelope:Decodable {
        struct Container:Decodable {
            let Directory:[Library]?
            let Metadata:[Song]?
            let size:Int?
            let totalSize:Int?
            let offset:Int?
        }
        let MediaContainer:Container
    }
    static func pin() async throws -> Pin {
        var req = try request(cloud,"/api/v2/pins",query:[.init(name:"strong",value:"true")])
        req.httpMethod = "POST"
        return try await read(req)
    }
    static func resources(_ pin:Pin) async throws -> (String,[Resource]) {
        for _ in 0..<100 {
            try await Task.sleep(for:.seconds(2))
            let result:Pin = try await read(request(cloud,"/api/v2/pins/\(pin.id)",query:[.init(name:"code",value:pin.code)]))
            guard let token = result.authToken,!token.isEmpty else { continue }
            let user:Account = try await read(request(cloud,"/api/v2/user",token:token))
            let rows:[Resource] = try await read(request(cloud,"/api/v2/resources",token:token,query:[.init(name:"includeHttps",value:"1")]))
            let servers = rows.filter { $0.provides.split(separator:",").contains("server") && $0.accessToken?.isEmpty == false }
            guard !servers.isEmpty else { throw ServerFailure.noLibrary }
            return (String(user.id),servers)
        }
        throw ServerFailure.expired
    }
    static func libraries(_ server:Resource) async throws -> (URL,[Library]) {
        guard let grant = server.accessToken else { throw ServerFailure.invalid }
        for connection in server.connections.sorted(by:{ $0.local == true && $1.local != true }) where connection.uri.scheme == "https" {
            try Task.checkCancellation()
            do {
                var req = try request(connection.uri,"/library/sections",token:grant)
                req.timeoutInterval = 8
                let envelope:Envelope = try await read(req)
                let music = (envelope.MediaContainer.Directory ?? []).filter { $0.type == "artist" && Int($0.key) != nil }
                if !music.isEmpty { return (connection.uri,music) }
            } catch { continue }
        }
        throw ServerFailure.noLibrary
    }
    struct Song:Decodable {
        struct MediaInfo:Decodable {
            struct PartInfo:Decodable { let key:String; let size:Int64?; let container:String? }
            let container:String?
            let audioChannels:Int?
            let Part:[PartInfo]?
        }
        let ratingKey:String
        let parentRatingKey:String?
        let title:String
        let parentTitle:String?
        let grandparentTitle:String?
        let originalTitle:String?
        let thumb:String?
        let parentThumb:String?
        let index:Int?
        let parentIndex:Int?
        let year:Int?
        let duration:Double?
        let Media:[MediaInfo]?
        struct Tag:Decodable { let tag:String }
        let Genre:[Tag]?
        func entry(_ server:MusicServer) throws -> ServerSong {
            guard let media = Media?.first,let part = media.Part?.first,part.key.hasPrefix("/library/parts/") else { throw ServerFailure.invalid }
            _ = try request(server.endpoint,part.key)
            let art = (thumb ?? parentThumb).flatMap { path in
                path.hasPrefix("/library/metadata/") && (try? request(server.endpoint,path)) != nil ? path : nil
            }
            let artist = originalTitle ?? grandparentTitle ?? "Unknown Artist"
            let item = RemoteTrackItem(id:UUID(),sourceID:nil,title:title,artist:artist,albumArtist:grandparentTitle ?? artist,
                album:parentTitle ?? "Unknown Album",trackNumber:index ?? 0,discNumber:parentIndex ?? 1,
                releaseYear:year ?? 0,genre:Genre?.first?.tag,genres:Genre?.map(\.tag),duration:(duration ?? 0)/1000,
                fileSizeBytes:part.size ?? 0,fileExtension:part.container ?? media.container ?? (part.key as NSString).pathExtension,
                originalFileName:nil,streamURL:server.endpoint,artworkURL:nil,artworkBase64:nil,coverArtID:nil,
                starred:nil,dateAdded:nil,lastPlayed:nil,technical:SmartAudio(channels:media.audioChannels,rate:nil,bits:nil))
            return try ServerSong(item,server:server,key:ratingKey,album:parentRatingKey ?? "",media:part.key,cover:art)
        }
    }
    static func catalog(_ server:MusicServer,token:String,album:String?) async throws -> [ServerSong] {
        guard let section = server.section, Int(section) != nil else { throw ServerFailure.invalid }
        let path = album.map { "/library/metadata/\($0)/children" } ?? "/library/sections/\(section)/all"
        var rows = [ServerSong](), seen = Set<String>()
        while true {
            try Task.checkCancellation()
            var req = try request(server.endpoint,path,token:token,query:album == nil ? [.init(name:"type",value:"10")] : [])
            req.setValue(String(rows.count),forHTTPHeaderField:"X-Plex-Container-Start")
            req.setValue("200",forHTTPHeaderField:"X-Plex-Container-Size")
            let page:Envelope = try await read(req)
            let box = page.MediaContainer
            let songs = box.Metadata ?? []
            guard box.size == songs.count, (box.offset ?? rows.count) == rows.count else { throw ServerFailure.invalid }
            for s in songs {
                guard seen.insert(s.ratingKey).inserted, album == nil || s.parentRatingKey == album else { throw ServerFailure.invalid }
                rows.append(try s.entry(server))
            }
            if let total = box.totalSize {
                if rows.count == total { break }
                guard !songs.isEmpty, rows.count < total else { throw ServerFailure.invalid }
            } else if songs.count < 200 { break }
        }
        return rows
    }
}

struct ServerRoute:Sendable {
    let server:MusicServer
    let secret:String
    let song:ServerSong
    func request(art:Bool = false, original:Bool = false) throws -> URLRequest {
        if server.plex {
            guard !original, let path = art ? song.cover : song.media,
                  path.hasPrefix(art ? "/library/metadata/" : "/library/parts/") else { throw ServerFailure.invalid }
            var request = try PlexAPI.request(server.endpoint,path,token:secret)
            request.setValue(art ? "image/*" : "*/*",forHTTPHeaderField:"Accept")
            return request
        }
        return try server.navRequest(song,secret:secret,art:art,original:original)
    }
}

final class ServerRoutes:@unchecked Sendable {
    static let shared = ServerRoutes()
    private let lock = NSLock()
    private var routes = [String:[URL:ServerRoute]]()
    func publish(_ snapshot:ServerSnapshot, secret:String) {
        var values = [URL:ServerRoute]()
        for song in snapshot.songs {
            let route = ServerRoute(server:snapshot.server,secret:secret,song:song)
            values[song.track.streamURL] = route
            if let url = song.track.artworkURL { values[url] = route }
        }
        lock.withLock { routes[snapshot.server.id] = values }
    }
    func remove(_ id:String) { lock.withLock { routes[id] = nil } }
    func lookup(_ url:URL) -> ServerRoute? { lock.withLock { routes[url.host ?? ""]?[url] } }
}

// AVFoundation requests ranges against an opaque local identifier. Never put a grant in a media URL.
final class ServerMediaLoader:NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let shared = ServerMediaLoader()
    static let queue = DispatchQueue(label:"meikyo.server.media")
    private var jobs = [ObjectIdentifier:Task<Void,Never>]()
    func resourceLoader(_ loader:AVAssetResourceLoader,shouldWaitForLoadingOfRequestedResource loading:AVAssetResourceLoadingRequest) -> Bool {
        guard let url = loading.request.url,url.extraServer else { return false }
        let id = ObjectIdentifier(loading)
        let box = Pending(loading:loading)
        jobs[id] = Task {
            do {
                try await Self.load(box,url:url)
                if !Task.isCancelled { loading.finishLoading() }
            } catch {
                if !Task.isCancelled { loading.finishLoading(with:ServerFailure.invalid) }
            }
            Self.queue.async { self.jobs[id] = nil }
        }
        return true
    }
    private struct Pending:@unchecked Sendable { let loading:AVAssetResourceLoadingRequest }
    func resourceLoader(_ loader:AVAssetResourceLoader,didCancel loading:AVAssetResourceLoadingRequest) {
        jobs.removeValue(forKey:ObjectIdentifier(loading))?.cancel()
    }
    static func range(_ start:Int64,_ end:Int64) -> String { "bytes=\(start)-\(min(end-start,1_048_576)+start-1)" }
    private static func load(_ pending:Pending,url:URL) async throws {
        let loading = pending.loading
        let data = loading.dataRequest
        var start = data?.currentOffset ?? 0
        let limit = data.map { $0.requestsAllDataToEndOfResource ? Int64.max : $0.requestedOffset + Int64($0.requestedLength) } ?? 2
        var end = limit
        while start < end {
            try Task.checkCancellation()
            guard let route = ServerRoutes.shared.lookup(url) else { throw ServerFailure.invalid }
            var request = try route.request()
            request.setValue(range(start,end),forHTTPHeaderField:"Range")
            request.setValue("identity",forHTTPHeaderField:"Accept-Encoding")
            let (bytes,response) = try await ServerTransport.session.data(for:request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, http.statusCode == 206,
                  let header = http.value(forHTTPHeaderField:"Content-Range"),
                  header.hasPrefix("bytes \(start)-\(start+Int64(bytes.count)-1)/"),
                  let total = header.split(separator:"/").last.flatMap({ Int64($0) }),
                  !bytes.isEmpty, Int64(bytes.count) <= min(total,end)-start,
                  ServerRoutes.shared.lookup(url) != nil else { throw ServerFailure.invalid }
            if let info = loading.contentInformationRequest {
                let ext = route.song.track.fileExtension ?? ""
                info.contentType = (UTType(filenameExtension:ext) ?? UTType(mimeType:http.mimeType ?? "") ?? .audio).identifier
                info.contentLength = total
                info.isByteRangeAccessSupported = true
            }
            guard let data else { return }
            data.respond(with:bytes)
            start += Int64(bytes.count)
            end = min(end,total)
        }
    }
}
