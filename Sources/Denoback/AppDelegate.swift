import AppKit
import ServiceManagement
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var manager: WallpaperManager!
    private var library: LibraryWindowController?

    // Datei-Öffnen-Ereignisse kommen vor didFinishLaunching an, darum hier anlegen.
    func applicationWillFinishLaunching(_ notification: Notification) {
        manager = WallpaperManager(store: SettingsStore())
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "photo.on.rectangle.angled",
                                           accessibilityDescription: "Denoback")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        NSApp.mainMenu = buildMainMenu()
        manager.apply()

        // Beim allerersten Start direkt die Bibliothek zeigen.
        if manager.settings.library.isEmpty { openLibrary() }
    }

    // Klick aufs App-Symbol (Finder/Dock), während die App schon läuft.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openLibrary()
        return false
    }

    @objc private func openLibrary() {
        if library == nil { library = LibraryWindowController(manager: manager) }
        library?.show()
    }

    /// Minimales Hauptmenü für die Zeit, in der die Bibliothek offen ist (⌘W, ⌘Q, ⌘C …).
    private func buildMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Über Denoback", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Denoback ausblenden", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Denoback beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "Ablage")
        fileMenu.addItem(withTitle: "Fenster schließen", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Bearbeiten")
        editMenu.addItem(withTitle: "Kopieren", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Alles auswählen", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Fenster")
        windowMenu.addItem(withTitle: "Im Dock ablegen", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        return main
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let item = urls.lazy.compactMap(WallpaperItem.init(url:)).first else { return }
        manager.setWallpaper(item, for: NSScreen.screens)
    }

    // MARK: - Menü

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let s = manager.settings

        menu.addItem(item("Bibliothek öffnen …", #selector(openLibrary), key: "l"))
        menu.addItem(item("Hintergrund wählen …", #selector(chooseForAll), key: "o"))

        if NSScreen.screens.count > 1 {
            let perScreen = NSMenuItem(title: "Für einen Bildschirm", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for (index, screen) in NSScreen.screens.enumerated() {
                let entry = item("\(screen.localizedName) …", #selector(chooseForScreen(_:)))
                entry.tag = index
                sub.addItem(entry)
            }
            perScreen.submenu = sub
            menu.addItem(perScreen)
        }

        let recentsItem = NSMenuItem(title: "Zuletzt verwendet", action: nil, keyEquivalent: "")
        let recents = NSMenu()
        let current = Set(s.assignments.values)
        for recent in s.recents {
            let entry = item(recent.name, #selector(applyRecent(_:)))
            entry.representedObject = recent
            entry.image = NSImage(systemSymbolName: recent.kind == .video ? "film" : "photo",
                                  accessibilityDescription: nil)
            entry.state = current.contains(recent) ? .on : .off
            entry.isEnabled = recent.exists
            recents.addItem(entry)
        }
        if s.recents.isEmpty {
            let empty = NSMenuItem(title: "Noch nichts", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            recents.addItem(empty)
        }
        recentsItem.submenu = recents
        menu.addItem(recentsItem)

        menu.addItem(.separator())

        let pause = item(s.paused ? "Fortsetzen" : "Pausieren", #selector(togglePaused), key: "p")
        pause.isEnabled = manager.hasVideo
        menu.addItem(pause)

        let mute = item("Ton", #selector(toggleMuted))
        mute.state = s.muted ? .off : .on
        mute.isEnabled = manager.hasVideo
        menu.addItem(mute)

        let battery = item("Im Akkubetrieb pausieren", #selector(togglePauseOnBattery))
        battery.state = s.pauseOnBattery ? .on : .off
        menu.addItem(battery)

        let scalingItem = NSMenuItem(title: "Skalierung", action: nil, keyEquivalent: "")
        let scalingMenu = NSMenu()
        for scaling in Scaling.allCases {
            let entry = item(scaling.title, #selector(setScaling(_:)))
            entry.representedObject = scaling.rawValue
            entry.state = s.scaling == scaling ? .on : .off
            scalingMenu.addItem(entry)
        }
        scalingItem.submenu = scalingMenu
        menu.addItem(scalingItem)

        menu.addItem(.separator())

        let login = item("Bei Anmeldung starten", #selector(toggleLaunchAtLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        let clear = item("Live-Hintergrund entfernen", #selector(clearAll))
        clear.isEnabled = !s.assignments.isEmpty
        menu.addItem(clear)

        menu.addItem(.separator())
        menu.addItem(item("Denoback beenden", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    // MARK: - Aktionen

    @objc private func chooseForAll() {
        pickFile { self.manager.setWallpaper($0, for: NSScreen.screens) }
    }

    @objc private func chooseForScreen(_ sender: NSMenuItem) {
        guard NSScreen.screens.indices.contains(sender.tag) else { return }
        let screen = NSScreen.screens[sender.tag]
        pickFile { self.manager.setWallpaper($0, for: [screen]) }
    }

    @objc private func applyRecent(_ sender: NSMenuItem) {
        guard let recent = sender.representedObject as? WallpaperItem else { return }
        manager.setWallpaper(recent, for: NSScreen.screens)
    }

    @objc private func togglePaused() { manager.togglePaused() }
    @objc private func toggleMuted() { manager.toggleMuted() }
    @objc private func togglePauseOnBattery() { manager.togglePauseOnBattery() }
    @objc private func clearAll() { manager.clearAll() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func setScaling(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let scaling = Scaling(rawValue: raw) else { return }
        manager.setScaling(scaling)
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            showError("Autostart konnte nicht geändert werden.", error.localizedDescription)
        }
    }

    private func pickFile(_ completion: @escaping (WallpaperItem) -> Void) {
        let panel = NSOpenPanel()
        panel.title = "Hintergrund wählen"
        panel.prompt = "Als Hintergrund"
        panel.allowedContentTypes = [.movie, .video, .image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            guard let item = WallpaperItem(url: url) else {
                self.showError("Dieses Dateiformat wird nicht unterstützt.", url.lastPathComponent)
                return
            }
            completion(item)
        }
    }

    private func showError(_ message: String, _ info: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
