import SwiftUI

struct SmartPlaylistSection: View {
    @EnvironmentObject private var store: SmartPlaylistStore
    @State private var draft: SmartList?
    @State private var confirmation: SmartList?
    var search = ""
    @Binding var showingRadio: Bool

    private func mixLabel(_ kind:MixKind) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(verbatim:kind.name).font(.headline)
            Text(verbatim:kind.subtitle).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
    }

    var body: some View {
        OfflineSongsLink()
        Section {
            Button { store.mixExpanded.toggle() } label: {
                HStack {
                    Label("Personalized Mixes",systemImage:"music.note.list")
                    Spacer()
                    Image(systemName:store.mixExpanded ? "chevron.up" : "chevron.down")
                }.font(.headline).contentShape(Rectangle())
            }
            if store.mixExpanded {
                ForEach(MixKind.allCases,id:\.self) { kind in
                    if search.isEmpty || kind.name.localizedCaseInsensitiveContains(search) {
                        if kind == .radio {
                            Button { showingRadio = true } label: { mixLabel(kind) }
                        } else {
                            NavigationLink { SmartResults(list:SmartList(),mix:PersonalizedMix(kind:kind)) }
                                label: { mixLabel(kind) }
                        }
                    }
                }
            }
        }.listRowBackground(MeiKyoMenuStyle.row)
        Section {
            Button { store.expanded.toggle() } label: {
                HStack {
                    Label("Smart Playlists", systemImage:"wand.and.stars")
                    Spacer()
                    Image(systemName: store.expanded ? "chevron.up" : "chevron.down")
                }.font(.headline).contentShape(Rectangle())
            }
            if store.expanded {
                Button { draft = SmartList() } label: { Label("New Smart Playlist",systemImage:"plus.circle.fill") }
                let custom = store.definitions.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                let lists = custom + SmartList.templates.map { store.overrides[$0.id] ?? $0 }
                ForEach(lists.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { list in
                    HStack {
                        NavigationLink { SmartResults(list:list) } label: {
                            VStack(alignment:.leading,spacing:4) {
                                Text(verbatim:list.name).font(.headline)
                                Text(verbatim:SmartLabels.sources[list.source]).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Menu { SmartPlaylistActions(list:list, draft:$draft, confirmation:$confirmation) } label: {
                            Image(systemName:"ellipsis.circle").frame(width:44,height:44)
                        }.menuOrder(.fixed).buttonStyle(.borderless).accessibilityLabel("Options")
                    }.contextMenu { SmartPlaylistActions(list:list, draft:$draft, confirmation:$confirmation) }
                }
            }
        }
        .listRowBackground(MeiKyoMenuStyle.row)
        .modifier(SmartPlaylistSheets(draft:$draft, confirmation:$confirmation))
    }
}

private struct SmartPlaylistSheets: ViewModifier {
    @EnvironmentObject private var store: SmartPlaylistStore
    @Binding var draft: SmartList?
    @Binding var confirmation: SmartList?
    var onSaved: (SmartList) -> Void = { _ in }
    var onRemoved: (SmartList, Bool) -> Void = { _, _ in }

    func body(content: Content) -> some View {
        content
        .sheet(item:$draft) { SmartEditor(list:$0, onSaved:onSaved) }
        .sheet(item:$confirmation) { item in
            let custom = store.definitions[item.id] != nil
            VStack(alignment:.leading,spacing:20) {
                Text(verbatim:item.name).font(.title2.bold())
                ScrollView {
                    if custom { Text("Delete this Smart Playlist? Your songs and regular playlists will stay in place.") }
                    else { Text("Restore the original name, library, rules, sort order and limit for this playlist? Your other playlists and music will stay unchanged.") }
                }
                HStack {
                    Button("Cancel") { confirmation = nil }
                    Spacer()
                    Button(custom ? "Delete Smart Playlist" : "Restore Defaults") {
                        store.remove(item.id)
                        onRemoved(item, custom)
                        confirmation = nil
                    }
                }.buttonStyle(.bordered)
            }.padding(24).foregroundStyle(.white).tint(.white)
                .presentationBackground(MeiKyoMenuStyle.surface).presentationDetents([.medium,.large])
        }
    }

}

private struct SmartPlaylistActions: View {
    @EnvironmentObject private var store: SmartPlaylistStore
    let list: SmartList
    @Binding var draft: SmartList?
    @Binding var confirmation: SmartList?

    var body: some View {
        Button("Edit Smart Playlist") { draft = list }
        Button("Duplicate Smart Playlist") {
            var copy = list
            copy.id = UUID()
            copy.name = String(format:String(localized:"Copy of %@"),list.name)
            draft = copy
        }
        if store.definitions[list.id] != nil {
            Button("Delete Smart Playlist",role:.destructive) { confirmation = list }
        } else { Button("Restore Defaults") { confirmation = list } }
    }
}

private struct SmartEditor: View {
    @EnvironmentObject private var store: SmartPlaylistStore
    @Environment(\.dismiss) private var dismiss
    @State var list: SmartList
    let onSaved: (SmartList) -> Void
    @State private var limit = ""
    @State private var rule: SmartRule?
    @State private var initialized = false
    private var parsedLimit: Int? { limit.isEmpty ? 0 : Int(limit) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Playlist name",text:$list.name)
                    choice("Library",$list.source,SmartLabels.sources)
                    choice("Match",Binding(get:{list.any ? 1 : 0},set:{list.any = $0 == 1}),SmartLabels.modes)
                    choice("Sort by",$list.order,SmartLabels.orders)
                    TextField("Limit (blank for unlimited)",text:$limit).keyboardType(.numberPad)
                    if (parsedLimit ?? -1) < 0 { Text("Check the value and range.") }
                }.listRowBackground(MeiKyoMenuStyle.row)
                Section {
                    ForEach(list.rules) { condition in
                        Button { rule = condition } label: {
                            HStack { Text(verbatim:condition.description); Spacer(); Image(systemName:"pencil") }
                        }
                    }
                    Button { rule = SmartRule(field:0) } label: { Label("Add Rule",systemImage:"plus.circle") }
                } header: { Text("Rules") } footer: {
                    Text("Dates use days ago. Exclusions always win. Without rules, all tracks in the selected library match.")
                }.listRowBackground(MeiKyoMenuStyle.row)
            }
            .modifier(MeiKyoMenuStyle()).scrollDismissesKeyboard(.interactively)
            .navigationTitle(Text(initialized && (store.definitions[list.id] != nil || SmartList.templates.contains { $0.id == list.id }) ? "Edit Smart Playlist" : "New Smart Playlist"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("Save") {
                        guard let parsedLimit else { return }
                        list.limit = parsedLimit
                        list.name = list.name.trimmingCharacters(in:.whitespacesAndNewlines)
                        store.save(list)
                        onSaved(list)
                        dismiss()
                    }.disabled(!list.valid || (parsedLimit ?? -1) < 0)
                }
            }
            .onAppear { if !initialized { initialized = true; limit = list.limit > 0 ? String(list.limit) : "" } }
            .sheet(item:$rule) { item in
                SmartRuleEditor(rule:item,existing:list.rules.contains { $0.id == item.id }) { updated in
                    if let i = list.rules.firstIndex(where: { $0.id == item.id }) {
                        if let updated { list.rules[i] = updated } else { list.rules.remove(at:i) }
                    } else if let updated { list.rules.append(updated) }
                }
            }
        }.preferredColorScheme(.dark)
    }
    private func choice(_ title:LocalizedStringKey,_ binding:Binding<Int>,_ labels:[String]) -> some View {
        Picker(title,selection:binding) {
            ForEach(labels.indices,id:\.self) { i in Text(verbatim:labels[i]).tag(i) }
        }
    }
}

