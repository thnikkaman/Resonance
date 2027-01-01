// Run from the repository root on macOS. All requests are intercepted locally.
// { sed -n '1,/^struct UserPlaylist:/{ /^struct UserPlaylist:/!p; }' Resonance/Models/Track.swift; cat Resonance/Services/ArtworkSearchService.swift Tools/ArtworkSearchFixture.swift; } | swift -
import Foundation

final class ArtworkFixtureProtocol: URLProtocol {
    static let lock = NSLock()
    static var times: [String:[Date]] = [:]
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        var status = 200
        var headers = ["Cache-Control": "no-store"]
        var body = #"{"release-groups":[]}"#
        if url.host == "musicbrainz.org" {
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "query" }!.value!
            let name = String(query.dropFirst(8).dropLast())
            let count = Self.lock.withLock {
                Self.times[name, default: []].append(Date())
                return Self.times[name]!.count
            }
            switch name {
            case "Busy" where count == 1:
                status = 503
                headers["Retry-After"] = "2"
            case "Limited" where count == 1: status = 429
            case "Unavailable": status = 503
            case "Invalid": status = 400
            case "Absent", "Broken", "Partial", "Busy", "Limited":
                let ids = name == "Partial" ? ["Broken", "OK"] : [name]
                let groups = ids.map { ["id": $0, "title": "Example"] }
                body = String(decoding: try! JSONSerialization.data(withJSONObject: ["release-groups": groups]), as: UTF8.self)
            default: break
            }
        } else {
            precondition(url.host == "coverartarchive.org")
            switch url.lastPathComponent {
            case "Absent": status = 404
            case "Broken": status = 503
            default: body = #"{"images":[{"id":1,"front":true,"image":"https://example.invalid/img"}]}"#
            }
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

precondition(URLProtocol.registerClass(ArtworkFixtureProtocol.self))
func checkSearch(_ name: String, expected: Int?) async {
    let result = try? await ArtworkSearchService.searchMusicBrainzArchive(artist: name, album: "")
    precondition(result?.count == expected, "Unexpected result for \(name)")
}

Task {
    await checkSearch("Busy", expected: 1)
    await checkSearch("Limited", expected: 1)
    await withTaskGroup(of: Void.self) { tasks in
        for (name, expected) in [("None", 0), ("Absent", 0), ("Broken", nil), ("Partial", 1), ("Invalid", nil)] {
            tasks.addTask { await checkSearch(name, expected: expected) }
        }
    }
    let cancelled = Task { await checkSearch("Cancelled", expected: nil) }
    cancelled.cancel()
    await cancelled.value
    await checkSearch("Unavailable", expected: nil)
    let times = ArtworkFixtureProtocol.lock.withLock { ArtworkFixtureProtocol.times }
    precondition(times["Cancelled"] == nil && times["Invalid"]?.count == 1)
    precondition(times["Unavailable"]?.count == 3 && times["Limited"]?.count == 2)
    let busy = times["Busy"]!
    precondition(busy.count == 2 && busy[1].timeIntervalSince(busy[0]) >= 1.98)
    let starts = times.values.flatMap { $0 }.sorted()
    for (a, b) in zip(starts, starts.dropFirst()) { precondition(b.timeIntervalSince(a) >= 0.98) }
    print("PASS retries, Retry-After, pacing, cancellation, empty results, absent covers, partial success and outages")
    exit(0)
}
dispatchMain()
