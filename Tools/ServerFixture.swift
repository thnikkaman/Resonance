@main struct ServerFixture {
    static func main() async throws {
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
