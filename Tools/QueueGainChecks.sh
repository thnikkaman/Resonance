#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
{
    sed -n '1,/^struct Album:/ { /^struct Album:/!p; }' Resonance/Models/Track.swift
    sed -n '/^enum QueueGainSelection {/,/^}/p; /^struct SongKey:/,/^}/ { /init?(_ t: RemoteTrackItem)/!p; }' Resonance/Services/LibraryStore.swift
    cat <<'SWIFT'
func song(_ title:String,_ path:String,disc:Int = 1) -> Track {
    Track(title:title,artist:"Artist",album:"Album",trackNumber:1,discNumber:disc,fileURL:URL(string:path))
}
let a = song("A","file:///A.flac")
let b = song("B","file:///B.wav")
let c = song("C","file:///C.flac")
let remote = "https://example.invalid/song"
var downloaded = b
downloaded.title = "Different title on server"
downloaded.fileURL = URL(string:remote)
let matched = song(" c ",remote)
let online = song("A",remote,disc:2)
let library = [a,b,c]
let queue = [b,a,matched,online,downloaded,b]
let groups = try QueueGainSelection.groups(queue:queue,library:library)
precondition(groups == [[b],[a],[c]])
let single = try QueueGainSelection.groups(queue:[downloaded],library:library)
precondition(single == [[b]])
let empty = try QueueGainSelection.groups(queue:[],library:library)
let missing = try QueueGainSelection.groups(queue:[online],library:library)
precondition(empty.isEmpty && missing.isEmpty)
print("PASS ReplayGain queue order, downloads, metadata, repeats, separate discs, empty and streaming-only queues")
SWIFT
} > "$work/main.swift"
swift "$work/main.swift"
