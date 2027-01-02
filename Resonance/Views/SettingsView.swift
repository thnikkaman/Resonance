import UniformTypeIdentifiers
import SwiftUI
import UIKit
import AVFoundation
import PhotosUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var equalizer: PlaybackEqualizer
    @EnvironmentObject private var remote: RemoteLibraryStore
    @EnvironmentObject private var errorLog: AppErrorLog
    @EnvironmentObject private var gestureCoordinator: ResonanceGestureCoordinator
    @EnvironmentObject private var accessoryBatteries: AccessoryBatteryStore
    let closeSettings: () -> Void
    @FocusState private var isTextFieldFocused: Bool
    @State private var accentHexDraft = ""
    @State private var showingServerQRCodeScanner = false
    @State private var streamingOptions = false
    @State private var serverQRCodeError: String?
    @State private var showingPersistentMusicFolderPicker = false
    @State private var persistentMusicFolderError: String?
    @State private var customThemePickerItem: PhotosPickerItem?
    @State private var customThemeImportFailed = false
    @State private var customThemeCropImage: UIImage?
    @State private var showingCustomThemeCrop = false
    @State private var diagnosticsFileSize: Int64 = 0
    @State private var logging = ResonanceDiagnostics.shared.debuggingEnabled
    @State private var verboseLogging = ResonanceDiagnostics.shared.verboseEnabled
    @State private var exportingDiagnostics = false
    @State private var deleteFailed = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var passwordVisible = false
    @State private var showingDiagnosticsDeleteConfirmation = false
    @StateObject private var accentHexCommitter = DebouncedSettingCommitter()
    private let palette = ["A855F7", "3B82F6", "14B8A6", "22C55E", "EAB308", "F97316", "EF4444"]

    private var buildDescription: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Unknown"
        return "\(version) (\(build))"
    }

    private var remoteHostUsesHTTP: Bool {
        settings.streamHost.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .hasPrefix("http://")
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
        Form {
            SettingsCategory(
                "Appearance",
                key: "appearance",
                isExpanded: $settings.settingsAppearanceExpanded
            ) {
                Picker("Theme", selection: $settings.appearance) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)

                Text("Visual style")
                    .font(.subheadline.weight(.semibold))

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(ResonanceVisualTheme.allCases) { theme in
                        ThemeChoiceButton(theme: theme) {
                            guard !gestureCoordinator.isHorizontalSwipeSuppressed else { return }
                            settings.visualTheme = theme
                        }
                    }
                }

                if settings.visualTheme == .waterfall {
                    let hasCustomThemeImage = settings.hasCustomThemeImage
                    PhotosPicker(
                        selection: $customThemePickerItem,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        Label(
                            hasCustomThemeImage
                                ? "Replace Waterfall Background"
                                : "Choose Waterfall Background",
                            systemImage: "photo.badge.plus"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ResonanceSettingsActionButtonStyle())

                    if settings.hasCustomThemeImage {
                        Button("Restore Waterfall Meadow", role: .destructive) {
                            settings.removeCustomThemeImage()
                        }
                        .buttonStyle(ResonanceSettingsActionButtonStyle())
                    }

                    Text("Choose an image at least 1206 × 2622 pixels. It will be center-cropped and stored privately on this device.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                MeiKyoPicker(
                    "Hero buttons",
                    selection: $settings.heroButtonStyle,
                    options: ResonanceHeroButtonStyle.allCases.map { ($0.title, $0) }
                )

                Text(settings.heroButtonStyle.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HeroButtonStylePreview()

                Toggle("Focus Album Art", isOn: $settings.focusAlbumArt)
                Text("Use full-width artwork with text-only hero buttons below it in album, artist, track, and Now Playing views.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    ForEach(palette, id: \.self) { hex in
                        Button {
                            guard !gestureCoordinator.isHorizontalSwipeSuppressed else { return }
                            applyAccentHex(hex)
                        } label: {
                            Circle()
                                .fill(Color(hex: hex) ?? .purple)
                                .frame(width: 30, height: 30)
                                .overlay {
                                    if settings.normalizedAccentHex == hex {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(settings.contrastingAccentTextColor)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .buttonStyle(ResonanceSwipeAwareButtonStyle())
                    }
                }

                SettingsColorEditor(draft: $accentHexDraft, fallback: Color(hex: settings.accentHex) ?? settings.accentColor,
                                    label: "Choose accent color from color wheel",
                                    onBeginEditing: { isTextFieldFocused = false }, onPick: applyAccentHex)

                Toggle("Apply theme color to text", isOn: applyThemeColorToTextBinding)
                Toggle("Red outline for cached artwork", isOn: $settings.showArtworkWarning)
                Toggle("Flac Alert", isOn: $settings.flacAlert)
                Text("Draws a gold border around albums made entirely from FLAC files.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Left Handed Mode", isOn: $settings.leftHandedAlphabet)
                Text("Places the alphabet index on the left and moves the browse gutter to the right.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ThemePreview()

            }
            .id("settings-top")

            SettingsCategory(
                "Playback",
                key: "playback",
                isExpanded: $settings.settingsPlaybackExpanded
            ) {
                EqualizerSettingsSection(equalizer: equalizer, accentColor: settings.accentColor)

                MeiKyoPicker(
                    "ReplayGain", selection: $settings.replayGainMode,
                    options: [("Off", .off), ("Track", .track), ("Album", .album)]
                )
                Text("Track matches song loudness. Album keeps relative levels. Embedded tags take priority over local analysis. Reload a song to apply new results. Cast is unaffected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                GainAnalysisControls(job: library.gainAnalysis)

                Text("Track transitions")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(settings.accentColor)
                Toggle("Gapless playback", isOn: $settings.preloadNextTrack)
                    .disabled(settings.crossfadeEnabled)
                Toggle("Gapless streaming playback", isOn: $settings.streamingGaplessExperimental)
                    .disabled(settings.crossfadeEnabled)
                Toggle("Crossfade", isOn: $settings.crossfadeEnabled)
                if settings.crossfadeEnabled {
                    Text("Crossfade preloads the next track and takes priority over gapless playback.")
                        .font(.caption).foregroundStyle(.secondary)
                    LabeledContent("Fade duration") {
                        Text(settings.crossfadeDuration == 1 ? String(localized: "1 second") : String(localized: "\(settings.crossfadeDuration) seconds"))
                    }
                    Slider(value: Binding(
                        get: { Double(settings.crossfadeDuration) },
                        set: { settings.crossfadeDuration = Int($0.rounded()) }
                    ), in: 1...15, step: 1)
                    .accessibilityLabel("Fade duration")
                    HStack {
                        Text("1 second")
                        Spacer()
                        Text("15 seconds")
                    }.font(.caption)
                    Toggle("Crossfade when skipping tracks", isOn: $settings.crossfadeOnSkip)
                    Toggle("Keep albums gapless", isOn: $settings.crossfadePreserveAlbums)
                    Text("Consecutive album tracks stay gapless when enabled. Audiobooks and repeat-one always skip crossfade.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Toggle("Continuous Artist Radio",isOn:$settings.continuousRadio)
                MeiKyoPicker("Radio discovery",selection:$settings.radioDiscovery,
                             options:[("Familiar",0),("Balanced",1),("Discovery",2)])

                Toggle("Resume playback after audio change", isOn: $settings.resumePlaybackAfterAudioChange)
                Text("Resume music that was playing before a call or voice conversation.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("Library")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(settings.accentColor)

                LabeledContent("Local preload budget", value: "\(Int(settings.localBufferMB)) MB")
                Slider(value: $settings.localBufferMB, in: 10...250, step: 10)

                if let preloaded = player.preloadedTrackTitle {
                    LabeledContent("Preloaded next track", value: preloaded)
                } else {
                    LabeledContent("Preloaded next track", value: "None")
                }
                Text(player.preloadDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("The budget controls how much of a large next file is scheduled before the boundary. Files larger than the budget receive a partial opening preload and continue from disk after playback starts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("Shared Playback")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(settings.accentColor)

                LabeledContent("Playback engine", value: player.playbackEngineStatus)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Last playback startup stage")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(player.playbackStartupDiagnostic)
                        .font(.caption.monospaced())
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Last playback runtime stage")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                    Text(player.playbackRuntimeDiagnostic)
                        .font(.caption.monospaced())
                        .fixedSize(horizontal: false, vertical: true)
                }
                Toggle("Show album artwork on Lock Screen", isOn: $settings.showLockScreenArtwork)
                LabeledContent("Audio channels", value: player.audioFormatStatus)
                if !accessoryBatteries.batteries.isEmpty {
                    Text("Bluetooth accessory battery")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(settings.accentColor)
                    ForEach(accessoryBatteries.batteries) { accessory in
                        LabeledContent(accessory.name, value: "(accessory.percentage)%")
                    }
                    Button {
                        accessoryBatteries.refresh()
                    } label: {
                        Label("Refresh accessory battery", systemImage: "arrow.clockwise")
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Active channel routing")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(player.downmixRoutingStatus)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if player.audioFormatStatus.contains("channel source") {
                    DisclosureGroup("5.1 Routing Monitor") {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Front left + rear left → left only", systemImage: "speaker.wave.2")
                            Label("Front right + rear right → right only", systemImage: "speaker.wave.2")
                            Label("Center + subwoofer → left and right", systemImage: "speaker.wave.3")
                            Label("50% output headroom protects summed channels", systemImage: "waveform.badge.shield")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }

                Text("Streaming Library")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(settings.accentColor)

                LabeledContent("Streaming buffer budget", value: "\(Int(settings.networkBufferMB)) MB")
                Slider(value: $settings.networkBufferMB, in: 10...250, step: 10)
                if player.currentTrack?.isRemote == true {
                    LabeledContent("Active network buffer", value: player.networkBufferStatus)
                }
            }

            SettingsCategory(
                "Streaming Server",
                key: "streaming",
                isExpanded: $settings.settingsStreamingExpanded
            ) {
                ConnectedServers {
                    MeiKyoPicker(
                        "Backend",
                        selection: $settings.streamBackend,
                        options: RemoteLibraryBackend.allCases.map { ($0.rawValue, $0) }
                    )
                    .onChange(of: settings.streamBackend) { _, backend in
                        settings.applyStreamingDefaults(for: backend)
                    }

                    HStack(spacing: 10) {
                        TextField("HTTPS server URL or hostname", text: $settings.streamHost)
                            .focused($isTextFieldFocused)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL).modifier(ServerUnderline())
                        Button {
                            isTextFieldFocused = false
                            showingServerQRCodeScanner = true
                        } label: {
                            Image(systemName: "qrcode.viewfinder")
                                .font(.title3)
                        }
                        .accessibilityLabel("Scan server address QR code")
                    }

                    if remoteHostUsesHTTP {
                        Label("HTTP addresses are not supported. Use an https:// address.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    TextField("Port (blank uses the HTTPS default)", text: $settings.streamPort)
                    .focused($isTextFieldFocused)
                    .keyboardType(.numberPad).modifier(ServerUnderline())

                    Label("HTTPS is required for remote servers.", systemImage: "lock.shield.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Label {
                        Text("Streaming is intended only for private, non-commercial use with music you lawfully purchased or otherwise lawfully acquired and are legally entitled to access, play, and stream. You are solely responsible for obtaining all licenses, permissions, and other rights required for the music and any other content on your server. Do not use MeiKyo to access, stream, download, copy, share, or distribute unauthorized or infringing content, or to operate a public or commercial music service. MeiKyo does not grant rights to content, verify your rights, or assume responsibility for your server or its contents. Use Streaming only in compliance with applicable law and the terms governing your server and content.")
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.shield.fill")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    LabeledContent(settings.streamBackend == .subsonic ? "API path" : "Manifest path") {
                        TextField(
                            settings.streamBackend == .subsonic ? "/rest" : "/resonance/library.json",
                            text: $settings.streamManifestPath
                        )
                        .focused($isTextFieldFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled().modifier(ServerUnderline())
                    }

                    if settings.streamBackend == .subsonic {
                        LabeledContent("Username") {
                            TextField("Navidrome / Subsonic", text: $settings.streamUsername)
                                .focused($isTextFieldFocused)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled().modifier(ServerUnderline())
                        }
                        LabeledContent("Password") {
                            HStack(spacing: 0) {
                                Group {
                                    if passwordVisible {
                                        TextField("Navidrome / Subsonic", text: $settings.streamPassword)
                                    } else {
                                        SecureField("Navidrome / Subsonic", text: $settings.streamPassword)
                                    }
                                }
                                .focused($isTextFieldFocused)
                                .textContentType(.password)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .accessibilityLabel("Password").modifier(ServerUnderline())
                                Button {
                                    passwordVisible.toggle()
                                } label: {
                                    Image(systemName: passwordVisible ? "eye.slash" : "eye")
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(settings.serverTint("primary"))
                                .accessibilityLabel(passwordVisible ? Text("Hide Password") : Text("Show Password"))
                            }
                            .onDisappear { passwordVisible = false }
                            .onChange(of: scenePhase) { _, phase in
                                if phase != .active { passwordVisible = false }
                            }
                        }
                        Label("The password is stored in the iOS Keychain.", systemImage: "key.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        Task { await remote.testConnection(using: settings) }
                    } label: {
                        Label(LocalizedStringKey(remote.isLoading ? "Testing…" : "Test Connection"), systemImage: "network")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(
                        remote.isLoading
                        || remoteHostUsesHTTP
                        || settings.streamHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || (settings.streamBackend == .subsonic
                            && (settings.streamUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || settings.streamPassword.isEmpty))
                    )

                    LabeledContent("Connection") {
                        Text(remote.connectionStatus)
                            .foregroundStyle(
                                remote.hasConnectionIssue
                                    ? Color.red
                                    : settings.textAccentColor
                            )
                            .fontWeight(remote.hasConnectionIssue ? .bold : .regular)
                    }

                    Button {
                        Task { await remote.activateCachedCatalogAndCheckForChanges(using: settings, forceCheck: true) }
                    } label: {
                        Label("Check for Remote Changes", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(
                        remote.isLoading
                        || remoteHostUsesHTTP
                        || settings.streamHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || (settings.streamBackend == .subsonic
                            && (settings.streamUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || settings.streamPassword.isEmpty))
                    )

                    Button {
                        Task { await remote.refresh(using: settings) }
                    } label: {
                        Label("Rebuild Remote Catalog", systemImage: "arrow.clockwise")
                    }
                    .disabled(
                        remote.isLoading
                        || remoteHostUsesHTTP
                        || settings.streamHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || (settings.streamBackend == .subsonic
                            && (settings.streamUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || settings.streamPassword.isEmpty))
                    )

                    LabeledContent("Backend in use", value: settings.streamBackend.shortName)
                    LabeledContent("Cached catalog", value: remote.catalogSyncStatus)
                    if let lastCheck = remote.lastCatalogCheck {
                        LabeledContent("Last background check", value: lastCheck.formatted(date: .abbreviated, time: .shortened))
                    }

                    if settings.streamBackend == .subsonic {
                        Text("Use the HTTPS server URL or Tailscale hostname, leave the port blank for standard HTTPS (or enter 443), and use /rest as the API path. MeiKyo authenticates with a salted Subsonic token and requests JSON responses.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("The Resonance Manifest backend requires an HTTPS server. Use /resonance/library.json as the manifest path and leave the port blank for standard HTTPS (or enter 443).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Button { streamingOptions = true } label: {
                    Label("Streaming Library Options",systemImage:"slider.horizontal.3").frame(maxWidth:.infinity,minHeight:44)
                }.buttonStyle(.bordered).tint(settings.accentColor)
                .sheet(isPresented:$streamingOptions) { RemoteLibraryOptionsSheet() }
                OfflineSettings()
                Toggle("Experimental background downloads", isOn: $settings.experimentalBackgroundDownloads)
                Text("Uses iOS background transfers so requested music can continue while the screen is locked. iOS may delay transfers, and force-quitting MeiKyo cancels them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            SettingsCategory(
                "Music Library Storage",
                key: "music-library-storage",
                isExpanded: $settings.settingsMusicLibraryExpanded
            ) {
                DuplicateReviewButton(library: library).tint(settings.accentColor)
                if library.usesPersistentMusicFolder && library.persistentMusicFolderIsConnected {
                    Label("Persistent Files folder connected", systemImage: "externaldrive.fill.badge.checkmark")
                        .foregroundStyle(.green)
                    LabeledContent("Library folder", value: library.activeMusicFolderName)
                    Text("Music and its subfolders are stored in a user-owned Files folder outside MeiKyo. They remain on the device when MeiKyo is deleted. The app will reconnect to this folder after reinstall when iOS preserves the folder bookmark.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Label("Using the app's temporary music folder", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Music in MeiKyo’s Finder/File Sharing folder is inside the app container and is deleted when MeiKyo is deleted. Choose a folder in Files to preserve the music and folder structure across app deletion.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    showingPersistentMusicFolderPicker = true
                } label: {
                    Label(
                        library.usesPersistentMusicFolder ? "Change Persistent Folder" : "Choose Persistent Music Folder",
                        systemImage: "folder.badge.plus"
                    )
                }
                Text("Choose or create a folder in the Files app, such as On My Device or iCloud Drive. MeiKyo copies the current library into it without deleting the existing copy, then uses the selected folder for scans, imports, downloads, metadata edits, and removal actions.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            SettingsCategory(
                "Finder File Sharing",
                key: "finder-file-sharing",
                isExpanded: $settings.settingsFinderExpanded
            ) {
                LabeledContent("Status") {
                    Label(
                        library.sharedFolderIsReady ? "Ready" : "Unavailable",
                        systemImage: library.sharedFolderIsReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(library.sharedFolderIsReady ? Color.green : Color.orange)
                }
                LabeledContent("Active folder", value: library.activeMusicFolderName)
                LabeledContent("Files in shared folder", value: "\(library.sharedFolderTrackCount)")
                if let lastScan = library.lastSharedFolderScan {
                    LabeledContent(
                        "Last scan",
                        value: lastScan.formatted(date: .abbreviated, time: .shortened)
                    )
                }
                Button {
                    Task { await library.scanSharedMusicFolder(forceMetadataRefresh: true) }
                } label: {
                    Label(
                        library.isScanning ? "Scanning…" : "Scan Shared Music Folder",
                        systemImage: "arrow.clockwise"
                    )
                }
                .disabled(library.isScanning)

                Text(library.usesPersistentMusicFolder
                     ? "The persistent Files folder is now the active library. Finder File Sharing remains available only as the legacy app-container transfer location; use the Files app or the Library import button for new music so it remains outside the app container."
                     : "Connect the device to your Mac, open it in Finder, choose MeiKyo, and drop music or folders into ‘\(LibraryStore.sharedMusicFolderName)’. This legacy folder is inside the app container and will be deleted with MeiKyo; choose a persistent Files folder above to preserve it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(library.sharedMusicFolderDisplayPath)
                    .font(.caption2.monospaced())
                    .textSelection(.enabled)
                Text(library.scanStatus)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            SettingsCategory(
                "Visualizer",
                key: "visualizer",
                isExpanded: $settings.settingsVisualizerExpanded
            ) {
                Text("ProjectM / MilkDrop")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(settings.accentColor)

                Toggle("Show synchronized lyrics", isOn: $settings.projectMFullscreenLyricsEnabled)
                Toggle("Automatically cycle visualizations", isOn: $settings.projectMAutoCyclePresets)
                Toggle("Shuffle visualization rotation", isOn: $settings.projectMShufflePresets)
                Toggle("Show frame diagnostics", isOn: $settings.showFrameDiagnostics)
                Toggle("Show FPS counter", isOn: $settings.showVisualizerFPSCounter)
                Text("Displays only the current visualizer frames-per-second number in the corner, updated once per second. It does not show a frame, response time, or other metrics.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                LabeledContent("Bundled catalog", value: "9,795 visualizations")
                Text("The complete catalog is indexed away from the live renderer. Fullscreen rotation loads one archive preset at a time so the visualizer does not keep the entire library in live renderer state.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Visualizations that remain below the sustained frame-rate threshold are automatically banished. Manual and automatic banishments are recorded separately in the privacy-safe diagnostics log for later review.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Link("Lyrics provided by LRCLIB", destination: URL(string: "https://lrclib.net/")!)
                    .font(.caption)

                if settings.visualizerTelemetryAvailable {
                    Toggle("Share anonymous visualizer diagnostics", isOn: $settings.visualizerTelemetryEnabled)
                    Text("When enabled, this internal testing build sends low-framerate automatic-banishment reports to music.koolkidz.us. Reports contain only a stable event ID, bundled visualization ID, app build, iOS major version, measured FPS, estimated frame gap, banishment reason, and event time. They contain no tracks, lyrics, credentials, configured server URLs, account IDs, or device IDs. Public App Store builds compile without this diagnostic capability.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    LabeledContent("Diagnostic server", value: "music.koolkidz.us")
                }

            }

            SettingsCategory(
                "Errors & Diagnostics",
                key: "reported-errors",
                isExpanded: $settings.settingsReportedErrorsExpanded
            ) {
                Toggle("Enable Logging", isOn: $logging)
                    .onChange(of: logging) { _, value in
                        ResonanceDiagnostics.shared.setDebuggingEnabled(value)
                        diagnosticsFileSize = ResonanceDiagnostics.shared.fileSizeBytes()
                    }
                Toggle("Verbose Logging", isOn: $verboseLogging)
                    .disabled(!logging)
                    .onChange(of: verboseLogging) { _, value in
                        ResonanceDiagnostics.shared.setVerboseEnabled(value)
                    }
                Text("Verbose logging adds interface and catalog events. Logs stay on this device until you share or delete them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Diagnostics file")
                        .font(.subheadline.weight(.semibold))
                    Text("Documents/Resonance-Diagnostics.log")
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                    Text("\(ByteCountFormatter.string(fromByteCount: diagnosticsFileSize, countStyle: .file)) / 100 MiB")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ShareLink(item: ResonanceDiagnostics.shared.diagnosticsFileURL) {
                    Label("Share Diagnostics Log", systemImage: "square.and.arrow.up")
                }

                .disabled(diagnosticsFileSize == 0)

                Button {
                    exportingDiagnostics = true
                } label: {
                    Label("Save Diagnostics File", systemImage: "folder")
                }
                .disabled(diagnosticsFileSize == 0)
                .sheet(isPresented: $exportingDiagnostics) {
                    DiagnosticsFileExport()
                }

                Button(role: .destructive) {
                    showingDiagnosticsDeleteConfirmation = true
                } label: {
                    Label("Delete Diagnostics File", systemImage: "trash")
                }
                .confirmationDialog(
                    "Delete the diagnostics file?",
                    isPresented: $showingDiagnosticsDeleteConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Delete Diagnostics File", role: .destructive) {
                        do {
                            try ResonanceDiagnostics.shared.deleteFile()
                            diagnosticsFileSize = 0
                        } catch {
                            deleteFailed = true
                        }
                    }
                    Button("Cancel", role: .cancel) { }
                }

                .alert("Could not delete diagnostics", isPresented: $deleteFailed) {
                    Button("OK", role: .cancel) {}
                }

                if errorLog.entries.isEmpty {
                    Label("No errors have been reported", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    if let latest = errorLog.latest {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(latest.source)
                                .font(.caption.weight(.semibold))
                            Text(latest.message)
                                .font(.callout.monospaced())
                                .fixedSize(horizontal: false, vertical: true)
                            Text(latest.timestamp.formatted(date: .abbreviated, time: .standard))
                                .font(.caption2)
                        }
                        .foregroundStyle(.red)
                    }

                    DisclosureGroup("Error History (\(errorLog.entries.count))") {
                        ForEach(errorLog.entries) { entry in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.source)
                                    .font(.caption.weight(.semibold))
                                Text(entry.message)
                                    .font(.caption.monospaced())
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(entry.timestamp.formatted(date: .numeric, time: .standard))
                                    .font(.caption2)
                            }
                            .foregroundStyle(.red)
                            .padding(.vertical, 3)
                        }
                    }

                    ShareLink(item: errorLog.copyText()) {
                        Label("Share Errors", systemImage: "square.and.arrow.up")
                    }
                    HStack {
                        Button {
                            UIPasteboard.general.string = errorLog.copyText()
                        } label: {
                            Label("Copy Errors", systemImage: "doc.on.doc")
                        }
                        Spacer()
                        Button {
                            errorLog.clear()
                        } label: {
                            Label("Clear", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .accessibilityLabel("Delete reported errors")
                    }
                }
            }
            .onAppear {
                diagnosticsFileSize = ResonanceDiagnostics.shared.fileSizeBytes()
            }

            SettingsCategory(
                "App Feature List",
                key: "prototype-status",
                isExpanded: $settings.settingsPrototypeExpanded
            ) {
                LabeledContent("Build", value: buildDescription)
                StatusRow(title: "Finder and Files app transfer folder", detail: "Available", icon: "checkmark.circle.fill")
                StatusRow(title: "Shared-folder rescanning", detail: "Launch, foreground, import, or manual", icon: "checkmark.circle.fill")
                StatusRow(title: "Local import and indexing", detail: "Available", icon: "checkmark.circle.fill")
                StatusRow(title: "Artist → albums → numbered tracks", detail: "Available", icon: "checkmark.circle.fill")
                StatusRow(title: "Playback and lock-screen controls", detail: "Artwork enabled", icon: "checkmark.circle.fill")
                StatusRow(title: "Shuffle, repeat, and queue controls", detail: "Artwork-complete queue", icon: "checkmark.circle.fill")
                StatusRow(title: "Play Next and Add to Queue actions", detail: "Tracks and albums", icon: "checkmark.circle.fill")
                StatusRow(title: "Now Playing track-swipe controls", detail: "Artwork and metadata swipe zone", icon: "checkmark.circle.fill")
                StatusRow(title: "Mini-player transport controls", detail: "Previous, play/pause, and next", icon: "checkmark.circle.fill")
                StatusRow(title: "Precision scrubbing and 15-second skips", detail: "Available", icon: "checkmark.circle.fill")
                StatusRow(title: "Volume and sleep timer", detail: "Available", icon: "checkmark.circle.fill")
                StatusRow(title: "Persistent navigation and mini-player", detail: "Available", icon: "checkmark.circle.fill")
                StatusRow(title: "Favorites and smart library collections", detail: "Persistent", icon: "checkmark.circle.fill")
                StatusRow(title: "Recently added and recently played", detail: "Up to 100 tracks", icon: "checkmark.circle.fill")
                StatusRow(title: "User playlists", detail: "Create, reorder, rename, and delete", icon: "checkmark.circle.fill")
                StatusRow(title: "Streaming library browser", detail: "Navidrome/Subsonic and Resonance Manifest backends", icon: "checkmark.circle.fill")
                StatusRow(title: "Streaming browse parity", detail: "Artists, album artists, albums, songs, favorites, recents, view modes, and alphabet index", icon: "checkmark.circle.fill")
                StatusRow(title: "Navidrome playlists", detail: "Create, rename, delete, add, remove, reorder, and play", icon: "checkmark.circle.fill")
                StatusRow(title: "Remote playback crash shield", detail: "Stable single-item AVPlayer path", icon: "checkmark.circle.fill")
                StatusRow(title: "Preloaded gapless audio engine", detail: "Beta — local files", icon: "checkmark.circle.fill")
                StatusRow(title: "Library metadata and custom artwork editing", detail: "Track, album, and artist edits", icon: "checkmark.circle.fill")
                StatusRow(title: "Direct audio-file tag writing", detail: "FLAC and MP3", icon: "checkmark.circle.fill")
                StatusRow(title: "Remote downloads", detail: "Progress, cancellation, replacement, and local indexing", icon: "checkmark.circle.fill")
                StatusRow(title: "QR server setup", detail: "Camera scan", icon: "checkmark.circle.fill")
                StatusRow(title: "Online artwork search", detail: "MusicBrainz / Cover Art Archive sources", icon: "checkmark.circle.fill")
                StatusRow(title: "Fullscreen ProjectM / MilkDrop visualizer", detail: "Landscape renderer with touch controls", icon: "checkmark.circle.fill")
                StatusRow(title: "Complete visualization catalog", detail: "9,795 presets indexed off the live renderer", icon: "checkmark.circle.fill")
                StatusRow(title: "Staged visualization loading", detail: "One active archive preset at a time", icon: "checkmark.circle.fill")
                StatusRow(title: "Visualizer rotation", detail: "Swipe, auto-cycle, shuffle, and persistent selection", icon: "checkmark.circle.fill")
                StatusRow(title: "Visualizer favorites and banishment", detail: "Manual exclusions persist", icon: "checkmark.circle.fill")
                StatusRow(title: "Low-framerate auto-banish", detail: "Manual and automatic events are distinguished in diagnostics", icon: "checkmark.circle.fill")
                StatusRow(title: "Visualizer FPS counter", detail: "Optional once-per-second corner readout", icon: "checkmark.circle.fill")
                StatusRow(title: "Native synchronized visualizer lyrics", detail: "MilkDrop feedback animation from a user-configured provider", icon: "checkmark.circle.fill")
                StatusRow(title: "User-configured lyrics providers", detail: "HTTPS GET/POST JSON or LRC responses", icon: "checkmark.circle.fill")
                StatusRow(title: "Visualizer diagnostics", detail: "Frame stalls, transitions, PCM staging, and teardown", icon: "checkmark.circle.fill")

            }

            SettingsCategory(
                "About",
                key: "about",
                isExpanded: $settings.settingsAboutExpanded
            ) {
                LabeledContent("Application", value: "MeiKyo 鳴響")
                LabeledContent("Version", value: buildDescription)
                Text("MeiKyo 鳴響 is an iOS music player for local audio libraries and user-authorized private music servers. Music can remain in a persistent Files folder selected by the user, outside the app container.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("ProjectM and MilkDrop")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(settings.accentColor)
                Text("The fullscreen visualizer uses projectM, an open-source library that reimplements the MilkDrop visualizer in a modern cross-platform engine. MeiKyo includes a native iOS bridge, synchronized visualizer lyrics, touch controls, and bundled user-contributed preset collections. The projectM library is licensed under LGPL-2.1; individual presets and textures may have separate creators and licenses.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Link("ProjectM", destination: ResonanceAppInformation.projectMURL)
                    Spacer()
                    Link("Preset project", destination: ResonanceAppInformation.projectMPresetsURL)
                }

                Text("Privacy and network services")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(settings.accentColor)
                Text("MeiKyo does not select a lyrics provider by default. Optional user-configured lyrics services, MusicBrainz/Cover Art Archive artwork lookup, and a configured music server receive only the requests needed for the features you use. Review each provider’s terms and privacy practices.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Link(destination: ResonanceAppInformation.privacyPolicyURL) {
                    Label("Read the MeiKyo Privacy Policy", systemImage: "hand.raised")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ResonanceSettingsActionButtonStyle())

                Text("© 2026 Brian Garcia. MeiKyo is independent of the projectM developers and the original MilkDrop authors.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .navigationTitle("Settings")
        .transparentDetailNavigation()
        .navigationBarTitleDisplayMode(horizontalSizeClass == .regular ? .inline : .large)
        .tint(settings.accentColor)
        .buttonStyle(ResonanceSettingsActionButtonStyle())
        .scrollContentBackground(.hidden)
        .listRowBackground(Color.clear)
        .listSectionSpacing(4)
        .listRowSpacing(2)
        // Form ignores the normal safe-area inset here and places its first
        // rows beneath the fixed iPad hierarchy toolbar. Reserve the actual
        // toolbar/category clearance in the content instead.
        .padding(.top, horizontalSizeClass == .regular ? 320 : 0)
        // The category hub is a fixed page. Each category owns its scrolling
        // once pushed onto the navigation stack.
        // The iPad category hub fits in the available height. It must not
        // inherit a stale Form offset from the phone navigation pager.
        .scrollDisabled(horizontalSizeClass == .regular)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if horizontalSizeClass != .regular {
                Color.clear.frame(height: 112)
            }
        }
            .background {
                ResonanceThemeBackdrop()
            }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            guard horizontalSizeClass == .regular else { return }
            // Form/List can retain the old phone pager's content offset when
            // this page is recreated on iPad. Explicitly restore the hub top.
            DispatchQueue.main.async {
                scrollProxy.scrollTo("settings-top", anchor: .top)
            }
        }
        .onChange(of: settings.showLockScreenArtwork) { _, _ in
            player.refreshNowPlayingMetadata()
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                ResonanceToolbarTextButton(
                    title: "Back",
                    systemImage: "chevron.left",
                    width: 76,
                    action: closeSettings
                )
            }
            .resonanceHideSharedBackground()
            ToolbarItem(placement: .principal) {
                ResonanceHierarchyNavigationLabel(
                    title: "Settings",
                    systemImage: "gearshape"
                )
            }
        }
        .onAppear {
            if accentHexDraft.isEmpty { accentHexDraft = settings.accentHex }
        }
        .sheet(isPresented: $showingServerQRCodeScanner) {
            ServerQRCodeScannerView { value in
                showingServerQRCodeScanner = false
                do {
                    try ServerQRCodeConfiguration.apply(value, to: settings)
                } catch {
                    serverQRCodeError = error.localizedDescription
                }
            }
            .ignoresSafeArea()
        }
        .fileImporter(
            isPresented: $showingPersistentMusicFolderPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            Task { @MainActor in
                if let error = await library.configurePersistentMusicFolder(at: url) {
                    persistentMusicFolderError = error
                }
            }
        }
        .alert(
            "Could Not Read Server QR Code",
            isPresented: Binding(
                get: { serverQRCodeError != nil },
                set: { if !$0 { serverQRCodeError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { serverQRCodeError = nil }
        } message: {
            Text(serverQRCodeError ?? "The QR code did not contain a usable server address.")
        }
        .alert(
            "Could Not Use Persistent Music Folder",
            isPresented: Binding(
                get: { persistentMusicFolderError != nil },
                set: { if !$0 { persistentMusicFolderError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { persistentMusicFolderError = nil }
        } message: {
            Text(persistentMusicFolderError ?? "MeiKyo could not access that Files folder.")
        }
        .onChange(of: settings.accentHex) { _, value in
            if accentHexDraft != value { accentHexDraft = value }
        }
        .onChange(of: accentHexDraft) { _, value in
            guard value.count == 6 else { return }
            accentHexCommitter.schedule(value) { [weak settings = settings] value in
                guard let settings else { return }
                guard settings.accentHex != value else { return }
                settings.accentHex = value
                settings.applyThemeColorToText = false
            }
        }
        .onChange(of: customThemePickerItem) { _, item in
            guard let item else { return }
            Task { @MainActor in
                defer { customThemePickerItem = nil }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self),
                          let image = UIImage(data: data),
                          let source = image.cgImage,
                          source.width >= Int(AppSettings.customThemeCanvasPixelSize.width),
                          source.height >= Int(AppSettings.customThemeCanvasPixelSize.height)
                    else {
                        customThemeImportFailed = true
                        return
                    }
                    customThemeCropImage = image
                    showingCustomThemeCrop = true
                } catch {
                    customThemeImportFailed = true
                }
            }
        }
        .alert("Could Not Import Background", isPresented: $customThemeImportFailed) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Choose an image that is at least 1206 × 2622 pixels.")
        }
        .sheet(isPresented: $showingCustomThemeCrop) {
            if let image = customThemeCropImage {
                CustomThemeCropView(image: image) { croppedData in
                    settings.setCustomThemeImage(croppedData)
                    showingCustomThemeCrop = false
                    customThemeCropImage = nil
                } onCancel: {
                    showingCustomThemeCrop = false
                    customThemeCropImage = nil
                }
            }
        }
        }
    }

    private func applyAccentHex(_ value: String) {
        accentHexCommitter.cancel()
        accentHexDraft = value
        settings.accentHex = value
        settings.applyThemeColorToText = false
    }

    private var applyThemeColorToTextBinding: Binding<Bool> {
        Binding(
            get: { settings.applyThemeColorToText },
            set: { value in
                // A pending hex edit must not finish after the user changes
                // this preference during a tab transition.
                accentHexCommitter.cancel()
                settings.applyThemeColorToText = value
            }
        )
    }
}

private enum ServerQRCodeError: LocalizedError {
    case empty
    case missingHost
    case insecureHTTP
    case unsupported

    var errorDescription: String? {
        switch self {
        case .empty:
            "The QR code was empty."
        case .missingHost:
            "The QR code did not contain a server host or URL."
        case .insecureHTTP:
            "Remote servers must use HTTPS. Scan an https:// address."
        case .unsupported:
            "Use a server URL, hostname, or a JSON object containing a url or host value."
        }
    }
}

private struct ServerQRCodeJSONPayload: Decodable {
    let url: String?
    let server: String?
    let host: String?
    let port: String?
    let https: Bool?
    let backend: String?
    let path: String?
}

@MainActor
private enum ServerQRCodeConfiguration {
    static func apply(_ rawValue: String, to settings: AppSettings) throws {
        let raw = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { throw ServerQRCodeError.empty }

        var address = raw
        var jsonPort: String?
        var jsonHTTPS: Bool?
        var jsonBackend: String?
        var jsonPath: String?
        if let data = raw.data(using: .utf8),
           let payload = try? JSONDecoder().decode(ServerQRCodeJSONPayload.self, from: data) {
            address = payload.url ?? payload.server ?? payload.host ?? ""
            jsonPort = payload.port
            jsonHTTPS = payload.https
            jsonBackend = payload.backend
            jsonPath = payload.path
        }
        guard !address.isEmpty else { throw ServerQRCodeError.missingHost }

        let candidate = address.contains("://") ? address : "https://\(address)"
        guard var components = URLComponents(string: candidate),
              let host = components.host,
              !host.isEmpty
        else {
            throw ServerQRCodeError.unsupported
        }
        guard components.scheme?.caseInsensitiveCompare("https") == .orderedSame else {
            if components.scheme?.caseInsensitiveCompare("http") == .orderedSame {
                throw ServerQRCodeError.insecureHTTP
            }
            throw ServerQRCodeError.unsupported
        }
        if jsonHTTPS == false { throw ServerQRCodeError.insecureHTTP }

        settings.streamHost = host
        settings.streamPort = components.port.map(String.init) ?? jsonPort ?? ""
        settings.streamUseHTTPS = true

        let path = jsonPath ?? components.path
        if let jsonBackend {
            let normalized = jsonBackend.lowercased()
            settings.streamBackend = normalized.contains("manifest")
                ? .resonanceManifest
                : .subsonic
        } else if path.localizedCaseInsensitiveContains("resonance/library.json") {
            settings.streamBackend = .resonanceManifest
        }
        if !path.isEmpty, path != "/" {
            settings.streamManifestPath = path
        }
        if settings.streamBackend == .resonanceManifest,
           settings.streamManifestPath == "/rest" {
            settings.streamManifestPath = "/resonance/library.json"
        }
        components = URLComponents()
    }
}

private struct ServerQRCodeScannerView: View {
    @Environment(\.dismiss) private var dismiss
    let onCode: (String) -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ServerQRCodeScannerRepresentable(onCode: onCode)
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .padding(.top, 18)
                .padding(.trailing, 16)
        }
        .background(Color.black)
    }
}

private struct ServerQRCodeScannerRepresentable: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ServerQRCodeScannerController {
        ServerQRCodeScannerController(onCode: onCode)
    }

    func updateUIViewController(_ controller: ServerQRCodeScannerController, context: Context) { }
}

@MainActor
private final class ServerQRCodeScannerController: UIViewController, @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
    private let onCode: (String) -> Void
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didEmitCode = false

    init(onCode: @escaping (String) -> Void) {
        self.onCode = onCode
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        requestCameraIfNeeded()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if !session.isRunning, previewLayer != nil {
            session.startRunning()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if session.isRunning { session.stopRunning() }
    }

    private func requestCameraIfNeeded() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureCaptureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.configureCaptureSession()
                    } else {
                        self.showMessage("Camera access is required to scan a server QR code.")
                    }
                }
            }
        default:
            showMessage("Allow camera access in Settings to scan a server QR code.")
        }
    }

    private func configureCaptureSession() {
        guard previewLayer == nil,
              let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device)
        else { return }

        guard session.canAddInput(input) else {
            showMessage("The camera could not be configured.")
            return
        }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            showMessage("The camera could not scan QR codes.")
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer.insertSublayer(layer, at: 0)
        previewLayer = layer
        session.startRunning()
    }

    private func showMessage(_ message: String) {
        let label = UILabel()
        label.text = message
        label.textColor = .white
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !didEmitCode,
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = object.stringValue
        else { return }
        didEmitCode = true
        session.stopRunning()
        onCode(value)
    }
}

@MainActor
private final class DebouncedSettingCommitter: ObservableObject {
    private var task: Task<Void, Never>?

    func schedule(_ value: String, commit: @escaping (String) -> Void) {
        task?.cancel()
        task = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: 180_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            commit(value)
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    deinit {
        task?.cancel()
    }
}

struct MeiKyoPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(String, Value)]
    let compact: Bool
    @State private var isPresented = false

    init(_ title: String, selection: Binding<Value>, options: [(String, Value)], compact: Bool = false) {
        self.title = title
        self._selection = selection
        self.options = options
        self.compact = compact
    }

    var body: some View {
        let current = options.first { $0.1 == selection }?.0 ?? "Choose"
        Button {
            isPresented = true
        } label: {
            HStack(spacing: 8) {
                if !compact {
                    Text(LocalizedStringKey(title))
                    Spacer(minLength: 12)
                }
                Text(LocalizedStringKey(current))
                    .foregroundStyle(compact ? .primary : .secondary)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(title)))
        .accessibilityValue(Text(LocalizedStringKey(current)))
        .meiKyoChoices(title, presented: $isPresented, selection: $selection, options: options)
    }
}

extension View {
    func meiKyoChoices<Value: Hashable>(
        _ title: String, presented: Binding<Bool>, selection: Binding<Value>, options: [(String, Value)]
    ) -> some View {
        popover(isPresented: presented) {
            VStack(spacing: 8) {
                Text(LocalizedStringKey(title)).font(.headline)
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(options.indices, id: \.self) { index in
                            let option = options[index]
                            let selected = selection.wrappedValue == option.1
                            Button {
                                selection.wrappedValue = option.1
                                presented.wrappedValue = false
                            } label: {
                                Text(LocalizedStringKey(option.0))
                                    .font(.body.weight(.medium))
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 28)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .overlay(alignment: .trailing) {
                                        if selected {
                                            Image(systemName: "checkmark").padding(.trailing, 6)
                                                .accessibilityHidden(true)
                                        }
                                    }
                                    .background(Color.white.opacity(selected ? 0.16 : 0),
                                                in: RoundedRectangle(cornerRadius: 10))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: CGFloat(min(options.count, 6)) * 48)
            }
            .padding(16)
            .frame(width: 280)
            .foregroundStyle(.white)
            .tint(.white)
            .presentationBackground(MeiKyoMenuStyle.surface)
            .presentationCompactAdaptation(.popover)
        }
    }
}

private struct SettingsCategory<Content: View>: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var isShowingPage = false
    let title: String
    let key: String
    // Kept in the interface so existing AppStorage-backed call sites remain
    // source-compatible. Category expansion is now represented by navigation;
    // the persisted keys remain harmless upgrade-compatibility state.
    @Binding var isExpanded: Bool
    let content: () -> Content

    init(
        _ title: String,
        key: String,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.key = key
        self._isExpanded = isExpanded
        self.content = content
    }

    var body: some View {
        Section {
            Button {
                isShowingPage = true
            } label: {
                HStack(spacing: 13) {
                    Image(systemName: systemImage)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(settings.accentColor)
                        .frame(width: 42, height: 42)
                        .background(
                            settings.accentColor.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        Text(LocalizedStringKey(title))
                            .font(.headline.weight(.bold))
                            .foregroundStyle(settings.textAccentColor)
                        Text(LocalizedStringKey(summary))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background {
                ResonanceSettingsCardSurface(cornerRadius: 18)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(settings.accentColor.opacity(0.22), lineWidth: 1)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8))
        }
        .navigationDestination(isPresented: $isShowingPage) {
            SettingsCategoryPage(
                title: title,
                key: key,
                content: content
            )
        }
    }

    private var systemImage: String {
        switch key {
        case "appearance": return "paintbrush.pointed"
        case "playback": return "waveform"
        case "streaming": return "network"
        case "music-library-storage": return "externaldrive"
        case "finder-file-sharing": return "folder"
        case "visualizer": return "sparkles.tv"
        case "reported-errors": return "exclamationmark.triangle"
        case "prototype-status": return "checklist"
        case "about": return "info.circle"
        default: return "gearshape"
        }
    }

    private var summary: String {
        switch key {
        case "appearance": return "Themes, colors, artwork, and browse preferences"
        case "playback": return "Audio engine, preload, buffers, and Lock Screen artwork"
        case "streaming": return "Server connection, backend, downloads, and remote catalog"
        case "music-library-storage": return "Persistent Files folder and library location"
        case "finder-file-sharing": return "Legacy transfer folder and library scanning"
        case "visualizer": return "ProjectM, lyrics, rotation, and visualizer diagnostics"
        case "reported-errors": return "Privacy-safe diagnostics and reported problems"
        case "prototype-status": return "Implemented features and current build details"
        case "about": return "App identity, licenses, privacy, and network services"
        default: return "Configure \(title.lowercased())"
        }
    }
}

private struct SettingsCategoryPage<Content: View>: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let title: String
    let key: String
    let content: () -> Content

    var body: some View {
        Form {
            Section {
                content()
            }
        }
        .navigationTitle(LocalizedStringKey(title))
        .transparentDetailNavigation()
        .navigationBarTitleDisplayMode(.inline)
        .tint(settings.accentColor)
        .buttonStyle(ResonanceSettingsActionButtonStyle())
        .scrollContentBackground(.hidden)
        .listRowBackground(Color.clear)
        .listSectionSpacing(4)
        .listRowSpacing(2)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if horizontalSizeClass != .regular {
                Color.clear.frame(height: 112)
            }
        }
        .background {
            ResonanceThemeBackdrop()
        }
        .onAppear {
            ResonanceDiagnostics.shared.record(
                "settings.category.opened",
                details: ["category": key]
            )
        }
    }
}

private struct ResonanceSettingsCardSurface: View {
    @EnvironmentObject private var settings: AppSettings
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            switch settings.heroButtonStyle {
            case .softGlass:
                shape
                    .fill(.ultraThinMaterial)
                    .overlay { shape.fill(settings.accentColor.opacity(0.08)) }
            case .matteCrystal:
                shape
                    .fill(settings.themeSurfaceColor.opacity(0.38))
                    .overlay {
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.08),
                                Color.clear,
                                settings.accentColor.opacity(0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .clipShape(shape)
                    }
            case .innerGlow:
                shape.fill(settings.accentColor.opacity(0.04))
            case .minimalTransparent:
                Color.clear
            }
        }
    }
}

private struct ResonanceSettingsActionButtonStyle: ButtonStyle {
    @EnvironmentObject private var settings: AppSettings

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(settings.textAccentColor)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background {
                ResonanceSettingsCardSurface(cornerRadius: 10)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(settings.accentColor.opacity(0.48), lineWidth: 1)
            }
            .opacity(configuration.isPressed ? 0.72 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct SettingsColorEditor: View {
    @Binding var draft: String
    let fallback: Color
    let label: LocalizedStringKey
    let onBeginEditing: () -> Void
    let onPick: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Hex Color Code")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                ColorPicker(
                    label,
                    selection: accentColorPickerBinding,
                    supportsOpacity: false
                )
                .labelsHidden()
                .accessibilityLabel(label)
            }
            RGBHexField(
                hex: $draft,
                onBeginEditing: onBeginEditing
            )
        }
    }

    private var accentColorPickerBinding: Binding<Color> {
        Binding(
            get: {
                Color(hex: draft)
                    ?? fallback
            },
            set: { color in
                guard let hex = hexValue(from: color) else { return }
                onPick(hex)
            }
        )
    }

    private func hexValue(from color: Color) -> String? {
        let uiColor = UIColor(color)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return nil
        }
        return String(
            format: "%02X%02X%02X",
            Int((red * 255).rounded()),
            Int((green * 255).rounded()),
            Int((blue * 255).rounded())
        )
    }
}

private struct RGBHexField: View {
    @Binding var hex: String
    let onBeginEditing: () -> Void
    @State private var red = "A8"
    @State private var green = "55"
    @State private var blue = "F7"
    @State private var selected: Channel = .red
    @State private var focusedChannel: Channel?

    private enum Channel { case red, green, blue }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                Text("#")
                    .foregroundStyle(.secondary)
                    .font(.title3.monospaced())
                channelField("Red", text: $red, color: .red, channel: .red)
                channelField("Green", text: $green, color: .green, channel: .green)
                channelField("Blue", text: $blue, color: .blue, channel: .blue)
                Spacer()
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color(hex: combined) ?? .clear)
                    .frame(width: 34, height: 28)
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(.quaternary))
            }

            HStack {
                Text(selectedLabel + " channel")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(selectedColor)
                Spacer()
                Text(selectedValue)
                    .font(.caption.monospaced().weight(.semibold))
            }

            GeometryReader { proxy in
                let controlWidth = proxy.size.width * 0.8
                HexChannelSlider(
                    value: Binding(
                        get: { selectedInteger },
                        set: { setSelectedInteger($0) }
                    ),
                    color: selectedColor,
                    accessibilityLabel: selectedLabel + " channel"
                )
                .frame(width: controlWidth, height: 55)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(height: 55)

            Text("Tap a two-character value to edit it. The insertion point opens at the right edge.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .onAppear { loadFromHex() }
        .onChange(of: hex) { _, _ in loadFromHex() }
        .onChange(of: red) { _, value in red = sanitize(value); saveToHex() }
        .onChange(of: green) { _, value in green = sanitize(value); saveToHex() }
        .onChange(of: blue) { _, value in blue = sanitize(value); saveToHex() }
    }

    private func channelField(
        _ label: String,
        text: Binding<String>,
        color: Color,
        channel: Channel
    ) -> some View {
        HexChannelTextField(
            text: text,
            isFocused: Binding(
                get: { focusedChannel == channel },
                set: { focused in
                    if focused {
                        selected = channel
                        focusedChannel = channel
                    } else if focusedChannel == channel {
                        focusedChannel = nil
                    }
                }
            ),
            textColor: channel == .red ? .systemRed : (channel == .green ? .systemGreen : .systemBlue),
            onBeginEditing: {
                onBeginEditing()
                selected = channel
            }
        )
        .frame(width: 43, height: 32)
        .background(
            selected == channel ? color.opacity(0.16) : Color.secondary.opacity(0.12),
            in: RoundedRectangle(cornerRadius: 7)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(selected == channel ? color : .clear, lineWidth: 1.5)
        )
        .accessibilityLabel(label + " hex value")
    }

    private var combined: String { red + green + blue }
    private var selectedValue: String { selected == .red ? red : selected == .green ? green : blue }
    private var selectedInteger: Int { Int(selectedValue, radix: 16) ?? 0 }
    private var selectedColor: Color { selected == .red ? .red : selected == .green ? .green : .blue }
    private var selectedLabel: String { selected == .red ? "Red" : selected == .green ? "Green" : "Blue" }

    private func setSelectedInteger(_ value: Int) {
        let formatted = String(format: "%02X", max(0, min(255, value)))
        switch selected {
        case .red: red = formatted
        case .green: green = formatted
        case .blue: blue = formatted
        }
    }

    private func sanitize(_ value: String) -> String {
        String(value.uppercased().filter { $0.isHexDigit }.prefix(2))
    }

    private func loadFromHex() {
        let cleaned = hex.uppercased().filter { $0.isHexDigit }
        let padded = String(cleaned.prefix(6)).padding(toLength: 6, withPad: "0", startingAt: 0)
        let values = [
            String(padded.prefix(2)),
            String(padded.dropFirst(2).prefix(2)),
            String(padded.dropFirst(4).prefix(2))
        ]
        if [red, green, blue] != values {
            red = values[0]
            green = values[1]
            blue = values[2]
        }
    }

    private func saveToHex() {
        guard red.count == 2, green.count == 2, blue.count == 2 else { return }
        if hex != combined { hex = combined }
    }
}

private struct HexChannelSlider: View {
    @Binding var value: Int
    let color: Color
    let accessibilityLabel: String

    private let thumbDiameter: CGFloat = 24
    private let trackHeight: CGFloat = 4

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, thumbDiameter)
            let thumbRadius = thumbDiameter / 2
            let usableWidth = max(1, width - thumbDiameter)
            let clampedValue = min(255, max(0, value))
            let ratio = CGFloat(clampedValue) / 255
            let thumbCenterX = thumbRadius + usableWidth * ratio

            VStack(spacing: 2) {
                ZStack(alignment: .topLeading) {
                    ForEach(0..<16, id: \.self) { nibble in
                        // Each marker represents the high nibble at its exact
                        // byte value: 0 = 00, 1 = 10, …, F = F0.
                        let hexValue = nibble * 16
                        let x = thumbRadius + usableWidth * CGFloat(hexValue) / 255
                        VStack(spacing: 1) {
                            Text(String(format: "%X", nibble))
                                .font(.system(size: 8, weight: .medium, design: .monospaced))
                            Rectangle()
                                .fill(color.opacity(0.65))
                                .frame(width: 1, height: 4)
                        }
                        .frame(width: 16)
                        .position(x: x, y: 7)
                    }
                }
                .foregroundStyle(.secondary)
                .frame(width: width, height: 16, alignment: .topLeading)
                .accessibilityHidden(true)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.secondary.opacity(0.28))
                        .frame(width: usableWidth, height: trackHeight)
                        .offset(x: thumbRadius)

                    Capsule()
                        .fill(color)
                        .frame(width: max(0, usableWidth * ratio), height: trackHeight)
                        .offset(x: thumbRadius)

                    Circle()
                        .fill(color)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .shadow(radius: 1)
                        .offset(x: thumbCenterX - thumbRadius)
                }
                // Keep the track layer in the same full-width coordinate
                // space as the nibble markers. Without this explicit leading
                // frame, its intrinsic width is centered before the thumb
                // inset is applied a second time.
                .frame(width: width, height: 28, alignment: .leading)
            }
            .frame(width: width, height: 46, alignment: .top)
            .contentShape(Rectangle())
            // Claim the drag before the enclosing Form can interpret it as
            // vertical scrolling. The slider should move only its channel.
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { gesture in
                        let x = min(max(0, gesture.location.x - thumbRadius), usableWidth)
                        let nextValue = Int((x / usableWidth * 255).rounded())
                        if nextValue != value {
                            value = nextValue
                        }
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(accessibilityLabel)
            .accessibilityValue(String(format: "%02X", clampedValue))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: value = min(255, value + 1)
                case .decrement: value = max(0, value - 1)
                @unknown default: break
                }
            }
        }
    }
}

private struct HexChannelTextField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let textColor: UIColor
    let onBeginEditing: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField(frame: .zero)
        field.delegate = context.coordinator
        field.textAlignment = .center
        field.font = .monospacedSystemFont(ofSize: 19, weight: .semibold)
        field.textColor = textColor
        field.keyboardType = .asciiCapable
        field.autocapitalizationType = .allCharacters
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.text = text
        field.addTarget(context.coordinator, action: #selector(Coordinator.textChanged(_:)), for: .editingChanged)

        let toolbar = UIToolbar()
        toolbar.sizeToFit()
        toolbar.items = [
            UIBarButtonItem(systemItem: .flexibleSpace),
            UIBarButtonItem(title: "Done", style: .done, target: context.coordinator, action: #selector(Coordinator.done))
        ]
        field.inputAccessoryView = toolbar
        context.coordinator.textField = field
        return field
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.parent = self
        uiView.textColor = textColor
        if isFocused, !uiView.isFirstResponder {
            uiView.becomeFirstResponder()
        } else if !isFocused, uiView.isFirstResponder {
            uiView.resignFirstResponder()
        }
        if uiView.text != text {
            uiView.text = text
            if uiView.isFirstResponder {
                moveCursorToEnd(uiView)
            }
        }
    }

    private func moveCursorToEnd(_ textField: UITextField) {
        let end = textField.endOfDocument
        textField.selectedTextRange = textField.textRange(from: end, to: end)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: HexChannelTextField
        weak var textField: UITextField?

        init(parent: HexChannelTextField) {
            self.parent = parent
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            parent.isFocused = true
            parent.onBeginEditing()
            DispatchQueue.main.async {
                let end = textField.endOfDocument
                textField.selectedTextRange = textField.textRange(from: end, to: end)
            }
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            parent.isFocused = false
        }

        func textField(
            _ textField: UITextField,
            shouldChangeCharactersIn range: NSRange,
            replacementString string: String
        ) -> Bool {
            guard let current = textField.text,
                  let swiftRange = Range(range, in: current) else { return false }
            let proposed = current.replacingCharacters(in: swiftRange, with: string).uppercased()
            return proposed.count <= 2 && proposed.allSatisfy(\.isHexDigit)
        }

        @objc func textChanged(_ sender: UITextField) {
            let cleaned = String((sender.text ?? "").uppercased().filter { $0.isHexDigit }.prefix(2))
            if sender.text != cleaned { sender.text = cleaned }
            parent.text = cleaned
        }

        @objc func done() {
            textField?.resignFirstResponder()
        }
    }
}

private extension UIApplication {
    func endEditing() {
        sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

private struct ThemePreview: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var player: PlayerController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Live Theme Preview").font(.subheadline.weight(.semibold))
            HStack(spacing: 12) {
                CurrentTrackArtworkPreview(size: 62)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Sample Album").font(.headline)
                    Text("Sample Artist").font(.caption).foregroundStyle(.secondary)
                    Text("01  First Track").font(.caption)
                }
                Spacer()
                Image(systemName: "pause.fill")
                Image(systemName: "forward.fill")
            }
            .padding(10)
            .background(settings.themeSurfaceColor, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(settings.accentColor.opacity(0.35), lineWidth: 1)
            }
        }
        .foregroundStyle(settings.textAccentColor)
        .padding(.vertical, 4)
    }
}

private struct HeroButtonStylePreview: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Hero button preview")
                .font(.subheadline.weight(.semibold))

            HStack(alignment: .center, spacing: 8) {
                VStack(spacing: 4) {
                    ResonanceHeroActionButton(
                        title: "Play",
                        systemImage: "play.fill",
                        tint: settings.accentColor,
                        prominent: true,
                        action: {}
                    )
                    ResonanceHeroActionButton(
                        title: "Favorite",
                        systemImage: "heart",
                        tint: settings.accentColor,
                        prominent: false,
                        action: {}
                    )
                }

                CurrentTrackArtworkPreview(size: 112)

                VStack(spacing: 4) {
                    ResonanceHeroActionButton(
                        title: "Play Next",
                        systemImage: "text.insert",
                        tint: settings.accentColor,
                        prominent: false,
                        action: {}
                    )
                    ResonanceHeroActionButton(
                        title: "Add to Queue",
                        systemImage: "text.append",
                        tint: settings.accentColor,
                        prominent: false,
                        action: {}
                    )
                }
            }
            .frame(maxWidth: .infinity)
            .padding(8)
            .background(
                settings.themeSurfaceColor.opacity(0.22),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(settings.accentColor.opacity(0.25), lineWidth: 1)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

private struct CurrentTrackArtworkPreview: View {
    @EnvironmentObject private var player: PlayerController
    let size: CGFloat

    var body: some View {
        ArtworkView(
            data: player.currentTrack.flatMap { player.artworkData(for: $0) },
            embedded: player.currentTrack.map { player.artworkIsEmbedded(for: $0) } ?? true,
            size: size
        )
    }
}

private struct CustomThemeCropView: View {
    let image: UIImage
    let onSave: (Data) -> Void
    let onCancel: () -> Void

    @State private var zoom: CGFloat = 1
    @State private var committedZoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var dragStartOffset: CGSize = .zero
    @State private var viewportSize: CGSize = .zero

    private let canvasAspectRatio = AppSettings.customThemeCanvasPixelSize.width / AppSettings.customThemeCanvasPixelSize.height

    // Decode the orientation once per presentation, not on every pan or zoom.
    @State private var preparedImage: UIImage?
    private var normalizedImage: UIImage { preparedImage ?? image }

    private func prepareImage() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        guard let cgImage = rendered.cgImage else { return rendered }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let viewportWidth = min(proxy.size.width - 32, 360)
                let viewportHeight = min(max(proxy.size.height - 150, 240), 620)

                VStack(spacing: 16) {
                    Text("The full image remains visible. Move and pinch it behind the crop frame to choose the background area.")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    cropViewport(width: viewportWidth, height: viewportHeight)

                    Text("The saved background will be \(Int(AppSettings.customThemeCanvasPixelSize.width)) × \(Int(AppSettings.customThemeCanvasPixelSize.height)) pixels.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 12)
            }
            .modifier(MeiKyoMenuStyle())
            .navigationTitle("Crop Background")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use This Crop") {
                        if let data = croppedJPEG(viewportSize: viewportSize) {
                            onSave(data)
                        }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func cropViewport(width: CGFloat, height: CGFloat) -> some View {
        let source = normalizedImage
        let baseScale = min(width / source.size.width, height / source.size.height)
        let baseRenderedWidth = source.size.width * baseScale
        let baseRenderedHeight = source.size.height * baseScale
        let cropHeight = min(baseRenderedHeight, baseRenderedWidth / canvasAspectRatio)
        let cropWidth = cropHeight * canvasAspectRatio
        let renderedWidth = baseRenderedWidth * zoom
        let renderedHeight = baseRenderedHeight * zoom

        func adjust(_ dx: CGFloat = 0, _ dy: CGFloat = 0, scale: CGFloat = 1) {
            zoom = max(1, zoom * scale)
            committedZoom = zoom
            offset = clampedOffset(
                CGSize(width: offset.width + dx * cropWidth / 10,
                       height: offset.height + dy * cropHeight / 10),
                viewportWidth: width, viewportHeight: height,
                cropWidth: cropWidth, cropHeight: cropHeight, baseScale: baseScale
            )
            dragStartOffset = offset
        }

        return ZStack {
            Image(uiImage: source)
                .resizable()
                .frame(width: renderedWidth, height: renderedHeight)
                .offset(offset)
            Rectangle()
                .stroke(.white.opacity(0.95), lineWidth: 2)
                .frame(width: cropWidth, height: cropHeight)
                .allowsHitTesting(false)
        }
        .frame(width: width, height: height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .onChanged { value in
                    offset = clampedOffset(
                        CGSize(
                            width: dragStartOffset.width + value.translation.width,
                            height: dragStartOffset.height + value.translation.height
                        ),
                        viewportWidth: width,
                        viewportHeight: height,
                        cropWidth: cropWidth,
                        cropHeight: cropHeight,
                        baseScale: baseScale
                    )
                }
                .onEnded { _ in dragStartOffset = offset }
        )
        .simultaneousGesture(
            MagnificationGesture()
                .onChanged { value in
                    zoom = max(1, committedZoom * value)
                    offset = clampedOffset(
                        offset,
                        viewportWidth: width,
                        viewportHeight: height,
                        cropWidth: cropWidth,
                        cropHeight: cropHeight,
                        baseScale: baseScale
                    )
                }
                .onEnded { _ in
                    committedZoom = zoom
                    dragStartOffset = offset
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Background zoom")
        .accessibilityValue(Text("\(Int(zoom * 100))%, \(Int(offset.width)) horizontal, \(Int(offset.height)) vertical"))
        .accessibilityAdjustableAction { direction in
            adjust(scale: direction == .increment ? 1.1 : 1 / 1.1)
        }
        .accessibilityAction(named: Text("Move left")) { adjust(-1) }
        .accessibilityAction(named: Text("Move right")) { adjust(1) }
        .accessibilityAction(named: Text("Move up")) { adjust(0, -1) }
        .accessibilityAction(named: Text("Move down")) { adjust(0, 1) }
        .onAppear {
            if preparedImage == nil { preparedImage = prepareImage() }
            viewportSize = CGSize(width: width, height: height)
            offset = .zero
            dragStartOffset = .zero
            zoom = 1
            committedZoom = 1
        }
    }

    private func clampedOffset(
        _ proposed: CGSize,
        viewportWidth: CGFloat,
        viewportHeight: CGFloat,
        cropWidth: CGFloat,
        cropHeight: CGFloat,
        baseScale: CGFloat
    ) -> CGSize {
        let source = normalizedImage
        let renderedWidth = source.size.width * baseScale * zoom
        let renderedHeight = source.size.height * baseScale * zoom
        let maxX = max(0, (renderedWidth - cropWidth) / 2)
        let maxY = max(0, (renderedHeight - cropHeight) / 2)
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    private func croppedJPEG(viewportSize: CGSize) -> Data? {
        guard viewportSize != .zero else { return nil }
        let source = normalizedImage
        let baseScale = min(viewportSize.width / source.size.width, viewportSize.height / source.size.height)
        let baseRenderedWidth = source.size.width * baseScale
        let baseRenderedHeight = source.size.height * baseScale
        let cropHeight = min(baseRenderedHeight, baseRenderedWidth / canvasAspectRatio)
        let cropWidth = cropHeight * canvasAspectRatio
        let renderedWidth = baseRenderedWidth * zoom
        let renderedHeight = baseRenderedHeight * zoom
        let imageX = (viewportSize.width - renderedWidth) / 2 + offset.width
        let imageY = (viewportSize.height - renderedHeight) / 2 + offset.height
        let cropX = (viewportSize.width - cropWidth) / 2
        let cropY = (viewportSize.height - cropHeight) / 2
        let targetSize = AppSettings.customThemeCanvasPixelSize
        guard let sourceCGImage = source.cgImage else { return nil }
        let selectedCenterX = (cropX + cropWidth / 2 - imageX) / renderedWidth
        let selectedCenterY = (cropY + cropHeight / 2 - imageY) / renderedHeight
        let targetScale = max(
            targetSize.width / source.size.width,
            targetSize.height / source.size.height
        )
        let outputImageWidth = source.size.width * targetScale
        let outputImageHeight = source.size.height * targetScale
        let outputImageRect = CGRect(
            x: targetSize.width / 2 - selectedCenterX * outputImageWidth,
            y: targetSize.height / 2 - selectedCenterY * outputImageHeight,
            width: outputImageWidth,
            height: outputImageHeight
        )
        let coreGraphicsImageRect = CGRect(
            x: outputImageRect.minX,
            y: targetSize.height - outputImageRect.maxY,
            width: outputImageRect.width,
            height: outputImageRect.height
        )
        let targetFormat = UIGraphicsImageRendererFormat()
        targetFormat.scale = 1
        let targetRenderer = UIGraphicsImageRenderer(size: targetSize, format: targetFormat)
        let cropped = targetRenderer.image { context in
            context.cgContext.interpolationQuality = .high
            context.cgContext.translateBy(x: 0, y: targetSize.height)
            context.cgContext.scaleBy(x: 1, y: -1)
            context.cgContext.draw(sourceCGImage, in: coreGraphicsImageRect)
        }
        return cropped.jpegData(compressionQuality: 0.82)
    }
}

private struct ThemeChoiceButton: View {
    @EnvironmentObject private var settings: AppSettings
    let theme: ResonanceVisualTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(hex: theme.accentHex) ?? .purple,
                                    Color(hex: theme.backgroundHex) ?? .black
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    if let imageName = theme.backgroundImageName {
                        Image(imageName)
                            .resizable()
                            .scaledToFill()
                            .opacity(0.40)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .allowsHitTesting(false)
                    }
                }
                .frame(height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        if settings.visualTheme == theme {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.white)
                                .padding(7)
                        }
                    }

                Text(LocalizedStringKey(theme.title))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(
                settings.visualTheme == theme
                    ? settings.accentColor.opacity(0.12)
                    : Color.secondary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        settings.visualTheme == theme ? settings.accentColor : .clear,
                        lineWidth: 1.5
                    )
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .buttonStyle(ResonanceSwipeAwareButtonStyle())
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityAddTraits(settings.visualTheme == theme ? .isSelected : [])
    }
}

private struct StatusRow: View {
    let title: String
    let detail: String
    let icon: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

private struct EqualizerSettingsSection: View {
    @ObservedObject var equalizer: PlaybackEqualizer
    let accentColor: Color
    @State private var userBandsExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Equalizer").font(.subheadline.weight(.semibold)).foregroundStyle(accentColor)
            Toggle("Enable equalizer", isOn: $equalizer.isEnabled)
            HStack(spacing: 8) {
                EQOption(title: String(localized: "Basic"), selected: equalizer.mode == .basic, accent: accentColor) {
                    equalizer.mode = .basic
                }
                EQOption(title: String(localized: "Advanced"), selected: equalizer.mode == .advanced, accent: accentColor) {
                    equalizer.mode = .advanced
                }
            }
            if equalizer.mode == .advanced {
                AdvancedEQEditor(equalizer: equalizer, accent: accentColor)
            } else {
                basic
            }
        }
    }

    @ViewBuilder private var basic: some View {
        EqualizerGraph(gains: equalizer.activeGainsDecibels, accentColor: accentColor)
            .frame(height: 178)
            .animation(.easeInOut(duration: 0.36), value: equalizer.activeGainsDecibels)
        HStack(spacing: 5) {
            ForEach(PlaybackEqualizerPreset.allCases) { preset in
                Button {
                    if preset == .user {
                        if equalizer.preset == .user {
                            userBandsExpanded.toggle()
                        } else {
                            equalizer.select(.user)
                            userBandsExpanded = true
                        }
                    } else {
                        equalizer.select(preset)
                        userBandsExpanded = false
                    }
                } label: {
                    Text(preset.rawValue)
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(equalizer.preset == preset ? accentColor.opacity(0.2) : Color.secondary.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .foregroundStyle(equalizer.preset == preset ? accentColor : .primary)
            }
        }

        if equalizer.preset == .user && userBandsExpanded {
            ForEach(PlaybackEqualizer.frequencies.indices, id: \.self) { index in
                let frequency = PlaybackEqualizer.frequencies[index]
                let gain = Double(equalizer.userGainsMilliBel[index])
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(frequency >= 1_000 ? "\(frequency / 1_000) kHz" : "\(frequency) Hz")
                        Spacer()
                        Text("\(equalizer.userGainsMilliBel[index]) mB")
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(
                        get: { gain },
                        set: { equalizer.setUserGain(Int($0.rounded()), at: index) }
                    ), in: Double(PlaybackEqualizer.minimumGainMilliBel)...Double(PlaybackEqualizer.maximumGainMilliBel), step: 10)
                    .tint(accentColor)
                }
            }
        }
        Text("Applies to phone and wired or Bluetooth output. Cast receivers use their own audio processing.")
            .font(.caption).foregroundStyle(.secondary)
    }
}

private struct EQOption: View {
    let title: String
    let selected: Bool
    let accent: Color
    var spoken: String? = nil
    var enabledBand: Bool? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(selected ? accent : Color.primary)
                .padding(.horizontal, 3)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? accent.opacity(0.17) : Color.secondary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8).stroke(selected ? accent : .clear, lineWidth: 1.5)
                }
                .overlay(alignment: .bottom) {
                    if let enabledBand {
                        Circle().strokeBorder(accent, lineWidth: 1)
                            .background(Circle().fill(enabledBand ? accent : Color.clear))
                            .frame(width: 6, height: 6).padding(.bottom, 4)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: spoken ?? title))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct AdvancedEQEditor: View {
    @ObservedObject var equalizer: PlaybackEqualizer
    let accent: Color
    @State private var index = 0
    @State private var choosing = false
    @State private var panel: EQPanel?
    @State private var candidate = ParametricEQ()
    @State private var invalid = false
    @State private var reader: Task<Void, Never>?
    private var band: ParametricEQ.Band { equalizer.profile.bands[index] }

    private func edit(_ change: (inout ParametricEQ.Band) -> Void) {
        var copy = equalizer.profile
        change(&copy.bands[index])
        equalizer.replace(copy)
    }

    private func typeTitle(_ type: ParametricEQ.Shape) -> String {
        switch type {
        case .peak: return String(localized: "Peak")
        case .low: return String(localized: "Low shelf")
        case .high: return String(localized: "High shelf")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: String(format: String(localized: "Current profile · %@"), equalizer.bank.active ?? String(localized: "Custom")))
                .font(.headline)
            EQResponseGraph(profile: equalizer.profile, accent: accent).equatable()
            VStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 6) {
                        ForEach(0..<5, id: \.self) { column in
                            bandButton(row * 5 + column)
                        }
                    }
                }
            }
            Toggle("Enable band", isOn: Binding(
                get: { band.enabled }, set: { value in edit { $0.enabled = value } }
            )).tint(accent)
            HStack(spacing: 6) {
                ForEach(ParametricEQ.Shape.allCases, id: \.self) { type in
                    EQOption(title: typeTitle(type), selected: band.shape == type, accent: accent) {
                        edit { $0.shape = type }
                    }
                }
            }
            controls
            Button {
                var copy = equalizer.profile
                copy.reset(index)
                equalizer.replace(copy)
            } label: {
                Text("Reset band").frame(maxWidth: .infinity, minHeight: 44)
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(accent))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(accent)
            Text("Higher Q narrows a peak or steepens a shelf. Cast uses its own EQ.")
                .font(.caption).foregroundStyle(.secondary)
            Group {
                Button("Browse AutoEq profiles") { panel = .browse }
                Button("Saved profiles") { panel = .saved }
                Button("Save as") { candidate = equalizer.profile; panel = .name }
                Button("Import AutoEq") { choosing = true }.disabled(reader != nil)
            }.buttonStyle(.bordered).tint(accent).controlSize(.large)
            Toggle("Automatically switch profiles", isOn: Binding(get: { equalizer.bank.automatic }, set: equalizer.setAutomatic)).tint(accent)
            if let id = equalizer.outputID {
                Button { panel = .assign(id) } label: {
                    VStack(alignment: .leading) {
                        Text(verbatim: String(format: String(localized: "Assign profile to %@"), equalizer.outputName))
                        Text(verbatim: equalizer.assignment ?? String(localized: "No assignment")).font(.caption)
                    }
                }.buttonStyle(.bordered).tint(accent)
            } else { Text("Select a Bluetooth audio output to assign a profile.").font(.caption) }
            Text("Use Save as to keep edits before switching. Linked profiles load on Bluetooth output changes. Other outputs restore your previous settings.").font(.caption).foregroundStyle(.secondary)
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.text, .data]) { result in
            switch result {
            case .success(let url):
                reader = Task { @MainActor in
                    let imported = await Task.detached(priority: .userInitiated) {
                        try? ParametricEQ.read(url)
                    }.value
                    guard !Task.isCancelled else { return }
                    reader = nil
                    if let imported { candidate = imported.profile; panel = .imported } else { invalid = true }
                }
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { invalid = true }
            }
        }
        .onDisappear { reader?.cancel(); reader = nil }
        .sheet(item: $panel) { page in
            EQBankSheet(eq: equalizer, page: page, profile: candidate) { index = 0 }
        }
        .alert("Import AutoEq", isPresented: $invalid) {
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Cannot read this profile. Choose a supported AutoEq ParametricEQ.txt file with a preamp and up to 10 filters.")
        }
    }

    private func bandButton(_ slot: Int) -> some View {
        EQOption(title: (slot+1).formatted(), selected: index == slot, accent: accent,
                 spoken: String(format: String(localized: "Band %lld"), locale: .current, Int64(slot+1)),
                 enabledBand: equalizer.profile.bands[slot].enabled) {
            index = slot
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            EQControl(title: String(localized: "Frequency"), value: Double(band.frequency),
                      range: 20...20000, step: 1, accent: accent) { value in
                edit { $0.frequency = Int(value) }
            }
            EQControl(title: String(localized: "Gain"), value: band.gain,
                      range: -12...12, step: 0.1, accent: accent) { value in edit { $0.gain = value } }
            EQControl(title: String(localized: "Q"), value: band.q,
                      range: 0.3...10, step: 0.01, accent: accent) { value in edit { $0.q = value } }
            EQControl(title: String(localized: "Preamp"), value: equalizer.profile.preamp,
                      range: -24...6, step: 0.1, accent: accent) { value in
                var copy = equalizer.profile
                copy.preamp = value
                equalizer.replace(copy)
            }
        }
    }
}