private struct SmartRuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var rule: SmartRule
    let existing: Bool
    let apply: (SmartRule?)->Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Rules",selection:Binding(get:{rule.field},set:{ i in
                        rule = SmartRule(id:rule.id,field:i,value:i >= 16 ? "0" : "")
                    })) {
                        ForEach(SmartLabels.fields.indices,id:\.self) { i in Text(verbatim:SmartLabels.fields[i]).tag(i) }
                    }
                    Picker("Match",selection:Binding(get:{rule.comparison},set:{ i in
                        let option = SmartRule.comparisons[i]
                        rule.op = option.0
                        rule.excluded = option.1
                    })) {
                        ForEach(rule.choices,id:\.self) { i in Text(verbatim:SmartLabels.ops[i]).tag(i) }
                    }
                    if rule.field >= 16 {
                        Picker("Value",selection:$rule.value) {
                            ForEach(0..<2,id:\.self) { i in Text(verbatim:SmartLabels.flags[(rule.field-16)*2+i]).tag(String(i)) }
                        }
                    } else {
                        TextField("Value",text:$rule.value).keyboardType(rule.field < 6 ? .default : .decimalPad)
                        if rule.op == .RANGE { TextField("Through",text:$rule.upper).keyboardType(.decimalPad) }
                    }
                    if !rule.valid { Text("Check the value and range.").font(.caption) }
                    if existing { Button("Remove rule") { apply(nil); dismiss() } }
                }.listRowBackground(MeiKyoMenuStyle.row)
            }.modifier(MeiKyoMenuStyle())
                .navigationTitle(Text(existing ? "Edit rule" : "Add Rule")).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement:.confirmationAction) { Button("Save") { apply(rule); dismiss() }.disabled(!rule.valid) }
                }
        }.preferredColorScheme(.dark)
    }
}

