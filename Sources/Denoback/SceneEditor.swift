import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Fenster

/// Eigenes Fenster für den Szenen-Editor.
final class SceneEditorController: NSWindowController, NSWindowDelegate {
    let editor: SceneEditorModel

    init(app: AppModel, item: WallpaperItem?) {
        editor = SceneEditorModel(app: app, item: item)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1260, height: 780),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 1080, height: 660)
        window.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: SceneEditorView(editor: editor))
        host.sizingOptions = []
        window.contentViewController = host
        window.setContentSize(NSSize(width: 1260, height: 780))
        window.center()
        super.init(window: window)
        window.delegate = self
        updateTitle()
        editor.onChange = { [weak self] in self?.updateTitle() }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func updateTitle() {
        window?.title = "Editor – \(editor.document.name)"
        window?.isDocumentEdited = editor.isDirty
    }

    func present() {
        NSApp.setActivationPolicy(.regular)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard editor.isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes to “\(editor.document.name)”?"
        alert.informativeText = "Otherwise they will be lost."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return editor.save()
        case .alertSecondButtonReturn: return true
        default: return false
        }
    }

    func windowWillClose(_ notification: Notification) {
        editor.discardDraft()
        AppWindows.didClose(window)
        onClose?()
    }

    var onClose: (() -> Void)?
}

// MARK: - Zustand

final class SceneEditorModel: ObservableObject {
    let app: AppModel
    @Published var document: SceneDocument { didSet { if document != oldValue { isDirty = true; onChange?() } } }
    /// Ausgewählte Ebene; `nil` = Hintergrund.
    @Published var selection: UUID?
    /// Wie die Vorschau läuft – zum Ausprobieren.
    @Published var previewMode: DisplayMode = .interactive
    @Published private(set) var isDirty = false
    @Published var showTemplates: Bool
    @Published var errorMessage: String?

    /// Gespeicherte Szene, sobald es eine gibt.
    private(set) var item: WallpaperItem?
    /// Paketordner, in den Bilder kopiert werden (vor dem ersten Speichern ein Entwurf).
    private(set) var package: URL
    var onChange: (() -> Void)?

    init(app: AppModel, item: WallpaperItem?) {
        self.app = app
        if let item, let doc = ScenePackage.load(item.url) {
            self.item = item
            package = item.url
            document = doc
            showTemplates = false
        } else {
            package = ScenePackage.folder.appendingPathComponent(".Drafts/\(UUID().uuidString).denoback")
            document = SceneTemplate.starryNight.document
            showTemplates = true
        }
        selection = document.layers.last?.id
        isDirty = item == nil
    }

    func use(_ template: SceneTemplate) {
        document = template.document
        selection = document.layers.last?.id
        showTemplates = false
        previewMode = document.suggestedMode == .still ? .animated : document.suggestedMode
    }

    // MARK: Ebenen

    var selectedIndex: Int? { document.layers.firstIndex { $0.id == selection } }

    func addLayer(_ kind: SceneLayerKind) {
        if kind == .image {
            chooseImage { name in
                var layer = SceneLayer(name: "Image", kind: .image)
                layer.image = name
                self.insert(layer)
            }
            return
        }
        var layer = SceneLayer(name: kind.title, kind: kind)
        if kind == .particles { layer.name = layer.particles.title }
        insert(layer)
    }

    func addParticles(_ style: ParticleStyle) {
        var layer = SceneLayer(name: style.title, kind: .particles)
        layer.particles = style
        layer.color = style.defaultColor
        insert(layer)
    }

    func addEffect(_ style: EffectStyle) {
        var layer = SceneLayer(name: style.title, kind: .effect)
        layer.use(style)
        insert(layer)
    }

    private func insert(_ layer: SceneLayer) {
        document.layers.append(layer)
        selection = layer.id
    }

    func delete(_ id: UUID) {
        guard let index = document.layers.firstIndex(where: { $0.id == id }) else { return }
        document.layers.remove(at: index)
        selection = document.layers.indices.contains(index) ? document.layers[index].id : document.layers.last?.id
    }

    func duplicate(_ id: UUID) {
        guard let index = document.layers.firstIndex(where: { $0.id == id }) else { return }
        var copy = document.layers[index]
        copy.id = UUID()
        copy.name += " Copy"
        copy.x = min(1, copy.x + 0.03)
        copy.y = min(1, copy.y + 0.03)
        document.layers.insert(copy, at: index + 1)
        selection = copy.id
    }

