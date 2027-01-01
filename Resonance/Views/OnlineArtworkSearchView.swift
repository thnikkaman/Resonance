import SwiftUI

private enum OnlineArtworkProviderNotice {
    static let title = "About Online Artwork"
    static let message = "This feature uses the MusicBrainz API to find community-maintained release metadata and the Cover Art Archive to retrieve cover images. MusicBrainz requires a meaningful application User-Agent and no more than one API request per second; MeiKyo follows those requirements. MusicBrainz states that non-commercial API use is free, while commercial use may require a commercial plan or contact with MetaBrainz. MusicBrainz core data is CC0; supplementary data is CC BY-NC-SA 3.0 and may require attribution and ShareAlike. The Cover Art Archive supplies the images, and MusicBrainz does not grant you rights to them. Use each image only if you have the necessary permission or other legal rights, and respect artist and label rights. MeiKyo does not verify rights or grant licenses. Searches and image requests send the relevant search and network information to these public services. More information: musicbrainz.org/doc/MusicBrainz_API, musicbrainz.org/doc/About/Data_License, and musicbrainz.org/doc/Cover_Art_Archive."
}

struct OnlineArtworkSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    let artist: String
    let albumArtist: String?
    let album: String?
    let stagesSelection: Bool
    let onApplyToApp: (Data) -> Void
    let onSaveToFiles: (Data) async -> String?

    init(
        artist: String,
        albumArtist: String? = nil,
        album: String?,
        stagesSelection: Bool = false,
        onApplyToApp: @escaping (Data) -> Void,
        onSaveToFiles: @escaping (Data) async -> String?
    ) {
        self.artist = artist
        self.albumArtist = albumArtist
        self.album = album
        let owner = albumArtist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        _searchArtist = State(initialValue: album != nil && !owner.isEmpty ? owner : artist)
        _searchAlbum = State(initialValue: album ?? "")
        self.stagesSelection = stagesSelection
        self.onApplyToApp = onApplyToApp
        self.onSaveToFiles = onSaveToFiles
    }

    @State private var suggestions: [ArtworkSearchSuggestion] = []
    @State private var unavailableSuggestionIDs: Set<String> = []
    @State private var unavailableProviders: [String] = []
    @State private var searchFailed = false
    @State private var selectedSuggestionID: String?
    @State private var recommendedSuggestionID: String?
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?
    private enum Field { case artist, album }
    private struct Search: Identifiable {
        let id = UUID()
        let artist: String
        let album: String
        let automatic: Bool
    }
    @State private var searchArtist: String
    @State private var searchAlbum: String
    @State private var request: Search?
    @State private var showingProviderNotice = false
    @FocusState private var focusedField: Field?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                archiveSearchBar
                Group {
                    if isLoading {
                        ProgressView("Searching album art…")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if suggestions.isEmpty || suggestions.allSatisfy({ unavailableSuggestionIDs.contains($0.id) }) {
                        VStack(spacing: 14) {
                            if searchFailed || !unavailableProviders.isEmpty {
                                ContentUnavailableView(
                                    "Artwork search unavailable", systemImage: "wifi.exclamationmark",
                                    description: Text("Couldn’t reach MusicBrainz or the Cover Art Archive. Try again in a moment.")
                                )
                            } else if !suggestions.isEmpty {
                                ContentUnavailableView(
                                    "Covers couldn’t load", systemImage: "exclamationmark.triangle",
                                    description: Text("Matches were found, but the images couldn’t be loaded. Try again.")
                                )
                            } else {
                                ContentUnavailableView(
                                    "No Artwork Found", systemImage: "photo.on.rectangle.angled",
                                    description: Text("Try a different artist or album.")
                                )
                            }
                            Button("Try Again") { submit() }
                            .disabled(!canSearch)
                            .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                if !unavailableProviders.isEmpty {
                                    Text("Unavailable sources: \(unavailableProviders.joined(separator: ", "))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                                    ForEach(suggestions.filter { !unavailableSuggestionIDs.contains($0.id) }) { suggestion in
                                        OnlineArtworkSuggestionCard(
                                            suggestion: suggestion,
                                            stagesSelection: stagesSelection,
                                            isSelected: selectedSuggestionID == suggestion.id,
                                            isRecommended: recommendedSuggestionID == suggestion.id,
                                            isSaving: isSaving,
                                            onSelect: { selectedSuggestionID = suggestion.id },
                                            onImageAvailabilityChanged: { id, available in
                                                guard !available else { return }
                                                unavailableSuggestionIDs.insert(id)
                                                let next = suggestions.first {
                                                    $0.id != id && !unavailableSuggestionIDs.contains($0.id)
                                                }
                                                if recommendedSuggestionID == id { recommendedSuggestionID = next?.id }
                                                if selectedSuggestionID == id { selectedSuggestionID = next?.id }
                                            },
                                            onApplyToApp: chooseForApp,
                                            onSaveToFiles: saveToFiles
                                        )
                                    }
                                }
                                .padding()
                            }
                        }
                        .scrollDismissesKeyboard(.interactively)
                    }
                }
            }
            .background { ResonanceThemeBackdrop() }
            .navigationTitle("Search Online Artwork")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focusedField = nil }
                }
            }
            .alert("Artwork Search", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "The artwork could not be loaded.")
            }
            .alert(OnlineArtworkProviderNotice.title, isPresented: $showingProviderNotice) {
                Button("OK") { acknowledgeProviderNotice() }
            } message: {
                Text(OnlineArtworkProviderNotice.message)
            }
            .onAppear {
                guard request == nil else { return }
                if settings.musicBrainzArtworkNoticeAcknowledged {
                    submit(automatic: true)
                } else {
                    showingProviderNotice = true
                }
            }
            .task(id: request?.id) {
                if let request { await search(request) }
            }
        }
        .tint(settings.accentColor)
    }

    private func acknowledgeProviderNotice() {
        settings.musicBrainzArtworkNoticeAcknowledged = true
        submit(automatic: true)
    }

    private var canSearch: Bool {
        !searchArtist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !searchAlbum.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit(automatic: Bool = false) {
        guard settings.musicBrainzArtworkNoticeAcknowledged else {
            showingProviderNotice = true
            return
        }
        focusedField = nil
        guard canSearch else { isLoading = false; return }
        let title = searchAlbum.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = searchArtist.trimmingCharacters(in: .whitespacesAndNewlines)
        if isLoading, let request, request.artist == name, request.album == title { return }
        isLoading = true
        request = Search(artist: name, album: title, automatic: automatic && !title.isEmpty)
    }

    private func search(_ input: Search) async {
        guard request?.id == input.id else { return }
        suggestions.removeAll()
        unavailableSuggestionIDs.removeAll()
        unavailableProviders.removeAll()
        searchFailed = false
        defer { if request?.id == input.id { isLoading = false } }
        do {
            let report: ArtworkSearchReport
            if input.automatic {
                report = try await ArtworkSearchService.searchReport(
                    artist: artist, album: album, albumArtist: albumArtist
                )
            } else {
                let results = try await ArtworkSearchService.searchMusicBrainzArchive(
                    artist: input.artist, album: input.album
                )
                report = ArtworkSearchReport(suggestions: results, unavailableProviders: [])
            }
            guard !Task.isCancelled, request?.id == input.id else { return }
            suggestions = report.suggestions
            unavailableProviders = report.unavailableProviders
            selectedSuggestionID = suggestions.first?.id
            recommendedSuggestionID = suggestions.first?.id
        } catch {
            guard !Task.isCancelled, request?.id == input.id else { return }
            searchFailed = true
        }
    }

    private var archiveSearchBar: some View {
        HStack(spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                    Text("Artist")
                    TextField("Artist", text: $searchArtist)
                        .focused($focusedField, equals: .artist)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .album }
                }
                GridRow {
                    Text("Album")
                    TextField("Album", text: $searchAlbum)
                        .focused($focusedField, equals: .album)
                        .submitLabel(.search)
                        .onSubmit { submit() }
                }
            }
            .textFieldStyle(.roundedBorder)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            Button { submit() } label: {
                Image(systemName: "magnifyingglass")
                    .frame(minWidth: 28, minHeight: 32)
            }
            .accessibilityLabel("Search MusicBrainz artwork")
            .buttonStyle(.borderedProminent)
            .disabled(!canSearch || isSaving)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background { ResonanceThemeSurfaceBackdrop() }
    }

    private func chooseForApp(_ data: Data) {
        dismiss()
        Task { onApplyToApp(data) }
    }

    private func saveToFiles(_ data: Data) {
        isSaving = false
        dismiss()
        Task {
            let error = await onSaveToFiles(data)
            ResonanceDiagnostics.shared.recordDeferred(
                "artwork.searchSave.complete",
                details: [
                    "success": String(error == nil),
                    "failureCount": error == nil ? "0" : "1"
                ]
            )
        }
    }
}

