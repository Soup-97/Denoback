import AppKit
import CoreImage
import QuartzCore

/// Builds the full-screen effects of effect layers.
///
/// Everything is Core Animation: textures are computed once and then only moved, so an effect costs no CPU while it
/// runs. Slow effects ask for 30 frames per second to save energy.
enum SceneEffects {
    static func make(_ layer: SceneLayer, size: CGSize) -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        let speed = max(0.1, layer.speed)
        switch layer.effect {
        case .aurora: aurora(layer, size, speed, root)
        case .fog: fog(layer, size, speed, root)
        case .waves: waves(layer, size, speed, root)
        case .rays: rays(layer, size, speed, root)
        case .colorFlow: colorFlow(layer, size, speed, root)
        case .neonGrid: neonGrid(layer, size, speed, root)
        case .lightning: lightning(layer, size, speed, root)
        case .grain: grain(layer, size, speed, root)
        case .vignette: vignette(layer, size, root)
        }
        return root
    }

    // MARK: - Helpers

    private static let calm = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)

    private static func loop(_ a: CAAnimation, _ duration: Double, reverses: Bool = false, on layer: CALayer, key: String) {
        a.duration = duration
        a.autoreverses = reverses
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        if a.preferredFrameRateRange == .default { a.preferredFrameRateRange = calm }
        layer.add(a, forKey: key)
    }

    /// Moves a value back and forth.
    private static func swing(_ keyPath: String, _ from: Double, _ to: Double, _ duration: Double, on layer: CALayer) {
        let a = CABasicAnimation(keyPath: keyPath)
        a.fromValue = from
        a.toValue = to
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        loop(a, duration, reverses: true, on: layer, key: keyPath)
    }

    /// A band that scrolls endlessly: two copies of a seamless texture side by side.
    private static func band(_ image: CGImage?, _ rect: CGRect, duration: Double, toLeft: Bool) -> CALayer {
        let strip = CALayer()
        strip.frame = CGRect(x: 0, y: rect.minY, width: rect.width * 2, height: rect.height)
        for i in 0..<2 {
            let tile = CALayer()
            tile.contents = image
            tile.contentsGravity = .resize
            tile.frame = CGRect(x: CGFloat(i) * rect.width, y: 0, width: rect.width, height: rect.height)
            strip.addSublayer(tile)
        }
        let a = CABasicAnimation(keyPath: "position.x")
        let start = strip.position.x
        a.fromValue = toLeft ? start : start - rect.width
        a.toValue = toLeft ? start - rect.width : start
        loop(a, duration, on: strip, key: "scroll")
        return strip
    }

    private static func rgb(_ hex: String) -> (Double, Double, Double) {
        let c = NSColor(hex: hex)
        return (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
    }

    private static let cache = NSCache<NSString, CGImage>()

    /// Computes a texture pixel by pixel (u, v in 0…1, v from the top) or takes it from the cache.
    private static func texture(_ key: String, _ width: Int, _ height: Int,
                                _ pixel: (Double, Double) -> (Double, Double, Double, Double)) -> CGImage? {
        if let hit = cache.object(forKey: key as NSString) { return hit }
        var data = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let (r, g, b, alpha) = pixel(Double(x) / Double(width), Double(y) / Double(height))
                let a = max(0, min(1, alpha)), i = (y * width + x) * 4
                data[i] = UInt8(max(0, min(1, r)) * a * 255)
                data[i + 1] = UInt8(max(0, min(1, g)) * a * 255)
                data[i + 2] = UInt8(max(0, min(1, b)) * a * 255)
                data[i + 3] = UInt8(a * 255)
            }
        }
        guard let provider = CGDataProvider(data: Data(data) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        cache.setObject(image, forKey: key as NSString)
        return image
    }

    private static func hash(_ x: Int, _ y: Int) -> Double {
        var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        return Double((h ^ (h >> 16)) & 0xFFFF) / 65535
    }

    /// Smooth noise that repeats after `period` cells horizontally, so textures have no seam.
    private static func noise(_ x: Double, _ y: Double, period: Int) -> Double {
        let xi = Int(floor(x)), yi = Int(floor(y))
        let fx = x - floor(x), fy = y - floor(y)
        let sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
        func at(_ a: Int, _ b: Int) -> Double { hash(((a % period) + period) % period, b) }
        let top = at(xi, yi) + (at(xi + 1, yi) - at(xi, yi)) * sx
        let bottom = at(xi, yi + 1) + (at(xi + 1, yi + 1) - at(xi, yi + 1)) * sx
        return top + (bottom - top) * sy
    }

    private static func clouds(_ u: Double, _ v: Double, cells: Int, rows: Double) -> Double {
        var sum = 0.0, weight = 0.5, n = cells, r = rows
        for octave in 0..<5 {
            sum += weight * noise(u * Double(n), v * r + Double(octave * 17), period: n)
            weight /= 2; n *= 2; r *= 2
        }
        return sum
    }

    // MARK: - Effects

    private static func aurora(_ layer: SceneLayer, _ size: CGSize, _ speed: Double, _ root: CALayer) {
        let low = rgb(layer.color), high = rgb(layer.color2)
        func curtain(_ seed: Int) -> CGImage? {
            texture("aurora-\(seed)-\(layer.color)-\(layer.color2)", 1024, 384) { u, v in
                let s = Double(seed) * 31
                // The lower edge winds up and down; fine vertical streaks run along it.
                let edge = 0.62 + 0.2 * noise(u * 5, s, period: 5) + 0.1 * noise(u * 12, s + 3, period: 12) - 0.08
                let streaks = 0.35 + 0.4 * noise(u * 60, s + 5, period: 60) + 0.35 * noise(u * 170, s + 7, period: 170)
                let patches = min(1, max(0, (noise(u * 4, s + 9, period: 4) - 0.15) * 1.8))
                let above = (edge - v) / edge          // 0 at the edge, 1 at the top
                let glow = above >= 0 ? pow(1 - above, 2.2) : exp(above * 22)
                let fadeTop = min(1, v * 5), fadeBottom = min(1, (1 - v) * 8)
                let t = min(1, max(0, above * 1.5))
                return (low.0 + (high.0 - low.0) * t, low.1 + (high.1 - low.1) * t, low.2 + (high.2 - low.2) * t,
                        glow * streaks * patches * fadeTop * fadeBottom)
            }
        }
        let h = size.height * (0.3 + 0.8 * layer.scale)
        for i in 0..<3 {
            let width = size.width * [1.5, 1.9, 1.2][i]
            let rect = CGRect(x: 0, y: size.height * layer.y - h / 2 + h * [0, -0.12, 0.1][i], width: width, height: h)
            let strip = band(curtain(i), rect, duration: [90, 130, 70][i] / speed, toLeft: i != 1)
            strip.opacity = [1, 0.7, 0.6][i]
            swing("opacity", [1, 0.35, 0.65][i], [0.5, 0.85, 0.15][i], [7, 9, 5][i] / speed, on: strip)
            root.addSublayer(strip)
        }
    }

    private static func fog(_ layer: SceneLayer, _ size: CGSize, _ speed: Double, _ root: CALayer) {
        let c = rgb(layer.color)
        let h = size.height * (0.2 + layer.scale)
        for i in 0..<2 {
            let image = texture("fog-\(i)-\(layer.color)", 768, 256) { u, v in
                let n = clouds(u, v + Double(i) * 9, cells: 4, rows: 2.5)
                return (c.0, c.1, c.2, max(0, n - 0.3) * 2.2 * pow(sin(.pi * v), 1.3))
            }
            let rect = CGRect(x: 0, y: size.height * layer.y - h / 2, width: size.width * [1.8, 1.3][i], height: h)
            root.addSublayer(band(image, rect, duration: [110, 60][i] / speed, toLeft: true))
        }
    }

    private static func waves(_ layer: SceneLayer, _ size: CGSize, _ speed: Double, _ root: CALayer) {
        let front = NSColor(hex: layer.color2), back = NSColor(hex: layer.color)
        let count = 4
        for i in 0..<count {
            let t = CGFloat(i) / CGFloat(count - 1)
            let length = size.width * [0.62, 0.8, 0.55, 1][i]
            let height = size.height * 0.07 * layer.scale * (0.6 + 0.8 * t)
            let top = size.height * (layer.y + (1 - layer.y) * 0.75 * Double(t) * 0.9)
            let copies = Int(ceil(size.width / length)) + 2
            let width = length * CGFloat(copies)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: size.height * 1.3))
            for step in 0...(copies * 40) {
                let x = CGFloat(step) / 40 * length
                let a = 2 * .pi * x / length
                path.addLine(to: CGPoint(x: x, y: top - height * (0.75 * sin(a) + 0.25 * sin(2 * a + 1 + t))))
            }
            path.addLine(to: CGPoint(x: width, y: size.height * 1.3))
            path.closeSubpath()
            let shape = CAShapeLayer()
            shape.frame = CGRect(x: 0, y: 0, width: width, height: size.height)
            shape.path = path
            shape.fillColor = (back.blended(withFraction: t, of: front) ?? back).withAlphaComponent(0.8).cgColor
            let a = CABasicAnimation(keyPath: "position.x")
            let x = shape.position.x
            a.fromValue = i % 2 == 0 ? x : x - length
            a.toValue = i % 2 == 0 ? x - length : x
            loop(a, [26, 19, 15, 12][i] / speed, on: shape, key: "scroll")
            swing("position.y", shape.position.y - height * 0.3, shape.position.y + height * 0.3, 3.5 + Double(i), on: shape)
            root.addSublayer(shape)
        }
    }

    private static func rays(_ layer: SceneLayer, _ size: CGSize, _ speed: Double, _ root: CALayer) {
        let c = rgb(layer.color)
        let side = max(size.width, size.height) * (0.5 + 1.1 * layer.scale)
        for i in 0..<2 {
            let image = texture("rays-\(i)-\(layer.color)", 512, 512) { u, v in
                let dx = u - 0.5, dy = v + 0.04
                let angle = atan2(dx, dy)                  // 0 = straight down
                let distance = hypot(dx, dy)
                let beams = noise((angle + 2) * 9, Double(i) * 5, period: 64) * 0.6
                    + noise((angle + 2) * 22, Double(i) * 5 + 2, period: 128) * 0.4
                let spread = max(0, 1 - pow(abs(angle) / 1.1, 2))
                return (c.0, c.1, c.2, max(0, beams - 0.35) * 1.9 * spread * pow(max(0, 1 - distance), 1.3))
            }
            let l = CALayer()
            l.contents = image
            l.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            l.anchorPoint = CGPoint(x: 0.5, y: 0)
            l.position = CGPoint(x: layer.x * size.width, y: -0.02 * size.height)
            swing("transform.rotation.z", i == 0 ? -0.06 : 0.07, i == 0 ? 0.06 : -0.07, [14, 19][i] / speed, on: l)
            swing("opacity", i == 0 ? 1 : 0.4, i == 0 ? 0.45 : 1, [6, 8][i] / speed, on: l)
            root.addSublayer(l)
        }
    }

    private static func colorFlow(_ layer: SceneLayer, _ size: CGSize, _ speed: Double, _ root: CALayer) {
        let a = NSColor(hex: layer.color), b = NSColor(hex: layer.color2)
        let spots: [(x: Double, y: Double, mix: Double, time: Double)] = [
            (0.22, 0.28, 0, 26), (0.78, 0.3, 1, 32), (0.5, 0.62, 0.5, 23), (0.2, 0.82, 0.8, 37), (0.82, 0.8, 0.2, 29),
        ]
        for (i, spot) in spots.enumerated() {
            let color = a.blended(withFraction: spot.mix, of: b) ?? a
            let d = size.width * (0.4 + 0.7 * layer.scale)
            let g = CAGradientLayer()
            g.type = .radial
            g.colors = [0.9, 0.5, 0.15, 0].map { color.withAlphaComponent($0).cgColor }
            g.locations = [0, 0.35, 0.7, 1]
            g.startPoint = CGPoint(x: 0.5, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 1)
            g.bounds = CGRect(x: 0, y: 0, width: d, height: d)
            let c = CGPoint(x: spot.x * size.width, y: spot.y * size.height)
            g.position = c
            let move = CAKeyframeAnimation(keyPath: "position")
            let rx = size.width * 0.18, ry = size.height * 0.2
            // Every cloud starts at another point of its path and turns the other way than the one before.
            move.values = (0...24).map { step -> NSValue in
                let angle = (Double(step) / 24 * (i % 2 == 0 ? 1 : -1) + Double(i) * 0.21) * 2 * .pi
                return NSValue(point: NSPoint(x: c.x + cos(angle) * rx, y: c.y + sin(angle) * ry))
            }
            move.calculationMode = .linear
            loop(move, spot.time / speed, on: g, key: "move")
            root.addSublayer(g)
        }
    }

    private static func neonGrid(_ layer: SceneLayer, _ size: CGSize, _ speed: Double, _ root: CALayer) {
        let unit = size.width / 1920
        let horizon = size.height * layer.y
        let depth = max(size.height - horizon, 1)
        let floor = CALayer()
        floor.frame = CGRect(x: 0, y: horizon, width: size.width, height: depth)
        floor.masksToBounds = true
        root.addSublayer(floor)

        // Lines into the distance.
        let fan = CGMutablePath()
        let half = Int(8 + 22 * layer.scale)
        let gap = size.width * 1.6 / CGFloat(half)
        for i in -half...half {
            fan.move(to: CGPoint(x: size.width / 2 + CGFloat(i) * gap * 0.12, y: 0))
            fan.addLine(to: CGPoint(x: size.width / 2 + CGFloat(i) * gap, y: depth))
        }
        let lines = CAShapeLayer()
        lines.frame = floor.bounds
        lines.path = fan
        lines.strokeColor = NSColor(hex: layer.color).withAlphaComponent(0.75).cgColor
        lines.lineWidth = 2 * unit
        lines.fillColor = nil
        floor.addSublayer(lines)

        // Cross lines: each runs from its own distance to that of the line in front of it, then starts over.
        let count = 18
        let step = 0.9 - 0.65 * layer.scale
        func y(_ z: Double) -> Double { Double(depth) * (1 / z) }
        func opacity(_ z: Double) -> Double { min(1, max(0, 1.15 - z / (1 + Double(count) * step))) }
        for i in 1...count {
            let line = CALayer()
            line.backgroundColor = NSColor(hex: layer.color).cgColor
            line.bounds = CGRect(x: 0, y: 0, width: size.width, height: max(1, 2.5 * unit))
            let z = 1 + Double(i) * step
            line.position = CGPoint(x: size.width / 2, y: y(z))
            line.opacity = Float(opacity(z))
            let steps = (0...10).map { 1 + (Double(i) - Double($0) / 10) * step }
            let move = CAKeyframeAnimation(keyPath: "position.y")
            move.values = steps.map { y($0) }
            move.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            loop(move, 1.1 / speed, on: line, key: "move")
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = opacity(steps[0])
            fade.toValue = opacity(steps[10])
            loop(fade, 1.1 / speed, on: line, key: "fade")
            floor.addSublayer(line)
        }

        // Glow along the horizon.
        let glow = CAGradientLayer()
        let color = NSColor(hex: layer.color2)
        glow.colors = [0, 0.7, 0].map { color.withAlphaComponent($0).cgColor }
        glow.frame = CGRect(x: 0, y: horizon - 30 * unit, width: size.width, height: 60 * unit)
        root.addSublayer(glow)
    }

    private static func lightning(_ layer: SceneLayer, _ size: CGSize, _ speed: Double, _ root: CALayer) {
        let unit = size.width / 1920
        let color = NSColor(hex: layer.color)
        let cycle = (34 - 26 * layer.scale) / speed
        var random = SeededRandom(seed: 11)
        let flash = CALayer()
        flash.frame = root.bounds
        flash.backgroundColor = color.cgColor
        flash.opacity = 0
        root.addSublayer(flash)

        let starts = [0.12, 0.45, 0.78]
        var flashValues = [0.0], flashTimes = [0.0]
        for (i, start) in starts.enumerated() {
            let path = CGMutablePath()
            var p = CGPoint(x: random.next(0.15...0.85) * size.width, y: -10)
            path.move(to: p)
            while p.y < size.height * 0.75 {
                let next = CGPoint(x: p.x + random.next(-60...60) * unit, y: p.y + random.next(25...70) * unit)
                path.addLine(to: next)
                if random.next(0...1) < 0.25 {
                    // Side branch
                    var q = next
                    let side = random.next(0...1) < 0.5 ? -1.0 : 1.0
                    for _ in 0..<4 {
                        q = CGPoint(x: q.x + side * random.next(15...55) * unit, y: q.y + random.next(15...45) * unit)
                        path.addLine(to: q)
                    }
                    path.move(to: next)
                }
                p = next
            }
            let bolt = CAShapeLayer()
            bolt.frame = root.bounds
            bolt.path = path
            bolt.strokeColor = NSColor.white.cgColor
            bolt.fillColor = nil
            bolt.lineWidth = 3 * unit
            bolt.lineJoin = .round
            bolt.shadowColor = color.cgColor
            bolt.shadowOpacity = 1
            bolt.shadowRadius = 14 * unit
            bolt.shadowOffset = .zero
            bolt.opacity = i == 0 ? 0.9 : 0   // visible in still pictures
            // Flickers twice within half a second.
            let s = 1 / cycle
            let times = [0, start, start + 0.04 * s, start + 0.12 * s, start + 0.18 * s, start + 0.6 * s, 1]
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = [0, 0, 1, 0.25, 0.9, 0, 0]
            a.keyTimes = times.map { NSNumber(value: $0) }
            loop(a, cycle, on: bolt, key: "strike")
            root.addSublayer(bolt)
            flashValues += [0, 0.3, 0.08, 0.2, 0]
            flashTimes += Array(times[1...5])
        }
        let a = CAKeyframeAnimation(keyPath: "opacity")
        a.values = flashValues + [0]
        a.keyTimes = (flashTimes + [1]).map { NSNumber(value: $0) }
        loop(a, cycle, on: flash, key: "flash")
    }

    private static func grain(_ layer: SceneLayer, _ size: CGSize, _ speed: Double, _ root: CALayer) {
        var random = SeededRandom(seed: 3)
        let image = texture("grain", 960, 600) { _, _ in
            let v = random.next(0...1)
            return (v, v, v, 1)
        }
        let l = CALayer()
        l.contents = image
        l.magnificationFilter = .nearest
        let grow = 1.15 + 1.4 * layer.scale
        l.bounds = CGRect(x: 0, y: 0, width: size.width * grow, height: size.height * grow)
        l.position = CGPoint(x: size.width / 2, y: size.height / 2)
        // Jumps to another spot ten times per second.
        let a = CAKeyframeAnimation(keyPath: "position")
        let reachX = Double(size.width) * 0.07, reachY = Double(size.height) * 0.07
        a.values = (0..<10).map { _ in
            NSValue(point: NSPoint(x: l.position.x + random.next(-reachX...reachX), y: l.position.y + random.next(-reachY...reachY)))
        }
        a.calculationMode = .discrete
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 10)
        loop(a, 1 / speed, on: l, key: "jump")
        root.addSublayer(l)
    }

    private static func vignette(_ layer: SceneLayer, _ size: CGSize, _ root: CALayer) {
        let g = CAGradientLayer()
        g.type = .radial
        let color = NSColor(hex: layer.color)
        g.colors = [0, 0, 0.45, 1].map { color.withAlphaComponent($0).cgColor }
        let start = 0.75 - 0.65 * layer.scale
        g.locations = [0, start, start + (1 - start) * 0.5, 1].map { NSNumber(value: $0) }
        g.startPoint = CGPoint(x: 0.5, y: 0.5)
        g.endPoint = CGPoint(x: 1.2, y: 1.2)
        g.frame = root.bounds
        root.addSublayer(g)
    }
}