private struct SmartResults: View {
    @State var list: SmartList
    var mix: PersonalizedMix? = nil
    @State private var rotation:RadioPlan?
    @State private var variation = 0
    @EnvironmentObject private var navigation:ResonanceLayerNavigation
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SmartList?
    @State private var confirmation: SmartList?
    @EnvironmentObject private var store:SmartPlaylistStore
    @EnvironmentObject private var library:LibraryStore
    @EnvironmentObject private var remote:RemoteLibraryStore
    @EnvironmentObject private var settings:AppSettings
    @EnvironmentObject private var player:PlayerController
    @State private var rows:[Track]?
    @State private var request = UUID()
    @State private var tools:Task<Void,Never>?
    @State private var progress = ""
    @State private var scope = ""
    @State private var changed = false

    var body: some View {
        List {
            Section {
                if changed { Text("Library changed. Reopen the playlist.") }
                else if let rows {
                    if rows.isEmpty {
                        if mix != nil { Text("No matches yet. Add music, play songs or rate some tracks.") }
                        else { Text("No matching tracks. Edit the rules or add music to your library.") }
                    }
                    else {
                        HStack {
                            Button("Play") { play(rows[0], in:rows) }
                            Button("Shuffle") {
                                if let rotation, let mix, let first = rows.randomElement() {
                                    player.startRadio(mix.seedArtist,plan:rotation,at:first,shuffle:true)
                                } else { player.shuffleAndPlay(rows) }
                            }
                            Button("Add to Queue") { player.addToQueue(rows) }
                        }.buttonStyle(.bordered)
                    }
                } else { ProgressView("Finding matching tracks…") }
                Button("Refresh results") {
                    if mix != nil { variation &+= 1 }
                    refresh()
                }.disabled(tools != nil)
                if let mix { OfflinePinButton(pin:.mix(mix),name:mix.title) }
                else if list.source != 1 { OfflinePinButton(pin:.smart(list.id),name:list.name) }
                if mix == nil {
                    Menu("Options") {
                        SmartPlaylistActions(list:list, draft:$draft, confirmation:$confirmation)
                    }.menuOrder(.fixed)
                }
            }.listRowBackground(MeiKyoMenuStyle.row)
            if list.source != 2 || settings.streamBackend == .subsonic {
                DisclosureGroup("Missing library data") {
                    Text("Uses indexed songs. Read missing local audio headers or load uncached album track lists only when needed. No music is downloaded.").font(.caption)
                    if tools == nil {
                        if list.source != 2 { Button("Read missing audio details") { run(false) } }
                        if list.source != 1 && settings.streamBackend == .subsonic {
                            Button("Load missing streaming tracks") { run(true) }
                        }
                    } else { Button("Cancel") { tools?.cancel() } }
                    if !progress.isEmpty { Text(verbatim:progress).font(.footnote) }
                }.listRowBackground(MeiKyoMenuStyle.row)
            }
            if let rows, !changed {
                ForEach(rows.indices,id:\.self) { i in
                    let t = rows[i]
                    Button { play(t,in:rows) } label: {
                        HStack {
                            let albumCover = t.isRemote ? nil : library.albumCover(t)
                            CachedPagerArtwork(
                                source: t.remoteArtworkSource,
                                fallback: t.localCoverQuery,
                                data: albumCover ?? t.artworkData,
                                embedded: albumCover == nil && t.artworkIsEmbedded,
                                size: settings.libraryThumbnailSize.points
                            )
                            .overlay { ServerRing(track:t,radius:8) }
                            .id(t.id)
                            .accessibilityHidden(true)
                            VStack(alignment:.leading) { Text(verbatim:t.title); Text(verbatim:t.artist+" · "+t.album).font(.caption) }
                        }
                    }.buttonStyle(.plain).ratingAnchor(t.id).contextMenu { SmartRating(track:t) }
                }.listRowBackground(MeiKyoMenuStyle.row)
            }
        }.modifier(MeiKyoMenuStyle()).navigationTitle(mix?.title ?? list.name).navigationBarTitleDisplayMode(.inline)
            .modifier(PlaylistSurface())
            .modifier(MixClearance())
            .modifier(SmartPlaylistSheets(draft:$draft, confirmation:$confirmation, onSaved:{ saved in
                // Saving a duplicate leaves the current results and queue intact.
                guard saved.id == list.id else { return }
                list = saved
                refresh()
            }, onRemoved:{ item, custom in
                if custom { dismiss() }
                else if let original = SmartList.templates.first(where: { $0.id == item.id }) {
                    list = original
                    refresh()
                }
            }))
            .task(id:request) {
                guard rows == nil else { return }
                if mix?.kind == .radio { await remote.prepareOfflineIndex(settings) }
                let snapshot = store.snapshot(library,remote,player)
                let generation = request
                let definition = list
                let localRevision = library.browseRevision, remoteRevision = remote.browseRevisionForViews
                let currentMix = mix, currentVariation = variation, now = Date()
                let worker = Task.detached(priority:.userInitiated) {
                    if let currentMix {
                        let station = currentMix.kind == .radio ? RadioStation.saved(currentMix.seedArtist) : nil
                        return try currentMix.plan(snapshot,variation:currentVariation,now:now,station:station)
                    }
                    return RadioPlan(tracks:try definition.evaluate(snapshot.rows(source:definition.source),now:now),pool:[])
                }
                let output = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, request == generation, let output else { return }
                guard (list.source == 2 || localRevision == library.browseRevision),
                      (list.source == 1 || (remoteRevision == remote.browseRevisionForViews && snapshot.scope == remote.smartScope))
                else { changed = true; return }
                scope = snapshot.scope
                rotation = mix?.kind == .radio ? output : nil
                rows = output.tracks
            }
            .onChange(of:remote.smartScope) { _,new in
                if list.source != 1 && rows != nil && new != scope { changed = true }
            }
            .onChange(of:store.ratingRevision) { _,_ in
                if navigation.layer == .root && !changed { refresh() }
            }
            .onDisappear { tools?.cancel() }
    }
    private func play(_ track: Track,in tracks:[Track]) {
        if let rotation, let mix { player.startRadio(mix.seedArtist,plan:rotation,at:track) }
        else { player.play(track,in:tracks) }
    }
    private func refresh() { changed = false; rows = nil; request = UUID() }
    private func run(_ streaming:Bool) {
        progress = String(localized:"Finding matching tracks…")
        tools = Task {
            defer { tools = nil }
            let report: (Int,Int,Int)->Void = { i,n,failed in
                progress = String(format:String(localized:"Checked %lld of %lld · Unavailable %lld"),Int64(i),Int64(n),Int64(failed))
            }
            do {
                if streaming { try await remote.loadMissingAlbums(using:settings,progress:report) }
                else { await store.readHeaders(library.tracks,progress:report) }
                if !Task.isCancelled { refresh() } else { progress = String(localized:"Canceled.") }
            } catch { progress = Task.isCancelled ? String(localized:"Canceled.") : String(localized:"Library changed. Reopen the playlist.") }
        }
    }
}

