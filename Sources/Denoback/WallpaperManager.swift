import AppKit
import AVFoundation
import CryptoKit

/// Verwaltet pro Bildschirm den Hintergrund.
///
/// - Standbilder laufen über den normalen System-Hintergrund (kostet keine Energie).
/// - Animierte und interaktive Hintergründe zeichnet ein eigenes Fenster auf Schreibtisch-Ebene.
/// - Ist ein eigenes Sperrbildschirm-Bild gewählt, zeichnet Denoback den Schreibtisch immer selbst
///   und der System-Hintergrund (den macOS auf dem Sperrbildschirm zeigt) bleibt dieses Bild.
final class WallpaperManager {
    let store: SettingsStore
    private let power = PowerMonitor()
    private var windows: [String: WallpaperWindow] = [:]
    private var screensAsleep = false
    private var screensLocked = false
    private var parallaxTimer: Timer?
    private var lastMouse: NSPoint?

    var settings: AppSettings { store.settings }

    init(store: SettingsStore) {
        self.store = store

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        let wc = NSWorkspace.shared.notificationCenter
        wc.addObserver(self, selector: #selector(sleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        wc.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        wc.addObserver(self, selector: #selector(wake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        wc.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)

        let dc = DistributedNotificationCenter.default()
        dc.addObserver(self, selector: #selector(locked), name: .init("com.apple.screenIsLocked"), object: nil)
        dc.addObserver(self, selector: #selector(unlocked), name: .init("com.apple.screenIsUnlocked"), object: nil)

        power.onChange = { [weak self] in self?.updatePlayback() }
    }

    // MARK: - Ändern

    private func update(_ change: (inout AppSettings) -> Void) {
        var s = store.settings
        change(&s)
        store.settings = s
        apply()
    }

    /// Schlüssel, die eine Änderung betrifft. `screenID == nil` heißt: alle Bildschirme.
    private static func keys(for screenID: String?, in s: AppSettings) -> [String] {
        if s.sameOnAll { return [AppSettings.allScreensKey] }
        if let screenID { return [screenID] }
        return NSScreen.screens.compactMap(\.displayUUID)
    }

    /// Wechselt von „überall gleich“ auf „pro Bildschirm“, ohne dass sich sichtbar etwas ändert.
    private static func splitSameOnAll(_ s: inout AppSettings) {
        let all = s.assignments[AppSettings.allScreensKey]
        for id in NSScreen.screens.compactMap(\.displayUUID) { s.assignments[id] = all }
        s.sameOnAll = false
    }

    func setWallpaper(_ item: WallpaperItem, screenID: String?) {
        update { s in
            if screenID != nil && s.sameOnAll && NSScreen.screens.count > 1 { Self.splitSameOnAll(&s) }
            for key in Self.keys(for: screenID, in: s) {
                let mode = s.assignments[key]?.mode ?? .defaultMode(for: item.kind)
                s.assignments[key] = Assignment(item: item, mode: mode)
            }
            s.recents.removeAll { $0 == item }
            s.recents.insert(item, at: 0)
            s.recents = Array(s.recents.prefix(12))
            if !s.library.contains(item) { s.library.insert(item, at: 0) }
        }
    }

    func setMode(_ mode: DisplayMode, screenID: String?) {
        update { s in
            for key in Self.keys(for: screenID, in: s) {
                guard var a = s.assignments[key], DisplayMode.allowed(for: a.item.kind).contains(mode) else { continue }
                a.mode = mode
                s.assignments[key] = a
            }
        }
    }

    func clear(screenID: String?) {
        update { s in
            if screenID != nil && s.sameOnAll && NSScreen.screens.count > 1 { Self.splitSameOnAll(&s) }
            for key in Self.keys(for: screenID, in: s) { s.assignments[key] = nil }
        }
    }

    func clearAll() { update { $0.assignments.removeAll() } }

    func setSameOnAll(_ on: Bool, sourceScreenID: String?) {
        update { s in
            guard s.sameOnAll != on else { return }
            if on {
                let ids = NSScreen.screens.compactMap(\.displayUUID)
                let source = sourceScreenID.flatMap { s.assignments[$0] }
                    ?? ids.lazy.compactMap { s.assignments[$0] }.first
                s.assignments[AppSettings.allScreensKey] = source
                s.sameOnAll = true
            } else {
                Self.splitSameOnAll(&s)
            }
        }
    }

    func setScaling(_ v: Scaling) { update { $0.scaling = v } }
    func setParallax(_ v: Double) { update { $0.parallax = v } }
    func setPlaybackPolicy(_ v: PlaybackPolicy) { update { $0.playback = v } }
    func setOnlyOnPower(_ v: Bool) { update { $0.onlyOnPower = v } }
    func setMuted(_ v: Bool) { update { $0.muted = v } }
    func setPaused(_ v: Bool) { update { $0.paused = v } }
    func togglePaused() { setPaused(!settings.paused) }
    func toggleMuted() { setMuted(!settings.muted) }
    func setLockScreenMode(_ v: LockScreenMode) { update { $0.lockScreen = v } }
    func setLockScreenImage(_ item: WallpaperItem) {
        update { $0.lockScreenImage = item.path; $0.lockScreen = .custom }
    }

    @discardableResult
    func addToLibrary(_ items: [WallpaperItem]) -> Int {
        var s = store.settings
        let new = items.reduce(into: [WallpaperItem]()) { acc, item in
            if !s.library.contains(item) && !acc.contains(item) { acc.append(item) }
        }
        guard !new.isEmpty else { return 0 }
        s.library.insert(contentsOf: new, at: 0)
        store.settings = s
        return new.count
    }

    func removeFromLibrary(_ item: WallpaperItem) {
        var s = store.settings
        s.library.removeAll { $0 == item }
        s.recents.removeAll { $0 == item }
        store.settings = s
    }

    // MARK: - Zustand

    /// Gilt für die angeschlossenen Bildschirme, gefiltert auf vorhandene Dateien.
    func effectiveAssignment(for screen: NSScreen) -> Assignment? {
        guard let id = screen.displayUUID, let a = settings.assignment(for: id), a.item.exists else { return nil }
        return a
    }

    private var hasAnimation: Bool {
        NSScreen.screens.contains { effectiveAssignment(for: $0).map { $0.item.kind == .video && $0.mode != .still } ?? false }
    }

    var isPlaybackBlocked: Bool { blockReason != nil }

    private var blockReason: String? {
        let s = settings
        if s.paused { return "Pausiert" }
        if screensAsleep { return "Pausiert – Bildschirm aus" }
        if screensLocked { return "Pausiert – Bildschirm gesperrt" }
        if s.onlyOnPower && power.onBattery { return "Pausiert – Akkubetrieb" }
        return nil
    }

    var playbackStatus: String {
        guard hasAnimation else { return "Kein animierter Hintergrund aktiv" }
        if let reason = blockReason { return reason }
        return settings.playback == .always ? "Spielt" : "Spielt, solange der Schreibtisch sichtbar ist"
    }

    var hasVideo: Bool { hasAnimation }

    // MARK: - Anwenden

    func apply() {
        let s = settings
        let lockItem = s.lockScreenItem
        var seen = Set<String>()

        for screen in NSScreen.screens {
            guard let id = screen.displayUUID else { continue }
            seen.insert(id)
            let assignment = effectiveAssignment(for: screen)

            // Fenster nur, wenn nötig: Bewegung, oder das System-Bild ist für den Sperrbildschirm reserviert.
            if let assignment, assignment.mode != .still || lockItem != nil {
                let window = windows[id] ?? WallpaperWindow(screen: screen)
                windows[id] = window
                window.show(assignment, on: screen, scaling: s.scaling, parallax: s.parallax)
            } else {
                removeWindow(id)
            }

            // System-Hintergrund (sichtbar bei Standbild, in Mission Control und auf dem Sperrbildschirm).
            if let lockItem {
                setSystemWallpaper(lockItem.url, on: screen)
            } else if let assignment {
                switch assignment.item.kind {
                case .image: setSystemWallpaper(assignment.item.url, on: screen)
                case .video: setPosterFrame(for: assignment.item, on: screen)
                }
            }
        }
        for id in windows.keys where !seen.contains(id) { removeWindow(id) }
        updatePlayback()
    }

    private func removeWindow(_ id: String) {
        windows.removeValue(forKey: id)?.close()
    }

    func updatePlayback() {
        let s = settings
        let play = !isPlaybackBlocked
        for window in windows.values {
            window.setPlayback(play, policy: s.playback, muted: s.muted)
        }
        updateParallaxTimer()
        NotificationCenter.default.post(name: .denobackSettingsChanged, object: nil)
    }

    // MARK: - Parallax

    private func updateParallaxTimer() {
        let needed = windows.values.contains { $0.isInteractive } && !screensAsleep && !screensLocked
        if needed && parallaxTimer == nil {
            lastMouse = nil
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.trackMouse() }
            RunLoop.main.add(timer, forMode: .common)
            parallaxTimer = timer
            trackMouse()
        } else if !needed {
            parallaxTimer?.invalidate()
            parallaxTimer = nil
        }
    }

    private func trackMouse() {
        let mouse = NSEvent.mouseLocation
        guard mouse != lastMouse else { return }
        lastMouse = mouse
        for window in windows.values where window.isInteractive {
            window.updateParallax(mouse: mouse)
        }
    }

    // MARK: - System-Hintergrund

    private func setSystemWallpaper(_ url: URL, on screen: NSScreen) {
        if NSWorkspace.shared.desktopImageURL(for: screen) == url { return }
        var options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: settings.scaling == .fill,
        ]
        if settings.scaling == .fit { options[.fillColor] = NSColor.black }
        do {
            try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: options)
        } catch {
            NSLog("Denoback: Hintergrund konnte nicht gesetzt werden: \(error)")
        }
    }

