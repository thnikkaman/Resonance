import SwiftUI

struct SmartPlaylistSection: View {
    @EnvironmentObject private var store: SmartPlaylistStore
    @State private var draft: SmartList?
    @State private var confirmation: SmartList?
    var search = ""

    var body: some View {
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
                    if rows.isEmpty { Text("No matching tracks. Edit the rules or add music to your library.") }
                    else {
                        HStack {
                            Button("Play") { play(rows[0], in:rows) }
                            Button("Shuffle") { player.shuffleAndPlay(rows) }
                            Button("Add to Queue") { player.addToQueue(rows) }
                        }.buttonStyle(.bordered)
                    }
                } else { ProgressView("Finding matching tracks…") }
                Button("Refresh results") { refresh() }.disabled(tools != nil)
                Menu("Options") {
                    SmartPlaylistActions(list:list, draft:$draft, confirmation:$confirmation)
                }.menuOrder(.fixed)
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
                            .id(t.id)
                            .accessibilityHidden(true)
                            VStack(alignment:.leading) { Text(verbatim:t.title); Text(verbatim:t.artist+" · "+t.album).font(.caption) }
                        }
                    }.buttonStyle(.plain).contextMenu { SmartRating(track:t) }
                }.listRowBackground(MeiKyoMenuStyle.row)
            }
        }.modifier(MeiKyoMenuStyle()).navigationTitle(list.name).navigationBarTitleDisplayMode(.inline)
            .modifier(PlaylistSurface())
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
                let snapshot = store.snapshot(library,remote,player)
                let generation = request
                let definition = list
                let localRevision = library.browseRevision, remoteRevision = remote.browseRevisionForViews
                let worker = Task.detached(priority:.userInitiated) {
                    try definition.evaluate(snapshot.rows(source:definition.source))
                }
                let output = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, request == generation, let output else { return }
                guard (list.source == 2 || localRevision == library.browseRevision),
                      (list.source == 1 || (remoteRevision == remote.browseRevisionForViews && snapshot.scope == remote.smartScope))
                else { changed = true; return }
                scope = snapshot.scope
                rows = output
            }
            .onChange(of:remote.smartScope) { _,new in
                if list.source != 1 && rows != nil && new != scope { changed = true }
            }
            .onDisappear { tools?.cancel() }
    }
    private func play(_ track: Track,in tracks:[Track]) { player.play(track,in:tracks) }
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
    @EnvironmentObject private var store:SmartPlaylistStore
    @EnvironmentObject private var remote:RemoteLibraryStore
    @EnvironmentObject private var settings:AppSettings
    let track:Track
    var body: some View {
        Menu("Rate song") {
            ForEach(1...5,id:\.self) { stars in
                Button { rate(stars) } label: { Text(verbatim:String(repeating:"★",count:stars)) }
            }
            Button("Clear rating") { rate(0) }
        }
    }
    private func rate(_ value:Int) {
        store.rate(track,stars:value,scope:remote.smartScope)
        Task {
            do {
                if track.isRemote { try await remote.syncRating(track,stars:value,using:settings) }
                store.ratingNotice = String(localized:"Rating saved")
            } catch { store.ratingNotice = String(localized:"Rating saved on this phone. Server sync unavailable.") }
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
