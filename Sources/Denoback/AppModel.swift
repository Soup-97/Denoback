import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// Seiten des Hauptfensters.
enum Page: String, CaseIterable, Identifiable {
    case screens, library, discover, playback, performance, lockScreen, account, general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .screens: return "Displays"
        case .library: return "Library"
        case .discover: return "Discover"
        case .account: return "Account"
        case .playback: return "Playback"
        case .performance: return "Performance"
        case .lockScreen: return "Lock Screen"
        case .general: return "General"
        }
    }

    var icon: String {
        switch self {
        case .screens: return "display.2"
        case .library: return "photo.stack"
        case .discover: return "globe"
        case .account: return "person.crop.circle"
        case .playback: return "play.circle"
        case .performance: return "gauge.with.dots.needle.50percent"
        case .lockScreen: return "lock"
        case .general: return "gearshape"
        }
    }
}

struct ScreenInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let frame: CGRect
}

/// Brücke zwischen dem WallpaperManager und den SwiftUI-Ansichten.
final class AppModel: ObservableObject {
    let manager: WallpaperManager
    let community: CommunityModel
    let meter: CostMeter
    @Published private(set) var settings: AppSettings
    @Published private(set) var screens: [ScreenInfo] = []
    @Published private(set) var playbackStatus = ""
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var page: Page? = .screens
    @Published var selectedScreenID: String?
    /// Öffnet den Szenen-Editor (neu oder für eine vorhandene Szene); setzt der AppDelegate.
    var openEditor: (WallpaperItem?) -> Void = { _ in }

    init(manager: WallpaperManager) {
        self.manager = manager
        community = CommunityModel(manager: manager)
        meter = CostMeter(manager: manager)
        settings = manager.settings
        refresh()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(refresh), name: .denobackSettingsChanged, object: nil)
        nc.addObserver(self, selector: #selector(refresh),
                       name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func refresh() {
        settings = manager.settings
        playbackStatus = manager.playbackStatus
        screens = NSScreen.screens.compactMap { screen in
            screen.displayUUID.map { ScreenInfo(id: $0, name: screen.localizedName, frame: screen.frame) }
        }
        if selectedScreenID == nil || !screens.contains(where: { $0.id == selectedScreenID }) {
            selectedScreenID = screens.first?.id
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - Ziel der Änderungen

    var multipleScreens: Bool { screens.count > 1 }

    /// Bildschirm, den Änderungen betreffen; `nil` = alle.
    var targetScreenID: String? {
        settings.sameOnAll || !multipleScreens ? nil : selectedScreenID
    }

    var targetName: String {
        if let id = targetScreenID { return screens.first { $0.id == id }?.name ?? "Display" }
        return multipleScreens ? "All Displays" : (screens.first?.name ?? "Display")
    }

    var targetAssignment: Assignment? {
        if let id = targetScreenID { return settings.assignments[id] }
        if settings.sameOnAll { return settings.assignments[AppSettings.allScreensKey] }
        return screens.first.flatMap { settings.assignments[$0.id] }
    }

    func assignment(for screen: ScreenInfo) -> Assignment? {
        settings.assignment(for: screen.id)
    }

    func isActive(_ item: WallpaperItem) -> Bool {
        screens.contains { assignment(for: $0)?.item == item }
    }

    func screenNames(for item: WallpaperItem) -> [String] {
        screens.filter { assignment(for: $0)?.item == item }.map(\.name)
    }

    // MARK: - Aktionen

    func applyToTarget(_ item: WallpaperItem) { manager.setWallpaper(item, screenID: targetScreenID) }
    func apply(_ item: WallpaperItem, screenID: String?) { manager.setWallpaper(item, screenID: screenID) }
    func setMode(_ mode: DisplayMode) { manager.setMode(mode, screenID: targetScreenID) }
    func clearTarget() { manager.clear(screenID: targetScreenID) }
    func setSameOnAll(_ on: Bool) { manager.setSameOnAll(on, sourceScreenID: selectedScreenID) }

    func remove(_ item: WallpaperItem) { manager.removeFromLibrary(item) }
    func reveal(_ item: WallpaperItem) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not change the login item."
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
        refresh()
    }

    /// Fügt Dateien hinzu; Ordner werden nach Bildern und Videos durchsucht.
    @discardableResult
    func add(_ urls: [URL]) -> [WallpaperItem] {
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
        manager.addToLibrary(items)
        return items
    }

    func chooseFilesForLibrary() {
        openPanel(title: "Add to Library", types: [.movie, .video, .image, .denobackScene, .folder], multiple: true) {
            self.add($0)
        }
    }

    func chooseFileForTarget() {
        openPanel(title: "Choose Wallpaper", types: [.movie, .video, .image, .denobackScene], multiple: false) { urls in
            if let item = self.add(urls).first { self.applyToTarget(item) }
        }
    }

    func chooseLockScreenImage() {
        openPanel(title: "Lock Screen Image", types: [.image], multiple: false) { urls in
            if let item = urls.first.flatMap(WallpaperItem.init(url:)) { self.manager.setLockScreenImage(item) }
        }
    }

    private func openPanel(title: String, types: [UTType], multiple: Bool, _ done: @escaping ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.title = title
        panel.prompt = "Choose"
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = multiple
        panel.canChooseDirectories = types.contains(.folder)
        panel.begin { response in
            if response == .OK { done(panel.urls) }
        }
    }

    // MARK: - Bindings für die Ansichten

    func binding<T>(_ keyPath: KeyPath<AppSettings, T>, _ set: @escaping (T) -> Void) -> Binding<T> {
        Binding(get: { self.settings[keyPath: keyPath] }, set: set)
    }
}
