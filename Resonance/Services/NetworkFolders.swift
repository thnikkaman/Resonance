import Foundation
import AVFoundation
import UniformTypeIdentifiers
import SMBClient

struct FolderGrant:Codable,Sendable {
    let user:String
    let password:String
    var encoded:String { get throws { try JSONEncoder().encode(self).base64EncodedString() } }
    static func decode(_ value:String) throws -> Self {
        guard let data = Data(base64Encoded:value) else { throw ServerFailure.invalid }
        return try JSONDecoder().decode(Self.self,from:data)
    }
}

extension MusicServer {
    var folder:Bool { provider == .smb || provider == .dav }
    var authority:String { (endpoint.host ?? "") + (endpoint.port.map { ":\($0)" } ?? "") }
    static func network(_ input:String,smb:Bool,user:String,allowHTTP:Bool = false) throws -> MusicServer {
        var raw = input.trimmingCharacters(in:.whitespacesAndNewlines)
        if smb && raw.hasPrefix("\\\\") { raw = "smb:" + raw.replacingOccurrences(of:"\\",with:"/") }
        if !smb && !raw.contains("://") { raw = "https://" + raw }
        guard var c = URLComponents(string:raw), let host = c.host?.lowercased(), !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              (1...65535).contains(c.port ?? 445), !raw.contains("\\"),
              raw.components(separatedBy:"://").last?.prefix(while:{ $0 != "/" }).hasSuffix(":") == false,
              !c.percentEncodedPath.lowercased().contains("%2f"), !c.path.contains("%"),
              !c.path.contains("\\"), !c.path.contains("//") else { throw ServerFailure.invalid }
        let parts = c.path.split(separator:"/").map(String.init)
        guard parts.allSatisfy(FolderSource.safe) else { throw ServerFailure.invalid }
        c.host = host
        c.scheme = c.scheme?.lowercased()
        if smb {
            guard c.scheme == "smb", !parts.isEmpty, !user.isEmpty else { throw ServerFailure.invalid }
            if c.port == 445 { c.port = nil }
        } else {
            guard !user.contains(":"), c.scheme == "https" ||
                (allowHTTP && c.scheme == "http" && (try? JellyfinAPI.address(raw)) != nil) else { throw ServerFailure.invalid }
            if c.port == (c.scheme == "http" ? 80 : 443) { c.port = nil }
        }
        c.path = "/" + parts.joined(separator:"/")
        guard let url = c.url else { throw ServerFailure.invalid }
        return MusicServer(endpoint:url,account:digest([user]),provider:smb ? .smb : .dav)
    }
}

struct FolderEntry:Sendable {
    let name:String
    let directory:Bool
    let size:Int64?
}

// Cancellation only calls NWConnection.cancel() via Session.disconnect().
private final class SMBTermination: @unchecked Sendable {
    private let client:SMBClient
    init(_ client:SMBClient) { self.client = client }
    func stop() { client.session.disconnect() }
}

struct FolderSource:Sendable {
    let server:MusicServer
    let grant:FolderGrant
    static let artLimit = 12 * 1024 * 1024
    static func safe(_ part:String) -> Bool {
        !part.isEmpty && part != "." && part != ".." && !part.contains("/") && !part.contains("\\") &&
            part.rangeOfCharacter(from:.controlCharacters) == nil
    }
    init(_ server:MusicServer,_ secret:String) throws {
        self.server = server
        grant = try FolderGrant.decode(secret)
        guard server.folder, MusicServer.digest([grant.user]) == server.account,
              try MusicServer.network(server.endpoint.absoluteString,smb:server.provider == .smb,
                                      user:grant.user,allowHTTP:true).endpoint == server.endpoint else { throw ServerFailure.invalid }
    }

