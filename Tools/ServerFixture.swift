import AVFoundation
@main struct ServerFixture {
    static func main() async throws {
        if ProcessInfo.processInfo.environment["MEIKYO_CHECK_JELLYFIN"] == "1" {
            let api = JellyfinAPI()
            do {
                let login = try await api.login("https://demo.jellyfin.org/stable",user:"demo",password:"")
                print("PASS demo login")
                let views = try await api.views(login)
                guard let view = views.first(where:{ $0.Name == "Music" }) else { throw ServerFailure.noLibrary }
                print("PASS demo music picker")
                let server = login.library(view)
                let songs = try await api.catalog(server,token:login.token)
                print("PASS demo metadata count",songs.count)
                let subset = try await api.catalog(server,token:login.token,album:songs[0].album)
                precondition(subset.contains { $0.track.id == songs[0].track.id })
                print("PASS demo scoped refresh")
            } catch {
                print("Demo failure",String(describing:type(of:error)),(error as? ServerTransport.HTTPFailure)?.status ?? (error as NSError).code)
                exit(1)
            }
        }
        var create = try PlexAPI.request(PlexAPI.cloud,"/api/v2/pins")
        precondition(!ServerTransport.accepts(201,for:create))
        create.httpMethod = "POST"
        precondition(ServerTransport.accepts(201,for:create) && ServerTransport.accepts(200,for:create))
        for code in [204,302,401,403,429,500] { precondition(!ServerTransport.accepts(code,for:create)) }
        let pin = PlexAPI.Pin(id:1,code:"test",authToken:nil)
        precondition(pin.browser?.absoluteString.hasPrefix("https://app.plex.tv/auth#?clientID=") == true)
        precondition(pin.browser?.absoluteString.contains("context%5Bdevice%5D%5Bproduct%5D=MeiKyo") == true)
        if ProcessInfo.processInfo.environment["MEIKYO_CHECK_PLEX_PIN"] == "1" {
            let live = try await PlexAPI.pin()
            precondition(!live.code.isEmpty && live.id > 0 && live.browser?.host == "app.plex.tv")
            print("PASS live anonymous PIN creation and browser URL construction")
        }
        let a = try MusicServer.nav("Test.invalid",port:"443",path:"/rest",user:"alice")
        let b = try MusicServer.nav("https://test.invalid/rest/",port:"",path:"/rest",user:"alice")
        let c = try MusicServer.nav("test.invalid",port:"",path:"/rest",user:"bob")
        precondition(a.id == b.id && a.id != c.id)
        for bad in ["http://test.invalid","https://user@example.invalid","a.invalid?code=123"] {
            precondition((try? MusicServer.nav(bad,port:"",path:"/rest",user:"name")) == nil)
        }
        let endpoint = URL(string:"https://a.invalid")!
        func plex(_ id:String,_ section:String) -> MusicServer {
            MusicServer(endpoint:endpoint,account:"1",machine:id,section:section,name:"Test",library:"Music")
        }
        let x = plex("a","1"), y = plex("a","2"), z = plex("b","1")
        for legacy in [a,x] {
            var raw = try JSONSerialization.jsonObject(with:JSONEncoder().encode(legacy)) as! [String:Any]
            raw["provider"] = nil
            let decoded = try JSONDecoder().decode(MusicServer.self,from:JSONSerialization.data(withJSONObject:raw))
            precondition(decoded == legacy && decoded.credential == legacy.credential && decoded.group == legacy.group)
        }
        try await jellyfin(plex:x)
        try await folders()
        precondition(x.id != y.id && x.group == y.group && z.group != x.group)
        precondition(ServerColor.valid("ffC107") == "#FFC107" && ServerColor.valid("#12345678") == nil)
        precondition(ServerColor.initial("primary") == "#12CABA")
        let data = Data(#"{"ratingKey":"1","parentRatingKey":"4","title":"Track","parentTitle":"Album","grandparentTitle":"Artist","parentIndex":2,"index":3,"thumb":"/library/metadata/4/thumb/5","Media":[{"container":"FLAC","audioChannels":6,"Part":[{"key":"/library/parts/4/5/file","size":200}]}]}"#.utf8)
        let input = try JSONDecoder().decode(PlexAPI.Song.self,from:data)
        let rows = try [x,y,z].map { try input.entry($0) }
        precondition(Set(rows.map(\.track.id)).count == 3 && Set(rows.map(\.track.albumKey)).count == 3)
        precondition(rows[0].track.serverFLAC && rows[0].track.technical?.channels == 6 && rows[0].track.discNumber == 2)
        precondition(Set(rows.map { $0.track.streamURL.serverGroup }).count == 2)
        precondition(Set(rows.map(\.track.artworkURL)).count == 3)
        let nav = try ServerSong(rows[0].track,server:a,key:"1",album:"4",cover:"4")
        let other = try ServerSong(rows[0].track,server:c,key:"1",album:"4",cover:"4")
        precondition(nav.track.id != other.track.id && nav.track.id != rows[0].track.id)
        let navRoute = ServerRoute(server:a,secret:"fixture-password",song:nav)
        for (art,original,call) in [(false,false,"stream"),(true,false,"getCoverArt"),(false,true,"download")] {
            let req = try navRoute.request(art:art,original:original)
            let url = req.url!
            precondition(url.host == "test.invalid" && url.path == "/rest/"+call+".view")
            precondition(!url.absoluteString.contains("fixture-password"))
            let params = URLComponents(url:url,resolvingAgainstBaseURL:false)!.queryItems!
            precondition(params.contains { $0.name == "u" && $0.value == "alice" })
            precondition(params.contains { $0.name == "t" } && params.contains { $0.name == "s" })
        }
        let routes = ServerRoutes.shared
        for (server,song) in zip([x,y,z],rows) {
            let snapshot = ServerSnapshot(server:server,songs:[song])
            let bytes = try JSONEncoder().encode(snapshot)
            let copy = try JSONDecoder().decode(ServerSnapshot.self,from:bytes)
            precondition(copy.songs.first?.track.id == song.track.id)
            routes.publish(copy,secret:"grant-"+server.section!)
            let route = routes.lookup(song.track.streamURL)!
            let req = try route.request()
            precondition(req.value(forHTTPHeaderField:"X-Plex-Token") == "grant-"+server.section!)
            precondition(!req.url!.absoluteString.contains("grant") && !String(decoding:bytes,as:UTF8.self).contains("grant"))
            precondition((try? route.request(original:true)) == nil)
        }
        routes.remove(x.id)
        precondition(routes.lookup(rows[0].track.streamURL) == nil && routes.lookup(rows[1].track.streamURL) != nil)
        for path in ["//evil.invalid","/library/../parts","/library/%2e%2e/path","/library/parts/1?redirect=1"] {
            precondition((try? PlexAPI.request(endpoint,path,token:"secret")) == nil)
        }
        precondition(ServerMediaLoader.range(45,100) == "bytes=45-99")
        precondition(ServerMediaLoader.range(1024,Int64.max) == "bytes=1024-1049599")
        print("PASS scoped identities, same-title albums, Plex siblings, account isolation, colors, FLAC, secure requests, ranges, cache round trip and disconnect")
    }
}

extension ServerFixture {
    static func jellyfin(plex:MusicServer) async throws {
        for bad in ["http://example.org","http://127.0.0.1","http://172.32.0.1","http://10.1",
                    "https://u:p@host","host?q","host#x","host/%2e%2e","host/%252e%252e","host/../base","host/%2F"] {
            precondition((try? JellyfinAPI.address(bad)) == nil)
        }
        let host = "test.invalid:8096/base/"
        let local = "http://192.168.1.3:8096/base"
        let auth = JellyfinAPI { req in
            precondition(req.url?.path == "/base/Users/AuthenticateByName" && req.httpMethod == "POST")
            precondition(!ServerTransport.accepts(201,for:req) && !ServerTransport.accepts(302,for:req))
            let body = try JSONDecoder().decode([String:String].self,from:req.httpBody!)
            precondition(body == ["Username":"demo","Pw":""])
            precondition(!req.value(forHTTPHeaderField:"Authorization")!.contains("Token"))
            return Data(#"{"ServerId":"a","User":{"Id":"1"},"AccessToken":"grant"}"#.utf8)
        }
        do { _ = try await auth.login(local,user:"demo",password:"");fatalError() } catch ServerFailure.invalid {}
        _ = try await auth.login(local,user:"demo",password:"",allowHTTP:true)
        let denied = JellyfinAPI { _ in throw ServerTransport.HTTPFailure(status:401) }
        do { _ = try await denied.login(host,user:"demo",password:"bad");fatalError() }
        catch let e as ServerTransport.HTTPFailure { precondition(e.status == 401) }
        let login = try await auth.login(host,user:"demo",password:"")
        let renewed = try await auth.login(host,user:"demo",password:"")
        let api = JellyfinAPI { req in
            precondition(req.url?.scheme == "https" && req.url?.port == 8096)
            precondition(req.value(forHTTPHeaderField:"Authorization")!.contains("Token=\"grant\""))
            if req.url?.path == "/base/UserViews" {
                return Data(#"{"Items":[{"Id":"1","Name":"A","CollectionType":"music"},{"Id":"2","Name":"A","CollectionType":"music"},{"Id":"3","Name":"B","CollectionType":"movies"}]}"#.utf8)
            }
            let q = URLComponents(url:req.url!,resolvingAgainstBaseURL:false)!.queryItems!
            func param(_ name:String)->String? { q.first { $0.name == name }?.value }
            precondition(req.url?.path == "/base/Items" && param("userId") == "1" && param("parentId") != nil)
            let first = #"{"Id":"1","Name":"Song","AlbumId":"4","AlbumPrimaryImageTag":"a","ImageTags":{"Primary":"b"},"RunTimeTicks":21000000,"Container":"ogg","MediaStreams":[{"Type":"Audio","Codec":"flac","Channels":6}],"UserData":{"PlayCount":4}}"#
            let last = #"{"Id":"2","Name":"Song","ImageTags":{"Primary":"c"}}"#
            if param("ids") == "2" { return Data("{\"Items\":[\(last)]}".utf8) }
            if param("albumIds") == "4" { return Data("{\"Items\":[\(first)]}".utf8) }
            let offset = param("startIndex")!
            precondition(offset == "0" || offset == "2")
            let page = offset == "0" ? first+","+first : last
            return Data("{\"Items\":[\(page)],\"TotalRecordCount\":3}".utf8)
        }
        let choices = try await api.views(login)
        precondition(choices.count == 2)
        let a = login.library(choices[0]), b = login.library(choices[1])
        precondition(renewed.matches(a) && renewed.matches(b) && !renewed.matches(plex))
        for other in [MusicServer(endpoint:a.endpoint,account:"2",machine:"a",provider:.jellyfin,deviceID:a.deviceID),
                      MusicServer(endpoint:a.endpoint,account:"1",machine:"a",provider:.jellyfin,deviceID:"other"),
                      MusicServer(endpoint:plex.endpoint,account:"1",machine:"a",provider:.jellyfin,deviceID:a.deviceID)] {
            precondition(!renewed.matches(other))
        }
        precondition(a.group == b.group && a.id != plex.id && a.group != plex.group)
        let rows = try await api.catalog(a,token:login.token)
        let other = try await api.catalog(b,token:login.token)
        precondition(rows.count == 2 && rows[0].track.id != other[0].track.id)
        precondition(rows[0].cover == "4" && rows[1].cover == "2")
        let t = rows[0].track
        precondition(t.duration == 2.1 && t.serverFLAC && t.playCount == 4 && t.technical?.channels == 6)
        precondition(t.streamURL.directOnly && t.streamURL.extraServer && t.streamURL.serverGroup == a.group)
        for row in rows {
            let subset = try await api.catalog(a,token:login.token,album:row.album)
            precondition(subset.count == 1 && subset.first?.track.id == row.track.id)
        }
        let routes = ServerRoutes.shared
        let data = try JSONEncoder().encode(ServerSnapshot(server:a,songs:rows))
        precondition(!String(decoding:data,as:UTF8.self).contains("grant"))
        let copy = try JSONDecoder().decode(ServerSnapshot.self,from:data)
        routes.publish(copy,secret:"grant")
        routes.publish(ServerSnapshot(server:b,songs:other),secret:"sibling")
        for payload in [#"{"Items":[]}"#,#"{"Items":[],"TotalRecordCount":2}"#,
                        #"{"Items":[{"Id":"1","Name":"X"}],"TotalRecordCount":2}"#] {
            do { _ = try await JellyfinAPI { _ in Data(payload.utf8) }.catalog(a,token:"grant");fatalError() }
            catch is ServerFailure { precondition(routes.lookup(t.streamURL) != nil) }
        }
        routes.publish(copy,secret:"rotated")
        let route = routes.lookup(t.streamURL)!
        var req = try route.request()
        req.setValue(ServerMediaLoader.range(24,72),forHTTPHeaderField:"Range")
        let art = try routes.lookup(t.artworkURL!)!.request(art:true)
        precondition(req.url?.path == "/base/Audio/1/stream" && req.url?.query == "static=true")
        precondition(art.url?.path == "/base/Items/4/Images/Primary" && art.url?.query == "maxWidth=1024")
        precondition(req.value(forHTTPHeaderField:"Range") == "bytes=24-71" && (try? route.request(original:true)) == nil)
        for request in [req,art] {
            precondition(request.value(forHTTPHeaderField:"Authorization")!.contains("Token=\"rotated\""))
            precondition(!request.url!.absoluteString.contains("rotated"))
        }
        routes.remove(a.id)
        precondition(routes.lookup(t.streamURL) == nil && routes.lookup(other[0].track.streamURL) != nil)
        print("PASS legacy records, Jellyfin permissions, login, siblings, pagination, metadata, targeted refresh, fallback, routes, ranges and disconnect")
    }
}

extension ServerFixture {
    static func folders() async throws {
        let user = "Fixture User"
        let grant = try FolderGrant(user:user,password:"LocalFixture").encoded
        let smb = try MusicServer.network(#"\\127.0.0.1:15445\Music Share"#,smb:true,user:user)
        let same = try MusicServer.network("smb://127.0.0.1:15445/Music%20Share/",smb:true,user:user)
        let other = try MusicServer.network("smb://127.0.0.1:15445/Music Share/Test Artist",smb:true,user:user)
        precondition(smb.id == same.id && smb.id != other.id && smb.group == other.group)
        for address in ["https://host/../a","http://10.1.1.1/path","host:0","host:65536","host:",
                        "host?x","host#x","https://u:p@host","host/path/%2E%2e","host/%252e%252e"] {
            precondition((try? MusicServer.network(address,smb:false,user:user)) == nil)
        }
        let anon = try MusicServer.network("Host/Audio Files",smb:false,user:"")
        let src = try FolderSource(anon,FolderGrant(user:"",password:"").encoded)
        let request = try src.dav("",listing:true)
        precondition(request.value(forHTTPHeaderField:"Authorization") == nil && request.url?.scheme == "https")
        let base = request.url!
        let links = ["https://host/Audio%20Files/Track%201.flac","Song.mp3","/Audio%20Files/","../bad",
                     "/other/track","nested/child","https://elsewhere.invalid/song","//host:9999/Audio%20Files/song","a%2fb","%2e%2e"]
        let xml = "<multistatus>"+links.map {
            "<response><href>\($0)</href><propstat><prop><resourcetype/></prop><status>HTTP/1.1 200 OK</status></propstat></response>"
        }.joined()+"</multistatus>"
        let parsed = try DAVListing.parse(Data(xml.utf8),base:base)
        precondition(parsed.map(\.name) == ["Track 1.flac","Song.mp3"])
        precondition((try? DAVListing.parse(Data(("<!DOCTYPE test>"+xml).utf8),base:base)) == nil)
        let task = Task { try await src.scan(album:nil) { _ in try await Task.sleep(for:.seconds(5)); return [] } }
        task.cancel()
        do { _ = try await task.value; fatalError() } catch is CancellationError {}
        let root = try await src.scan(album:nil) { _ in
            [FolderEntry(name:"Cover.jpg",directory:false,size:13000000),FolderEntry(name:"01 Music.flac",directory:false,size:100)]
        }
        precondition(root[0].track.serverFLAC && root[0].cover == nil && root[0].album == ".")
        let snapshot = ServerSnapshot(server:anon,songs:root)
        let copy = try JSONDecoder().decode(ServerSnapshot.self,from:JSONEncoder().encode(snapshot))
        let url = root[0].track.streamURL
        precondition(url.directOnly && url.extraServer && copy.songs[0].track.streamURL == url)
        let routes = ServerRoutes.shared
        routes.publish(copy,secret:try src.grant.encoded)
        precondition(routes.lookup(url) != nil)
        routes.remove(anon.id)
        precondition(routes.lookup(url) == nil)
        print("PASS scoped folder identity, address validation, DAV confinement, cancellation, covers and restore")
        guard ProcessInfo.processInfo.environment["MEIKYO_FOLDER_FIXTURES"] == "1" else { return }
        if let port = ProcessInfo.processInfo.environment["MEIKYO_UNAVAILABLE_PORT"] {
            let offline = try MusicServer.network("smb://127.0.0.1:\(port)/Music Share",smb:true,user:user)
            do { _ = try await FolderSource(offline,grant).catalog(album:nil); fatalError("unavailable server") } catch {}
            var req = URLRequest(url:URL(string:"http://127.0.0.1:\(port)/")!)
            req.httpMethod = "PROPFIND"
            do { _ = try await ServerTransport.session.data(for:req); fatalError("unavailable server") } catch {}
            print("PASS unreachable endpoints")
        }
        let dav = try MusicServer.network("http://192.168.1.20:18091/",smb:false,user:user,allowHTTP:true)
        for server in [dav,smb] {
            do {
                let source = try FolderSource(server,grant)
                let bad = try FolderSource(server,FolderGrant(user:user,password:"incorrect").encoded)
                do { _ = try await fixtureScan(bad); fatalError("invalid login accepted") } catch {}
                let songs = try await fixtureScan(source)
                precondition(songs.count == 4 && Set(songs.map(\.track.id)).count == 4)
                precondition(Set(songs.compactMap(\.track.artworkURL)).count == 2)
                let first = songs.first { $0.track.trackNumber == 1 }!
                precondition(first.track.title == "Sample" && first.track.releaseYear == 2026 &&
                             first.track.artist == "Test Artist feat. Guest" && first.track.albumArtist == "Test Artist")
                let subset = try await fixtureScan(source,album:first.album)
                precondition(subset.count == 2 && subset.contains { $0.track.id == first.track.id })
                let route = ServerRoute(server:server,secret:grant,song:first)
                precondition((try? route.request(original:true)) == nil)
                let expected = Data((0..<64).map { UInt8(($0+80)%256) })
                if server.provider == .smb {
                    routes.publish(ServerSnapshot(server:server,songs:songs),secret:grant)
                    let asset = AVURLAsset(url:first.track.streamURL)
                    asset.resourceLoader.setDelegate(ServerMediaLoader.shared,queue:ServerMediaLoader.queue)
                    let tracks = try await asset.loadTracks(withMediaType:.audio)
                    guard let audio = tracks.first else { throw ServerFailure.invalid }
                    for start in [3,0] {
                        let reader = try AVAssetReader(asset:asset)
                        reader.timeRange = CMTimeRange(start:CMTime(seconds:Double(start),preferredTimescale:44100),
                                                       duration:CMTime(seconds:0.2,preferredTimescale:44100))
                        let output = AVAssetReaderTrackOutput(track:audio,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM])
                        reader.add(output)
                        guard reader.startReading(),output.copyNextSampleBuffer() != nil else { throw ServerFailure.invalid }
                        reader.cancelReading()
                    }
                    print("PASS SMB AVFoundation seek and decode")
                    routes.remove(server.id)
                    let cover = try await source.artwork(first.cover!)
                    precondition(cover == Data("cover".utf8))
                    try await source.withSMBFile(first.media!) { reader,size in
                        for offset:UInt64 in [131196,124] {
                            let bytes = try await reader.read(offset:offset,length:64)
                            precondition(bytes == expected)
                        }
                    }
                } else {
                    var req = try loopback(route.request())
                    req.setValue(ServerMediaLoader.range(124,188),forHTTPHeaderField:"Range")
                    let (data,response) = try await ServerTransport.session.data(for:req)
                    precondition((response as? HTTPURLResponse)?.statusCode == 206 && data == expected)
                    let cover = try await ServerTransport.data(loopback(route.request(art:true)))
                    precondition(cover == Data("cover".utf8))
                }
                print("PASS",server.provider.rawValue,"read-only fixture, bad credentials, listing, names, refresh, range and art")
            } catch {
                print("FAIL",server.provider.rawValue,String(describing:type(of:error)),(error as NSError).code)
                exit(1)
            }
        }
    }
    // Only the test harness swaps the private test origin for the isolated loopback listener.
    static func loopback(_ request:URLRequest) throws -> URLRequest {
        var local = request
        var c = URLComponents(url:request.url!,resolvingAgainstBaseURL:false)!
        c.host = "127.0.0.1"
        local.url = c.url
        return local
    }
    static func fixtureScan(_ source:FolderSource,album:String? = nil) async throws -> [ServerSong] {
        if source.server.provider == .smb { return try await source.catalog(album:album) }
        return try await source.scan(album:album) { path in
            let req = try source.dav(path,listing:true)
            precondition(req.value(forHTTPHeaderField:"Depth") == "1")
            let (data,response) = try await ServerTransport.session.data(for:loopback(req))
            guard (response as? HTTPURLResponse)?.statusCode == 207 else { throw ServerFailure.invalid }
            return try DAVListing.parse(data,base:req.url!)
        }
    }
}