private struct EQControl: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let accent: Color
    let change: (Double) -> Void
    private var frequency: Bool { step == 1 }
    private var display: String {
        if frequency { return Int(value).formatted() + " Hz" }
        return String(format: step == 0.01 ? "%.2f" : "%+.1f dB", locale: .current, value)
    }
    private func set(_ proposed: Double) {
        change(ParametricEQ.stepped(proposed, range: range, step: step))
    }
    private func fine(_ up: Bool) -> some View {
        Button { set(value + (up ? step : -step)) } label: {
            Image(systemName: up ? "plus" : "minus")
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(accent)
        .disabled(up ? value >= range.upperBound : value <= range.lowerBound)
        .accessibilityLabel(Text(verbatim: String(format: up ? String(localized: "Increase %@")
                                                  : String(localized: "Decrease %@"), title)))
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(verbatim: title)
                Spacer()
                Text(verbatim: display).monospacedDigit()
            }.font(.subheadline).accessibilityHidden(true)
            HStack(spacing: 5) {
                fine(false)
                Slider(value: Binding(
                    get: { frequency ? log(value / 20) / log(1000) : value },
                    set: { set(frequency ? Double(ParametricEQ.frequency($0)) : $0) }
                ), in: frequency ? 0...1 : range)
                .tint(accent)
                .accessibilityLabel(Text(verbatim: title))
                .accessibilityValue(Text(verbatim: display))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: set(value + step)
                    case .decrement: set(value - step)
                    @unknown default: break
                    }
                }
                fine(true)
            }
        }
    }
}

