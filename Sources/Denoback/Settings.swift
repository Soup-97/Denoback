import AppKit
import UniformTypeIdentifiers

enum WallpaperKind: String, Codable {
    case image, video
    /// Im Denoback-Editor gebaute Szene (Paket „.denoback“).
    case scene

    var title: String {
        switch self {
        case .image: return "Image"
        case .video: return "Video"
        case .scene: return "Scene"
        }
    }

    /// Symbol für Etiketten auf Vorschaubildern.
    var symbol: String {
        switch self {
        case .image: return "photo"
        case .video: return "play.fill"
        case .scene: return "square.stack.3d.up.fill"
        }
    }

    /// Hat eigene Bewegung (Video läuft, Szene animiert).
    var isAnimatable: Bool { self != .image }
}

enum Scaling: String, Codable, CaseIterable, Identifiable {
    case fill, fit

    var id: String { rawValue }
    var title: String {
        switch self {
        case .fill: return "Fill"
        case .fit: return "Fit"
        }
    }
}

/// Wie ein Hintergrund dargestellt wird.
enum DisplayMode: String, Codable, CaseIterable, Identifiable {
    case still, animated, interactive

    var id: String { rawValue }

    var title: String {
        switch self {
        case .still: return "Still"
        case .animated: return "Animated"
        case .interactive: return "Interactive"
        }
    }

    var explanation: String {
        switch self {
        case .still: return "Shows a still image. Uses almost no energy."
        case .animated: return "The video or scene plays in a loop."
        case .interactive: return "The wallpaper moves slightly with the pointer (parallax effect)."
        }
    }

    static func allowed(for kind: WallpaperKind) -> [DisplayMode] {
        kind.isAnimatable ? allCases : [.still, .interactive]
    }

    static func defaultMode(for kind: WallpaperKind) -> DisplayMode {
        kind.isAnimatable ? .animated : .still
    }

    /// Wert der Kategorie auf dem Community-Server.
    var categoryValue: String { self == .still ? "static" : rawValue }

    init?(categoryValue: String?) {
        switch categoryValue {
        case "static": self = .still
        case "animated": self = .animated
        case "interactive": self = .interactive
        default: return nil
        }
    }
}

/// Wann Videos abgespielt werden.
enum PlaybackPolicy: String, Codable, CaseIterable, Identifiable {
    case always, whenVisible

    var id: String { rawValue }
    var title: String {
        switch self {
        case .always: return "Always"
        case .whenVisible: return "Only when the desktop is visible"
        }
    }
}

/// Was auf dem Sperrbildschirm zu sehen ist.
enum LockScreenMode: String, Codable, CaseIterable, Identifiable {
    case desktop, custom

    var id: String { rawValue }
    var title: String {
        switch self {
        case .desktop: return "Still of the desktop"
        case .custom: return "Custom Image"
        }
    }
}

struct WallpaperItem: Codable, Hashable, Identifiable {
    var id: String { path }

    let path: String
    let kind: WallpaperKind

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var exists: Bool { FileManager.default.fileExists(atPath: path) }

    init?(url: URL) {
        if ScenePackage.isPackage(url) {
            guard FileManager.default.fileExists(atPath: url.appendingPathComponent(ScenePackage.documentName).path)
            else { return nil }
            kind = .scene
            path = url.resolvingSymlinksInPath().standardizedFileURL.path
            return
        }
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

    /// Adresse des Community-Servers. Nicht in der Oberfläche änderbar: Sie wird beim Bauen
    /// fest eingetragen (Info.plist-Schlüssel `DenobackServerURL`, siehe scripts/build-app.sh).
    /// Nur für Entwicklung lässt sie sich per Startargument überschreiben:
    /// `open build.noindex/Denoback.app --args -DenobackServerURL http://127.0.0.1:8090`
    static var serverURL: String {
        if let dev = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["DenobackServerURL"] as? String {
            return dev
        }
        return Bundle.main.object(forInfoDictionaryKey: "DenobackServerURL") as? String ?? ""
    }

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
