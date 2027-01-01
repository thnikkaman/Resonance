import Foundation
enum MetadataReader { static let supportedExtensions: Set<String> = ["flac"] }
struct Track {
    var id = UUID()
    var artist = "Alpha", albumArtist = "Alpha", album = "Greatest Hits", title = "夜"
    var trackNumber = 3, discNumber = 1, releaseYear = 2024
    var fileURL: URL?
}
struct RemoteTrackItem {
    var id = UUID()
    var artist = "Alpha", albumArtist = "Alpha", album = "Greatest Hits", title = "夜"
    var trackNumber = 3, discNumber = 1, releaseYear = 2024
    var sourceID: String? = "one"
    var originalFileName: String? = "03 – 夜.FLAC"
}

@main struct Check {
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
        let fm = FileManager.default
        let bytes = try Data(contentsOf: root.appendingPathComponent("source.flac"))
        let leaf = "03 – 夜.FLAC"
        precondition(remoteOriginalFileName(fromPath: "A\\B\\03%20–%20夜.FLAC") == leaf)
        precondition(remoteOriginalFileName(fromPath: "A/%2520.flac") == "%20.flac")
        for bad in ["", ".", "..", "x%2Fy.flac", "a%5Cb.flac", "x%00.flac", "file.txt", "dir/"] {
            precondition(remoteOriginalFileName(fromPath: bad) == nil)
        }
        let target = root.appendingPathComponent(leaf)
        let stage = root.appendingPathComponent("a.part")
        try Data("old".utf8).write(to: target)
        let consent = LocalCopies.Identity(target)!
        let length = Int64(bytes.count)
        for (status, mime, count, size, accepted) in [(200,"audio/flac",length,length,true),
            (206,"audio/flac",length,length,false),(200,"application/json",length,length,false),
            (200,"audio/flac",length-1,length,false),(200,"audio/flac",length,length+1,false),
            (200,"text/xml",length,length,false),(200,"audio/flac",0,0,false)] {
            let response = HTTPURLResponse(url: URL(string:"https://fixture.invalid/download.view")!, statusCode:status,
                                          httpVersion:nil, headerFields:["Content-Type":mime,"Content-Length":String(length)])!
            precondition(OriginalAudio.valid(response, bytes: count, catalog: size) == accepted)
        }
        try bytes.write(to: stage)
        do { try OriginalAudio.commit(stage,target,consent:nil); fatalError("overwrote without consent") } catch {}
        precondition(LocalCopies.Identity(target) == consent)
        try bytes.write(to: stage)
        try OriginalAudio.commit(stage,target,consent:consent)
        try Data([1]).write(to: stage)
        do { try OriginalAudio.commit(stage,target,consent:consent); fatalError("stale consent") } catch {}
        let row = RemoteTrackItem()
        let a = Track(fileURL:target)
        var b = a
        b.artist = "Beta"
        b.albumArtist = "Beta"
        var guest = a
        guest.artist = "Guest"
        let groups = Dictionary(grouping: [a,a,b,b,guest], by: LibraryBrowseGrouping.mixedArtistAlbumIdentity)
        precondition(groups.values.map(\.count).sorted() == [2,3])
        func plan(_ local: [Track]) -> Planner.Plan { Planner.plan([row,row],local:local,root:root) }
        precondition(plan([a]).present == 1)
        var other = a
        other.trackNumber = 4
        precondition(plan([other]).tracks.count == 1)
        other.trackNumber = 0
        precondition(plan([other]).present == 1)
        other.discNumber = 2
        precondition(plan([other]).tracks.count == 1)
        let folder = root.appendingPathComponent("Alpha/Greatest Hits")
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        let path = folder.appendingPathComponent(leaf)
        let copy = Track(fileURL:path)
        precondition(plan([copy]).tracks.count == 1)
        try bytes.write(to:path)
        precondition(plan([]).conflicts == 1 && plan([copy]).occupied.count == 1)
        let alias = root.appendingPathComponent("alias.flac")
        try fm.linkItem(at:target,to:alias)
        let local = [a,copy,Track(fileURL:alias),Track(fileURL:stage)]
        let review = try LocalCopies.review(local)
        precondition(review.groups.count == 1 && review.groups[0].copies.count == 2)
        precondition(LocalCopies.remove(review.groups,selected:[a.id,copy.id]).isEmpty)
        try Data([2]).write(to:path)
        precondition(LocalCopies.remove(review.groups,selected:[copy.id]).isEmpty)
        try bytes.write(to:path)
        let fresh = try LocalCopies.review([a,copy])
        try fm.removeItem(at:path)
        precondition(LocalCopies.remove(fresh.groups,selected:[a.id]).isEmpty)
        try bytes.write(to:path)
        let verified = try LocalCopies.review([a,copy])
        precondition(LocalCopies.remove(verified.groups,selected:[copy.id]) == [copy.id])
        let job = Task.detached { try LocalCopies.review(local) }
        job.cancel()
        do { _ = try await job.value; fatalError("ignored cancellation") } catch is CancellationError {}
        print("PASS original bytes, album collisions, preflight, protected replacement and duplicate review")
    }
}
