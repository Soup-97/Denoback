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
    case image, particles, effect, text, glow
    var id: String { rawValue }

    var title: String {
        switch self {
        case .image: return "Image"
        case .particles: return "Particles"
        case .effect: return "Effect"
        case .text: return "Text & Clock"
        case .glow: return "Light"
        }
    }

    var symbol: String {
        switch self {
        case .image: return "photo"
        case .particles: return "sparkles"
        case .effect: return "wand.and.stars"
        case .text: return "textformat"
        case .glow: return "sun.max"
        }
    }
}

enum ParticleStyle: String, Codable, CaseIterable, Identifiable {
    case snow, stars, fireflies, bubbles, rain, embers
    case petals, leaves, confetti, dust, shootingStars, warp, fireworks
    var id: String { rawValue }

    var title: String {
        switch self {
        case .snow: return "Snow"
        case .stars: return "Stars"
        case .fireflies: return "Fireflies"
        case .bubbles: return "Bubbles"
        case .rain: return "Rain"
        case .embers: return "Embers"
        case .petals: return "Petals"
        case .leaves: return "Leaves"
        case .confetti: return "Confetti"
        case .dust: return "Dust"
        case .shootingStars: return "Shooting Stars"
        case .warp: return "Warp"
        case .fireworks: return "Fireworks"
        }
    }
}

/// Full-screen effect of an effect layer.
enum EffectStyle: String, Codable, CaseIterable, Identifiable {
    case aurora, fog, waves, rays, colorFlow, neonGrid, lightning, grain, vignette
    var id: String { rawValue }

    var title: String {
        switch self {
        case .aurora: return "Aurora"
        case .fog: return "Fog"
        case .waves: return "Waves"
        case .rays: return "Light Rays"
        case .colorFlow: return "Color Flow"
        case .neonGrid: return "Neon Grid"
        case .lightning: return "Lightning"
        case .grain: return "Film Grain"
        case .vignette: return "Vignette"
        }
    }

    var symbol: String {
        switch self {
        case .aurora: return "wind"
        case .fog: return "cloud.fog"
        case .waves: return "water.waves"
        case .rays: return "sun.haze"
        case .colorFlow: return "paintpalette"
        case .neonGrid: return "grid"
        case .lightning: return "cloud.bolt"
        case .grain: return "film"
        case .vignette: return "circle.dashed"
        }
    }

    var explanation: String {
        switch self {
        case .aurora: return "Glowing curtains that drift across the sky."
        case .fog: return "Soft clouds that roll past."
        case .waves: return "Layered water with a moving surface."
        case .rays: return "Beams of light falling in from above."
        case .colorFlow: return "Large, soft color clouds that blend into each other."
        case .neonGrid: return "A retro grid that rushes toward you."
        case .lightning: return "A flash now and then, with bolts."
        case .grain: return "Fine, moving noise like on old film."
        case .vignette: return "Darkens the edges of the picture."
        }
    }

    /// Color, second color, opacity and height the effect starts with.
    var defaults: (color: String, color2: String, opacity: Double, y: Double, scale: Double) {
        switch self {
        case .aurora: return ("#4DFFB0", "#8A5CFF", 0.85, 0.4, 0.6)
        case .fog: return ("#DDE6F0", "#FFFFFF", 0.5, 0.7, 0.6)
        case .waves: return ("#1E88C9", "#0A3D6B", 0.85, 0.7, 0.4)
        case .rays: return ("#FFE9B0", "#FFFFFF", 0.6, 0, 0.8)
        case .colorFlow: return ("#FF4D8D", "#4D7CFF", 0.8, 0.5, 0.6)
        case .neonGrid: return ("#FF3DDB", "#39E6FF", 0.9, 0.6, 0.5)
        case .lightning: return ("#CFE0FF", "#FFFFFF", 0.9, 0.5, 0.5)
        case .grain: return ("#FFFFFF", "#000000", 0.15, 0.5, 0.5)
        case .vignette: return ("#000000", "#000000", 0.7, 0.5, 0.5)
        }
    }

    var usesSecondColor: Bool { [.aurora, .waves, .colorFlow, .neonGrid].contains(self) }
    var usesColor: Bool { self != .grain }
    var moves: Bool { self != .vignette }
    /// Name of the vertical position slider, if the effect has one.
    var heightTitle: String? {
        switch self {
        case .aurora, .fog: return "Top ↕ Bottom"
        case .waves: return "Water Level"
        case .neonGrid: return "Horizon"
        default: return nil
        }
    }
    /// Name of the size slider.
    var scaleTitle: String {
        switch self {
        case .aurora, .fog: return "Height"
        case .waves: return "Wave Height"
        case .rays: return "Length"
        case .colorFlow: return "Size"
        case .neonGrid: return "Density"
        case .lightning: return "Frequency"
        case .grain: return "Grain Size"
        case .vignette: return "Reach"
        }
    }
}

