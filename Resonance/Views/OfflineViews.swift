import SwiftUI

extension OfflineStore {
    func pinTitle(_ pin:OfflinePin) -> LocalizedStringKey {
        choices.pins[pin] == nil ? "Keep available offline" : "Stop keeping offline"
    }
}

struct OfflineConfirmation: ViewModifier {
    @ObservedObject var store: OfflineStore
    @State private var showing = false
    func body(content:Content) -> some View {
        content.onChange(of:store.confirmation) { _,pin in showing = pin != nil }
            .sheet(isPresented:$showing,onDismiss:{ store.confirmation = nil }) {
                VStack(spacing:20) {
                    Text("Enable automatic offline downloads for this server? Defaults to Wi-Fi only and 5 GB. Change these in Streaming Server → Offline Downloads.")
                    HStack {
                        Button("Cancel") { showing = false }
                        Spacer()
                        Button("OK") { store.enablePin() }
                    }.buttonStyle(.bordered)
                }.foregroundStyle(.white).tint(.white).padding(24)
                    .presentationBackground(MeiKyoMenuStyle.surface).presentationDetents([.medium,.large])
            }
    }
}

struct OfflinePinButton: View {
    @EnvironmentObject private var store: OfflineStore
    let pin: OfflinePin
    let name: String
    var body: some View {
        Button { store.toggle(pin,name:name) } label: {
            Label(store.pinTitle(pin),systemImage:store.choices.pins[pin] == nil ? "pin" : "pin.slash")
        }
    }
}

struct OfflineAlbumPin: View {
    @EnvironmentObject private var settings: AppSettings
    let album: RemoteAlbum
    var body: some View {
        if let first = album.tracks.first,
           let key = settings.streamBackend == .subsonic ? first.serverAlbumID : first.albumKey {
            OfflinePinButton(pin:.album(key),name:album.artist + " · " + album.title)
        }
    }
}

struct OfflineSettings: View {
    @EnvironmentObject private var store: OfflineStore
    @EnvironmentObject private var settings: AppSettings
    @State private var expanded = false
    @State private var managing = false

    private func binding<T>(_ key:WritableKeyPath<OfflineChoices,T>) -> Binding<T> {
        Binding(get:{ store.choices[keyPath:key] },set:{ new in store.update { $0[keyPath:key] = new } })
    }

    var body: some View {
        DisclosureGroup(isExpanded:$expanded) {
            VStack(alignment:.leading,spacing:14) {
                Toggle("Automatic offline downloads",isOn:binding(\.enabled))
                Text("Sync selected collections approximately every 6 hours. Original files stay in private app storage. Cleanup only removes automatic copies. Disabling sync keeps saved copies.")
                    .font(.caption).foregroundStyle(.secondary)
                if store.choices.enabled {
                    Toggle("Wi-Fi only",isOn:binding(\.wifi))
                    Toggle("Only while charging",isOn:binding(\.charging))
                    MeiKyoPicker("Storage limit",selection:binding(\.limit),options:[1,2,5,10,20,50,100].map { ("\($0) GB",$0) })
                    Toggle("Remove obsolete automatic downloads",isOn:binding(\.prune))
                    Button { managing = true } label: {
                        HStack {
                            Text("Manage offline collections")
                            Text(verbatim:"(\(store.choices.pins.count))")
                        }.frame(maxWidth:.infinity)
                    }
                    if store.status == .running {
                        Button("Cancel") { store.cancel() }
                    } else { Button("Sync now") { store.sync() } }
                    if let status = store.status { Text(verbatim:status.text).font(.callout) }
                }
                LabeledContent("Storage used",value:ByteCountFormatter.string(fromByteCount:store.catalog.used,countStyle:.decimal))
                LabeledContent("Last successful sync",value:store.choices.last?.formatted(date:.abbreviated,time:.shortened) ?? String(localized:"Never"))
            }.padding(.vertical,10).buttonStyle(.bordered)
        } label: { Label("Offline Downloads",systemImage:"arrow.down.circle").font(.headline) }
        .tint(settings.accentColor).padding(12)
        .background(settings.accentColor.opacity(expanded ? 0.14 : 0.06),in:RoundedRectangle(cornerRadius:14))
        .overlay { RoundedRectangle(cornerRadius:14).stroke(settings.accentColor.opacity(expanded ? 0.85 : 0.5)).allowsHitTesting(false) }
        .sheet(isPresented:$managing) { OfflineManager(store:store,scope:store.scope) }
        .onChange(of:store.scope) { _,_ in managing = false }
    }
}