    func dav(_ relative:String,listing:Bool = false) throws -> URLRequest {
        guard server.provider == .dav,
              relative.split(separator:"/",omittingEmptySubsequences:true).allSatisfy({ Self.safe(String($0)) }),
              var c = URLComponents(url:server.endpoint,resolvingAgainstBaseURL:false) else { throw ServerFailure.invalid }
        if !c.path.hasSuffix("/") { c.path += "/" }
        c.path += relative
        if listing && !c.path.hasSuffix("/") { c.path += "/" }
        guard let url = c.url else { throw ServerFailure.invalid }
        var req = URLRequest(url:url)
        if !grant.user.isEmpty || !grant.password.isEmpty {
            let encoded = Data((grant.user+":"+grant.password).utf8).base64EncodedString()
            req.setValue("Basic "+encoded,forHTTPHeaderField:"Authorization")
        }
        if listing {
            req.httpMethod = "PROPFIND"
            req.setValue("1",forHTTPHeaderField:"Depth")
            req.setValue("application/xml; charset=utf-8",forHTTPHeaderField:"Content-Type")
            req.httpBody = Data(#"<D:propfind xmlns:D="DAV:"><D:prop><D:resourcetype/><D:getcontentlength/></D:prop></D:propfind>"#.utf8)
        }
        return req
    }

    func listDAV(_ path:String) async throws -> [FolderEntry] {
        let request = try dav(path,listing:true)
        let (data,response) = try await ServerTransport.session.data(for:request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.statusCode == 207,
              let base = request.url else { throw ServerFailure.invalid }
        return try DAVListing.parse(data,base:base)
    }

    func smbPath(_ relative:String) throws -> String {
        let parts = server.endpoint.path.split(separator:"/").dropFirst().map(String.init) + relative.split(separator:"/").map(String.init)
        guard parts.allSatisfy(Self.safe) else { throw ServerFailure.invalid }
        return parts.joined(separator:"\\")
    }

    func connectSMB() async throws -> SMBClient {
        guard server.provider == .smb,let host = server.endpoint.host,
              let share = server.endpoint.path.split(separator:"/").first else { throw ServerFailure.invalid }
        let client = SMBClient(host:host,port:server.endpoint.port ?? 445)
        let account = grant.user.components(separatedBy:"\\")
        guard account.count <= 2, let name = account.last, !name.isEmpty else { throw ServerFailure.invalid }
        let cancellation = SMBTermination(client)
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await authorize(client,name:name,domain:account.count == 2 ? account[0] : nil,share:String(share))
        } onCancel: { cancellation.stop() }
    }

    private func authorize(_ client:SMBClient,name:String,domain:String?,share:String) async throws -> SMBClient {
        do {
            let session = client.session
            let hello = try await session.negotiate(securityMode:[.signingEnabled,.signingRequired],dialects:[.smb202,.smb210])
            guard [0x0202,0x0210].contains(hello.dialectRevision),
                  !hello.securityMode.intersection([.signingEnabled,.signingRequired]).isEmpty else { throw ServerFailure.invalid }
            try Task.checkCancellation()
            let login = try await session.sessionSetup(username:name,password:grant.password,
                                                        domain:domain,requireSigning:true)
            guard login.sessionFlags.intersection([.guest,.nullSession]).isEmpty else { throw ServerFailure.invalid }
            let tree = try await client.connectShare(share)
            guard tree.shareType == 1, tree.shareFlags.intersection([.dfs,.dfsRoot]).isEmpty,
                  !tree.capabilities.contains(.dfs) else { throw ServerFailure.invalid }
            try Task.checkCancellation()
            return client
        } catch { client.session.disconnect(); throw error }
    }

    func listSMB(_ client:SMBClient,_ path:String) async throws -> [FolderEntry] {
        let cancellation = SMBTermination(client)
        let files = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await client.session.queryDirectory(path:smbPath(path),pattern:"*")
        } onCancel: { cancellation.stop() }
        return files.compactMap {
            guard $0.fileAttributes.intersection([.hidden,.reparsePoint,.system]).isEmpty else { return nil }
            return FolderEntry(name:$0.fileName,directory:$0.fileAttributes.contains(.directory),size:Int64(exactly:$0.endOfFile))
        }
    }
}

