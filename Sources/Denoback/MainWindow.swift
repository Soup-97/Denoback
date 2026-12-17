import AppKit
import SwiftUI

// MARK: - Fenster

final class MainWindowController: NSWindowController, NSWindowDelegate {
    let model: AppModel

    init(model: AppModel) {
        self.model = model
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "Denoback"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 760, height: 520)
        window.isReleasedWhenClosed = false
        // Über einen Hosting-Controller, damit SwiftUI die Werkzeugleiste des Fensters steuert
        // (erst damit wird die Seitenleiste ab macOS 26 zur schwebenden Glasfläche).
        let host = NSHostingController(rootView: MainView(model: model, community: model.community))
        host.sizingOptions = []
        window.contentViewController = host
        window.toolbarStyle = .unified
        window.center()
        window.setFrameAutosaveName("DenobackMain")
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ page: Page) {
        model.page = page
        // Solange das Fenster offen ist, erscheint die App im Dock und im App-Umschalter.
        NSApp.setActivationPolicy(.regular)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        AppWindows.didClose(window)
    }
}

struct MainView: View {
    @ObservedObject var model: AppModel
    /// Bewusst nicht beobachtet: Änderungen der Community sollen die Seitenleiste nicht neu aufbauen
    /// (sonst springt deren Auswahl z. B. nach dem Hochladen zurück).
    let community: CommunityModel