struct SmartRating: View {
    @EnvironmentObject private var store: SmartPlaylistStore
    @EnvironmentObject private var remote: RemoteLibraryStore
    let track: Track

    var body: some View {
        Button("Rate song") {
            store.ratingTarget = RatingTarget(track:track,scope:remote.smartScope,anchor:nil)
        }
    }
}

struct PlaylistSurface: ViewModifier {
    @EnvironmentObject private var navigation: ResonanceLayerNavigation
    func body(content:Content) -> some View {
        content.onAppear { navigation.playlistVisible = true }
            .onDisappear { if navigation.layer != .player { navigation.playlistVisible = false } }
    }
}

struct SmartRatingNotice: View {
    @ObservedObject var store:SmartPlaylistStore
    var body: some View {
        if let message = store.ratingNotice {
            Text(verbatim:message).font(.callout.bold()).foregroundStyle(.white)
                .padding().background(MeiKyoMenuStyle.surface,in:Capsule()).padding()
                .allowsHitTesting(false)
                .task(id:message) {
                    try? await Task.sleep(for:.seconds(3))
                    if !Task.isCancelled { store.ratingNotice = nil }
                }
        }
    }
}

private extension MixKind {
    static let names = [
        String(localized:"Daily Mix"),
        String(localized:"On Repeat"),
        String(localized:"Rediscover"),
        String(localized:"Deep Cuts"),
        String(localized:"Hidden Gems"),
        String(localized:"Favorites Mix"),
        String(localized:"Artist Radio")
    ]
    static let descriptions = [
        String(localized:"Familiar songs and new discoveries"),
        String(localized:"Often played and heard in the past 30 days"),
        String(localized:"Last heard at least 90 days ago"),
        String(localized:"Rarely played songs by artists you enjoy"),
        String(localized:"Unplayed music from your library"),
        String(localized:"Favorites and songs rated 4 or 5 stars"),
        String(localized:"Choose an artist to mix with similar genres")
    ]
    var name:String { Self.names[rawValue] }
    var subtitle:String { Self.descriptions[rawValue] }
}

private extension PersonalizedMix {
    var title:String { kind == .radio ? kind.name + " · " + seedArtist : kind.name }
}

private struct MixClearance: ViewModifier {
    @Environment(\.alphabetPlayerBounds) private var bounds
    func body(content: Content) -> some View {
        content.contentMargins(.bottom, bounds?.lowerBound == 0 ? 110 : 32, for:.scrollContent)
            .contentMargins(.top, (bounds?.lowerBound ?? 0) > 0 ? 172 : 0, for:.scrollContent)
    }
}

struct MixNavigation: ViewModifier {
    @Binding var showingRadio: Bool
    @State private var selected: String?
    @State private var setup: RadioRequest?
    @State private var destination: PersonalizedMix?

