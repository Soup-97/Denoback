import AppKit
import QuartzCore

/// Zeichnet eine Szene mit Core Animation – im Schreibtisch-Fenster und in der Vorschau des Editors.
/// Jede Ebene steckt in einem „Halter“, der für die Mausreaktion verschoben wird;
/// die Ebene selbst trägt Position, Drehung und die Dauer-Animation.
final class SceneRenderer {
    let root = CALayer()
    private let background = CAGradientLayer()
    private var holders: [(layer: SceneLayer, holder: CALayer, content: CALayer)] = []
    private var document = SceneDocument()
    private var package: URL?
    private var size: CGSize = .zero
    private var clockTimer: Timer?
    private var pointer = CGPoint(x: 0.5, y: 0.5)
    private(set) var isAnimating = true

    /// Ob die Ebenen auf die Maus reagieren (Darstellung „Interaktiv“).
    var reactsToMouse = true {
        didSet { if !reactsToMouse { setPointer(CGPoint(x: 0.5, y: 0.5), animated: true) } }
    }

    init() {
        root.isGeometryFlipped = true   // y wächst nach unten, wie im Editor
        root.masksToBounds = true
        root.addSublayer(background)
        root.actions = Self.noActions
        background.actions = Self.noActions
    }

    deinit { clockTimer?.invalidate() }

    static let noActions: [String: CAAction] = [
        "bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "sublayers": NSNull(),
        "transform": NSNull(), "opacity": NSNull(), "hidden": NSNull(), "string": NSNull(),
    ]

    // MARK: - Aufbauen

    func load(_ document: SceneDocument, package: URL?) {
        self.document = document
        self.package = package
        rebuild()
    }

    func layout(_ size: CGSize) {
        guard size != self.size, size.width > 0, size.height > 0 else { return }
        self.size = size
        rebuild()
    }

    private func rebuild() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        holders.forEach { $0.holder.removeFromSuperlayer() }
        holders = []
        root.frame = CGRect(origin: .zero, size: size)
        guard size.width > 0 else { return }

        // Hintergrundverlauf, Winkel 0 = von oben nach unten.
        background.frame = root.bounds
        let colors = document.background.colors.isEmpty ? ["#000000"] : document.background.colors
        background.colors = (colors.count == 1 ? colors + colors : colors).map { NSColor(hex: $0).cgColor }
        let a = document.background.angle * .pi / 180
        background.startPoint = CGPoint(x: 0.5 - sin(a) / 2, y: 0.5 - cos(a) / 2)
        background.endPoint = CGPoint(x: 0.5 + sin(a) / 2, y: 0.5 + cos(a) / 2)