    /// Verschiebt in der Anzeige-Reihenfolge (oberste Ebene zuerst).
    func moveDisplayed(from source: IndexSet, to destination: Int) {
        var displayed = Array(document.layers.reversed())
        displayed.move(fromOffsets: source, toOffset: destination)
        document.layers = displayed.reversed()
    }

    func chooseImage(_ done: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.title = "Image for the Layer"
        panel.prompt = "Choose"
        panel.allowedContentTypes = [.image]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                done(try ScenePackage.importImage(url, into: self.package))
            } catch {
                self.errorMessage = "Could not use the image: \(error.localizedDescription)"
            }
        }
    }

    // MARK: Speichern

    /// Speichert die Szene und legt sie in die Bibliothek. Gibt zurück, ob es geklappt hat.
    @discardableResult
    func save() -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: ScenePackage.folder, withIntermediateDirectories: true)
            let wanted = ScenePackage.sanitized(document.name)
            if let old = item {
                // Umbenannt? Dann das Paket mitnehmen und alle Verweise anpassen.
                if old.url.deletingPathExtension().lastPathComponent != wanted {
                    let target = ScenePackage.newPackageURL(named: wanted)
                    try fm.moveItem(at: old.url, to: target)
                    package = target
                }
            } else {
                let target = ScenePackage.newPackageURL(named: wanted)
                if fm.fileExists(atPath: package.path) {
                    try fm.moveItem(at: package, to: target)
                }
                package = target
            }
            try ScenePackage.save(document, to: package)
            SceneRenderer.writePreview(document, package: package)

            guard let saved = WallpaperItem(url: package) else { return false }
            if let old = item, old != saved {
                app.manager.replace(old, with: saved)
            } else if item == nil {
                _ = app.manager.addToLibrary([saved])
            }
            item = saved
            app.manager.reload(saved)
            isDirty = false
            onChange?()
            return true
        } catch {
            errorMessage = "Saving failed: \(error.localizedDescription)"
            return false
        }
    }

    /// Speichert und setzt die Szene als Hintergrund – in der Darstellung, die gerade in der Vorschau läuft.
    func useAsWallpaper() {
        guard save(), let item else { return }
        app.manager.setWallpaper(item, screenID: app.targetScreenID, mode: previewMode)
    }

    /// Ein nie gespeicherter Entwurf (z. B. mit kopierten Bildern) wird beim Schließen entfernt.
    func discardDraft() {
        guard item == nil else { return }
        try? FileManager.default.removeItem(at: package)
    }
}

// MARK: - Ansicht

struct SceneEditorView: View {
    @ObservedObject var editor: SceneEditorModel

