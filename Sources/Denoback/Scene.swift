import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Eine Szene ist ein im Denoback-Editor gebauter Hintergrund aus Ebenen.
// Gespeichert als Paket „Name.denoback“ (ein Ordner, den der Finder wie eine Datei zeigt):
//   scene.json   – Aufbau der Szene
//   preview.jpg  – Vorschaubild (auch Standbild für Sperrbildschirm und Mission Control)
//   <uuid>.png … – Bilder, die in Ebenen verwendet werden
// Positionen und Größen sind relativ zur Bildschirmgröße, damit eine Szene auf jedem Bildschirm passt.

extension UTType {
    static let denobackScene = UTType(exportedAs: "app.denoback.scene", conformingTo: .package)
}

enum SceneLayerKind: String, Codable, CaseIterable, Identifiable {
    case image, particles, text, glow
    var id: String { rawValue }

    var title: String {
        switch self {
        case .image: return "Image"
        case .particles: return "Particles"
        case .text: return "Text & Clock"
        case .glow: return "Light"
        }
    }

    var symbol: String {
        switch self {
        case .image: return "photo"
        case .particles: return "sparkles"
        case .text: return "textformat"
        case .glow: return "sun.max"
        }
    }
}

enum ParticleStyle: String, Codable, CaseIterable, Identifiable {
    case snow, stars, fireflies, bubbles, rain, embers
    var id: String { rawValue }

    var title: String {
        switch self {
        case .snow: return "Snow"
        case .stars: return "Stars"
        case .fireflies: return "Fireflies"
        case .bubbles: return "Bubbles"
        case .rain: return "Rain"
        case .embers: return "Embers"
        }
    }
}

/// Dauerhafte Bewegung einer Ebene.
enum LayerAnimation: String, Codable, CaseIterable, Identifiable {
    case none, float, pulse, spin, drift, flicker
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "None"
        case .float: return "Float"
        case .pulse: return "Pulse"
        case .spin: return "Spin"
        case .drift: return "Drift"
        case .flicker: return "Flicker"
        }
    }
}

/// Wie eine Ebene auf den Mauszeiger reagiert (nur im Modus „Interaktiv“).
enum MouseReaction: String, Codable, CaseIterable, Identifiable {
    case none, depth, follow, repel
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "None"
        case .depth: return "Depth"
        case .follow: return "Follows the mouse"
        case .repel: return "Avoids the mouse"
        }
    }

    var explanation: String {
        switch self {
        case .none: return "Stays in place."
        case .depth: return "Shifts against the mouse for a sense of depth."
        case .follow: return "Moves toward the pointer."
        case .repel: return "Moves away from the pointer."
        }
    }
}

struct SceneLayer: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var kind: SceneLayerKind
    var isVisible = true

    /// Dateiname im Paket (nur bei Bild-Ebenen).
    var image: String?
    var particles: ParticleStyle = .snow
    /// Text; {time} and {date} are kept up to date.
    var text = "{time}"
    /// Schriftgröße bezogen auf einen 1920 Punkte breiten Bildschirm.
    var fontSize: Double = 160
    var bold = true
    var color = "#FFFFFF"

    /// Mittelpunkt, 0…1 (y von oben).
    var x: Double = 0.5
    var y: Double = 0.5
    /// Breite relativ zum Bildschirm (Bild, Licht) bzw. Menge (Partikel).
    var scale: Double = 0.5
    var opacity: Double = 1
    var rotation: Double = 0

    var animation: LayerAnimation = .none
    var speed: Double = 1
    var reaction: MouseReaction = .none
    var strength: Double = 0.5

    init(name: String, kind: SceneLayerKind) {
        self.name = name
        self.kind = kind
        switch kind {
        case .particles: scale = 0.5; reaction = .depth; strength = 0.3
        case .glow: color = "#FFD27A"; scale = 0.35; opacity = 0.8; animation = .pulse
        case .text: y = 0.42
        case .image: scale = 0.4
        }
    }

    // Tolerant lesen: fehlende Felder bekommen ihre Standardwerte.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.decodeIfPresent(String.self, forKey: .name) ?? "Layer",
                  kind: try c.decodeIfPresent(SceneLayerKind.self, forKey: .kind) ?? .glow)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        isVisible = try c.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        image = try c.decodeIfPresent(String.self, forKey: .image)
        particles = try c.decodeIfPresent(ParticleStyle.self, forKey: .particles) ?? particles
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? text
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? fontSize
        bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? bold
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? color
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? x
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? y
        scale = try c.decodeIfPresent(Double.self, forKey: .scale) ?? scale
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? opacity
        rotation = try c.decodeIfPresent(Double.self, forKey: .rotation) ?? rotation
        animation = try c.decodeIfPresent(LayerAnimation.self, forKey: .animation) ?? animation
        speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? speed
        reaction = try c.decodeIfPresent(MouseReaction.self, forKey: .reaction) ?? reaction
        strength = try c.decodeIfPresent(Double.self, forKey: .strength) ?? strength
    }
}