private struct OfflineManager: View {
    @ObservedObject var store: OfflineStore
    let scope: String
    @Environment(\.dismiss) private var dismiss
    @State private var selected:[OfflinePin:String]
    let options:[OfflinePin]
    init(store:OfflineStore,scope:String) {
        self.store = store
        self.scope = scope
        let saved = store.choices.pins
        _selected = State(initialValue:saved)
        options = [.favorites] + saved.keys.filter { $0 != .favorites }.sorted { (saved[$0] ?? "") < (saved[$1] ?? "") }
    }
    var body:some View {
        NavigationStack {
            List(options,id:\.self) { pin in
                let title = pin == .favorites ? String(localized:"Streaming favorites") : store.choices.pins[pin] ?? ""
                Button { selected[pin] = selected[pin] == nil ? title : nil } label: {
                    HStack {
                        Text(verbatim:title)
                        Spacer()
                        Image(systemName:selected[pin] == nil ? "circle" : "checkmark.circle.fill")
                    }.contentShape(Rectangle())
                }.accessibilityAddTraits(selected[pin] == nil ? [] : .isSelected)
                    .listRowBackground(MeiKyoMenuStyle.row)
            }.modifier(MeiKyoMenuStyle())
                .navigationTitle("Manage offline collections").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("OK") {
                            if store.scope == scope { store.update { $0.pins = selected } }
                            dismiss()
                        }
                    }
                }
        }
    }
}

struct OfflineSongsLink: View {
    @EnvironmentObject private var store: OfflineStore
    var body:some View {
        if store.visible {
            NavigationLink { OfflineSongs() } label: { Label("Offline songs",systemImage:"arrow.down.circle") }
                .listRowBackground(MeiKyoMenuStyle.row)
        }
    }
}

private struct OfflineSongs: View {
    @EnvironmentObject private var store: OfflineStore
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var settings: AppSettings
    @State private var songs = [Track]()
    @State private var refresh = UUID()
    var body: some View {
        List {
            Section {
                if let first = songs.first {
                    HStack {
                        Button("Play") { player.play(first,in:songs) }
                        Button("Shuffle") { player.shuffleAndPlay(songs) }
                        Button("Add to Queue") { player.addToQueue(songs) }
                    }.buttonStyle(.bordered)
                } else { Text("No automatic downloads yet.") }
                Button("Refresh results") { store.restore() }
            }.listRowBackground(MeiKyoMenuStyle.row)
            ForEach(songs) { track in
                Button { player.play(track,in:songs) } label: {
                    HStack {
                        CachedPagerArtwork(source:nil,fallback:StreamingArtworkTrackQuery(artist:track.artist,albumArtist:track.albumArtist,album:track.album,title:track.title),
                                           data:nil,embedded:false,size:settings.libraryThumbnailSize.points).overlay { ServerRing(track:track,radius:8) }
                        VStack(alignment:.leading) {
                            Text(verbatim:track.title)
                            Text(verbatim:track.artist+" · "+track.album).font(.caption)
                        }
                    }
                }.buttonStyle(.plain).listRowBackground(MeiKyoMenuStyle.row)
                    .ratingAnchor(track.id).contextMenu { SmartRating(track:track) }
            }
        }.modifier(MeiKyoMenuStyle()).modifier(PlaylistSurface())
            .navigationTitle("Offline songs").navigationBarTitleDisplayMode(.inline)
            .contentMargins(.bottom,110,for:.scrollContent)
            .onReceive(store.$catalog) { _ in refresh = UUID() }
            .onChange(of:store.scope) { _,_ in songs = [] }
            .task(id:refresh) {
                let value = store.catalog
                let output = await Task.detached(priority:.userInitiated) { value.songs }.value
                if !Task.isCancelled { songs = output }
            }
    }
}