    func body(content: Content) -> some View {
        content.modifier(MixClearance())
            .sheet(isPresented:$showingRadio,onDismiss:{
                if let selected {
                    if RadioStation.saved(selected) != nil { destination = PersonalizedMix(kind:.radio,seedArtist:selected) }
                    else { setup = RadioRequest(seed:selected,edit:true) }
                }
                selected = nil
            }) {
                RadioPicker { selected = $0 }
                    .presentationDetents([.height(520),.large])
                    .presentationBackground(MeiKyoMenuStyle.surface)
            }
            .modifier(RadioLaunch(request:$setup))
            .navigationDestination(item:$destination) { mix in
                SmartResults(list:SmartList(),mix:mix)
            }
    }
}

private struct RadioPicker: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var remote: RemoteLibraryStore
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var radioPlayer:PlayerController
    @EnvironmentObject private var pickerSettings:AppSettings
    @State private var artists: [RadioArtist]?
    @State private var query = ""
    @FocusState private var focused: Bool
    var adding = false
    let choose: (String) -> Void

    private struct Revision: Hashable {
        let local: Int
        let remote: Int
        let scope: String
    }
    private var revision: Revision {
        Revision(local:library.browseRevision,remote:remote.browseRevisionForViews,scope:remote.smartScope)
    }
    var body: some View {
        VStack(spacing:12) {
            Text(verbatim:adding ? String(localized:"Add Artists") : MixKind.radio.name).font(.headline)
            HStack {
                TextField("Search artists",text:$query)
                    .focused($focused).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .submitLabel(.search).onSubmit { focused = false }
                if !query.isEmpty {
                    Button { query = ""; focused = true } label: {
                        Image(systemName:"xmark.circle.fill").frame(width:44,height:44)
                    }.accessibilityLabel("Clear search")
                }
            }.padding(.leading,12).frame(minHeight:46)
                .foregroundStyle(.black).tint(MeiKyoMenuStyle.surface).environment(\.colorScheme,.light)
                .background(.white,in:RoundedRectangle(cornerRadius:10))
            if let artists {
                let matches = RadioArtist.matches(artists,query:query)
                if artists.isEmpty { Text("No matches yet. Add music, play songs or rate some tracks.") }
                else if matches.isEmpty { Text("No matching artists") }
                else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing:0) {
                                ForEach(matches) { artist in
                                    Button { choose(artist.name); dismiss() } label: {
                                        Text(verbatim:artist.name).lineLimit(1)
                                            .frame(maxWidth:.infinity,minHeight:48,maxHeight:48,alignment:.leading)
                                            .contentShape(Rectangle())
                                    }.id(artist.id)
                                }
                            }
                        }.frame(maxHeight:336).scrollDismissesKeyboard(.interactively)
                            .onChange(of:query) { _,_ in
                                if let first = matches.first { proxy.scrollTo(first.id,anchor:.top) }
                            }
                    }
                }
            } else { ProgressView("Finding matching tracks…") }
            Button("Cancel") { dismiss() }.frame(minHeight:44)
        }
        .padding(16).foregroundStyle(.white).tint(.white).buttonStyle(.plain)
        .task(id:revision) {
            artists = nil
            await remote.prepareOfflineIndex(pickerSettings)
            let current = revision, snapshot = radioPlayer.smartLists.snapshot(library,remote,radioPlayer)
            let worker = Task.detached(priority:.userInitiated) {
                let music = try snapshot.rows(source:0,mixing:true).filter { !$0.book && !$0.genres.contains(where:RadioArtist.isBook) }
                return try RadioArtist.index(local:music.map(\.track),remote:[])
            }
            let result = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, current == revision else { return }
            artists = result
        }
    }
}

struct SongHeart: View {
    let track: Track?
    @EnvironmentObject private var store: SmartPlaylistStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var remote: RemoteLibraryStore
    @EnvironmentObject private var settings: AppSettings
    @State private var syncing = false

    var body: some View {
        let item = track.flatMap { remote.playerItem($0) }
        let favorite = item?.isFavorite ?? (track.map { !$0.isRemote && library.isFavorite($0) } ?? false)
        GeometryReader { proxy in
            let anchor = proxy.frame(in:.global)
            Image(systemName:favorite ? "heart.fill" : "heart")
                .font(.system(size:22)).foregroundStyle(settings.accentColor)
                .frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
                .gesture(LongPressGesture().exclusively(before:TapGesture()).onEnded { action in
                    switch action {
                    case .first: rate(anchor)
                    case .second: toggle(item)
                    }
                })
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(favorite ? Text("Remove from Favorites. Touch and hold to rate song.") : Text("Add to Favorites. Touch and hold to rate song."))
                .accessibilityAction { toggle(item) }
                .accessibilityAction(named:Text("Rate song")) { rate(anchor) }
        }.frame(width:44,height:36).disabled(track == nil)
    }

    private func rate(_ anchor:CGRect) {
        guard var track else { return }
        // A restored queue can lack the transient provider ID.
        if track.isRemote && track.replayGainSourceID == nil {
            track.replayGainSourceID = remote.playerItem(track)?.sourceID
        }
        store.ratingTarget = RatingTarget(track:track,scope:remote.smartScope,anchor:anchor)
    }

