import SwiftUI

extension AppSettings {
    func serverTint(_ group:String) -> Color {
        guard showServerOrigin else { return accentColor }
        return serverRGB(serverHex(group))
    }
}
private func serverRGB(_ value:String) -> Color {
    let n = Int(value.dropFirst(),radix:16) ?? 0
    return Color(red:Double(n>>16)/255,green:Double((n>>8)&255)/255,blue:Double(n&255)/255)
}

struct ServerRing:View {
    @EnvironmentObject private var settings:AppSettings
    var groups:[String]
    var flac:Bool
    var isTrack = false
    var radius:CGFloat
    init(groups:[String],flac:Bool,isTrack:Bool,radius:CGFloat) {
        self.groups = groups
        self.flac = flac
        self.isTrack = isTrack
        self.radius = radius
    }
    init(track:Track,radius:CGFloat) {
        groups = track.isRemote ? [track.fileURL?.serverGroup ?? "primary"] : []
        flac = track.isRemote && (track.serverFLAC || track.fileURL?.pathExtension.lowercased() == "flac")
        isTrack = true
        self.radius = radius
    }
    var body:some View {
        let show = settings.showServerOrigin && !groups.isEmpty
        let outer:CGFloat = isTrack ? 2 : 3
        let shape = RoundedRectangle(cornerRadius:radius)
        ZStack {
            if show {
                if groups.count == 1 {
                    shape.strokeBorder(settings.serverTint(groups[0]),lineWidth:outer)
                } else {
                    Canvas { context,size in
                        let rect = CGRect(origin:.zero,size:size).insetBy(dx:outer/2,dy:outer/2)
                        let path = Path(roundedRect:rect,cornerRadius:max(0,radius-outer/2))
                        let start = 0.0
                        let count = Double(groups.count)
                        // Clip a continuous border to equal clockwise sectors from noon.
                        let center = CGPoint(x:size.width/2,y:size.height/2)
                        for (i,group) in groups.enumerated() {
                            var layer = context
                            var wedge = Path()
                            wedge.move(to:center)
                            wedge.addArc(center:center,radius:max(size.width,size.height),
                                         startAngle:.degrees(start-90+360*Double(i)/count),
                                         endAngle:.degrees(start-90+360*Double(i+1)/count),clockwise:false)
                            wedge.closeSubpath()
                            layer.clip(to:wedge)
                            layer.stroke(path,with:.color(settings.serverTint(group)),lineWidth:outer)
                        }
                    }
                }
            }
            if flac && settings.flacAlert && (!isTrack || show) {
                shape.inset(by:show ? outer+1 : 0).strokeBorder(serverRGB("#FFC107"),lineWidth:show ? 2 : 3)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct ServerColorEditor:View {
    @EnvironmentObject private var settings:AppSettings
    @Environment(\.dismiss) private var dismiss
    let group:String
    @State var hex:String
    var body:some View {
        ScrollView {
            VStack(spacing:20) {
                Text("Server color").font(.title2.bold())
                SettingsColorEditor(draft:$hex, fallback:serverRGB(settings.serverHex(group)),
                                    label:"Server color", onBeginEditing:{}, onPick:{ hex = $0 })
                HStack {
                    Button("Cancel") { dismiss() }
                    Spacer()
                    Button("OK") { settings.setServerHex(hex,group:group); dismiss() }
                        .disabled(ServerColor.valid(hex) == nil)
                }.buttonStyle(.bordered)
            }.padding(24)
        }.foregroundStyle(.white).tint(.white).presentationBackground(MeiKyoMenuStyle.surface)
            .presentationDetents([.medium,.large])
    }
}
private struct ServerToggle:ToggleStyle {
    let color:Color
    func makeBody(configuration:Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                configuration.label
                Spacer()
                Capsule().fill(color.opacity(configuration.isOn ? 0.32 : 0.13))
                    .frame(width:51,height:31)
                    .overlay(alignment:configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? color : .white).padding(3)
                    }
            }.frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityRepresentation {
            Toggle(isOn:configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

private struct ServerCardButton:ButtonStyle {
    let color:Color
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.padding(9).background(color.opacity(configuration.isPressed ? 0.32 : 0.08),in:RoundedRectangle(cornerRadius:12))
            .overlay { RoundedRectangle(cornerRadius:12).strokeBorder(color,lineWidth:2).allowsHitTesting(false) }
    }
}
private struct ServerCard<Content:View>:View {
    @EnvironmentObject private var settings:AppSettings
    let title:String
    let group:String
    @ViewBuilder var content:()->Content
    @State private var choosing = false
    var body:some View {
        let color = settings.serverTint(group)
        VStack(alignment:.leading,spacing:12) {
            Text(verbatim:title).font(.headline)
            if settings.showServerOrigin {
                Button { choosing = true } label: {
                    HStack {
                        Text("Server color")
                        Spacer()
                        Circle().fill(color).frame(width:18,height:18)
                        Text(verbatim:settings.serverHex(group)).monospaced()
                    }.frame(minHeight:44).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            content()
        }.buttonStyle(ServerCardButton(color:color)).tint(color)
            .padding(14).background(color.opacity(24.0/255),in:RoundedRectangle(cornerRadius:16))
            .overlay { RoundedRectangle(cornerRadius:16).strokeBorder(color,lineWidth:2).allowsHitTesting(false) }
            .sheet(isPresented:$choosing) { ServerColorEditor(group:group,hex:String(settings.serverHex(group).suffix(6))) }
    }
}

private enum ServerForm:String,Identifiable { case nav, plex, jellyfin, smb, dav; var id:String { rawValue } }

private struct AddServerLabel:View {
    var body:some View {
        Label("Add Server",systemImage:"plus.circle.fill")
            .labelStyle(.titleAndIcon)
            .font(.headline)
            .frame(maxWidth:.infinity,minHeight:48)
            .foregroundStyle(.white)
            .tint(.white)
            .background(MeiKyoMenuStyle.surface,in:RoundedRectangle(cornerRadius:14))
            .contentShape(Rectangle())
    }
}

struct ConnectedServers<Primary:View>:View {
    @EnvironmentObject private var settings:AppSettings
    @EnvironmentObject private var remote:RemoteLibraryStore
    @State private var expanded = false
    @State private var form:ServerForm?
    @State private var remove:MusicServer?
    @State private var error:String?
    @ViewBuilder var primary:()->Primary
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Connected Servers").font(.title2.bold())
            MeiKyoActionMenu(actions: [
                .init("Navidrome", "server.rack") {
                    if settings.streamHost.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                        settings.streamBackend = .subsonic
                        expanded = true
                    } else { form = .nav }
                },
                .init("Plex", "play.circle") { form = .plex },
                .init("Jellyfin", "music.note.house") { form = .jellyfin },
                .init("SMB", "externaldrive.connected.to.line.below") { form = .smb },
                .init("WebDAV", "folder.badge.gearshape") { form = .dav },
                .init("Cancel", "xmark") {}
            ]) {
                AddServerLabel()
            }.buttonStyle(.plain)
            Toggle("Show server origin",isOn:$settings.showServerOrigin)
                .toggleStyle(ServerToggle(color:settings.serverTint("primary")))
            ServerCard(title:settings.streamHost.isEmpty ? String(localized:"Primary connection") : settings.streamHost,group:"primary") {
                DisclosureGroup("Connection settings",isExpanded:$expanded) {
                    VStack(alignment:.leading,spacing:12) { primary() }.padding(.top,10)
                }
            }
            ForEach(remote.servers) { server in
                ServerCard(title:server.title,group:server.group) {
                    if server.plex {
                        Text("Plex supports direct phone playback. Downloads, casting and server playlist editing are unavailable.").font(.caption)
                    }
                    if remote.rebuilding.contains(server.id) {
                        if server.folder {
                            ProgressView("Reading music folders…")
                            Button("Cancel") { remote.cancelFolder(server) }
                        } else { ProgressView("Loading music…") }
                    }
                    else {
                        Button("Rebuild Remote Catalog") {
                            Task {
                                error = nil
                                do { try await remote.connect(server,settings:settings) }
                                catch is CancellationError {}
                                catch ServerFailure.noLibrary where server.folder {
                                    self.error = String(localized:"No supported audio files found in this folder.")
                                } catch {
                                    self.error = server.folder ? String(localized:"Could not read the network folder. Check the address, permissions and sign-in.") :
                                        String(localized:"Could not load music. Check the server address, credentials and library access.")
                                }
                            }
                        }
                    }
                    Button("Disconnect",role:.destructive) { remove = server }
                }
            }
            if let error { Text(verbatim:error) }
        }.sheet(item:$form) { ServerSetup(form:$0) }
        .alert(Text(verbatim:remove?.title ?? ""),isPresented:Binding(get:{ remove != nil },set:{ if !$0 { remove = nil } }),presenting:remove) { server in
            Button("Disconnect",role:.destructive) { remote.disconnect(server) }
            Button("Cancel",role:.cancel) {}
        } message: { _ in Text("Remove this connection and its cached catalog from this device?") }
    }
}

private struct ServerSetup:View {
    let form:ServerForm
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var open
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var settings:AppSettings
    @EnvironmentObject private var remote:RemoteLibraryStore
    @State private var host = ""
    @State private var port = ""
    @State private var path = "/rest"
    @State private var user = ""
    @State private var secret = ""
    @State private var visible = false
    @State private var resources = [PlexAPI.Resource]()
    @State private var machine:PlexAPI.Resource?
    @State private var endpoint:URL?
    @State private var sections = [PlexAPI.Library]()
    @State private var message = ""
    @State private var work:Task<Void,Never>?
    @State private var jellyLogin:JellyfinAPI.Login?
    @State private var views = [JellyfinAPI.ViewInfo]()
    @State private var confirmHTTP = false
    @State private var connectionStage = "idle"
    private var folder:Bool { form == .smb || form == .dav }
    private var httpWarning:LocalizedStringKey {
        form == .dav ? "HTTP sends credentials and media without encryption. Continue only on a trusted private network." :
            "HTTP sends your password and session token without encryption. Only continue on a trusted private network. Use HTTPS whenever possible."
    }
    private func addFolder(allowHTTP:Bool) {
        run(String(localized:"Reading music folders…")) {
            let name = user.trimmingCharacters(in:.whitespacesAndNewlines)
            let server = try MusicServer.network(host,smb:form == .smb,user:name,allowHTTP:allowHTTP)
            let grant = try FolderGrant(user:name,password:secret).encoded
            try await remote.connect(server,grant:grant,settings:settings)
            secret = ""
            dismiss()
        }
    }
    private func stage(_ name:String) {
        connectionStage = name
        ResonanceDiagnostics.shared.recordDeferredAlways(form == .plex ? "plex.signin" : "jellyfin.signin",details:["stage":name])
    }
    private func run(_ status:String, _ action:@escaping @MainActor () async throws -> Void) {
        guard work == nil else { return }
        message = status
        work = Task { @MainActor in
            defer { work = nil }
            do { try await action(); message = "" }
            catch ServerFailure.duplicate { message = String(localized:"Already connected. Use connection settings to edit this server.") }
            catch ServerFailure.expired { message = String(localized:"Sign-in expired or incomplete. Please try again.") }
            catch ServerFailure.browser { message = String(localized:"A browser is required to sign in.") }
            catch ServerFailure.noLibrary { message = folder ? String(localized:"No supported audio files found in this folder.") : form == .jellyfin ? String(localized:"No accessible music found. Check your Jellyfin libraries and permissions.") : String(localized:"No accessible music library found. Check sharing and HTTPS access.") }
            catch {
                if folder {
                    message = String(localized:"Could not read the network folder. Check the address, permissions and sign-in.")
                    ResonanceDiagnostics.shared.recordDeferredAlways("folder.failure",details:["provider":form.rawValue,"code":String((error as NSError).code)])
                    return
                }
                if form != .nav {
                    let code = (error as? ServerTransport.HTTPFailure)?.status ?? (error as? URLError)?.errorCode ?? 0
                    ResonanceDiagnostics.shared.recordDeferredAlways(form == .plex ? "plex.failure" : "jellyfin.failure",details:[
                        "stage":connectionStage,"code":String(code),"type":String(describing:type(of:error))
                    ])
                }
                message = form == .plex ? String(localized:"Could not connect. Check your Plex access and secure server connection, then try again.") : String(localized:"Could not load music. Check the server address, credentials and library access.") }
        }
    }
    private func authenticate(allowHTTP:Bool) {
        run(String(localized:"Loading music…")) {
            stage("login")
            let api = JellyfinAPI()
            let login = try await api.login(host,user:user,password:secret,allowHTTP:allowHTTP)
            try Task.checkCancellation()
            secret = ""
            try remote.renewJellyfin(login)
            stage("libraries")
            let choices = try await api.views(login)
            try Task.checkCancellation()
            views = choices
            jellyLogin = login
        }
    }

    @ViewBuilder private var jellyfin:some View {
        if let login = jellyLogin {
            Text("Choose a Jellyfin music library").font(.headline)
            ForEach(views) { view in
                Button(view.Name) {
                    run(String(localized:"Loading music…")) {
                        stage("catalog")
                        try await remote.connect(login.library(view),grant:login.token,settings:settings)
                        stage("ready")
                        dismiss()
                    }
                }
            }
        } else { credentials }
    }

    private var credentials:some View {
        VStack(spacing:18) {
            if folder {
                Text(verbatim:form == .smb ? "SMB" : "WebDAV").font(.headline)
                if form == .smb {
                    Text("Enter smb://server/share or a subfolder. Use a Windows username and password on a trusted network. Signed SMB 2 or 3 required. Artist and album names come from folders.").font(.caption)
                } else {
                    Text("Enter the full WebDAV folder URL. Use HTTPS. Leave both fields blank for anonymous access. Artist and album names come from folders.").font(.caption)
                }
                TextField("Network folder address",text:$host).keyboardType(.URL)
            } else if form == .jellyfin {
                Text("Enter the full server address, including any port or base path. Use HTTPS or a private IPv4 address such as http://192.168.1.20:8096.").font(.caption)
                TextField("Jellyfin server URL",text:$host).keyboardType(.URL)
            } else {
                TextField("HTTPS server URL or hostname",text:$host).keyboardType(.URL)
                TextField("Port (blank uses HTTPS default)",text:$port).keyboardType(.numberPad)
                TextField("API or manifest path",text:$path)
            }
            TextField("Username",text:$user).textContentType(.username)
            HStack {
                Group {
                    if visible { TextField("Password",text:$secret) }
                    else { SecureField("Password",text:$secret) }
                }.textContentType(.password)
                Button { visible.toggle() } label: { Image(systemName:visible ? "eye.slash" : "eye").frame(width:44,height:44) }
                    .accessibilityLabel(visible ? Text("Hide password") : Text("Show password"))
            }
            Button {
                if folder {
                    if form == .dav && host.trimmingCharacters(in:.whitespacesAndNewlines).lowercased().hasPrefix("http://") {
                        confirmHTTP = true
                    } else { addFolder(allowHTTP:false) }
                    return
                }
                if form == .jellyfin {
                    if (try? JellyfinAPI.address(host))?.scheme == "http" { confirmHTTP = true }
                    else { authenticate(allowHTTP:false) }
                    return
                }
                run(String(localized:"Loading music…")) {
                    let server = try MusicServer.nav(host,port:port,path:path,user:user)
                    try await remote.connect(server,grant:secret,settings:settings)
                    dismiss()
                }
            } label: {
                AddServerLabel()
                    .overlay { RoundedRectangle(cornerRadius:14).strokeBorder(.white,lineWidth:1) }
            }
            .buttonStyle(.plain)
            .disabled(host.isEmpty || (form != .dav && user.isEmpty) || (form == .nav && secret.isEmpty))
        }.autocorrectionDisabled().textInputAutocapitalization(.never).textFieldStyle(.roundedBorder)
    }
    @ViewBuilder private var plex:some View {
        if let machine,let endpoint {
            Text("Choose a music library").font(.headline)
            ForEach(sections) { section in
                Button(section.title) {
                    run(String(localized:"Loading Plex music…")) {
                        stage("catalog")
                        try await remote.connect(MusicServer(endpoint:endpoint,account:user,machine:machine.id,
                            section:section.key,name:machine.name,library:section.title),grant:machine.accessToken,settings:settings)
                        dismiss()
                    }
                }
            }
            Button("Choose a Plex server") { self.machine = nil }
        } else if !resources.isEmpty {
            Text("Choose a Plex server").font(.headline)
            ForEach(resources) { resource in
                Button(resource.name) {
                    run(String(localized:"Connecting to Plex…")) {
                        stage("libraries")
                        (endpoint,sections) = try await PlexAPI.libraries(resource)
                        machine = resource
                    }
                }
            }
        } else {
            Button("Sign in with Plex") {
                run(String(localized:"Opening Plex sign-in…")) {
                    stage("pin")
                    let pin = try await PlexAPI.pin()
                    try Task.checkCancellation()
                    stage("browser")
                    guard let url = pin.browser else { throw ServerFailure.browser }
                    let opened = await withCheckedContinuation { continuation in
                        open(url) { continuation.resume(returning:$0) }
                    }
                    guard opened else { stage("browser.unavailable"); throw ServerFailure.browser }
                    stage("authorization")
                    message = String(localized:"Checking Plex authorization…")
                    (user,resources) = try await PlexAPI.resources(pin)
                    stage("servers")
                }
            }
        }
        Text("Plex supports direct phone playback. Downloads, casting and server playlist editing are unavailable.").font(.caption)
    }
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:18) {
                    Group {
                        switch form {
                        case .plex: plex
                        case .jellyfin: jellyfin
                        case .nav,.smb,.dav: credentials
                        }
                    }.disabled(work != nil)
                    if work != nil { ProgressView() }
                    if !message.isEmpty { Text(verbatim:message) }
                }.buttonStyle(.bordered).padding()
            }.background(MeiKyoMenuStyle.surface.ignoresSafeArea())
            .navigationTitle("Add Server").toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") { work?.cancel(); dismiss() } }
            }
        }.preferredColorScheme(.dark).foregroundStyle(.white).tint(.white)
            .alert(httpWarning,isPresented:$confirmHTTP) {
                Button("Cancel",role:.cancel) {}
                Button("Add Server") {
                    if form == .dav { addFolder(allowHTTP:true) }
                    else { authenticate(allowHTTP:true) }
                }
            }
            .onDisappear { work?.cancel() }
            .onChange(of:phase) { _,value in if value != .active { visible = false } }
    }
}
struct ServerUnderline:ViewModifier {
    @EnvironmentObject private var settings:AppSettings
    func body(content:Content)->some View {
        content.overlay(alignment:.bottom) {
            if settings.showServerOrigin {
                Rectangle().fill(settings.serverTint("primary")).frame(height:1).allowsHitTesting(false)
            }
        }
    }
}