    var body: some View {
        HStack(spacing: 0) {
            LayerSidebar(editor: editor)
                .frame(width: 236)
            Divider()
            VStack(spacing: 0) {
                EditorTopBar(editor: editor)
                PreviewArea(editor: editor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            Inspector(editor: editor)
                .frame(width: 300)
        }
        .background {
            Backdrop(item: nil).ignoresSafeArea()
        }
        .sheet(isPresented: $editor.showTemplates) {
            TemplatePicker(editor: editor)
        }
        .alert("Oops", isPresented: Binding(get: { editor.errorMessage != nil },
                                              set: { if !$0 { editor.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(editor.errorMessage ?? "")
        }
    }
}

// MARK: Obere Leiste

private struct EditorTopBar: View {
    @ObservedObject var editor: SceneEditorModel

    var body: some View {
        HStack(spacing: 12) {
            TextField("Name", text: $editor.document.name)
                .textFieldStyle(.plain)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .frame(maxWidth: 280)

            Spacer(minLength: 8)

            Button("Save") { editor.save() }
                .keyboardShortcut("s")
                .glassButton()
                .controlSize(.large)
            Button { editor.useAsWallpaper() } label: {
                Label("Set as Wallpaper", systemImage: "checkmark.circle.fill")
            }
            .glassButton(prominent: true)
            .controlSize(.large)
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }
}

// MARK: Ebenen-Liste

private struct LayerSidebar: View {
    @ObservedObject var editor: SceneEditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Layers").font(.system(size: 17, weight: .bold, design: .rounded))
                Spacer()
                Menu {
                    ForEach(SceneLayerKind.allCases) { kind in
                        switch kind {
                        case .particles:
                            Menu {
                                ForEach(ParticleStyle.allCases) { style in
                                    Button(style.title) { editor.addParticles(style) }
                                }
                            } label: { Label(kind.title, systemImage: kind.symbol) }
                        case .effect:
                            Menu {
                                ForEach(EffectStyle.allCases) { style in
                                    Button { editor.addEffect(style) } label: { Label(style.title, systemImage: style.symbol) }
                                }
                            } label: { Label(kind.title, systemImage: kind.symbol) }
                        case .image, .text, .glow:
                            Button { editor.addLayer(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                        }
                    }
                } label: {
                    Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .glassButton()
                .fixedSize()
                .help("Add Layer")
            }
            .padding(.horizontal, 14)
            .padding(.top, 46)

            List(selection: $editor.selection) {
                ForEach(editor.document.layers.reversed()) { layer in
                    LayerRow(layer: layer) {
                        if let i = editor.document.layers.firstIndex(where: { $0.id == layer.id }) {
                            editor.document.layers[i].isVisible.toggle()
                        }
                    }
                    .tag(Optional(layer.id))
                    .contextMenu {
                        Button("Duplicate") { editor.duplicate(layer.id) }
                        Button("Delete", role: .destructive) { editor.delete(layer.id) }
                    }
                }
                .onMove { editor.moveDisplayed(from: $0, to: $1) }

                Label {
                    Text("Background")
                } icon: {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(LinearGradient(colors: editor.document.background.colors.map(Color.init(hex:)),
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 22, height: 22)
                }
                .tag(UUID?.none)
            }
            .scrollContentBackground(.hidden)
            .onDeleteCommand { if let id = editor.selection { editor.delete(id) } }

            Text("The top of the list is in front. Drag to reorder.")
                .font(.caption2).foregroundStyle(.secondary)
                .padding(.horizontal, 14).padding(.bottom, 12)
        }
    }
}

private struct LayerRow: View {
    let layer: SceneLayer
    let toggleVisible: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: layer.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color(hex: layer.color).gradient, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(layer.name).lineLimit(1)
                if layer.reaction != .none {
                    Text(layer.reaction.title).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(action: toggleVisible) {
                Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                    .foregroundStyle(layer.isVisible ? .secondary : .tertiary)
            }
            .buttonStyle(.plain)
            .help(layer.isVisible ? "Hide" : "Show")
        }
        .opacity(layer.isVisible ? 1 : 0.5)
    }
}

// MARK: Vorschau

private struct PreviewArea: View {
    @ObservedObject var editor: SceneEditorModel
    @State private var dragStart: CGPoint?

    private var aspect: CGFloat {
        let f = NSScreen.main?.frame.size ?? CGSize(width: 16, height: 10)
        return f.width / max(f.height, 1)
    }

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geo in
                let size = fitted(in: geo.size)
                ZStack {
                    ScenePreview(document: editor.document, package: editor.package, mode: editor.previewMode,
                                 pointer: $pointer)
                    selectionOutline(size: size)
                }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.15)) }
                .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let p) = phase {
                        pointer = CGPoint(x: p.x / size.width, y: p.y / size.height)
                    } else {
                        pointer = CGPoint(x: 0.5, y: 0.5)
                    }
                }
                .gesture(dragGesture(size: size))
                .simultaneousGesture(SpatialTapGesture().onEnded { select(at: $0.location, size: size) })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 24)