// Accept only direct children. Never use a returned href as an authenticated request URL.
final class DAVListing:NSObject,XMLParserDelegate {
    let base:URL
    init(base:URL) { self.base = base }
    private var results = [FolderEntry]()
    private var href = "", text = ""
    private var directory = false, link = false, resource = false, success = false, multi = false
    private var size:Int64?
    private var status = 0
    static func parse(_ bytes:Data,base:URL) throws -> [FolderEntry] {
        guard !bytes.contains(0), let xml = String(data:bytes,encoding:.utf8),
              !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { throw ServerFailure.invalid }
        let delegate = DAVListing(base:base)
        let parser = XMLParser(data:bytes)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = delegate
        guard parser.parse(), delegate.multi else { throw ServerFailure.invalid }
        return delegate.results
    }
    func parser(_ parser:XMLParser,didStartElement tag:String,namespaceURI:String?,qualifiedName:String?,attributes:[String:String]) {
        text = ""
        if Task.isCancelled { parser.abortParsing(); return }
        switch tag {
        case "multistatus": multi = true
        case "response": href = ""; directory = false; link = false; size = nil; success = false; status = 0
        case "propstat": resource = false; status = 0
        case "resourcetype": resource = true
        case "collection": directory = true
        case "redirectref","link","symlink": link = true
        default: break
        }
    }
    func parser(_ parser:XMLParser,foundCharacters string:String) { text += string }
    func parser(_ parser:XMLParser,didEndElement tag:String,namespaceURI:String?,qualifiedName:String?) {
        let value = text.trimmingCharacters(in:.whitespacesAndNewlines)
        switch tag {
        case "href": if href.isEmpty { href = value }
        case "getcontentlength": size = Int64(value)
        case "status": status = Int(value.split(separator:" ").dropFirst().first ?? "") ?? 0
        case "propstat": if status == 200 && resource { success = true }
        case "response":
            guard !link, let name = child(href) else { return }
            guard success else { parser.abortParsing(); return }
            results.append(FolderEntry(name:name,directory:directory,size:size))
        default: break
        }
    }
    private func child(_ value:String) -> String? {
        guard let c = URLComponents(string:value), c.user == nil, c.password == nil, c.fragment == nil, c.query == nil,
              !c.path.contains("%"), !c.percentEncodedPath.lowercased().contains("%2f"),
              c.path.split(separator:"/").allSatisfy({ FolderSource.safe(String($0)) }),
              let url = URL(string:value,relativeTo:base)?.absoluteURL,
              url.scheme?.lowercased() == base.scheme, url.host?.lowercased() == base.host?.lowercased(),
              (url.port ?? (url.scheme == "https" ? 443 : 80)) == (base.port ?? (base.scheme == "https" ? 443 : 80)) else { return nil }
        let parent = base.path.split(separator:"/")
        let parts = url.path.split(separator:"/")
        guard parts.count == parent.count+1, parts.starts(with:parent), let last = parts.last else { return nil }
        return String(last)
    }
}

extension FolderSource {
    static let covers = ["cover.jpg","folder.jpg","cover.png","folder.png","cover.jpeg","folder.jpeg","front.jpg","front.png","cover.webp"]
    static let audio:Set<String> = {
        let supported = Set(AVURLAsset.audiovisualTypes().map(\.rawValue))
        var result:Set<String> = ["mp3","flac","wav","m4a","m4b","aac","mp4"]
        for ext in ["ogg","opus","webm","alac","amr","oga"] {
            if let type = UTType(filenameExtension:ext), supported.contains(type.identifier) { result.insert(ext) }
        }
        return result
    }()

    func catalog(album:String?) async throws -> [ServerSong] {
        let client = server.provider == .smb ? try await connectSMB() : nil
        defer { client?.session.disconnect() }
        return try await scan(album:album) { path in
            if let client { return try await listSMB(client,path) }
            return try await listDAV(path)
        }
    }

    func scan(album:String?,list:(String) async throws -> [FolderEntry]) async throws -> [ServerSong] {
        let first = album == "." ? "" : (album ?? "")
        var queue = [(first,0)], index = 0, songs = [ServerSong]()
        while index < queue.count {
            try Task.checkCancellation()
            let (path,depth) = queue[index]
            index += 1
            let entries = try await list(path)
            var seen = Set<String>(), audio = [FolderEntry](), cover:Int?, image:String?
            let prefix = path.isEmpty ? "" : path+"/"
            for entry in entries {
                try Task.checkCancellation()
                let name = entry.name
                guard Self.safe(name), !name.hasPrefix("."), seen.insert(name).inserted else { continue }
                if entry.directory {
                    if album == nil {
                        guard depth < 48, queue.count < 5000 else { throw ServerFailure.invalid }
                        queue.append((prefix+name,depth+1))
                    }
                } else if let rank = Self.covers.firstIndex(of:name.lowercased()), rank < (cover ?? Int.max),
                          (0...Int64(Self.artLimit)).contains(entry.size ?? 0) {
                    cover = rank
                    image = prefix+name
                } else if Self.audio.contains((name as NSString).pathExtension.lowercased()) {
                    guard songs.count + audio.count < 100000 else { throw ServerFailure.invalid }
                    audio.append(entry)
                }
            }
            guard !audio.isEmpty else { continue }
            let metadata = FolderNames(server.endpoint,path)
            for entry in audio {
                try Task.checkCancellation()
                let key = prefix+entry.name
                let track = metadata.track(entry,server.endpoint)
                songs.append(try ServerSong(track,server:server,key:MusicServer.digest([key]),
                                            album:path.isEmpty ? "." : path,media:key,cover:image))
            }
        }
        try Task.checkCancellation()
        guard !songs.isEmpty else { throw ServerFailure.noLibrary }
        return songs
    }
}