/// Small random generator with a fixed seed, so still pictures always look the same.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }

    mutating func next(_ range: ClosedRange<Double>) -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return range.lowerBound + Double(z >> 11) / Double(1 << 53) * (range.upperBound - range.lowerBound)
    }
}

/// Pictures of image layers with their adjustments baked in, computed once instead of on every frame.
enum LayerImages {
    private static let cache: NSCache<NSString, CGImage> = {
        let c = NSCache<NSString, CGImage>()
        c.countLimit = 6
        return c
    }()
    private static let context = CIContext()

    static func load(_ url: URL, _ layer: SceneLayer) -> CGImage? {
        let key = "\(url.path)|\(layer.blur)|\(layer.saturation)|\(layer.brightness)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let source = original(url) else { return nil }
        var result = source
        if layer.blur > 0 || layer.saturation != 1 || layer.brightness != 1 {
            let input = CIImage(cgImage: source)
            let blur = layer.blur * 0.04 * Double(max(source.width, source.height))
            var image = blur > 0 ? input.clampedToExtent().applyingGaussianBlur(sigma: blur) : input
            image = image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: layer.saturation])
            // Brightness multiplies, so black and transparent stay as they are.
            let b = layer.brightness
            image = image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: b, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: b, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0),
            ])
            result = context.createCGImage(image, from: input.extent) ?? source
        }
        cache.setObject(result, forKey: key)
        return result
    }

    private static func original(_ url: URL) -> CGImage? {
        let key = url.path as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    static func tint(_ image: CGImage, _ color: NSColor) -> CGImage? {
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: rect)
        ctx.setBlendMode(.sourceAtop)
        ctx.setFillColor(color.withAlphaComponent(0.85).cgColor)
        ctx.fill(rect)
        return ctx.makeImage()
    }
}