    private func toggle(_ item:RemoteTrackItem?) {
        guard let track, !syncing else { return }
        if let item {
            let scope = remote.smartScope
            syncing = true
            Task {
                defer { syncing = false }
                guard scope == remote.smartScope else { return }
                let ok = await remote.toggleFavorite(item,using:settings)
                guard scope == remote.smartScope else { return }
                if !ok { store.ratingNotice = String(localized:"Favorite changed on this phone. Server sync failed.") }
                else { announce(!item.isFavorite) }
            }
        } else if track.fileURL?.isFileURL == true || (!track.isRemote && track.replayGainSourceID == nil) {
            library.toggleFavorite(track)
            announce(library.isFavorite(track))
        }
    }
    private func announce(_ favorite:Bool) {
        store.ratingNotice = favorite ? String(localized:"Added to Favorites") : String(localized:"Removed from Favorites")
    }
}

private struct RatingRowBounds: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value:inout Anchor<CGRect>?,nextValue:()->Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}
private struct RatingAnchor: ViewModifier {
    @EnvironmentObject private var store: SmartPlaylistStore
    let id: UUID
    func body(content: Content) -> some View {
        let active = store.ratingTarget?.track.id == id && store.ratingTarget?.anchor == nil
        content.anchorPreference(key:RatingRowBounds.self,value:.bounds) { active ? $0 : nil }
    }
}
extension View {
    func ratingAnchor(_ id:UUID) -> some View { modifier(RatingAnchor(id:id)) }
}

struct RatingPresentation: ViewModifier {
    @EnvironmentObject private var store: SmartPlaylistStore
    @EnvironmentObject private var remote: RemoteLibraryStore
    @EnvironmentObject private var settings: AppSettings

    func body(content:Content) -> some View {
        content.accessibilityHidden(store.ratingTarget != nil)
            .overlayPreferenceValue(RatingRowBounds.self) { row in
                if let target = store.ratingTarget {
                    GeometryReader { proxy in
                        let anchor = target.anchor.map {
                            $0.offsetBy(dx:-proxy.frame(in:.global).minX,dy:-proxy.frame(in:.global).minY)
                        } ?? row.map { proxy[$0] }
                        let rating = store.history[SmartPlaylistStore.key(target.track,scope:target.scope)]?.rating
                            ?? remote.playerItem(target.track)?.userRating ?? 0
                        let width = min(256,max(1,proxy.size.width - 16))
                        let height: CGFloat = rating > 0 ? 132 : 88
                        let point = position(anchor,size:proxy.size,width:width,height:height)
                        Color.black.opacity(0.22).ignoresSafeArea().onTapGesture { store.ratingTarget = nil }
                        VStack(spacing:4) {
                            Text(verbatim:target.track.title).font(.system(size:14,weight:.bold))
                                .lineLimit(1).truncationMode(.tail).frame(height:20)
                            HStack(spacing:0) {
                                ForEach(1...5,id:\.self) { n in
                                    Button { save(n,target) } label: {
                                        Image(systemName:n <= rating ? "star.fill" : "star")
                                            .font(.system(size:30))
                                            .foregroundStyle(Color(red:1,green:213/255,blue:79/255))
                                            .frame(maxWidth:.infinity,minHeight:48).contentShape(Rectangle())
                                    }
                                    .accessibilityLabel(Text(verbatim:String(localized:"Rate song") + " \(n) / 5"))
                                }
                            }.environment(\.layoutDirection,.leftToRight).frame(height:48)
                            if rating > 0 {
                                Button("Clear rating") { save(0,target) }.frame(height:40)
                            }
                        }
                        .buttonStyle(.plain).foregroundStyle(.white).padding(8).frame(width:width)
                        .background(MeiKyoMenuStyle.surface,in:RoundedRectangle(cornerRadius:14))
                        .overlay { RoundedRectangle(cornerRadius:14).strokeBorder(.white,lineWidth:1) }
                        .position(point)
                        .accessibilityAction(.escape) { store.ratingTarget = nil }
                    }.onChange(of:remote.smartScope) { _,_ in store.ratingTarget = nil }
                }
            }
    }

    private func position(_ anchor:CGRect?,size:CGSize,width:CGFloat,height:CGFloat) -> CGPoint {
        guard let anchor, anchor.intersects(CGRect(origin:.zero,size:size)) else {
            return CGPoint(x:size.width/2,y:size.height/2)
        }
        let x = min(size.width-width/2-8,max(width/2+8,anchor.midX))
        let y = anchor.minY >= height+8 ? anchor.minY-height/2-8 : anchor.maxY+height/2+8
        return CGPoint(x:x,y:max(height/2,min(size.height-height/2,y)))
    }