private struct EQResponseGraph: View, Equatable {
    let profile: ParametricEQ
    let accent: Color

    var body: some View {
        let curve = profile.preview()
        let caption = String(format: String(localized: "Response at 48 kHz · maximum %+.1f dB"),
                             locale: .current, curve.maximum)
        VStack(alignment: .leading, spacing: 4) {
            Canvas { context, size in
                let inset: CGFloat = 20
                let width = max(1, size.width - inset*2)
                let height = size.height - 24
                for i in 0...6 {
                    let y = height * CGFloat(i) / 6 + 2
                    var line = Path()
                    line.move(to: CGPoint(x: inset, y: y))
                    line.addLine(to: CGPoint(x: width + inset, y: y))
                    context.stroke(line, with: .color(.secondary.opacity(i == 3 ? 0.65 : 0.23)))
                }
                for (index, label) in ["20 Hz", "200", "2k", "20k"].enumerated() {
                    let x = inset + width * CGFloat(index) / 3
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: 2))
                    line.addLine(to: CGPoint(x: x, y: height + 2))
                    context.stroke(line, with: .color(.secondary.opacity(0.3)))
                    context.draw(Text(verbatim: label).font(.caption2), at: CGPoint(x: x, y: height + 14))
                }
                var path = Path()
                for (i, db) in curve.points.enumerated() {
                    let point = CGPoint(x: inset + width * CGFloat(i) / 300,
                                        y: 2 + height * CGFloat(15 - min(15, max(-15, db))) / 30)
                    if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                context.stroke(path, with: .color(accent), lineWidth: 2.5)
            }
            .frame(height: 178).accessibilityHidden(true)
            Text(verbatim: caption).font(.caption)
            if let reduction = curve.reduction {
                Text(verbatim: String(format: String(localized: "Possible clipping. Lower the preamp by about %.1f dB."),
                                      locale: .current, reduction))
                    .font(.caption.weight(.semibold)).foregroundStyle(.orange)
            }
        }
    }
}