private struct FolderNames {
    let artist:String, album:String, year:Int
    init(_ url:URL,_ path:String) {
        let parts = (url.path+"/"+path).split(separator:"/").map(String.init)
        let host = url.host ?? "Unknown Artist"
        let leaf = parts.last ?? host
        var fields = leaf.components(separatedBy:" - ")
        if fields.count >= 4, ["FLAC","MP3","AAC","WAV","ALAC","OGG","OPUS"].contains(fields.last!.uppercased()) {
            fields.removeLast()
        }
        if fields.count >= 3, let last = fields.last, last.count == 4, let n = Int(last) {
            artist = fields[0]
            album = fields.dropFirst().dropLast().joined(separator:" - ")
            year = n
        } else {
            artist = parts.dropLast().last ?? host
            album = leaf
            year = 0
        }
    }
    func track(_ entry:FolderEntry,_ url:URL) -> RemoteTrackItem {
        let file = entry.name as NSString
        let base = file.deletingPathExtension
        var title = base, performer = artist, number = 0
        let digits = base.prefix { $0.isASCII && $0.isNumber }
        let rest = base.dropFirst(digits.count)
        let separators = CharacterSet(charactersIn:"-_. –—")
        if (1...3).contains(digits.count), let ch = rest.unicodeScalars.first, separators.contains(ch) {
            number = Int(digits) ?? 0
            title = rest.trimmingCharacters(in:separators)
        }
        if let split = title.range(of:" - ") {
            let prefix = String(title[..<split.lowerBound])
            if prefix.caseInsensitiveCompare(artist) == .orderedSame ||
                prefix.lowercased().hasPrefix(artist.lowercased()+" feat. ") {
                performer = prefix
                title = String(title[split.upperBound...])
            }
        }
        return RemoteTrackItem(id:UUID(),sourceID:nil,title:title.isEmpty ? base : title,artist:performer,
            albumArtist:artist,album:album,trackNumber:number,discNumber:1,releaseYear:year,
            genre:nil,genres:nil,duration:0,fileSizeBytes:entry.size ?? 0,fileExtension:file.pathExtension.lowercased(),
            originalFileName:nil,streamURL:url,artworkURL:nil,artworkBase64:nil,coverArtID:nil,
            starred:nil,dateAdded:nil,lastPlayed:nil)
    }
}

extension FolderSource {
    // One handle per AVFoundation loading request, reused for all of its offset reads.
    func withSMBFile<T>(_ path:String,read:(FileReader,Int64) async throws -> T) async throws -> T {
        let client = try await connectSMB()
        let cancellation = SMBTermination(client)
        defer { cancellation.stop() }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await readFile(client,path,read:read)
        } onCancel: { cancellation.stop() }
    }

    private func readFile<T>(_ client:SMBClient,_ path:String,read:(FileReader,Int64) async throws -> T) async throws -> T {
        let reader = client.fileReader(path:try smbPath(path))
        do {
            guard let length = Int64(exactly:try await reader.fileSize), length > 0 else { throw ServerFailure.invalid }
            let result = try await read(reader,length)
            try? await reader.close()
            return result
        } catch {
            if !Task.isCancelled { try? await reader.close() }
            throw error
        }
    }

    func artwork(_ path:String) async throws -> Data {
        if server.provider == .smb {
            return try await withSMBFile(path) { reader,length in
                guard length <= Self.artLimit else { throw ServerFailure.invalid }
                return try await reader.read(offset:0,length:UInt32(length))
            }
        }
        let (bytes,response) = try await ServerTransport.session.bytes(for:dav(path))
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.expectedContentLength <= Self.artLimit else { throw ServerFailure.invalid }
        var data = Data()
        for try await byte in bytes {
            guard data.count < Self.artLimit else { throw ServerFailure.invalid }
            data.append(byte)
        }
        return data
    }
}
