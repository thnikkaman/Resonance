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
    enum Provider:String, Codable, Sendable { case nav, plex, jellyfin, smb, dav }
    let provider:Provider
    let deviceID:String?

    init(endpoint:URL, account:String, machine:String? = nil, section:String? = nil, name:String? = nil,
         library:String? = nil, provider:Provider? = nil, deviceID:String? = nil) {
        self.endpoint = endpoint
        self.account = account
        self.machine = machine
        self.section = section
        self.name = name
        self.library = library
        self.provider = provider ?? (machine == nil ? .nav : .plex)
        self.deviceID = deviceID
    }

    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        try self.init(endpoint:c.decode(URL.self,forKey:.endpoint),account:c.decode(String.self,forKey:.account),
                      machine:c.decodeIfPresent(String.self,forKey:.machine),section:c.decodeIfPresent(String.self,forKey:.section),
                      name:c.decodeIfPresent(String.self,forKey:.name),library:c.decodeIfPresent(String.self,forKey:.library),
                      provider:c.decodeIfPresent(Provider.self,forKey:.provider),deviceID:c.decodeIfPresent(String.self,forKey:.deviceID))
    }
    var plex:Bool { provider == .plex }
    var id:String { Self.digest([machine ?? endpoint.absoluteString, section ?? "", account, provider.rawValue]) }
    var group:String {
        if folder { return Self.digest([provider.rawValue,endpoint.scheme ?? "",authority]) }
        return machine.map { Self.digest([provider.rawValue,$0]) } ?? id
    }
    var title:String {
        if folder { return (provider == .smb ? "SMB" : "WebDAV") + " · " + authority + endpoint.path }
        if provider == .jellyfin {
            let port = endpoint.port.map { ":\($0)" } ?? ""
            return "Jellyfin · \(endpoint.host ?? "")\(port) · \(library ?? "")"
        }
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
        let albumKey = server.folder ? MusicServer.digest([album]) : album
        t.serverAlbumID = prefix+"album:"+(albumKey.isEmpty ? "single:"+key : albumKey)
        let scheme = "meikyo-"+server.provider.rawValue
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
    var directOnly:Bool { scheme == "meikyo-plex" || scheme == "meikyo-jellyfin" || scheme == "meikyo-smb" || scheme == "meikyo-dav" }
    var extraServer:Bool { directOnly || scheme == "meikyo-nav" }
    var serverGroup:String { extraServer && pathComponents.count > 1 ? pathComponents[1] : "primary" }
}

final class ServerTransport:NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = ServerTransport()
    static let session:URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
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
        if server.folder {
            guard !original, let path = art ? song.cover : song.media else { throw ServerFailure.invalid }
            return try FolderSource(server,secret).dav(path)
        }
        if server.provider == .jellyfin {
            guard !original, let id = art ? song.cover : song.key, JellyfinAPI.valid(id) else { throw ServerFailure.invalid }
            return try JellyfinAPI.request(server,secret,art ? "/Items/\(id)/Images/Primary" : "/Audio/\(id)/stream",
                                           art ? ["maxWidth":"1024"] : ["static":"true"],accept:art ? "image/*" : "*/*")
        }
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
        if let route = ServerRoutes.shared.lookup(url), route.server.provider == .smb {
            guard let path = route.song.media else { throw ServerFailure.invalid }
            let source = try FolderSource(route.server,route.secret)
            try await source.withSMBFile(path) { reader,length in
                if let info = loading.contentInformationRequest {
                    info.contentType = (UTType(filenameExtension:route.song.track.fileExtension ?? "") ?? .audio).identifier
                    info.contentLength = length
                    info.isByteRangeAccessSupported = true
                }
                guard let data else { return }
                let end = min(limit,length)
                while start < end {
                    try Task.checkCancellation()
                    let bytes = try await reader.read(offset:UInt64(start),length:UInt32(min(262144,end-start)))
                    try Task.checkCancellation()
                    guard !bytes.isEmpty, bytes.count <= end-start, ServerRoutes.shared.lookup(url) != nil else { throw ServerFailure.invalid }
                    data.respond(with:bytes)
                    start += Int64(bytes.count)
                }
            }
            return
        }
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

struct JellyfinAPI:Sendable {
    var send:@Sendable (URLRequest) async throws -> Data = { try await ServerTransport.data($0) }