struct SceneBackground: Codable, Hashable {
    var colors: [String] = ["#0B1026", "#2B1B4A", "#5A2A5E"]
    /// Richtung des Verlaufs in Grad (0 = von oben nach unten).
    var angle: Double = 0
}

struct SceneDocument: Codable, Hashable {
    var version = 1
    var name = "New Scene"
    var background = SceneBackground()
    /// Von unten nach oben gezeichnet.
    var layers: [SceneLayer] = []

    var isInteractive: Bool { layers.contains { $0.isVisible && $0.reaction != .none } }
    var isAnimated: Bool {
        layers.contains { $0.isVisible && ($0.animation != .none || $0.kind == .particles || ($0.text.contains("{time}") || $0.text.contains("{zeit}"))) }
    }

    /// Passende Darstellung bzw. Kategorie für diese Szene.
    var suggestedMode: DisplayMode { isInteractive ? .interactive : isAnimated ? .animated : .still }
}

// MARK: - Paket lesen und schreiben

enum ScenePackage {
    static let fileExtension = "denoback"
    static let documentName = "scene.json"
    static let previewName = "preview.jpg"

    /// Ordner für eigene Szenen.
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Denoback/Scenes", isDirectory: true)
    }

    static func isPackage(_ url: URL) -> Bool { url.pathExtension.lowercased() == fileExtension }

    static func load(_ url: URL) -> SceneDocument? {
        guard let data = try? Data(contentsOf: url.appendingPathComponent(documentName)) else { return nil }
        return try? JSONDecoder().decode(SceneDocument.self, from: data)
    }

    static func save(_ document: SceneDocument, to url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(document).write(to: url.appendingPathComponent(documentName), options: .atomic)
        // Bilder, die keine Ebene mehr nutzt, aufräumen.
        let used = Set(document.layers.compactMap(\.image))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        for file in files where file != documentName && file != previewName && !used.contains(file) {
            try? FileManager.default.removeItem(at: url.appendingPathComponent(file))
        }
    }

    /// Nur einfache Dateinamen innerhalb des Pakets – nie Pfade nach draußen.
    static func resource(_ name: String?, in package: URL) -> URL? {
        guard let name, !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else { return nil }
        return package.appendingPathComponent(name)
    }

    /// Kopiert ein Bild ins Paket und gibt den neuen Dateinamen zurück.
    static func importImage(_ source: URL, into package: URL) throws -> String {
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let ext = source.pathExtension.isEmpty ? "png" : source.pathExtension.lowercased()
        let name = "\(UUID().uuidString.prefix(8)).\(ext)"
        try FileManager.default.copyItem(at: source, to: package.appendingPathComponent(name))
        return name
    }

    /// Freier Paketname im Szenen-Ordner.
    static func newPackageURL(named name: String) -> URL {
        let base = sanitized(name)
        var url = folder.appendingPathComponent("\(base).\(fileExtension)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(n).\(fileExtension)")
            n += 1
        }
        return url
    }

    static func sanitized(_ name: String) -> String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "/:\\\0")).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Scene" : String(cleaned.prefix(60))
    }

    // MARK: ZIP (zum Hochladen und Herunterladen)

    /// Packt das Paket in eine ZIP-Datei (mit dem Paketordner als oberster Ebene).
    static func zip(_ package: URL) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let out = folder.appendingPathComponent("\(package.deletingPathExtension().lastPathComponent).zip")
        try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", "--norsrc", package.path, out.path])
        return out
    }

    /// Entpackt eine heruntergeladene Szene. Akzeptiert nur genau ein Szenen-Paket mit gültiger scene.json.
    static func unzip(_ zip: URL, into destination: URL) throws -> URL {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, temp.path])

        let packages = (try fm.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil))
            .filter { isPackage($0) }
        guard packages.count == 1, let package = packages.first, load(package) != nil else {
            throw PocketBaseError(message: "The scene is damaged or not a Denoback wallpaper.")
        }
        // Nichts außer einfachen Dateien im Paket zulassen (keine Unterordner, keine Verknüpfungen).
        for file in try fm.contentsOfDirectory(at: package, includingPropertiesForKeys: [.isRegularFileKey]) {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey])
            if values.isRegularFile != true { try fm.removeItem(at: file) }
        }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.moveItem(at: package, to: destination)
        return destination
    }

    private static func run(_ tool: String, _ args: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw PocketBaseError(message: "Could not pack the scene.")
        }
    }
}