private enum EQPanel: Identifiable {
    case browse, saved, name, imported, assign(String), license, loading, failed
    case preview(String?), online(String), overwrite(String, Bool), remove(String)
    var id: String { String(describing: self) }
}

private struct EQBankSheet: View {
    @ObservedObject var eq: PlaybackEqualizer
    @State var page: EQPanel
    @State var profile: ParametricEQ
    let applied: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var models = [AutoEqCatalog.Model]()
    @State private var query = ""
    @State private var name = ""
    @State private var download: Task<Void, Never>?
    private let teal = Color(red: 0, green: 0.4, blue: 0.6)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Equalizer").font(.title2.bold())
                Spacer()
                Button("Cancel") { download?.cancel(); dismiss() }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) { content }
            }
        }
        .padding().foregroundStyle(.white).tint(.white)
        .buttonStyle(.bordered).controlSize(.large)
        .background(teal.ignoresSafeArea()).presentationBackground(teal)
        .preferredColorScheme(.dark)
        .onDisappear { download?.cancel() }
    }
    private func finish() { applied(); dismiss() }
    private func save(_ raw: String, apply: Bool, overwrite: Bool = false) {
        guard let key = eq.nameForSave(raw) else { return }
        if !overwrite && eq.bank.saved[key] != nil { page = .overwrite(key, apply); return }
        eq.save(profile, as: key, apply: apply, overwrite: overwrite)
        if apply { applied() }
        dismiss()
    }
    private func preview(_ title: String) -> some View {
        VStack(alignment: .leading) {
            Text(verbatim: title).font(.headline)
            EQResponseGraph(profile: profile, accent: .white)
            LabeledContent("Preamp", value: String(format: "%+.1f dB", locale: .current, profile.preamp))
        }
    }
    @ViewBuilder private var content: some View {
        switch page {
        case .browse: browser
        case .license:
            Text(verbatim: AutoEqCatalog.resource("LICENSE"))
            Button("Browse AutoEq profiles") { page = .browse }
        case .loading: ProgressView("Loading…")
        case .failed:
            Text("Could not load the profile. Check your connection and try again.")
            Button("Browse AutoEq profiles") { page = .browse }
        case .saved:
            Button("Custom") { profile = eq.bank.custom; page = .preview(nil) }
            ForEach(eq.names, id: \.self) { key in
                Button { if let value = eq.bank.saved[key] { profile = value; page = .preview(key) } } label: { Text(verbatim: key) }
            }
        case .assign(let id):
            Button("No assignment") { eq.assign(nil, to: id); dismiss() }
            ForEach(eq.names, id: \.self) { key in
                Button { eq.assign(key, to: id); dismiss() } label: { Text(verbatim: key) }
            }
        case .preview(let key):
            preview(key ?? String(localized: "Custom"))
            Button("Apply") { eq.loadProfile(key); finish() }
            if let key { Button("Delete") { page = .remove(key) } }
        case .online(let key):
            preview(key)
            Button("Save") { save(key, apply: false) }
            Button("Save and apply") { save(key, apply: true) }
        case .imported:
            preview(String(localized: "Imported profile"))
            Button("Save as") { name = String(localized: "Imported profile"); page = .name }
        case .name:
            TextField("Profile name", text: $name).padding().background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
            Button("Save and apply") { save(name, apply: true) }.disabled(eq.nameForSave(name) == nil)
        case .overwrite(let key, let apply):
            Text(verbatim: String(format: String(localized: "Replace the saved profile %@?"), key))
            Button("Replace") { save(key, apply: apply, overwrite: true) }
        case .remove(let key):
            Text(verbatim: String(format: String(localized: "Delete %@ and remove its device assignments?"), key))
            Button("Delete") { eq.removeProfile(key); dismiss() }
        }
    }

    @ViewBuilder private var browser: some View {
        let key = AutoEqCatalog.normalized(query)
        let prefix = AutoEqCatalog.normalized(eq.outputName)
        let suggest = key.isEmpty && prefix.count >= 4
        let matches = key.isEmpty ? models : models.filter { $0.key.contains(key) }
        let top = suggest ? matches.filter { $0.key.hasPrefix(prefix) } : []
        TextField("Search by brand or model", text: $query)
            .padding().background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
            .task {
                guard models.isEmpty else { return }
                models = await Task.detached { AutoEqCatalog.index(AutoEqCatalog.resource("index")) }.value
            }
        Button("AutoEq · MIT license") { page = .license }
        if models.isEmpty { ProgressView("Loading…") }
        else if matches.isEmpty { Text("No matching profiles") }
        if !top.isEmpty {
            Text(verbatim: String(format: String(localized: "Suggested for %@"), eq.outputName)).font(.headline)
            rows(top)
            Divider()
        }
        rows(top.isEmpty ? matches : matches.filter { !$0.key.hasPrefix(prefix) })
    }

    private func rows(_ items: [AutoEqCatalog.Model]) -> some View {
        ForEach(items) { item in
            Button {
                page = .loading
                download = Task {
                    do {
                        let value = try await AutoEqCatalog.fetch(item)
                        try Task.checkCancellation()
                        profile = value
                        page = .online(item.name)
                    } catch { if !Task.isCancelled { page = .failed } }
                }
            } label: { Text(verbatim: item.name).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
}

private struct EqualizerGraph: View {
    let gains: [Double]
    let accentColor: Color
    private let labels = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    var body: some View {
        GeometryReader { proxy in
            let graphHeight = proxy.size.height - 22
            ZStack(alignment: .topLeading) {
                ForEach(0..<5, id: \.self) { row in
                    let y = graphHeight * CGFloat(row) / 4
                    Path { path in path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: proxy.size.width, y: y)) }
                        .stroke(row == 2 ? Color.secondary.opacity(0.65) : Color.secondary.opacity(0.2), lineWidth: row == 2 ? 1 : 0.5)
                }
                HStack(alignment: .top, spacing: 3) {
                    ForEach(labels.indices, id: \.self) { index in
                        let db: Double = gains.indices.contains(index) ? gains[index] : 0.0
                        let normalizedGain: Double = min(1.0, max(0.0, (db + 15.0) / 30.0))
                        let x: CGFloat = graphHeight * CGFloat(1.0 - normalizedGain)
                        ZStack(alignment: .top) {
                            UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                                .fill(accentColor)
                                .frame(height: max(2, graphHeight - x))
                                .offset(y: x)
                            Rectangle().fill(Color.clear).frame(height: graphHeight)
                        }
                        .frame(maxWidth: .infinity)
                        .clipped()
                        Text(labels[index]).font(.system(size: 9, weight: .regular, design: .rounded)).foregroundStyle(.secondary)
                    }
                }
                .frame(height: proxy.size.height)
            }
        }
        .accessibilityLabel("10 band equalizer graph")
    }
}