    private func save(_ stars:Int,_ target:RatingTarget) {
        store.ratingTarget = nil
        guard remote.smartScope == target.scope else { return }
        let track = target.track
        store.rate(track,stars:stars,scope:target.scope)
        store.ratingNotice = String(localized:"Rating saved")
        guard track.isRemote || (track.fileURL?.isFileURL != true && track.replayGainSourceID != nil) else { return }
        Task {
            guard remote.smartScope == target.scope else { return }
            do { try await remote.syncRating(track,stars:stars,using:settings) }
            catch {
                if remote.smartScope == target.scope,
                   store.history[SmartPlaylistStore.key(track,scope:target.scope)]?.rating == stars {
                    store.ratingNotice = String(localized:"Rating saved on this phone. Server sync unavailable.")
                }
            }
        }
    }
}

struct RadioRequest: Identifiable {
    let id = UUID()
    let seed:String
    var edit = false
    var session:UUID?
    var remoteArtist:RemoteArtist?
}

func radioTitle(_ seed:String) -> String {
    String(format:String(localized:"%1$@ Radio"),seed)
}

struct ArtistRadioButton: View {
    let seed:String
    var remoteArtist:RemoteArtist?
    @EnvironmentObject private var settings:AppSettings
    @State private var request:RadioRequest?
    var body:some View {
        ResonanceHeroMenuLabel(title:"Radio",systemImage:"antenna.radiowaves.left.and.right",tint:settings.accentColor,prominent:false)
        .gesture(LongPressGesture(minimumDuration:0.45).exclusively(before:TapGesture()).onEnded { action in
            switch action {
            case .first: edit()
            case .second: start()
            }
        })
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("Radio")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { start() }
        .accessibilityAction(named:"Edit Radio") { edit() }
        .modifier(RadioLaunch(request:$request))
    }
    private func start() { request = RadioRequest(seed:seed,remoteArtist:remoteArtist) }
    private func edit() { request = RadioRequest(seed:seed,edit:true,remoteArtist:remoteArtist) }
}

struct RadioLaunch: ViewModifier {
    @Binding var request:RadioRequest?
    @State private var editor:RadioRequest?
    @EnvironmentObject private var player:PlayerController
    @EnvironmentObject private var library:LibraryStore
    @EnvironmentObject private var remote:RemoteLibraryStore
    @EnvironmentObject private var settings:AppSettings
    func body(content:Content) -> some View {
        content.sheet(item:$editor) { item in
            RadioEditor(item:item).presentationBackground(.clear)
        }.task(id:request?.id) {
            guard let item = request else { return }
            defer { if request?.id == item.id { request = nil } }
            let scope = remote.offlineScope(settings)
            let token = player.radioSession
            await remote.prepareOfflineIndex(settings)
            if let artist = item.remoteArtist { await remote.prepareRadioArtist(artist,settings:settings) }
            guard !Task.isCancelled, scope == remote.offlineScope(settings) else { return }
            guard !item.edit, let saved = RadioStation.saved(item.seed) else { editor = item; return }
            let snapshot = player.smartLists.snapshot(library,remote,player)
            let mix = PersonalizedMix(kind:.radio,seedArtist:item.seed)
            let worker = Task.detached(priority:.userInitiated) {
                try mix.plan(snapshot,variation:Int.random(in:1...Int.max),now:Date(),station:saved)
            }
            let result = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, token == player.radioSession, scope == remote.offlineScope(settings) else { return }
            if let result, let first = result.tracks.first { player.startRadio(item.seed,plan:result,at:first) }
            else { editor = item }
        }
    }
}

private extension RadioLevel {
    var label:LocalizedStringKey {
        switch self {
        case .preferred: "Preferred"
        case .included: "Included"
        case .excluded: "Excluded"
        }
    }
}