            HStack(spacing: 14) {
                PreviewModeSwitch(editor: editor)
                Text(hint)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: 260, alignment: .leading)
            }
            .padding(.bottom, 16)
        }
    }

    @State private var pointer = CGPoint(x: 0.5, y: 0.5)

    private var hint: String {
        switch editor.previewMode {
        case .still: return "Still: no motion. Click selects a layer, drag moves it."
        case .animated: return "Animated: layers move, the mouse is ignored."
        case .interactive: return "Interactive: move the mouse over the preview to see the reactions."
        }
    }

    private func fitted(in available: CGSize) -> CGSize {
        let w = min(available.width, available.height * aspect)
        return CGSize(width: w, height: w / aspect)
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                guard let i = editor.selectedIndex, !editor.document.layers[i].isFullScreen else { return }
                if dragStart == nil {
                    dragStart = CGPoint(x: editor.document.layers[i].x, y: editor.document.layers[i].y)
                }
                guard let start = dragStart else { return }
                editor.document.layers[i].x = clamp(start.x + value.translation.width / size.width)
                editor.document.layers[i].y = clamp(start.y + value.translation.height / size.height)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func clamp(_ v: Double) -> Double { (min(1.1, max(-0.1, v)) * 1000).rounded() / 1000 }

    /// Ungefähre Fläche einer Ebene in der Vorschau (für Auswahl und Rahmen).
    private func frame(of layer: SceneLayer, size: CGSize) -> CGRect? {
        let unit = size.width / 1920
        let c = CGPoint(x: layer.x * size.width, y: layer.y * size.height)
        let w: CGFloat, h: CGFloat
        switch layer.kind {
        case .particles, .effect: return nil
        case .image: w = size.width * layer.scale; h = w * 0.62
        case .glow: w = size.width * layer.scale * 0.6; h = w
        case .text:
            h = CGFloat(layer.fontSize) * unit * 1.2
            w = max(h * 2.4, CGFloat(SceneRenderer.expand(layer.text).count) * CGFloat(layer.fontSize) * unit * 0.55)
        }
        return CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
    }

    private func select(at point: CGPoint, size: CGSize) {
        for layer in editor.document.layers.reversed() where layer.isVisible {
            if let rect = frame(of: layer, size: size), rect.contains(point) {
                editor.selection = layer.id
                return
            }
        }
    }

    @ViewBuilder private func selectionOutline(size: CGSize) -> some View {
        if let i = editor.selectedIndex, let rect = frame(of: editor.document.layers[i], size: size) {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
                .allowsHitTesting(false)
        }
    }
}

/// Zeigt die Szene mit dem echten Renderer.
private struct ScenePreview: NSViewRepresentable {
    let document: SceneDocument
    let package: URL
    let mode: DisplayMode
    @Binding var pointer: CGPoint

    func makeNSView(context: Context) -> SceneHostView { SceneHostView() }

    func updateNSView(_ view: SceneHostView, context: Context) {
        view.show(document, package: package)
        view.renderer.reactsToMouse = mode == .interactive
        view.renderer.setAnimating(mode != .still)
        if mode == .interactive { view.renderer.setPointer(pointer, animated: true) }
    }
}

final class SceneHostView: NSView {
    let renderer = SceneRenderer()
    private var shown: SceneDocument?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(renderer.root)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ document: SceneDocument, package: URL) {
        guard document != shown else { return }
        shown = document
        renderer.load(document, package: package)
    }

    override func layout() {
        super.layout()
        renderer.layout(bounds.size)
    }
}

// MARK: Inspektor

private struct Inspector: View {
    @ObservedObject var editor: SceneEditorModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let i = editor.selectedIndex {
                    LayerInspector(editor: editor, layer: $editor.document.layers[i])
                } else {
                    BackgroundInspector(editor: editor)
                }
            }
            .padding(16)
            .padding(.top, 30)
        }
        .scrollContentBackground(.hidden)
    }
}

/// Abschnitt im Inspektor.
private struct InspectorSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 16)
    }
}

/// Schieberegler mit Beschriftung und Wert.
private struct ValueSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var format: (Double) -> String = { String(format: "%.0f %%", $0 * 100) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.callout)
                Spacer()
                Text(format(value)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: $value, in: range).controlSize(.small)
        }
    }
}

private struct BackgroundInspector: View {
    @ObservedObject var editor: SceneEditorModel