private struct DiagnosticsFileExport: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(
            forExporting: [ResonanceDiagnostics.shared.diagnosticsFileURL], asCopy: true
        )
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}

private struct GainAnalysisControls: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @ObservedObject var job: GainAnalysisJob
    @State private var picker: Scope?
    @State private var target: Target?
    @State private var showingConfirmation = false

    enum Scope: String, Identifiable {
        case song, album
        var id: String { rawValue }
    }

    enum Target {
        case song(Track), album(Album), missing, queue([Track])

        var title: String {
            switch self {
            case .song(let track): return track.title
            case .album(let album): return album.title
            case .missing: return String(localized: "Analyze missing results in library")
            case .queue: return String(localized: "Analyze current queue")
            }
        }
    }

    private var analysisActions: [MeiKyoActionMenu<Text>.Action] {
        let queue = MeiKyoActionMenu<Text>.Action("Analyze current queue", "music.note.list") {
            target = .queue(player.queue)
            showingConfirmation = true
        }
        if library.tracks.isEmpty { return [queue] }
        return [
            .init("Analyze missing results in library", "waveform") {
                target = .missing
                showingConfirmation = true
            },
            queue,
            .init("Choose an album", "square.stack") { picker = .album },
            .init("Choose a song", "music.note") { picker = .song }
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ReplayGain analysis").font(.headline)
            Text("Plug in your phone before analyzing music. Decoding audio can use a lot of battery and warm up your phone.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if job.running {
                if let p = job.progress {
                    ProgressView(value: min(Double(p.total), Double(p.completed) + p.fraction),
                                 total: Double(max(1, p.total)))
                    Text(verbatim: "\(p.completed) / \(p.total)  ·  \(p.current)")
                        .font(.caption).lineLimit(2)
                }
                Button(LocalizedStringKey(job.cancelling ? "Cancelling…" : "Cancel analysis")) { job.cancel() }
                    .disabled(job.cancelling)
            } else {
                MeiKyoActionMenu(actions: analysisActions) {
                    Text("Analyze local music")
                }
                .disabled(library.tracks.isEmpty && player.queue.isEmpty)
                if library.tracks.isEmpty && player.queue.isEmpty {
                    Text("Add music to your local library first.").font(.caption)
                }
                if let p = job.progress {
                    Text(LocalizedStringKey(p.cancelled ? "Analysis cancelled" : "Analysis finished")).font(.subheadline.bold())
                    Text(String(format: String(localized: "Measured %lld · Skipped %lld · Albums updated %lld · Errors %lld"),
                                Int64(p.measured), Int64(p.skipped), Int64(p.albums), Int64(p.failed)))
                        .font(.caption)
                }
            }
        }
        .buttonStyle(.bordered)
        .sheet(item: $picker, onDismiss: { showingConfirmation = target != nil }) { scope in
            GainAnalysisPicker(scope: scope) { selection in
                target = selection
                picker = nil
            }
        }
        .sheet(isPresented: $showingConfirmation, onDismiss: { target = nil }) {
            GainAnalysisConfirmation(
                target: target,
                onCancel: {
                    showingConfirmation = false
                    target = nil
                },
                onStart: { queueGroups in
                    guard let selection = target else { return }
                    showingConfirmation = false
                    switch selection {
                    case .queue: library.startGainAnalysis(queueGroups, album: false, player: player)
                    case .song(let track): library.startGainAnalysis([[track]], album: false, player: player)
                    case .album(let album): library.startGainAnalysis([album.tracks], album: true, player: player)
                    case .missing: library.startGainAnalysis(library.catalogAlbums().map(\.tracks), album: true, player: player)
                    }
                    target = nil
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }
}

private struct GainAnalysisPicker: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let scope: GainAnalysisControls.Scope
    let choose: (GainAnalysisControls.Target) -> Void
    @State private var query = ""

    private func matches(_ fields: String...) -> Bool {
        query.isEmpty || fields.contains { $0.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                if scope == .song {
                    ForEach(library.tracks.filter { matches($0.title, $0.artist, $0.album) }) { track in
                        Button { choose(.song(track)) } label: {
                            row(track.title, "\(track.artist) · \(track.album)")
                        }
                    }
                    .listRowBackground(MeiKyoMenuStyle.row)
                } else {
                    ForEach(library.catalogAlbums().filter { matches($0.title, $0.artist) }) { album in
                        Button { choose(.album(album)) } label: { row(album.title, album.artist) }
                    }
                    .listRowBackground(MeiKyoMenuStyle.row)
                }
            }
            .buttonStyle(.plain)
            .modifier(MeiKyoMenuStyle())
            .navigationTitle(LocalizedStringKey(scope == .song ? "Choose a song" : "Choose an album"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func row(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading) {
            Text(verbatim: title)
            Text(verbatim: subtitle).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}


private struct GainAnalysisConfirmation: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var offline: OfflineStore
    let target: GainAnalysisControls.Target?
    @State private var groups: [[Track]]?
    let onCancel: () -> Void
    let onStart: ([[Track]]) -> Void

    private var canStart: Bool {
        if case .queue = target { return groups?.isEmpty == false }
        return target != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Start ReplayGain Analysis?")
                .font(.title2.bold())
                .foregroundStyle(.white)
            Text(verbatim: target?.title ?? "")
                .font(.headline)
                .foregroundStyle(.white.opacity(0.82))
            ScrollView { VStack(alignment: .leading, spacing: 12) {
                if case .queue(let queue) = target {
                    if queue.isEmpty {
                        Text("The playback queue is empty.")
                    } else if let groups {
                        if groups.isEmpty { Text("No local copies are available for this queue.") }
                        else {
                            Text(String(format:String(localized:"Unique local files: %lld of %lld queue entries"),
                                        Int64(groups.count),Int64(queue.count))).bold()
                        }
                        Text("Track gain only. Repeats and streaming-only songs are skipped. Nothing is downloaded.")
                    } else { ProgressView("Finding matching tracks…") }
                }
                Text("Plug in your phone before analyzing music. Decoding audio can use a lot of battery and warm up your phone.")
                .foregroundStyle(.white.opacity(0.82))
                Text("Keep MeiKyo open. Completed results are saved in the app and reused on later runs. Music files stay unchanged. Album gain needs every song on the album. ReplayGain stays at your chosen setting.")
            } }
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Button("Cancel", action: onCancel)
                    .buttonStyle(.bordered)
                    .tint(.white)
                Button("Start analysis") { onStart(groups ?? []) }
                    .disabled(!canStart)
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0, green: 0.4, blue: 0.6))
            }
            .frame(maxWidth: .infinity)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(MeiKyoMenuStyle.surface.ignoresSafeArea())
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .task {
            guard case .queue(let queue) = target, !queue.isEmpty else { return }
            let local = library.tracks
            let urls = offline.catalog.urls, scope = offline.scope
            let worker = Task.detached(priority:.userInitiated) {
                let resolved = queue.map { track in
                    guard track.isRemote, let url = urls[track.id],
                          track.fileURL?.scheme != "meikyo-offline" || track.fileURL?.host == scope else { return track }
                    var copy = track
                    copy.fileURL = url
                    return copy
                }
                return try QueueGainSelection.groups(queue:resolved,library:local)
            }
            let result = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
            if !Task.isCancelled { groups = result }
        }
    }
}

private struct DuplicateReviewButton: View {
    @ObservedObject var library: LibraryStore
    @State private var showing = false
    var body: some View {
        Button("Review duplicate tracks") { showing = true }.buttonStyle(.bordered)
            .sheet(isPresented: $showing) { DuplicateReviewSheet(library: library) }
    }
}

private struct DuplicateReviewSheet: View {
    @EnvironmentObject private var player: PlayerController
    @ObservedObject var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var review: LocalCopies.Review?
    @State private var selected = Set<UUID>()
    @State private var confirming = false
    @State private var removing = false
    @State private var result: String?
    private let teal = Color(red: 0, green: 0.4, blue: 0.6)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Review duplicate tracks").font(.title2.bold())
            if let result { Text(verbatim: result) }
            else if let review {
                if confirming { Text("Permanently delete these files from this device? This cannot be undone.").bold() }
                else if review.groups.isEmpty { Text("No identical copies found among matching tracks.") }
                else { Text("Select files to delete. Keep at least one copy in each group.") }
                if review.unread > 0 {
                    Text(verbatim: String(format: String(localized: "Files that could not be checked · %lld"), Int64(review.unread)))
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(review.groups) { group in
                            if !confirming || group.copies.contains(where: { selected.contains($0.id) }) {
                                Text(verbatim: group.title).font(.headline)
                                ForEach(Array(group.copies.enumerated()), id: \.element.id) { i, copy in
                                    if !confirming || selected.contains(copy.id) {
                                        row(group, copy, i)
                                    }
                                }
                                Divider()
                            }
                        }
                    }
                }
            } else { ProgressView("Checking matching tracks for identical file contents…") }
            Spacer(minLength: 0)
            HStack {
                Button(result == nil ? "Cancel" : "Done") { dismiss() }.disabled(removing)
                if let review, !review.groups.isEmpty, result == nil {
                    Button {
                        guard confirming else { confirming = true; return }
                        removing = true
                        Task {
                            let deleted = await library.removeConfirmedCopies(review.groups, selected: selected)
                            let indexes = IndexSet(player.upcomingTracks.enumerated().compactMap { deleted.contains($0.element.id) ? $0.offset : nil })
                            if !indexes.isEmpty { player.removeUpcoming(atOffsets: indexes) }
                            let count = deleted.count
                            result = String(format: String(localized: "Deleted · %lld. Skipped · %lld."), Int64(count), Int64(selected.count-count))
                            removing = false
                        }
                    } label: {
                        if removing { ProgressView() }
                        else if confirming { Text("Delete") }
                        else { Text(verbatim: String(format: String(localized: "Delete selected (%lld)"), Int64(selected.count))) }
                    }.disabled(selected.isEmpty || removing)
                }
            }.buttonStyle(.bordered).controlSize(.large)
        }
        .interactiveDismissDisabled(removing)
        .padding().foregroundStyle(.white).tint(.white).background(teal.ignoresSafeArea())
        .presentationBackground(teal).preferredColorScheme(.dark)
        .task {
            let tracks = library.tracks
            let worker = Task.detached(priority: .utility) { try LocalCopies.review(tracks) }
            await withTaskCancellationHandler {
                do { review = try await worker.value }
                catch { if !Task.isCancelled { result = String(localized: "Review the files again before deleting.") } }
            } onCancel: { worker.cancel() }
        }
    }

    private func row(_ group: LocalCopies.Group, _ copy: LocalCopies.Entry, _ i: Int) -> some View {
        let checked = selected.contains(copy.id)
        let last = !checked && group.copies.filter { !selected.contains($0.id) }.count <= 1
        return Button {
            if checked { selected.remove(copy.id) } else if !last { selected.insert(copy.id) }
        } label: {
            HStack {
                if !confirming { Image(systemName: checked ? "checkmark.circle.fill" : "circle") }
                Text(verbatim: "#"+String(i+1)+" · "+ByteCountFormatter.string(fromByteCount: copy.identity.bytes, countStyle: .file)+"\\n"+copy.url.path)
                    .multilineTextAlignment(.leading).font(.footnote).fixedSize(horizontal: false, vertical: true)
            }
        }.buttonStyle(.plain).disabled(last || confirming)
    }
}