    var body: some View {
        NavigationSplitView {
            List(selection: $model.page) {
                ForEach(Page.groups, id: \.0) { group in
                    Section(group.0) {
                        ForEach(group.1) { page in
                            Label {
                                Text(page.title)
                            } icon: {
                                IconBadge(symbol: page.icon, color: page.tint, size: 22)
                            }
                            // Must be `Page`, not `Page?`: otherwise the rows can't be selected at all.
                            .tag(page)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 250)
        } detail: {
            Group {
                switch model.page ?? .screens {
                case .screens: ScreensPage(model: model)
                case .library: LibraryView(model: model, community: model.community)
                case .discover: DiscoverPage(model: model, community: model.community)
                case .account: AccountPage(model: model, community: model.community)
                case .playback: PlaybackPage(model: model)
                case .performance: PerformancePage(model: model, meter: model.meter)
                case .lockScreen: LockScreenPage(model: model)
                case .general: GeneralPage(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background { backdrop }
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    model.manager.setPaused(!model.settings.paused)
                } label: {
                    Label(model.settings.paused ? "Resume" : "Pause",
                          systemImage: model.settings.paused ? "play.fill" : "pause.fill")
                }
                .help(model.settings.paused ? "Resume Playback" : "Pause All")
            }
        }
        // Ein Titel für alle Seiten, damit kein alter Titel hängen bleibt (sichtbar nur im Fenstermenü).
        .navigationTitle((model.page ?? .screens).title)
        // Hochladen ist von mehreren Seiten aus erreichbar, darum hängen die Blätter hier.
        .background { UploadSheets(model: model, community: community) }
    }

    /// Der aktuelle Hintergrund, weich gezeichnet; reicht ab macOS 26 bis unter die Seitenleiste.
    @ViewBuilder private var backdrop: some View {
        let view = Backdrop(item: model.targetAssignment?.item ?? model.settings.library.first)
        if #available(macOS 26.0, *) {
            view.backgroundExtensionEffect().ignoresSafeArea()
        } else {
            view.ignoresSafeArea()
        }
    }
}

/// Hält die Blätter zum Hochladen; beobachtet die Community getrennt vom Rest des Fensters.
private struct UploadSheets: View {
    let model: AppModel
    @ObservedObject var community: CommunityModel

    var body: some View {
        Color.clear
            .sheet(isPresented: $community.showUploadPicker) {
                UploadPicker(model: model, community: community)
            }
            .sheet(item: $community.uploadCandidate) { item in
                UploadSheet(item: item, model: model, community: community)
            }
    }
}

// MARK: - Bausteine

/// Vorschaubild eines Hintergrunds mit Platzhalter.
struct ThumbnailView: View {
    let item: WallpaperItem?
    var cornerRadius: CGFloat = Design.tileRadius
    @State private var image: NSImage?

    var body: some View {
        Color.primary.opacity(0.08)
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                } else if let item, !item.exists {
                    Label("File missing", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.secondary)
                } else if item == nil {
                    Image(systemName: "photo").font(.title2).foregroundStyle(.tertiary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .task(id: item) {
                image = item.flatMap(Thumbnails.cached)
                if let item { image = await Thumbnails.image(for: item) }
            }
    }
}

// MARK: - Bildschirme

struct ScreensPage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        PageScaffold(title: "Displays", subtitle: "What plays on which display, and how.") {
            if model.multipleScreens {
                Toggle("Same on All Displays", isOn: model.binding(\.sameOnAll) { model.setSameOnAll($0) })
                    .toggleStyle(.switch)
            }
        } content: {
            Card(footer: model.multipleScreens && !model.settings.sameOnAll
                 ? "Click a display to configure it." : nil) {
                ScreenArrangement(model: model)
                    .frame(height: model.multipleScreens ? 200 : 180)
            }

            current

            if let assignment = model.targetAssignment {
                Card(title: "Display Mode") {
                    HStack(spacing: 10) {
                        let allowed = DisplayMode.allowed(for: assignment.item.kind)
                        ForEach(DisplayMode.allCases) { mode in
                            OptionTile(symbol: mode.symbol, title: mode.title,
                                       subtitle: allowed.contains(mode) ? mode.shortExplanation : "Only for videos",
                                       selected: assignment.mode == mode,
                                       enabled: allowed.contains(mode)) { model.setMode(mode) }
                        }
                    }

                    if assignment.mode == .interactive {
                        RowDivider().padding(.top, 10)
                        SettingRow(symbol: "cursorarrow.motionlines", color: .purple, title: "Motion Strength") {
                            Slider(value: model.binding(\.parallax) { model.manager.setParallax($0) }, in: 0...1) {
                                EmptyView()
                            } minimumValueLabel: {
                                Text("Subtle").font(.caption).foregroundStyle(.secondary)
                            } maximumValueLabel: {
                                Text("Strong").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: 280)
                        }
                    }

                    RowDivider().padding(.top, assignment.mode == .interactive ? 0 : 10)
                    SettingRow(symbol: "arrow.up.left.and.arrow.down.right", color: .cyan, title: "Scaling",
                               subtitle: "Fill crops the edges, Fit shows everything.") {
                        Picker("Scaling", selection: model.binding(\.scaling) { model.manager.setScaling($0) }) {
                            ForEach(Scaling.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                }
            }
        }
    }

    /// Großes Vorschaubild des aktuellen Hintergrunds mit den wichtigsten Knöpfen.
    private var current: some View {
        let assignment = model.targetAssignment
        return Card(padding: 14) {
            HStack(alignment: .center, spacing: 18) {
                ThumbnailView(item: assignment?.item, cornerRadius: 14)
                    .frame(width: 240, height: 150)
                    .overlay(alignment: .topLeading) {
                        if let assignment { GlassBadge(text: assignment.mode.title, symbol: assignment.mode.symbol).padding(8) }
                    }
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.targetName).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(assignment?.item.name ?? "No Wallpaper Selected")
                        .font(.title2.weight(.semibold))
                        .lineLimit(2)
                    Text(assignment.map { $0.item.kind.title } ?? "Pick something from your library.")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    HStack(spacing: 8) {
                        Button { model.page = .library } label: { Label("Library", systemImage: "photo.stack") }
                            .glassButton(prominent: true)
                        Button { model.chooseFileForTarget() } label: { Label("File…", systemImage: "folder") }
                            .glassButton()
                        if assignment != nil {
                            Button(role: .destructive) { model.clearTarget() } label: { Image(systemName: "trash") }
                                .glassButton()
                                .help("Remove Wallpaper")
                        }
                    }
                    .controlSize(.large)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

extension DisplayMode {
    /// Kurze Erklärung für die Auswahlkacheln.
    var shortExplanation: String {
        switch self {
        case .still: return "A calm image"
        case .animated: return "In motion"
        case .interactive: return "Follows the mouse"
        }
    }
}

/// Zeigt die Bildschirme so angeordnet wie in den Systemeinstellungen.
struct ScreenArrangement: View {
    @ObservedObject var model: AppModel

    var body: some View {
        GeometryReader { geo in
            let union = model.screens.map(\.frame).reduce(CGRect.null) { $0.union($1) }
            let spacing: CGFloat = 10
            let scale = union.isNull ? 1 : min(geo.size.width / union.width, (geo.size.height - 24) / union.height)
            let offsetX = (geo.size.width - union.width * scale) / 2

            ZStack(alignment: .topLeading) {
                ForEach(model.screens) { screen in
                    let rect = CGRect(
                        x: offsetX + (screen.frame.minX - union.minX) * scale,
                        y: (union.maxY - screen.frame.maxY) * scale,
                        width: screen.frame.width * scale,
                        height: screen.frame.height * scale
                    ).insetBy(dx: spacing / 2, dy: spacing / 2)
                    tile(screen, size: rect.size)
                        .offset(x: rect.minX, y: rect.minY)
                }
            }
        }
    }

    private func tile(_ screen: ScreenInfo, size: CGSize) -> some View {
        let selected = model.settings.sameOnAll || !model.multipleScreens || model.selectedScreenID == screen.id
        let assignment = model.assignment(for: screen)
        return VStack(spacing: 6) {
            ThumbnailView(item: assignment?.item, cornerRadius: 10)
                .frame(width: size.width, height: size.height)
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor : Color.white.opacity(0.15),
                                      lineWidth: selected ? 3 : 1)
                }
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
            Text(screen.name).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                .frame(width: size.width)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if model.settings.sameOnAll { return }
            withAnimation(.spring(response: 0.3)) { model.selectedScreenID = screen.id }
        }
    }
}

// MARK: - Wiedergabe

struct PlaybackPage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        PageScaffold(title: "Playback", subtitle: "When wallpapers play, and when they save energy.") {
            statusCard

            Card(title: "When to Play",
                 footer: "“Only When Visible” pauses as soon as windows or full-screen apps cover the desktop completely.") {
                HStack(spacing: 10) {
                    OptionTile(symbol: "infinity", title: "Always", subtitle: "Plays continuously",
                               selected: model.settings.playback == .always) {
                        model.manager.setPlaybackPolicy(.always)
                    }
                    OptionTile(symbol: "eye", title: "Only When Visible", subtitle: "Saves energy",
                               selected: model.settings.playback == .whenVisible) {
                        model.manager.setPlaybackPolicy(.whenVisible)
                    }
                }
                RowDivider().padding(.top, 10)
                SettingRow(symbol: "bolt.fill", color: .yellow, title: "Only on Power Adapter",
                           subtitle: "On battery, the wallpaper stays still.") {
                    Toggle("", isOn: model.binding(\.onlyOnPower) { model.manager.setOnlyOnPower($0) })
                        .toggleStyle(.switch).labelsHidden()
                }
            }

            Card(title: "Sound") {
                SettingRow(symbol: model.settings.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                           color: .pink, title: "Play video sound") {
                    Toggle("", isOn: Binding(get: { !model.settings.muted }, set: { model.manager.setMuted(!$0) }))
                        .toggleStyle(.switch).labelsHidden()
                }
            }
        }
    }

    private var statusCard: some View {
        let status = model.playbackStatus
        let color: Color = status.hasPrefix("Playing") ? .green : status.hasPrefix("Paused") ? .orange : .gray
        return Card(padding: 16) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(color.opacity(0.2)).frame(width: 44, height: 44)
                    Circle().fill(color).frame(width: 12, height: 12)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Right Now").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(status).font(.title3.weight(.semibold))
                }
                Spacer()
                Button {
                    model.manager.setPaused(!model.settings.paused)
                } label: {
                    Label(model.settings.paused ? "Resume" : "Pause",
                          systemImage: model.settings.paused ? "play.fill" : "pause.fill")
                }
                .glassButton(prominent: model.settings.paused)
                .controlSize(.large)
            }
        }
    }
}

// MARK: - Sperrbildschirm

struct LockScreenPage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        PageScaffold(title: "Lock Screen", subtitle: "What you see before you log in.") {
            Card(footer: "macOS only shows still images on the lock screen. With “Custom Image”, Denoback draws the desktop itself so both stay independent.") {
                HStack(spacing: 10) {
                    OptionTile(symbol: "macwindow", title: "Same as Desktop",
                               subtitle: "A still of your wallpaper",
                               selected: model.settings.lockScreen == .desktop) {
                        model.manager.setLockScreenMode(.desktop)
                    }
                    OptionTile(symbol: "lock.rectangle", title: "Custom Image",
                               subtitle: "Independent of the desktop",
                               selected: model.settings.lockScreen == .custom) {
                        model.manager.setLockScreenMode(.custom)
                    }
                }
            }

