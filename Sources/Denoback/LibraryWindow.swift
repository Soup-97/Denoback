import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Modell

final class LibraryModel: ObservableObject {
    let manager: WallpaperManager
    @Published private(set) var settings: AppSettings

    init(manager: WallpaperManager) {
        self.manager = manager
        settings = manager.settings
        NotificationCenter.default.addObserver(
            self, selector: #selector(changed), name: .denobackSettingsChanged, object: nil)
    }

    @objc private func changed() { settings = manager.settings }

    var items: [WallpaperItem] { settings.library }

    func isActive(_ item: WallpaperItem) -> Bool {
        settings.assignments.values.contains(item)
    }

    /// Namen der Bildschirme, auf denen der Eintrag gerade läuft.
    func screenNames(for item: WallpaperItem) -> [String] {
        NSScreen.screens.compactMap { screen in
            guard let id = screen.displayUUID, settings.assignments[id] == item else { return nil }
            return screen.localizedName
        }
    }

    func apply(_ item: WallpaperItem, to screens: [NSScreen] = NSScreen.screens) {
        manager.setWallpaper(item, for: screens)
    }

    func remove(_ item: WallpaperItem) { manager.removeFromLibrary(item) }

    func reveal(_ item: WallpaperItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    /// Fügt Dateien hinzu; Ordner werden nach Bildern und Videos durchsucht.
    @discardableResult
    func add(_ urls: [URL]) -> Int {
        var items: [WallpaperItem] = []
        for url in urls {
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            if isDir.boolValue {
                let files = FileManager.default.enumerator(
                    at: url, includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while let file = files?.nextObject() as? URL {
                    if let item = WallpaperItem(url: file) { items.append(item) }
                }
            } else if let item = WallpaperItem(url: url) {
                items.append(item)
            }
        }
        return manager.addToLibrary(items)
    }

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.title = "Zur Bibliothek hinzufügen"
        panel.prompt = "Hinzufügen"
        panel.allowedContentTypes = [.movie, .video, .image, .folder]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            self?.add(panel.urls)
        }
    }
}

// MARK: - Fenster

final class LibraryWindowController: NSWindowController, NSWindowDelegate {
    convenience init(manager: WallpaperManager) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.title = "Denoback – Bibliothek"
        window.minSize = NSSize(width: 480, height: 340)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: LibraryView(model: LibraryModel(manager: manager)))
        window.center()
        window.setFrameAutosaveName("DenobackLibrary")
        self.init(window: window)
        window.delegate = self
    }

    func show() {
        // Solange das Fenster offen ist, erscheint die App im Dock und im App-Umschalter.
        NSApp.setActivationPolicy(.regular)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

// MARK: - Ansicht

struct LibraryView: View {
    @ObservedObject var model: LibraryModel
    @State private var dropTargeted = false

    private let columns = [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 16)]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if model.items.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(model.items, id: \.self) { item in
                            LibraryTile(item: item, model: model)
                        }
                    }
                    .padding(20)
                }
            }
        }
        .frame(minWidth: 480, minHeight: 340)
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls) > 0
        } isTargeted: { dropTargeted = $0 }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Bibliothek").font(.title2.weight(.semibold))
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                model.chooseFiles()
            } label: {
                Label("Hinzufügen", systemImage: "plus")
            }
            .keyboardShortcut("o")
            .controlSize(.large)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var subtitle: String {
        let videos = model.items.filter { $0.kind == .video }.count
        let images = model.items.count - videos
        return "\(videos) \(videos == 1 ? "Video" : "Videos") · \(images) \(images == 1 ? "Bild" : "Bilder")"
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.stack")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.secondary)
            Text("Noch keine Hintergründe").font(.title3.weight(.medium))
            Text("Zieh Videos, Bilder oder ganze Ordner hierher\noder klick auf „Hinzufügen“.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Dateien wählen …") { model.chooseFiles() }
                .controlSize(.large)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LibraryTile: View {
    let item: WallpaperItem
    @ObservedObject var model: LibraryModel
    @State private var thumbnail: NSImage?
    @State private var hovering = false

    var body: some View {
        let active = model.isActive(item)
        VStack(alignment: .leading, spacing: 8) {
            // Feste 16:10-Fläche; das Vorschaubild füllt sie und wird abgeschnitten.
            Color.secondary.opacity(0.15)
                .aspectRatio(16 / 10, contentMode: .fit)
                .overlay {
                    if let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                    } else if !item.exists {
                        Label("Datei fehlt", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .topLeading) {
                if item.kind == .video {
                    Image(systemName: "play.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(6)
                        .background(.black.opacity(0.55), in: Circle())
                        .padding(8)
                }
            }
            .overlay(alignment: .topTrailing) {
                if active {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white, Color.accentColor)
                        .padding(6)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(active ? Color.accentColor : .primary.opacity(hovering ? 0.25 : 0.08),
                                  lineWidth: active ? 3 : 1)
            }
            .scaleEffect(hovering ? 1.02 : 1)
            .animation(.easeOut(duration: 0.12), value: hovering)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .opacity(item.exists ? 1 : 0.5)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if item.exists { model.apply(item) } }
        .help(item.exists ? "Klicken, um als Hintergrund zu verwenden" : item.path)
        .contextMenu { menu }
        .task(id: item) { thumbnail = await Thumbnails.image(for: item) }
    }

    private var detail: String {
        let names = model.screenNames(for: item)
        if !names.isEmpty { return "Aktiv auf " + names.joined(separator: ", ") }
        return item.kind == .video ? "Video" : "Bild"
    }

    @ViewBuilder private var menu: some View {
        Button("Auf allen Bildschirmen verwenden") { model.apply(item) }
            .disabled(!item.exists)
        if NSScreen.screens.count > 1 {
            Menu("Nur auf Bildschirm") {
                ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { _, screen in
                    Button(screen.localizedName) { model.apply(item, to: [screen]) }
                }
            }
            .disabled(!item.exists)
        }
        Divider()
        Button("Im Finder zeigen") { model.reveal(item) }
            .disabled(!item.exists)
        Button("Aus Bibliothek entfernen", role: .destructive) { model.remove(item) }
    }
}