    struct ViewInfo:Decodable,Identifiable,Sendable {
        let Id:String, Name:String, CollectionType:String?
        var id:String { Id }
    }
    struct Login:Sendable {
        let server:MusicServer
        let token:String
        func matches(_ other:MusicServer) -> Bool {
            other.provider == .jellyfin && server.endpoint == other.endpoint && server.machine == other.machine &&
                server.account == other.account && server.deviceID == other.deviceID
        }
        func library(_ view:ViewInfo) -> MusicServer {
            var copy = server
            copy.section = view.Id
            copy.library = view.Name
            return copy
        }
    }
    private struct Auth:Decodable {
        struct Account:Decodable { let Id:String }
        let ServerId:String, User:Account, AccessToken:String
    }
    private struct Views:Decodable { let Items:[ViewInfo] }
    private struct Page:Decodable { let Items:[Item], TotalRecordCount:Int?, StartIndex:Int? }
    private struct Item:Decodable {
        struct Stream:Decodable { let `Type`:String?, Codec:String?, Channels:Int?, SampleRate:Int?, BitDepth:Int? }
        struct History:Decodable { let PlayCount:Int?, LastPlayedDate:String? }
        let Id:String, Name:String, Artists:[String]?, AlbumArtist:String?, Album:String?, AlbumId:String?
        let ProductionYear:Int?, Genres:[String]?, DateCreated:String?, UserData:History?
        let ParentIndexNumber:Int?, IndexNumber:Int?, RunTimeTicks:Int64?, Container:String?, MediaStreams:[Stream]?
        let AlbumPrimaryImageTag:String?, ImageTags:[String:String]?