            if model.settings.lockScreen == .custom {
                Card(padding: 14) {
                    HStack(spacing: 18) {
                        ThumbnailView(item: model.settings.lockScreenImage.flatMap {
                            WallpaperItem(url: URL(fileURLWithPath: $0))
                        }, cornerRadius: 14)
                        .frame(width: 240, height: 150)
                        .overlay(alignment: .center) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(12)
                                .glass(in: Circle(), tint: .black.opacity(0.2))
                                .environment(\.colorScheme, .dark)
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Lock Screen Image").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Text(model.settings.lockScreenImage.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
                                 ?? "No image selected yet")
                                .font(.title3.weight(.semibold))
                            Button { model.chooseLockScreenImage() } label: { Label("Choose Image…", systemImage: "photo") }
                                .glassButton(prominent: model.settings.lockScreenImage == nil)
                                .controlSize(.large)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
}

// MARK: - Allgemein

struct GeneralPage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        PageScaffold(title: "General", subtitle: "Startup and app info.") {
            Card {
                SettingRow(symbol: "power", color: .green, title: "Open at Login",
                           subtitle: "Denoback then runs quietly in the menu bar.") {
                    Toggle("", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                        .toggleStyle(.switch).labelsHidden()
                }
            }

            Card(title: "About") {
                SettingRow(symbol: "sparkles", color: .indigo, title: "Denoback",
                           subtitle: "Live wallpapers for the Mac · Open Source") {
                    Text("Version " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–"))
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
                RowDivider()
                SettingRow(symbol: "xmark", color: .red, title: "Quit Denoback",
                           subtitle: "The desktop then shows the still image again.") {
                    Button("Quit") { NSApp.terminate(nil) }.glassButton()
                }
            }
        }
    }
}