// MARK: - Vorlagen

enum SceneTemplate: String, CaseIterable, Identifiable {
    case empty, starryNight, snowfall, fireflies, clock
    var id: String { rawValue }

    var title: String {
        switch self {
        case .empty: return "Empty"
        case .starryNight: return "Starry Night"
        case .snowfall: return "Snowfall"
        case .fireflies: return "Fireflies"
        case .clock: return "Big Clock"
        }
    }

    var symbol: String {
        switch self {
        case .empty: return "square.dashed"
        case .starryNight: return "moon.stars"
        case .snowfall: return "snowflake"
        case .fireflies: return "sparkles"
        case .clock: return "clock"
        }
    }

    var document: SceneDocument {
        var doc = SceneDocument()
        doc.name = self == .empty ? "New Scene" : title
        switch self {
        case .empty:
            doc.background.colors = ["#1B2440", "#3A2F5B"]
        case .starryNight:
            doc.background = SceneBackground(colors: ["#03061A", "#0F1A45", "#2A2260"], angle: 0)
            var stars = SceneLayer(name: "Stars", kind: .particles)
            stars.particles = .stars; stars.scale = 0.7; stars.strength = 0.2
            var moon = SceneLayer(name: "Moon", kind: .glow)
            moon.color = "#F4F1DE"; moon.x = 0.75; moon.y = 0.25; moon.scale = 0.16; moon.opacity = 0.95
            moon.animation = .float; moon.speed = 0.4; moon.reaction = .depth; moon.strength = 0.6
            var halo = SceneLayer(name: "Glow", kind: .glow)
            halo.color = "#7FA7FF"; halo.x = 0.75; halo.y = 0.25; halo.scale = 0.5; halo.opacity = 0.35
            halo.reaction = .depth; halo.strength = 0.4
            doc.layers = [stars, halo, moon]
        case .snowfall:
            doc.background = SceneBackground(colors: ["#0E1B2E", "#25405E", "#6B8CAE"], angle: 0)
            var far = SceneLayer(name: "Snow (back)", kind: .particles)
            far.particles = .snow; far.scale = 0.4; far.opacity = 0.6; far.strength = 0.15
            var near = SceneLayer(name: "Snow (front)", kind: .particles)
            near.particles = .snow; near.scale = 0.6; near.strength = 0.6
            var light = SceneLayer(name: "Lantern", kind: .glow)
            light.color = "#FFC56E"; light.x = 0.2; light.y = 0.7; light.scale = 0.3; light.opacity = 0.55
            light.animation = .flicker; light.speed = 0.6
            doc.layers = [far, light, near]
        case .fireflies:
            doc.background = SceneBackground(colors: ["#04140D", "#0D2A1C", "#1C3B22"], angle: 20)
            var glow = SceneLayer(name: "Forest Light", kind: .glow)
            glow.color = "#9BE58A"; glow.x = 0.5; glow.y = 0.9; glow.scale = 0.9; glow.opacity = 0.3
            var flies = SceneLayer(name: "Fireflies", kind: .particles)
            flies.particles = .fireflies; flies.scale = 0.6; flies.reaction = .follow; flies.strength = 0.25
            doc.layers = [glow, flies]
        case .clock:
            doc.background = SceneBackground(colors: ["#141E30", "#243B55"], angle: 135)
            var glow = SceneLayer(name: "Shine", kind: .glow)
            glow.color = "#6EC6FF"; glow.y = 0.45; glow.scale = 0.6; glow.opacity = 0.35
            glow.reaction = .follow; glow.strength = 0.3
            var time = SceneLayer(name: "Time", kind: .text)
            time.text = "{time}"; time.fontSize = 220; time.y = 0.42
            time.reaction = .depth; time.strength = 0.5
            var date = SceneLayer(name: "Date", kind: .text)
            date.text = "{date}"; date.fontSize = 44; date.bold = false; date.y = 0.58; date.opacity = 0.75
            date.reaction = .depth; date.strength = 0.35
            doc.layers = [glow, time, date]
        }
        return doc
    }
}

// MARK: - Farben als Text (#RRGGBB)

extension NSColor {
    convenience init(hex: String) {
        var value: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))).scanHexInt64(&value)
        self.init(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                  green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        return String(format: "#%02X%02X%02X",
                      Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }
}

extension Color {
    init(hex: String) { self.init(nsColor: NSColor(hex: hex)) }
    var hexString: String { NSColor(self).hexString }
}
