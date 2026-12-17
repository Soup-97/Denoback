import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var manager: WallpaperManager!
    private var mainWindow: MainWindowController?
    private var editors: [SceneEditorController] = []
    private var model: AppModel!
    private let popover = NSPopover()
    private let classicMenu = NSMenu()

    // Datei-Öffnen-Ereignisse kommen vor didFinishLaunching an, darum hier anlegen.
    func applicationWillFinishLaunching(_ notification: Notification) {
        manager = WallpaperManager(store: SettingsStore())
    }

    /// Das Denoback-Maskottchen als Vorlage (macOS färbt es hell oder dunkel ein).
    private static func menuBarIcon() -> NSImage? {
        if let image = Bundle.main.image(forResource: "MenuBarIcon") {
            image.size = NSSize(width: 18, height: 18)
            image.isTemplate = true
            image.accessibilityDescription = "Denoback"
            return image
        }
        return NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: "Denoback")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Self.menuBarIcon()
        // Linksklick: Schnellmenü. Rechtsklick (oder ctrl-Klick): klassisches Menü.
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        classicMenu.delegate = self

        model = AppModel(manager: manager)
        model.openEditor = { [weak self] item in self?.openEditor(item) }
        popover.behavior = .transient
        popover.animates = true
        let quick = NSHostingController<QuickPanel>(rootView: QuickPanel(model: model) { [weak self] page in
            self?.popover.performClose(nil)
            self?.show(page)
        })
        // Größe selbst setzen: Wächst das Popover nach dem Öffnen, rutscht es sonst über den Bildschirmrand.
        quick.sizingOptions = []
        popover.contentViewController = quick

        NSApp.mainMenu = buildMainMenu()
        manager.apply()

        // Beim allerersten Start direkt die Bibliothek zeigen.
        // `open Denoback.app --args -DenobackOpenPage playback` öffnet direkt eine Seite.
        let openArg = UserDefaults.standard.string(forKey: "DenobackOpenPage")
        if openArg == "editor" {
            openEditor(nil)
        } else if openArg == "quick" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showPopover() }
        } else if openArg == "menu" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showClassicMenu() }
        } else if let page = openArg.flatMap(Page.init(rawValue:)) {
            show(page)
        } else if manager.settings.library.isEmpty {
            show(.library)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let item = urls.lazy.compactMap(WallpaperItem.init(url:)).first else { return }
        // Doppelklick auf eine Szene öffnet sie im Editor, alles andere wird Hintergrund.
        if item.kind == .scene, model != nil {
            _ = manager.addToLibrary([item])
            openEditor(item)
        } else {
            manager.setWallpaper(item, screenID: nil)
        }
    }

    /// Öffnet den Editor; eine Szene, die schon offen ist, kommt nach vorn.
    func openEditor(_ item: WallpaperItem?) {
        if let item, let open = editors.first(where: { $0.editor.item == item }) {
            open.present()
            return
        }
        let controller = SceneEditorController(app: model, item: item)
        controller.onClose = { [weak self, weak controller] in
            self?.editors.removeAll { $0 === controller }
        }
        editors.append(controller)
        controller.present()
    }

    // Klick aufs App-Symbol (Finder/Dock), während die App schon läuft.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show(.screens)
        return false
    }

    private func show(_ page: Page) {
        if mainWindow == nil { mainWindow = MainWindowController(model: model) }
        mainWindow?.show(page)
    }

    // MARK: - Menüleiste

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showClassicMenu()
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func showClassicMenu() {
        popover.performClose(nil)
        statusItem.menu = classicMenu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        // Vor dem Anzeigen auf die volle Inhaltshöhe bringen (der Inhalt ändert sich je nach Auswahl).
        if let host = popover.contentViewController as? NSHostingController<QuickPanel> {
            let size = host.sizeThatFits(in: NSSize(width: QuickPanel.totalWidth, height: 2000))
            popover.contentSize = NSSize(width: QuickPanel.totalWidth, height: ceil(size.height))
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Klassisches Menü (Rechtsklick), gegliedert in: Jetzt · Darstellung · Wiedergabe · Hintergründe · App.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let s = manager.settings
        let screens = NSScreen.screens

        // Jetzt
        menu.addItem(.sectionHeader(title: "Now"))
        if s.sameOnAll || screens.count == 1 {
            menu.addItem(statusLine(screens.count > 1 ? "All Displays" : nil,
                                    screens.first.flatMap(manager.effectiveAssignment(for:))))
        } else {
            for screen in screens {
                menu.addItem(statusLine(screen.localizedName, manager.effectiveAssignment(for: screen)))
            }
        }
        let status = NSMenuItem(title: manager.playbackStatus, action: nil, keyEquivalent: "")
        status.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)
        status.isEnabled = false
        menu.addItem(status)

        // Darstellung – direkt wählbar statt im Untermenü
        let current = Set(screens.compactMap { manager.effectiveAssignment(for: $0)?.mode })
        let kinds = Set(screens.compactMap { manager.effectiveAssignment(for: $0)?.item.kind })
        if !kinds.isEmpty {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: "Display Mode"))
            for mode in DisplayMode.allCases {
                let entry = item(mode.title, #selector(setMode(_:)), symbol: mode.symbol)
                entry.representedObject = mode.rawValue
                entry.state = current == [mode] ? .on : (current.contains(mode) ? .mixed : .off)
                entry.isEnabled = kinds.contains { DisplayMode.allowed(for: $0).contains(mode) }
                menu.addItem(entry)
            }
        }

        // Wiedergabe
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Playback"))
        let pause = item(s.paused ? "Resume" : "Pause", #selector(togglePaused),
                         key: "p", symbol: s.paused ? "play.fill" : "pause.fill")
        pause.isEnabled = manager.hasVideo || s.paused
        menu.addItem(pause)
        let mute = item("Sound", #selector(toggleMuted), symbol: "speaker.wave.2.fill")
        mute.state = s.muted ? .off : .on
        mute.isEnabled = manager.hasVideo
        menu.addItem(mute)
        let visible = item("Only When Visible", #selector(toggleWhenVisible), symbol: "eye.fill")
        visible.state = s.playback == .whenVisible ? .on : .off
        menu.addItem(visible)
        let power = item("Only on Power Adapter", #selector(toggleOnlyOnPower), symbol: "bolt.fill")
        power.state = s.onlyOnPower ? .on : .off
        menu.addItem(power)

        // Hintergründe
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Wallpapers"))
        let recentsItem = item("Recently Used", nil, symbol: "clock.arrow.circlepath")
        let recents = NSMenu()
        let active = Set(screens.compactMap { manager.effectiveAssignment(for: $0)?.item })
        for recent in s.recents {
            let entry = item(recent.name, #selector(applyRecent(_:)),
                             symbol: recent.kind == .video ? "film" : recent.kind == .scene ? "square.stack.3d.up" : "photo")
            entry.representedObject = recent
            entry.state = active.contains(recent) ? .on : .off
            entry.isEnabled = recent.exists
            recents.addItem(entry)
        }
        if s.recents.isEmpty {
            let empty = NSMenuItem(title: "Nothing yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            recents.addItem(empty)
        }
        recentsItem.submenu = recents
        menu.addItem(recentsItem)
        menu.addItem(item("Library…", #selector(openLibrary), key: "l", symbol: "photo.stack"))
        menu.addItem(item("Create New Wallpaper…", #selector(newScene), key: "n", symbol: "wand.and.stars"))

        // App
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(openSettings), key: ",", symbol: "gearshape"))
        menu.addItem(item("Quit Denoback", #selector(quit), key: "q", symbol: "power"))
    }

    private func statusLine(_ screenName: String?, _ assignment: Assignment?) -> NSMenuItem {
        let text = assignment.map { "\($0.item.name) · \($0.mode.title)" } ?? "No Wallpaper"
        let title = screenName.map { "\($0): \(text)" } ?? text
        let entry = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        entry.image = NSImage(systemSymbolName: "display", accessibilityDescription: nil)
        entry.isEnabled = false
        return entry
    }

    private func item(_ title: String, _ action: Selector?, key: String = "", symbol: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return item
    }

    // MARK: - Aktionen

    @objc private func openLibrary() { show(.library) }
    @objc private func openSettings() { show(.screens) }
    @objc private func newScene() { openEditor(nil) }
    @objc private func togglePaused() { manager.togglePaused() }
    @objc private func toggleMuted() { manager.toggleMuted() }
    @objc private func toggleOnlyOnPower() { manager.setOnlyOnPower(!manager.settings.onlyOnPower) }
    @objc private func toggleWhenVisible() {
        manager.setPlaybackPolicy(manager.settings.playback == .whenVisible ? .always : .whenVisible)
    }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func applyRecent(_ sender: NSMenuItem) {
        guard let recent = sender.representedObject as? WallpaperItem else { return }
        manager.setWallpaper(recent, screenID: nil)
    }

    @objc private func setMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = DisplayMode(rawValue: raw) else { return }
        manager.setMode(mode, screenID: nil)
    }

    // MARK: - Hauptmenü (sichtbar, solange das Fenster offen ist)

    private func buildMainMenu() -> NSMenu {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Denoback",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Denoback", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Denoback", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(submenu(appMenu))

        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(submenu(fileMenu))

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(submenu(editMenu))

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        main.addItem(submenu(windowMenu))
        NSApp.windowsMenu = windowMenu

        return main
    }

    private func submenu(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem()
        item.submenu = menu
        return item
    }
}