/// Dauerhafte Bewegung einer Ebene.
enum LayerAnimation: String, Codable, CaseIterable, Identifiable {
    case none, float, pulse, spin, drift, flicker, sway, orbit, bounce, fade, zoom, shake
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "None"
        case .float: return "Float"
        case .pulse: return "Pulse"
        case .spin: return "Spin"
        case .drift: return "Drift"
        case .flicker: return "Flicker"
        case .sway: return "Sway"
        case .orbit: return "Orbit"
        case .bounce: return "Bounce"
        case .fade: return "Fade"
        case .zoom: return "Slow Zoom"
        case .shake: return "Shake"
        }
    }
}

/// Wie eine Ebene auf den Mauszeiger reagiert (nur im Modus „Interaktiv“).
enum MouseReaction: String, Codable, CaseIterable, Identifiable {
    case none, depth, follow, repel, tilt, grow, lightUp
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "None"
        case .depth: return "Depth"
        case .follow: return "Follows the mouse"
        case .repel: return "Avoids the mouse"
        case .tilt: return "Tilts in 3D"
        case .grow: return "Grows near the mouse"
        case .lightUp: return "Lights up near the mouse"
        }
    }

    var explanation: String {
        switch self {
        case .none: return "Stays in place."
        case .depth: return "Shifts against the mouse for a sense of depth."
        case .follow: return "Moves toward the pointer."
        case .repel: return "Moves away from the pointer."
        case .tilt: return "Turns toward the pointer like a card."
        case .grow: return "Gets bigger the closer the pointer is."
        case .lightUp: return "Faint at rest, bright when the pointer comes close."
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
    var effect: EffectStyle = .aurora
    /// Second color of effects that use two.
    var color2 = "#FFFFFF"
    /// Picture adjustments (image layers): blur 0…1, saturation and brightness around 1.
    var blur: Double = 0
    var saturation: Double = 1
    var brightness: Double = 1
    /// Colored halo around text, 0…1.
    var halo: Double = 0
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
        case .effect: use(effect)
        }
    }

    /// Switches the effect and takes over its starting values.
    mutating func use(_ style: EffectStyle) {
        let d = style.defaults
        effect = style
        color = d.color; color2 = d.color2; opacity = d.opacity; y = d.y; scale = d.scale
    }

    /// Whether the layer fills the whole screen and so has no frame of its own.
    var isFullScreen: Bool { kind == .particles || kind == .effect }

    var symbol: String { kind == .effect ? effect.symbol : kind.symbol }

    // Tolerant lesen: fehlende Felder bekommen ihre Standardwerte.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.decodeIfPresent(String.self, forKey: .name) ?? "Layer",
                  kind: try c.decodeIfPresent(SceneLayerKind.self, forKey: .kind) ?? .glow)
        // Unknown styles from a newer version fall back instead of making the scene unreadable.
        if kind == .effect, let style = try? c.decodeIfPresent(EffectStyle.self, forKey: .effect) { use(style) }
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        isVisible = try c.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        image = try c.decodeIfPresent(String.self, forKey: .image)
        particles = (try? c.decodeIfPresent(ParticleStyle.self, forKey: .particles)) ?? particles
        color2 = try c.decodeIfPresent(String.self, forKey: .color2) ?? color2
        blur = try c.decodeIfPresent(Double.self, forKey: .blur) ?? blur
        saturation = try c.decodeIfPresent(Double.self, forKey: .saturation) ?? saturation
        brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? brightness
        halo = try c.decodeIfPresent(Double.self, forKey: .halo) ?? halo
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? text
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? fontSize
        bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? bold
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? color
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? x
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? y
        scale = try c.decodeIfPresent(Double.self, forKey: .scale) ?? scale
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? opacity
        rotation = try c.decodeIfPresent(Double.self, forKey: .rotation) ?? rotation
        animation = (try? c.decodeIfPresent(LayerAnimation.self, forKey: .animation)) ?? animation
        speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? speed
        reaction = (try? c.decodeIfPresent(MouseReaction.self, forKey: .reaction)) ?? reaction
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
        layers.contains { layer in
            guard layer.isVisible else { return false }
            switch layer.kind {
            case .particles: return true
            case .effect: return layer.effect.moves || layer.animation != .none
            case .text: return layer.animation != .none || layer.text.contains("{time}") || layer.text.contains("{zeit}")
            case .image, .glow: return layer.animation != .none
            }
        }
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
    case northernLights, cherryBlossom, ocean, neonDrive, thunderstorm, colorFlow, celebration
    var id: String { rawValue }

    var title: String {
        switch self {
        case .empty: return "Empty"
        case .starryNight: return "Starry Night"
        case .snowfall: return "Snowfall"
        case .fireflies: return "Fireflies"
        case .clock: return "Big Clock"
        case .northernLights: return "Northern Lights"
        case .cherryBlossom: return "Cherry Blossom"
        case .ocean: return "Ocean"
        case .neonDrive: return "Neon Drive"
        case .thunderstorm: return "Thunderstorm"
        case .colorFlow: return "Color Flow"
        case .celebration: return "Celebration"
        }
    }

    var symbol: String {
        switch self {
        case .empty: return "square.dashed"
        case .starryNight: return "moon.stars"
        case .snowfall: return "snowflake"
        case .fireflies: return "sparkles"
        case .clock: return "clock"
        case .northernLights: return "wind"
        case .cherryBlossom: return "camera.macro"
        case .ocean: return "water.waves"
        case .neonDrive: return "grid"
        case .thunderstorm: return "cloud.bolt.rain"
        case .colorFlow: return "paintpalette"
        case .celebration: return "party.popper"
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
        case .northernLights:
            doc.background = SceneBackground(colors: ["#020716", "#07182E", "#0D2B3A"], angle: 0)
            var stars = Self.particles(.stars, amount: 0.6); stars.strength = 0.15
            var aurora = Self.effect(.aurora); aurora.reaction = .depth; aurora.strength = 0.4
            let shooting = Self.particles(.shootingStars, amount: 0.3)
            var fog = Self.effect(.fog); fog.y = 0.92; fog.scale = 0.35; fog.opacity = 0.25; fog.color = "#8FC7C9"
            doc.layers = [stars, aurora, shooting, fog]
        case .cherryBlossom:
            doc.background = SceneBackground(colors: ["#F7C9D4", "#E39BB5", "#8E6C9C"], angle: 20)
            var sun = SceneLayer(name: "Sun", kind: .glow)
            sun.color = "#FFF3DC"; sun.x = 0.22; sun.y = 0.2; sun.scale = 0.5; sun.opacity = 0.8
            var rays = Self.effect(.rays); rays.x = 0.22; rays.opacity = 0.35
            var back = Self.particles(.petals, amount: 0.3); back.name = "Petals (back)"; back.opacity = 0.6; back.strength = 0.15
            var front = Self.particles(.petals, amount: 0.45); front.strength = 0.6
            doc.layers = [sun, rays, back, front]
        case .ocean:
            doc.background = SceneBackground(colors: ["#FFB27A", "#F0718A", "#5B4B8A"], angle: 0)
            var sun = SceneLayer(name: "Sunset", kind: .glow)
            sun.color = "#FFE3A3"; sun.y = 0.58; sun.scale = 0.4; sun.opacity = 0.95
            sun.reaction = .depth; sun.strength = 0.2
            var waves = Self.effect(.waves); waves.y = 0.66; waves.color = "#3E6FA8"; waves.color2 = "#14264F"
            waves.reaction = .depth; waves.strength = 0.3
            doc.layers = [sun, waves]
        case .neonDrive:
            doc.background = SceneBackground(colors: ["#0B0221", "#3A0A5E", "#FF4F9A", "#12042B"], angle: 0)
            var sun = SceneLayer(name: "Sun", kind: .glow)
            sun.color = "#FFB347"; sun.y = 0.5; sun.scale = 0.34; sun.opacity = 1; sun.animation = .pulse; sun.speed = 0.5
            let stars = Self.particles(.stars, amount: 0.4)
            let grid = Self.effect(.neonGrid)
            let vignette = Self.effect(.vignette)
            doc.layers = [stars, sun, grid, vignette]
        case .thunderstorm:
            doc.background = SceneBackground(colors: ["#0A0E17", "#1B2433", "#2E3A4A"], angle: 0)
            var clouds = Self.effect(.fog); clouds.name = "Clouds"; clouds.y = 0.12; clouds.scale = 0.6
            clouds.color = "#6E7B8F"; clouds.opacity = 0.7
            let lightning = Self.effect(.lightning)
            let rain = Self.particles(.rain, amount: 0.8)
            doc.layers = [lightning, clouds, rain]
        case .colorFlow:
            doc.background = SceneBackground(colors: ["#1A0B2E", "#0B1A3A"], angle: 45)
            var grain = Self.effect(.grain); grain.opacity = 0.08
            doc.layers = [Self.effect(.colorFlow), grain]
        case .celebration:
            doc.background = SceneBackground(colors: ["#070B22", "#1A1440", "#3B1F52"], angle: 0)
            var confetti = Self.particles(.confetti, amount: 0.25); confetti.reaction = .depth; confetti.strength = 0.5
            doc.layers = [Self.particles(.stars, amount: 0.3), Self.particles(.fireworks, amount: 0.5), confetti]
        }
        return doc
    }

    private static func particles(_ style: ParticleStyle, amount: Double) -> SceneLayer {
        var layer = SceneLayer(name: style.title, kind: .particles)
        layer.particles = style
        layer.color = style.defaultColor
        layer.scale = amount
        return layer
    }

    private static func effect(_ style: EffectStyle) -> SceneLayer {
        var layer = SceneLayer(name: style.title, kind: .effect)
        layer.use(style)
        return layer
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