        func entry(_ server:MusicServer) throws -> ServerSong {
            func nonempty(_ value:String?) -> String? { value?.isEmpty == false ? value : nil }
            let artist = nonempty(Artists?.first) ?? "Unknown Artist"
            let stream = MediaStreams?.first { $0.Type?.lowercased() == "audio" }
            let formats = [Container,stream?.Codec].compactMap { nonempty($0?.lowercased()) }
            let ext = formats.contains("flac") ? "flac" : formats.first
            let album = nonempty(AlbumId)
            guard valid(Id), album.map(valid) ?? true else { throw ServerFailure.invalid }
            let cover = album != nil && AlbumPrimaryImageTag?.isEmpty == false ? album :
                (ImageTags?["Primary"]?.isEmpty == false ? Id : album)
            let track = RemoteTrackItem(id:UUID(),sourceID:nil,title:Name,artist:artist,
                albumArtist:Track.resolvedAlbumArtist(AlbumArtist,artist:artist),album:nonempty(Album) ?? "Unknown Album",
                trackNumber:IndexNumber ?? 0,discNumber:ParentIndexNumber ?? 1,releaseYear:ProductionYear ?? 0,
                genre:Genres?.first,genres:Genres,duration:Double(RunTimeTicks ?? 0)/10_000_000,
                fileSizeBytes:0,fileExtension:ext,originalFileName:nil,streamURL:server.endpoint,
                artworkURL:nil,artworkBase64:nil,coverArtID:nil,starred:nil,dateAdded:date(DateCreated),
                lastPlayed:date(UserData?.LastPlayedDate),playCount:UserData?.PlayCount,
                technical:SmartAudio(channels:stream?.Channels,rate:stream?.SampleRate,bits:stream?.BitDepth),
                container:Container,codec:stream?.Codec)
            return try ServerSong(track,server:server,key:Id,album:album ?? "single:"+Id,cover:cover)
        }
    }
    private static func date(_ raw:String?) -> Date? {
        guard let raw else { return nil }
        return (try? Date.ISO8601FormatStyle(includingFractionalSeconds:true).parse(raw)) ??
            (try? Date.ISO8601FormatStyle().parse(raw))
    }
    static func valid(_ id:String) -> Bool {
        !id.isEmpty && id.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) ||
            (97...122).contains($0) || $0 == 45 || $0 == 95 }
    }
    static func address(_ input:String) throws -> URL {
        let text = input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard var c = URLComponents(string:text.contains("://") ? text : "https://"+text),
              let host = c.host?.lowercased(), !host.isEmpty, c.user == nil, c.password == nil,
              c.query == nil, c.fragment == nil, !text.contains("\\"), !c.path.contains("\\"),
              !c.path.contains("%"), !c.percentEncodedPath.lowercased().contains("%2f"),
              !c.path.split(separator:"/").contains(where:{ $0 == "." || $0 == ".." }),
              (1...65535).contains(c.port ?? 443) else { throw ServerFailure.invalid }
        c.scheme = c.scheme?.lowercased()
        c.host = host
        if c.scheme == "http" {
            let bytes = host.components(separatedBy:".").compactMap { UInt8($0) }
            guard bytes.count == 4, bytes.map(String.init).joined(separator:".") == host,
                  bytes[0] == 10 || (bytes[0] == 172 && (16...31).contains(bytes[1])) ||
                  (bytes[0] == 192 && bytes[1] == 168) else { throw ServerFailure.invalid }
        } else if c.scheme != "https" { throw ServerFailure.invalid }
        while c.path.hasSuffix("/") { c.path.removeLast() }
        guard let url = c.url else { throw ServerFailure.invalid }
        return url
    }
    static func request(_ server:MusicServer,_ token:String?,_ path:String,_ params:[String:String] = [:],
                        accept:String = "application/json") throws -> URLRequest {
        guard server.provider == .jellyfin, let device = server.deviceID, valid(device),
              token.map(valid) ?? true, try address(server.endpoint.absoluteString) == server.endpoint,
              var c = URLComponents(url:server.endpoint,resolvingAgainstBaseURL:false) else { throw ServerFailure.invalid }
        c.path += path
        if !params.isEmpty { c.queryItems = params.map { URLQueryItem(name:$0.key,value:$0.value) } }
        guard let url = c.url else { throw ServerFailure.invalid }
        var req = URLRequest(url:url)
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1"
        var header = "MediaBrowser Client=\"MeiKyo\", Device=\"iOS\", DeviceId=\"\(device)\", Version=\"\(version)\""
        if let token { header += ", Token=\"\(token)\"" }
        req.setValue(header,forHTTPHeaderField:"Authorization")
        req.setValue(accept,forHTTPHeaderField:"Accept")
        return req
    }
    func login(_ host:String,user:String,password:String,allowHTTP:Bool = false) async throws -> Login {
        let url = try Self.address(host)
        let name = user.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty, url.scheme == "https" || allowHTTP else { throw ServerFailure.invalid }
        let device = MusicServer.digest(["jellyfin",PlexAPI.client,url.absoluteString,name.lowercased()])
        let target = MusicServer(endpoint:url,account:name,provider:.jellyfin,deviceID:device)
        var req = try Self.request(target,nil,"/Users/AuthenticateByName")
        req.httpMethod = "POST"
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        req.httpBody = try JSONEncoder().encode(["Username":name,"Pw":password])
        let result = try JSONDecoder().decode(Auth.self,from:await send(req))
        guard Self.valid(result.ServerId), Self.valid(result.User.Id), Self.valid(result.AccessToken) else { throw ServerFailure.invalid }
        return Login(server:MusicServer(endpoint:url,account:result.User.Id,machine:result.ServerId,
                                       provider:.jellyfin,deviceID:device),token:result.AccessToken)
    }
    func views(_ login:Login) async throws -> [ViewInfo] {
        let req = try Self.request(login.server,login.token,"/UserViews",["userId":login.server.account])
        let pages = try JSONDecoder().decode(Views.self,from:await send(req))
        let music = pages.Items.filter { $0.CollectionType?.lowercased() == "music" && Self.valid($0.Id) }
        guard !music.isEmpty else { throw ServerFailure.noLibrary }
        return music
    }
    func catalog(_ server:MusicServer, token:String, album:String? = nil) async throws -> [ServerSong] {
        guard let view = server.section, Self.valid(view) else { throw ServerFailure.invalid }
        var params = ["userId":server.account,"parentId":view,"recursive":"true","includeItemTypes":"Audio",
                      "fields":"Genres,DateCreated,MediaStreams","enableUserData":"true","limit":"200"]
        if let album {
            if album.hasPrefix("single:") { params["ids"] = String(album.dropFirst(7)) }
            else { params["albumIds"] = album }
        }
        var offset = 0, total:Int?
        var seen = Set<String>(), songs = [ServerSong]()
        while true {
            try Task.checkCancellation()
            params["startIndex"] = String(offset)
            let req = try Self.request(server,token,"/Items",params)
            let page = try JSONDecoder().decode(Page.self,from:await send(req))
            if let count = page.TotalRecordCount {
                guard total == nil || total == count else { throw ServerFailure.invalid }
                total = count
            }
            guard (page.StartIndex ?? offset) == offset, page.Items.count <= 200 else { throw ServerFailure.invalid }
            let prior = songs.count
            for item in page.Items where seen.insert(item.Id).inserted {
                try Task.checkCancellation()
                let song = try item.entry(server)
                guard album == nil || album == song.album else { throw ServerFailure.invalid }
                songs.append(song)
            }
            guard page.Items.isEmpty || songs.count > prior else { throw ServerFailure.invalid }
            offset += page.Items.count
            if let total {
                if offset == total { break }
                guard offset < total, !page.Items.isEmpty else { throw ServerFailure.invalid }
            } else if page.Items.count < 200 { break }
        }
        guard !songs.isEmpty else { throw ServerFailure.noLibrary }
        return songs
    }
}