        for layer in document.layers where layer.isVisible {
            let holder = CALayer()
            holder.frame = root.bounds
            holder.actions = Self.noActions
            guard let content = makeContent(layer) else { continue }
            content.actions = Self.noActions
            holder.addSublayer(content)
            root.addSublayer(holder)
            addAnimation(layer, to: content)
            holders.append((layer, holder, content))
        }
        updateClock()
        setPointer(pointer, animated: false)
        if !isAnimating { pause() }
    }

    /// Umrechnung: Werte im Dokument beziehen sich auf einen 1920 Punkte breiten Bildschirm.
    private var unit: CGFloat { size.width / 1920 }

    private func center(_ layer: SceneLayer) -> CGPoint {
        CGPoint(x: layer.x * size.width, y: layer.y * size.height)
    }

    private func makeContent(_ layer: SceneLayer) -> CALayer? {
        let result: CALayer
        switch layer.kind {
        case .image:
            guard let url = package.flatMap({ ScenePackage.resource(layer.image, in: $0) }),
                  let image = NSImage(contentsOf: url),
                  let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                return placeholder(layer)
            }
            let width = size.width * layer.scale
            let height = width * CGFloat(cg.height) / max(CGFloat(cg.width), 1)
            result = CALayer()
            result.contents = cg
            result.contentsGravity = .resizeAspect
            result.bounds = CGRect(x: 0, y: 0, width: width, height: height)
            result.position = center(layer)

        case .glow:
            let d = size.width * layer.scale
            let g = CAGradientLayer()
            g.type = .radial
            let color = NSColor(hex: layer.color)
            g.colors = [color.cgColor, color.withAlphaComponent(0.35).cgColor, color.withAlphaComponent(0).cgColor]
            g.locations = [0, 0.35, 1]
            g.startPoint = CGPoint(x: 0.5, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 1)
            g.bounds = CGRect(x: 0, y: 0, width: d, height: d)
            g.position = center(layer)
            result = g

        case .text:
            let t = CATextLayer()
            t.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
            t.alignmentMode = .center
            t.isWrapped = false
            let fontSize = CGFloat(layer.fontSize) * unit
            t.font = NSFont.systemFont(ofSize: fontSize, weight: layer.bold ? .bold : .regular)
            t.fontSize = fontSize
            t.foregroundColor = NSColor(hex: layer.color).cgColor
            t.string = Self.expand(layer.text)
            t.bounds = CGRect(x: 0, y: 0, width: size.width * 1.5, height: fontSize * 1.3)
            t.position = center(layer)
            t.shadowColor = NSColor.black.cgColor
            t.shadowOpacity = 0.25
            t.shadowRadius = 12 * unit
            t.shadowOffset = .zero
            result = t

        case .particles:
            result = makeEmitter(layer)
        }
        result.opacity = Float(layer.opacity)
        if layer.rotation != 0, layer.kind != .particles {
            result.setAffineTransform(CGAffineTransform(rotationAngle: layer.rotation * .pi / 180))
        }
        return result
    }

    /// Rahmen für eine Bild-Ebene ohne Bild (nur im Editor sichtbar sinnvoll).
    private func placeholder(_ layer: SceneLayer) -> CALayer {
        let l = CALayer()
        let width = size.width * layer.scale
        l.bounds = CGRect(x: 0, y: 0, width: width, height: width * 0.6)
        l.position = center(layer)
        l.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
        l.borderColor = NSColor.white.withAlphaComponent(0.35).cgColor
        l.borderWidth = 2
        l.cornerRadius = 12 * unit
        return l
    }

    // MARK: - Partikel

    private func makeEmitter(_ layer: SceneLayer) -> CAEmitterLayer {
        let e = CAEmitterLayer()
        e.frame = CGRect(origin: .zero, size: size)
        e.renderMode = .additive
        let amount = Float(max(0.05, layer.scale) * 2)   // 0…2
        let u = unit
        let cell = CAEmitterCell()
        cell.contents = Self.dot
        cell.color = NSColor(hex: layer.color).cgColor
        let w = size.width, h = size.height

        switch layer.particles {
        case .snow:
            e.emitterShape = .line
            e.emitterPosition = CGPoint(x: w / 2, y: -20)
            e.emitterSize = CGSize(width: w * 1.3, height: 1)
            cell.birthRate = 28 * amount
            cell.lifetime = Float(h / (40 * u)) + 4
            cell.velocity = 40 * u
            cell.velocityRange = 20 * u
            cell.emissionLongitude = .pi / 2
            cell.emissionRange = .pi / 6
            cell.yAcceleration = 4 * u
            cell.xAcceleration = 3 * u
            cell.scale = 0.18 * u
            cell.scaleRange = 0.12 * u
            cell.alphaRange = 0.4
            cell.spinRange = 1
            e.renderMode = .unordered

        case .rain:
            e.emitterShape = .line
            e.emitterPosition = CGPoint(x: w / 2, y: -60)
            e.emitterSize = CGSize(width: w * 1.3, height: 1)
            cell.contents = Self.streak
            cell.birthRate = 120 * amount
            cell.lifetime = 2.5
            cell.velocity = 900 * u
            cell.velocityRange = 200 * u
            cell.emissionLongitude = .pi / 2 + 0.08
            cell.scale = 0.6 * u
            cell.scaleRange = 0.3 * u
            cell.alphaRange = 0.5
            cell.color = NSColor(hex: layer.color).withAlphaComponent(0.55).cgColor
            e.renderMode = .unordered

        case .stars:
            e.emitterShape = .rectangle
            e.emitterMode = .surface
            e.emitterPosition = CGPoint(x: w / 2, y: h / 2)
            e.emitterSize = CGSize(width: w, height: h)
            cell.birthRate = 18 * amount
            cell.lifetime = 9
            cell.lifetimeRange = 4
            cell.velocity = 0
            cell.scale = 0.1 * u
            cell.scaleRange = 0.08 * u
            cell.color = NSColor(hex: layer.color).withAlphaComponent(0).cgColor
            cell.alphaSpeed = 0.35

        case .fireflies:
            e.emitterShape = .rectangle
            e.emitterMode = .surface
            e.emitterPosition = CGPoint(x: w / 2, y: h * 0.62)
            e.emitterSize = CGSize(width: w, height: h * 0.7)
            cell.birthRate = 5 * amount
            cell.lifetime = 10
            cell.lifetimeRange = 4
            cell.velocity = 18 * u
            cell.velocityRange = 14 * u
            cell.emissionRange = .pi * 2
            cell.scale = 0.35 * u
            cell.scaleRange = 0.2 * u
            cell.color = NSColor(hex: layer.color).withAlphaComponent(0).cgColor
            cell.alphaSpeed = 0.25
            cell.alphaRange = 0.3

        case .bubbles:
            e.emitterShape = .line
            e.emitterPosition = CGPoint(x: w / 2, y: h + 40)
            e.emitterSize = CGSize(width: w, height: 1)
            cell.contents = Self.ring
            cell.birthRate = 6 * amount
            cell.lifetime = Float(h / (50 * u)) + 4
            cell.velocity = 50 * u
            cell.velocityRange = 25 * u
            cell.emissionLongitude = -.pi / 2
            cell.emissionRange = .pi / 10
            cell.xAcceleration = 4 * u
            cell.scale = 0.6 * u
            cell.scaleRange = 0.4 * u
            cell.color = NSColor(hex: layer.color).withAlphaComponent(0.5).cgColor
            e.renderMode = .unordered

        case .embers:
            e.emitterShape = .line
            e.emitterPosition = CGPoint(x: w / 2, y: h + 10)
            e.emitterSize = CGSize(width: w, height: 1)
            cell.birthRate = 16 * amount
            cell.lifetime = 7
            cell.lifetimeRange = 3
            cell.velocity = 110 * u
            cell.velocityRange = 60 * u
            cell.emissionLongitude = -.pi / 2
            cell.emissionRange = .pi / 5
            cell.xAcceleration = 10 * u
            cell.scale = 0.12 * u
            cell.scaleRange = 0.08 * u
            cell.alphaSpeed = -0.14
        }

        e.emitterCells = [cell]
        // Vorlaufen lassen, damit die Szene nicht leer startet.
        e.beginTime = CACurrentMediaTime() - Double(min(cell.lifetime + cell.lifetimeRange, 60))
        return e
    }

    /// Weicher Lichtpunkt.
    private static let dot: CGImage? = makeImage(size: 64) { ctx, s in
        let colors = [NSColor.white.cgColor, NSColor.white.withAlphaComponent(0.6).cgColor,
                      NSColor.white.withAlphaComponent(0).cgColor] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.25, 1])!
        ctx.drawRadialGradient(gradient, startCenter: CGPoint(x: s / 2, y: s / 2), startRadius: 0,
                               endCenter: CGPoint(x: s / 2, y: s / 2), endRadius: s / 2, options: [])
    }

    /// Feiner Strich für Regen.
    private static let streak: CGImage? = makeImage(width: 4, height: 64) { ctx, _ in
        let colors = [NSColor.white.withAlphaComponent(0).cgColor, NSColor.white.cgColor] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 64), options: [])
    }

    /// Ring für Blasen.
    private static let ring: CGImage? = makeImage(size: 64) { ctx, s in
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(3)
        ctx.strokeEllipse(in: CGRect(x: 4, y: 4, width: s - 8, height: s - 8))
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.12).cgColor)
        ctx.fillEllipse(in: CGRect(x: 4, y: 4, width: s - 8, height: s - 8))
    }

    private static func makeImage(size: CGFloat, _ draw: (CGContext, CGFloat) -> Void) -> CGImage? {
        makeImage(width: Int(size), height: Int(size)) { ctx, _ in draw(ctx, size) }
    }

    private static func makeImage(width: Int, height: Int, _ draw: (CGContext, CGFloat) -> Void) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(ctx, CGFloat(width))
        return ctx.makeImage()
    }

    // MARK: - Dauer-Animationen

    private func addAnimation(_ layer: SceneLayer, to content: CALayer) {
        let speed = max(0.1, layer.speed)
        let anim: CAAnimation
        switch layer.animation {
        case .none:
            return
        case .float:
            let a = CABasicAnimation(keyPath: "position.y")
            a.byValue = -0.025 * size.height
            a.duration = 3 / speed
            a.autoreverses = true
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            anim = a
        case .pulse:
            let a = CABasicAnimation(keyPath: "transform.scale")
            a.fromValue = 1
            a.toValue = 1.08
            a.duration = 1.8 / speed
            a.autoreverses = true
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            anim = a
        case .spin:
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.byValue = 2 * Double.pi
            a.duration = 20 / speed
            anim = a
        case .drift:
            let a = CABasicAnimation(keyPath: "position.x")
            a.byValue = 0.05 * size.width
            a.duration = 8 / speed
            a.autoreverses = true
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            anim = a
        case .flicker:
            let a = CAKeyframeAnimation(keyPath: "opacity")
            let base = layer.opacity
            a.values = [base, base * 0.55, base * 0.9, base * 0.4, base * 0.95, base]
            a.keyTimes = [0, 0.15, 0.3, 0.55, 0.8, 1]
            a.duration = 2.4 / speed
            anim = a
        }
        anim.repeatCount = .infinity
        anim.isRemovedOnCompletion = false
        content.add(anim, forKey: "denoback.animation")
    }

    // MARK: - Abspielen

    func setAnimating(_ on: Bool) {
        guard on != isAnimating else { return }
        isAnimating = on
        if on { resume() } else { pause() }
    }

    private func pause() {
        let now = root.convertTime(CACurrentMediaTime(), from: nil)
        root.speed = 0
        root.timeOffset = now
    }

    private func resume() {
        let paused = root.timeOffset
        root.speed = 1
        root.timeOffset = 0
        root.beginTime = 0
        root.beginTime = root.convertTime(CACurrentMediaTime(), from: nil) - paused
    }

    // MARK: - Maus

    /// Mausposition relativ zur Szene, 0…1 (y von oben).
    func setPointer(_ p: CGPoint, animated: Bool) {
        pointer = p
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(0.45)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        for entry in holders {
            let offset = reactsToMouse ? offset(for: entry.layer, pointer: p) : .zero
            entry.holder.actions = animated ? nil : Self.noActions
            entry.holder.setAffineTransform(CGAffineTransform(translationX: offset.x, y: offset.y))
        }
        CATransaction.commit()
    }

    private func offset(for layer: SceneLayer, pointer p: CGPoint) -> CGPoint {
        let s = CGFloat(layer.strength)
        let c = layer.kind == .particles ? CGPoint(x: 0.5, y: 0.5) : CGPoint(x: layer.x, y: layer.y)
        switch layer.reaction {
        case .none:
            return .zero
        case .depth:
            let reach = 90 * unit * s
            return CGPoint(x: (0.5 - p.x) * 2 * reach, y: (0.5 - p.y) * 2 * reach)
        case .follow:
            return CGPoint(x: (p.x - c.x) * size.width * s, y: (p.y - c.y) * size.height * s)
        case .repel:
            let dx = (p.x - c.x) * size.width, dy = (p.y - c.y) * size.height
            let distance = max(hypot(dx, dy), 1)
            let radius = 520 * unit
            guard distance < radius else { return .zero }
            let push = (radius - distance) * s
            return CGPoint(x: -dx / distance * push, y: -dy / distance * push)
        }
    }

    // MARK: - Uhr

    private func updateClock() {
        let needsClock = holders.contains { $0.layer.kind == .text && $0.layer.text.contains("{") }
        if needsClock && clockTimer == nil {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(timer, forMode: .common)
            clockTimer = timer
        } else if !needsClock {
            clockTimer?.invalidate()
            clockTimer = nil
        }
    }

    private func tick() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for entry in holders where entry.layer.kind == .text {
            (entry.content as? CATextLayer)?.string = Self.expand(entry.layer.text)
        }
        CATransaction.commit()
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f
    }()

    static func expand(_ text: String) -> String {
        let now = Date()
        return text
            .replacingOccurrences(of: "{time}", with: timeFormatter.string(from: now))
            .replacingOccurrences(of: "{date}", with: dateFormatter.string(from: now))
            // Scenes from the first German version
            .replacingOccurrences(of: "{zeit}", with: timeFormatter.string(from: now))
            .replacingOccurrences(of: "{datum}", with: dateFormatter.string(from: now))
    }

    // MARK: - Standbild

    /// Rendert die Szene als Bild (für Vorschau und System-Hintergrund). Partikel fehlen dabei.
    static func snapshot(_ document: SceneDocument, package: URL?, size: CGSize) -> CGImage? {
        let renderer = SceneRenderer()
        renderer.load(document, package: package)
        renderer.layout(size)
        renderer.setAnimating(false)
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Die Szene zählt y von oben, der Bitmap-Kontext von unten.
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        renderer.root.render(in: ctx)
        renderer.clockTimer?.invalidate()
        return ctx.makeImage()
    }

    /// Schreibt preview.jpg ins Paket.
    static func writePreview(_ document: SceneDocument, package: URL) {
        guard let image = snapshot(document, package: package, size: CGSize(width: 2560, height: 1600)),
              let data = NSBitmapImageRep(cgImage: image)
                .representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else { return }
        try? data.write(to: package.appendingPathComponent(ScenePackage.previewName), options: .atomic)
    }
}
