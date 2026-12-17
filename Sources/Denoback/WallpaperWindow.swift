import AppKit
import AVFoundation

/// Randloses Fenster auf Schreibtisch-Ebene (unter den Schreibtisch-Symbolen).
/// Zeigt ein Video oder Bild, optional mit Parallax-Effekt.
final class WallpaperWindow: NSWindow {
    private let wallpaperView = WallpaperView()
    private var wantsPlaying = false
    /// Whether the content is moving right now.
    private(set) var isPlaying = false
    private var policy: PlaybackPolicy = .whenVisible
    private(set) var isInteractive = false
    private var margin: CGFloat = 0

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        isOpaque = true
        hasShadow = false
        backgroundColor = .black
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = wallpaperView
        setFrame(screen.frame, display: false)

        NotificationCenter.default.addObserver(
            self, selector: #selector(occlusionChanged),
            name: NSWindow.didChangeOcclusionStateNotification, object: self)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    var isAnimated: Bool { wallpaperView.canPlay }

    func show(_ assignment: Assignment, on screen: NSScreen, scaling: Scaling, parallax: Double) {
        if frame != screen.frame { setFrame(screen.frame, display: true) }
        isInteractive = assignment.mode == .interactive
        let isScene = assignment.item.kind == .scene
        // Maximale Verschiebung: 12–60 pt je nach Stärke. Szenen bewegen ihre Ebenen selbst.
        margin = isInteractive && !isScene ? CGFloat(12 + 48 * parallax) : 0
        wallpaperView.configure(item: assignment.item, scaling: scaling, margin: margin)
        wallpaperView.canPlay = assignment.item.kind.isAnimatable && assignment.mode != .still
        wallpaperView.scene?.reactsToMouse = isInteractive
        orderFront(nil)
        refresh()
    }

    func setPlayback(_ playing: Bool, policy: PlaybackPolicy, muted: Bool) {
        wantsPlaying = playing
        self.policy = policy
        wallpaperView.player?.isMuted = muted
        refresh()
    }

    /// Verschiebt den Inhalt passend zur Mausposition (globale Koordinaten).
    func updateParallax(mouse: NSPoint) {
        guard isInteractive else { return }
        let f = frame
        if let scene = wallpaperView.scene {
            let x = max(0, min(1, (mouse.x - f.minX) / f.width))
            let y = max(0, min(1, (f.maxY - mouse.y) / f.height))
            scene.setPointer(CGPoint(x: x, y: y), animated: true)
            return
        }
        guard margin > 0 else { return }
        let dx = max(-1, min(1, (mouse.x - f.midX) / (f.width / 2)))
        let dy = max(-1, min(1, (mouse.y - f.midY) / (f.height / 2)))
        wallpaperView.setOffset(CGPoint(x: -dx * margin, y: -dy * margin))
    }

    override func close() {
        NotificationCenter.default.removeObserver(self)
        wallpaperView.unload()
        super.close()
    }

    /// Vergisst einen geladenen Hintergrund, damit er beim nächsten Anzeigen neu gelesen wird.
    func forget(_ item: WallpaperItem) { wallpaperView.forget(item) }

    @objc private func occlusionChanged() { refresh() }

    private func refresh() {
        let visible = occlusionState.contains(.visible)
        let play = wallpaperView.canPlay && wantsPlaying && (policy == .always || visible)
        if play {
            wallpaperView.player?.play()
        } else {
            wallpaperView.player?.pause()
        }
        wallpaperView.scene?.setAnimating(play)
        isPlaying = play
    }
}

final class WallpaperView: NSView {
    /// Enthält den Inhalt; wird für den Parallax-Effekt verschoben.
    private let container = CALayer()
    private let playerLayer = AVPlayerLayer()
    private let imageLayer = CALayer()
    private(set) var player: AVQueuePlayer?
    private(set) var scene: SceneRenderer?
    private var looper: AVPlayerLooper?
    private var currentPath: String?
    private var margin: CGFloat = 0
    var canPlay = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        layer?.addSublayer(container)
        container.addSublayer(playerLayer)
        container.addSublayer(imageLayer)
        let noAnimation: [String: CAAction] = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]
        playerLayer.actions = noAnimation
        imageLayer.actions = noAnimation
        layoutContent()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutContent()
    }

    private func layoutContent() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let rect = bounds.insetBy(dx: -margin, dy: -margin)
        container.bounds = CGRect(origin: .zero, size: rect.size)
        container.position = CGPoint(x: bounds.midX, y: bounds.midY)
        playerLayer.frame = container.bounds
        imageLayer.frame = container.bounds
        scene?.layout(bounds.size)
        if margin == 0 { container.setAffineTransform(.identity) }
        CATransaction.commit()
    }

    func configure(item: WallpaperItem, scaling: Scaling, margin: CGFloat) {
        if currentPath != item.path { load(item) }
        self.margin = margin
        playerLayer.videoGravity = scaling == .fill ? .resizeAspectFill : .resizeAspect
        imageLayer.contentsGravity = scaling == .fill ? .resizeAspectFill : .resizeAspect
        layoutContent()
    }

    func setOffset(_ offset: CGPoint) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.4)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        container.setAffineTransform(CGAffineTransform(translationX: offset.x, y: offset.y))
        CATransaction.commit()
    }

    private func load(_ item: WallpaperItem) {
        unload()
        currentPath = item.path
        switch item.kind {
        case .video:
            let player = AVQueuePlayer()
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.allowsExternalPlayback = false
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: item.url))
            playerLayer.player = player
            self.player = player
            playerLayer.isHidden = false
            imageLayer.isHidden = true
        case .image:
            let image = NSImage(contentsOf: item.url)
            imageLayer.contents = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            imageLayer.isHidden = false
            playerLayer.isHidden = true
        case .scene:
            let renderer = SceneRenderer()
            renderer.load(ScenePackage.load(item.url) ?? SceneDocument(), package: item.url)
            renderer.layout(bounds.size)
            renderer.setAnimating(false)
            layer?.addSublayer(renderer.root)
            scene = renderer
            imageLayer.isHidden = true
            playerLayer.isHidden = true
        }
    }

    func forget(_ item: WallpaperItem) {
        if currentPath == item.path { unload() }
    }

    func unload() {
        scene?.setAnimating(false)
        scene?.root.removeFromSuperlayer()
        scene = nil
        player?.pause()
        looper?.disableLooping()
        looper = nil
        player?.removeAllItems()
        playerLayer.player = nil
        player = nil
        imageLayer.contents = nil
        currentPath = nil
    }
}
