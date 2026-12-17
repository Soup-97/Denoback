import AppKit
import UniformTypeIdentifiers

enum WallpaperKind: String, Codable {
    case image, video
}

enum Scaling: String, Codable, CaseIterable, Identifiable {
    case fill, fit

    var id: String { rawValue }
    var title: String {
        switch self {
        case .fill: return "Füllen"
        case .fit: return "Einpassen"
        }
    }
}

/// Wie ein Hintergrund dargestellt wird.
enum DisplayMode: String, Codable, CaseIterable, Identifiable {
    case still, animated, interactive

    var id: String { rawValue }

    var title: String {
        switch self {
        case .still: return "Standbild"
        case .animated: return "Animiert"
        case .interactive: return "Interaktiv"
        }
    }

    var explanation: String {
        switch self {
        case .still: return "Zeigt ein festes Bild. Braucht praktisch keine Energie."
        case .animated: return "Spielt das Video in Endlosschleife ab."
        case .interactive: return "Der Hintergrund bewegt sich leicht mit dem Mauszeiger (Parallax-Effekt)."
        }
    }

    static func allowed(for kind: WallpaperKind) -> [DisplayMode] {
        kind == .video ? allCases : [.still, .interactive]
    }

    static func defaultMode(for kind: WallpaperKind) -> DisplayMode {
        kind == .video ? .animated : .still
    }
}

/// Wann Videos abgespielt werden.
enum PlaybackPolicy: String, Codable, CaseIterable, Identifiable {
    case always, whenVisible

    var id: String { rawValue }
    var title: String {
        switch self {
        case .always: return "Immer"
        case .whenVisible: return "Nur wenn der Schreibtisch sichtbar ist"
        }
    }
}

/// Was auf dem Sperrbildschirm zu sehen ist.
enum LockScreenMode: String, Codable, CaseIterable, Identifiable {
    case desktop, custom

    var id: String { rawValue }
    var title: String {
        switch self {
        case .desktop: return "Standbild vom Schreibtisch"
        case .custom: return "Eigenes Bild"
        }
    }
}

struct WallpaperItem: Codable, Hashable {
    let path: String
    let kind: WallpaperKind

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var exists: Bool { FileManager.default.fileExists(atPath: path) }

    init?(url: URL) {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return nil }
        if type.conforms(to: .movie) || type.conforms(to: .video) {
            kind = .video
        } else if type.conforms(to: .image) {
            kind = .image
        } else {
            return nil
        }
        // Symlinks auflösen, damit dieselbe Datei nie doppelt in der Bibliothek landet.
        path = url.resolvingSymlinksInPath().standardizedFileURL.path
    }
}

/// Ein Hintergrund samt Darstellungsmodus, zugewiesen an einen Bildschirm.
struct Assignment: Codable, Hashable {
    var item: WallpaperItem
    var mode: DisplayMode

    init(item: WallpaperItem, mode: DisplayMode) {
        self.item = item
        self.mode = DisplayMode.allowed(for: item.kind).contains(mode) ? mode : .defaultMode(for: item.kind)
    }
}

struct AppSettings: Codable {
    /// Schlüssel für „gleich auf allen Bildschirmen“.
    static let allScreensKey = "*"

    /// Zuordnung Bildschirm-UUID (oder `allScreensKey`) → Hintergrund
    var assignments: [String: Assignment] = [:]
    var sameOnAll = true
    var recents: [WallpaperItem] = []
    var library: [WallpaperItem] = []
    var scaling: Scaling = .fill
    var parallax: Double = 0.5

    var playback: PlaybackPolicy = .whenVisible
    var onlyOnPower = true
    var muted = true
    var paused = false

    var lockScreen: LockScreenMode = .desktop
    var lockScreenImage: String?

    init() {}

    /// Der Hintergrund, der auf diesem Bildschirm gerade gelten soll.
    func assignment(for screenID: String) -> Assignment? {
        sameOnAll ? assignments[Self.allScreensKey] : assignments[screenID]
    }

    var lockScreenItem: WallpaperItem? {
        guard lockScreen == .custom, let path = lockScreenImage,
              let item = WallpaperItem(url: URL(fileURLWithPath: path)), item.exists else { return nil }
        return item
    }

    // MARK: Tolerant decodieren, damit alte Einstellungen weiter funktionieren.

    private enum LegacyKeys: String, CodingKey { case pauseOnBattery }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)

        if let new = try? c.decodeIfPresent([String: Assignment].self, forKey: .assignments) {
            assignments = new
        } else if let old = try? c.decodeIfPresent([String: WallpaperItem].self, forKey: .assignments) {
            assignments = old.mapValues { Assignment(item: $0, mode: .defaultMode(for: $0.kind)) }
        }
        // Alte Versionen speicherten pro Bildschirm.
        sameOnAll = try c.decodeIfPresent(Bool.self, forKey: .sameOnAll)
            ?? (assignments.isEmpty || assignments[Self.allScreensKey] != nil)
        recents = try c.decodeIfPresent([WallpaperItem].self, forKey: .recents) ?? []
        library = try c.decodeIfPresent([WallpaperItem].self, forKey: .library) ?? recents
        scaling = try c.decodeIfPresent(Scaling.self, forKey: .scaling) ?? .fill
        parallax = try c.decodeIfPresent(Double.self, forKey: .parallax) ?? 0.5
        playback = try c.decodeIfPresent(PlaybackPolicy.self, forKey: .playback) ?? .whenVisible
        onlyOnPower = try c.decodeIfPresent(Bool.self, forKey: .onlyOnPower)
            ?? legacy.decodeIfPresent(Bool.self, forKey: .pauseOnBattery) ?? true
        muted = try c.decodeIfPresent(Bool.self, forKey: .muted) ?? true
        paused = try c.decodeIfPresent(Bool.self, forKey: .paused) ?? false
        lockScreen = try c.decodeIfPresent(LockScreenMode.self, forKey: .lockScreen) ?? .desktop
        lockScreenImage = try c.decodeIfPresent(String.self, forKey: .lockScreenImage)
    }
}

extension Notification.Name {
    /// Einstellungen oder Wiedergabezustand haben sich geändert.
    static let denobackSettingsChanged = Notification.Name("DenobackSettingsChanged")
}

final class SettingsStore {
    private static let key = "DenobackSettings"
    private let defaults = UserDefaults.standard

    var settings: AppSettings {
        didSet {
            save()
            NotificationCenter.default.post(name: .denobackSettingsChanged, object: nil)
        }
    }

    init() {
        if let data = defaults.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: Self.key)
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    /// Stabile Kennung des Bildschirms, auch über Neustarts hinweg.
    var displayUUID: String? {
        guard let id = displayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