private struct RadioEditor:View {
    let item:RadioRequest
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var player:PlayerController
    @EnvironmentObject private var library:LibraryStore
    @EnvironmentObject private var remote:RemoteLibraryStore
    @EnvironmentObject private var settings:AppSettings
    @State private var draft = RadioStation(choices:[])
    @State private var recommendations:[RadioChoice]?
    @State private var adding = false
    @State private var target:RadioChoice?
    @State private var reset = false
    @State private var invalid = false
    @State private var saving = false
    @State private var scrollID:String?
    private let teal = Color(red:0,green:0.4,blue:0.6)
    private var suggestions:[RadioChoice] {
        let known = Set(draft.choices.map(\.id))
        return Array((recommendations ?? []).lazy.filter { !known.contains($0.id) }.prefix(12))
    }
    private func row(_ choice:RadioChoice, suggestion:Bool = false) -> some View {
        Button { target = choice } label: {
            HStack {
                Text(verbatim:choice.name).multilineTextAlignment(.leading)
                Spacer()
                if suggestion { Image(systemName:"plus").accessibilityLabel("Add Artists") }
                else {
                    Text(choice.level.label).font(.caption.bold()).padding(.horizontal,10).padding(.vertical,7)
                        .foregroundStyle(choice.level == .preferred ? teal : .white)
                        .background(choice.level == .preferred ? Color.white :
                            choice.level == .included ? Color(red:0,green:0.52,blue:0.8) : Color(red:0,green:0.22,blue:0.34),in:Capsule())
                }
            }.frame(minHeight:46).contentShape(Rectangle())
        }.id(choice.id)
    }
    private func add(_ name:String,level:RadioLevel? = nil) {
        draft.put(name,level:level)
        invalid = false
        scrollID = RadioArtist.key(name)
    }
    private var list:some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:6) {
                    Text("Choose which artists belong in this station.")
                    Text("Tap an artist to change how often they play.").font(.callout)
                    ForEach(draft.choices) { choice in row(choice) }
                    if !suggestions.isEmpty {
                        Text("Suggestions").font(.headline).padding(.top,10)
                        ForEach(suggestions) { choice in row(choice,suggestion:true) }
                    }
                    Button("Reset Recommendations") { reset = true }.frame(minHeight:44)
                }
            }.onChange(of:scrollID) { _,id in
                if let id { withAnimation { proxy.scrollTo(id,anchor:.center) }; scrollID = nil }
            }
        }
    }
    var body:some View {
        VStack(spacing:8) {
            Text(verbatim:radioTitle(item.seed)).font(.title2.bold()).multilineTextAlignment(.center)
            if recommendations == nil { ProgressView().frame(maxHeight:.infinity) }
            else {
                list
                if invalid { Text("Choose at least one artist with playable music.").accessibilityAddTraits(.isStaticText) }
                Button("Add Artists") { adding = true }.frame(minHeight:44)
                Button { saving = true } label: {
                    Text(item.session == nil ? LocalizedStringKey("Save & Play Radio") : "Save Changes")
                        .bold().foregroundStyle(teal).frame(maxWidth:.infinity,minHeight:48)
                        .background(.white,in:RoundedRectangle(cornerRadius:14))
                }
            }
            Button("Cancel") { dismiss() }.frame(minHeight:44)
        }.disabled(saving).buttonStyle(.plain).foregroundStyle(.white).tint(.white)
            .padding(18).background(teal,in:RoundedRectangle(cornerRadius:24))
            .overlay(RoundedRectangle(cornerRadius:24).stroke(.white,lineWidth:1)).padding(10)
            .sheet(isPresented:$adding) {
                RadioPicker(adding:true) { add($0) }.presentationBackground(teal)
            }
            .sheet(item:$target) { choice in
                VStack {
                    Text(verbatim:choice.name).font(.headline)
                    ForEach([RadioLevel.preferred,.included,.excluded],id:\.rawValue) { level in
                        let selected = draft.choices.first(where:{ $0.id == choice.id })?.level == level
                        Button { add(choice.name,level:level); target = nil } label: {
                            HStack {
                                Text(level.label)
                                Spacer()
                                if selected { Image(systemName:"checkmark") }
                            }.frame(minHeight:48).contentShape(Rectangle())
                        }.accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    Button("Cancel") { target = nil }.frame(minHeight:44)
                }.buttonStyle(.plain).padding(24).foregroundStyle(.white)
                    .presentationBackground(teal).presentationDetents([.medium,.large])
            }
            .alert("Reset this list to the original recommendations? Changes take effect when you save.",isPresented:$reset) {
                Button("Reset Recommendations") {
                    draft = RadioStation(choices:Array((recommendations ?? []).prefix(7)))
                    invalid = false
                }
                Button("Cancel",role:.cancel) {}
            }
            .task {
                let snapshot = player.smartLists.snapshot(library,remote,player), seed = item.seed
                let worker = Task.detached(priority:.userInitiated) { try RadioStation.recommendations(seed,snapshot:snapshot) }
                let rows = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, let rows else { return }
                recommendations = rows
                draft = RadioStation.saved(seed) ?? RadioStation(choices:Array(rows.prefix(7)))
            }
            .task(id:saving) { if saving { await save() } }
    }

    private func save() async {
        defer { saving = false }
        let snapshot = player.smartLists.snapshot(library,remote,player), station = draft
        let mix = PersonalizedMix(kind:.radio,seedArtist:item.seed)
        let scope = remote.offlineScope(settings)
        let worker = Task.detached(priority:.userInitiated) {
            try mix.plan(snapshot,variation:Int.random(in:1...Int.max),now:Date(),station:station)
        }
        let plan = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled, scope == remote.offlineScope(settings) else { return }
        guard let plan, let first = plan.tracks.first else { invalid = true; return }
        if let session = item.session {
            while player.radioSession == session && player.radioTransitioning {
                try? await Task.sleep(for:.milliseconds(150))
                guard !Task.isCancelled else { return }
            }
            guard player.updateRadio(plan,session:session) else { dismiss(); return }
        } else { player.startRadio(item.seed,plan:plan,at:first) }
        station.save(item.seed)
        dismiss()
    }
}