    var body: some View {
        Text("Background").font(.system(size: 20, weight: .bold, design: .rounded))

        InspectorSection(title: "Gradient") {
            ForEach(editor.document.background.colors.indices, id: \.self) { i in
                HStack {
                    ColorPicker("Color \(i + 1)", selection: Binding(
                        get: { Color(hex: editor.document.background.colors[i]) },
                        set: { editor.document.background.colors[i] = $0.hexString }))
                    if editor.document.background.colors.count > 1 {
                        Button { editor.document.background.colors.remove(at: i) } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if editor.document.background.colors.count < 4 {
                Button {
                    editor.document.background.colors.append(editor.document.background.colors.last ?? "#000000")
                } label: { Label("Add Color", systemImage: "plus") }
                .glassButton()
            }
            ValueSlider(title: "Direction", value: $editor.document.background.angle, range: 0...360) {
                "\(Int($0))°"
            }
        }

        InspectorSection(title: "Scene") {
            SettingRow(symbol: editor.document.suggestedMode.symbol, color: .indigo,
                       title: editor.document.suggestedMode.title,
                       subtitle: "How the scene is categorized when you share it.") { EmptyView() }
        }
    }
}

private struct LayerInspector: View {
    @ObservedObject var editor: SceneEditorModel
    @Binding var layer: SceneLayer

    var body: some View {
        HStack {
            IconBadge(symbol: layer.symbol, color: Color(hex: layer.color), size: 28)
            TextField("Name", text: $layer.name)
                .textFieldStyle(.plain)
                .font(.system(size: 20, weight: .bold, design: .rounded))
            Menu {
                Button("Duplicate") { editor.duplicate(layer.id) }
                Button("Delete", role: .destructive) { editor.delete(layer.id) }
            } label: { Image(systemName: "ellipsis") }
            .menuStyle(.button).menuIndicator(.hidden).glassButton().fixedSize()
        }

        InspectorSection(title: layer.kind.title) { kindSpecific }

        if !layer.isFullScreen {
            InspectorSection(title: "Position") {
                ValueSlider(title: "Left ↔ Right", value: $layer.x, range: -0.1...1.1)
                ValueSlider(title: "Top ↕ Bottom", value: $layer.y, range: -0.1...1.1)
                if layer.kind != .text {
                    ValueSlider(title: "Size", value: $layer.scale, range: 0.02...1.5)
                }
                ValueSlider(title: "Rotation", value: $layer.rotation, range: -180...180) { "\(Int($0))°" }
            }
        }

        InspectorSection(title: "Appearance") {
            if layer.kind != .image && (layer.kind != .effect || layer.effect.usesColor) {
                ColorPicker("Color", selection: Binding(get: { Color(hex: layer.color) },
                                                        set: { layer.color = $0.hexString }))
            }
            if layer.kind == .effect && layer.effect.usesSecondColor {
                ColorPicker("Second Color", selection: Binding(get: { Color(hex: layer.color2) },
                                                               set: { layer.color2 = $0.hexString }))
            }
            ValueSlider(title: "Opacity", value: $layer.opacity, range: 0.05...1)
            if layer.kind == .image {
                ValueSlider(title: "Blur", value: $layer.blur, range: 0...1)
                ValueSlider(title: "Saturation", value: $layer.saturation, range: 0...2)
                ValueSlider(title: "Brightness", value: $layer.brightness, range: 0.2...1.8)
            }
            if layer.kind == .text {
                ValueSlider(title: "Glow", value: $layer.halo, range: 0...1)
            }
        }

        InspectorSection(title: "Motion") {
            Picker("Animation", selection: Binding(get: { layer.animation }, set: { layer.animation = $0 })) {
                ForEach(LayerAnimation.allCases) { Text($0.title).tag($0) }
            }
            if layer.animation != .none || (layer.kind == .effect && layer.effect.moves) {
                ValueSlider(title: "Speed", value: $layer.speed, range: 0.1...3) { String(format: "%.1f×", $0) }
            }
        }

        InspectorSection(title: "Mouse Reaction") {
            Picker("Reaction", selection: $layer.reaction) {
                ForEach(MouseReaction.allCases) { Text($0.title).tag($0) }
            }
            Text(layer.reaction.explanation).font(.caption).foregroundStyle(.secondary)
            if layer.reaction != .none {
                ValueSlider(title: "Strength", value: $layer.strength, range: 0.05...1)
            }
        }
    }

    @ViewBuilder private var kindSpecific: some View {
        switch layer.kind {
        case .image:
            HStack(spacing: 12) {
                Group {
                    if let url = ScenePackage.resource(layer.image, in: editor.package), let image = NSImage(contentsOf: url) {
                        Image(nsImage: image).resizable().scaledToFit()
                    } else {
                        Image(systemName: "photo").foregroundStyle(.secondary)
                    }
                }
                .frame(width: 72, height: 48)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                Button("Choose Image…") { editor.chooseImage { layer.image = $0 } }.glassButton()
            }
            Text("Tip: PNGs with a transparent background work best.").font(.caption).foregroundStyle(.secondary)

        case .particles:
            Picker("Type", selection: Binding(get: { layer.particles }, set: { style in
                if layer.name == layer.particles.title { layer.name = style.title }
                layer.particles = style
                layer.color = style.defaultColor
            })) {
                ForEach(ParticleStyle.allCases) { Text($0.title).tag($0) }
            }
            ValueSlider(title: "Amount", value: $layer.scale, range: 0.05...1)

        case .effect:
            Picker("Type", selection: Binding(get: { layer.effect }, set: { style in
                if layer.name == layer.effect.title { layer.name = style.title }
                layer.use(style)
            })) {
                ForEach(EffectStyle.allCases) { Text($0.title).tag($0) }
            }
            Text(layer.effect.explanation).font(.caption).foregroundStyle(.secondary)
            ValueSlider(title: layer.effect.scaleTitle, value: $layer.scale, range: 0.05...1)
            if let title = layer.effect.heightTitle {
                ValueSlider(title: title, value: $layer.y, range: 0...1)
            }
            if layer.effect == .rays {
                ValueSlider(title: "Left ↔ Right", value: $layer.x, range: -0.1...1.1)
            }

        case .text:
            TextField("Text", text: $layer.text, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...3)
            HStack(spacing: 6) {
                Button("+ Time") { layer.text += "{time}" }
                Button("+ Date") { layer.text += "{date}" }
            }
            .glassButton()
            .controlSize(.small)
            ValueSlider(title: "Font Size", value: $layer.fontSize, range: 16...420) { "\(Int($0)) pt" }
            Toggle("Bold", isOn: $layer.bold)

        case .glow:
            Text("A soft light, great for a sun, moon, lamps or color accents.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension ParticleStyle {
    var defaultColor: String {
        switch self {
        case .snow, .stars, .bubbles: return "#FFFFFF"
        case .rain: return "#BFD6FF"
        case .fireflies: return "#D9FF6B"
        case .embers: return "#FF8A3D"
        case .petals: return "#FFD1DF"
        case .leaves: return "#E08A3C"
        case .confetti: return "#FF5C7A"
        case .dust: return "#FFF1CF"
        case .shootingStars, .warp: return "#FFFFFF"
        case .fireworks: return "#FFC04D"
        }
    }
}

// MARK: Vorlagen

private struct TemplatePicker: View {
    @ObservedObject var editor: SceneEditorModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("New Wallpaper").font(.system(size: 24, weight: .bold, design: .rounded))
                Text("Start with a template. You can change everything afterwards.").foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                ForEach(SceneTemplate.allCases) { template in
                    Button { editor.use(template) } label: {
                        VStack(spacing: 10) {
                            TemplateThumb(template: template)
                                .frame(height: 92)
                            Label(template.title, systemImage: template.symbol)
                                .font(.callout.weight(.semibold))
                        }
                        .padding(10)
                        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
        .padding(26)
        .frame(width: 780)
    }
}

/// Kleines Standbild einer Vorlage.
private struct TemplateThumb: View {
    let template: SceneTemplate
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else {
                Color.black.opacity(0.3)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onAppear {
            image = SceneRenderer.snapshot(template.document, package: nil, size: CGSize(width: 320, height: 200))
        }
    }
}

/// Umschalter, wie die Vorschau läuft: Standbild, Animiert oder Interaktiv.
private struct PreviewModeSwitch: View {
    @ObservedObject var editor: SceneEditorModel

    var body: some View {
        GlassGroup {
                HStack(spacing: 2) {
                    ForEach(DisplayMode.allCases) { mode in
                        let selected = editor.previewMode == mode
                        Button {
                            withAnimation(.spring(response: 0.3)) { editor.previewMode = mode }
                        } label: {
                            Label(mode.title, systemImage: mode.symbol)
                                .font(.callout.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                                .background { if selected { Capsule().fill(Color.accentColor.gradient) } }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(PressStyle())
                        .help("Preview: \(mode.explanation)")
                    }
                }
                .padding(4)
                .glass(in: Capsule())
            }

    }
}