private struct OnlineArtworkSuggestionCard: View {
    let suggestion: ArtworkSearchSuggestion
    let stagesSelection: Bool
    let isSelected: Bool
    let isRecommended: Bool
    let isSaving: Bool
    let onSelect: () -> Void
    let onImageAvailabilityChanged: (String, Bool) -> Void
    let onApplyToApp: (Data) -> Void
    let onSaveToFiles: (Data) -> Void
    @State private var imageData: Data?
    @State private var isLoading = true
    @State private var loadError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onSelect) {
                Group {
                    if let imageData {
                        ArtworkView(data: imageData, embedded: false, size: 150, showWarningBorder: false)
                    } else if isLoading {
                        ProgressView().frame(width: 150, height: 150)
                    } else {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                            .frame(width: 150, height: 150)
                    }
                }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)

            if isSelected {
                Text(isRecommended ? "Recommended match" : "Selected cover")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
            }
            Text(suggestion.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
            Text(suggestion.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(suggestion.source)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Button(stagesSelection ? "Use Artwork" : "Apply to App") {
                guard let imageData else { return }
                onApplyToApp(imageData)
            }
            .buttonStyle(.borderedProminent)
            .disabled(imageData == nil || isSaving)

        }
        .padding(10)
        .background { ResonanceThemeSurfaceBackdrop() }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(isSelected ? .red : Color.accentColor.opacity(0.22), lineWidth: isSelected ? 3 : 1)
        }
        .task { await loadImage() }
    }

    private func loadImage() async {
        do {
            let bytes = try await ArtworkSearchService.imageData(from: suggestion.imageURL)
            guard !Task.isCancelled else { return }
            imageData = bytes
            isLoading = false
            onImageAvailabilityChanged(suggestion.id, true)
        } catch {
            guard !Task.isCancelled else { return }
            loadError = true
            isLoading = false
            onImageAvailabilityChanged(suggestion.id, false)
        }
    }
}