    /// Setzt ein Standbild des Videos als System-Hintergrund.
    private func setPosterFrame(for item: WallpaperItem, on screen: NSScreen) {
        let posterURL = Self.posterURL(for: item)
        if FileManager.default.fileExists(atPath: posterURL.path) {
            setSystemWallpaper(posterURL, on: screen)
            return
        }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: item.url))
        generator.appliesPreferredTrackTransform = true
        generator.generateCGImageAsynchronously(for: .zero) { [weak self] cgImage, _, _ in
            guard let cgImage,
                  let data = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]) else { return }
            try? FileManager.default.createDirectory(at: posterURL.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            try? data.write(to: posterURL)
            DispatchQueue.main.async {
                guard let self, self.settings.lockScreenItem == nil,
                      self.effectiveAssignment(for: screen)?.item == item else { return }
                self.setSystemWallpaper(posterURL, on: screen)
            }
        }
    }

    private static func posterURL(for item: WallpaperItem) -> URL {
        let hash = Insecure.MD5.hash(data: Data(item.path.utf8)).map { String(format: "%02x", $0) }.joined()
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Denoback/Posters/\(hash).png")
    }

    // MARK: - Benachrichtigungen

    @objc private func screensChanged() { apply() }
    @objc private func sleep() { screensAsleep = true; updatePlayback() }
    @objc private func wake() { screensAsleep = false; updatePlayback() }
    @objc private func locked() { screensLocked = true; updatePlayback() }
    @objc private func unlocked() { screensLocked = false; updatePlayback() }
}
