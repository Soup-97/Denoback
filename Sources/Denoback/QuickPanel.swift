import AppKit
import SwiftUI

/// Schnellmenü, das sich beim Klick auf das Menüleisten-Symbol öffnet.
/// Aufbau von oben nach unten: Kopf → Vorschau → Bildschirm → Darstellung → Hintergründe → Wiedergabe.
struct QuickPanel: View {
    @ObservedObject var model: AppModel
    /// Öffnet eine Seite im Hauptfenster.
    var openPage: (Page) -> Void

    private let width: CGFloat = 340
    /// Gesamtbreite inklusive Rand; das Popover bekommt genau diese Breite.
    static let totalWidth: CGFloat = 340 + 32

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            hero
            if model.multipleScreens { screenChips.frame(height: 30) }
            if let assignment = model.targetAssignment {
                section("Display Mode") { modeButtons(assignment) }
            }
            section("Wallpapers", trailing: AnyView(
                Button("All") { openPage(.library) }.buttonStyle(.link).font(.caption.weight(.medium))
            )) { carousel.frame(height: 64) }
            section("Playback") { toggles }
            if model.manager.hasVideo {
                CostLine(model: model, meter: model.meter) { openPage(.performance) }
            }
        }
        .padding(16)
        .frame(width: width + 32)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Kopf

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Denoback").font(.system(size: 15, weight: .semibold))
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 7, height: 7)
                    Text(model.playbackStatus).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            IconButton(symbol: "photo.stack", help: "Library") { openPage(.library) }
            IconButton(symbol: "gearshape", help: "Settings") { openPage(.screens) }
            IconButton(symbol: "power", help: "Quit Denoback") { NSApp.terminate(nil) }
        }
    }

    private var statusColor: Color {
        let status = model.playbackStatus
        if status.hasPrefix("Playing") { return .green }
        if status.hasPrefix("Paused") { return .orange }
        return .secondary.opacity(0.5)
    }

    // MARK: - Vorschau

    private var hero: some View {
        let assignment = model.targetAssignment
        return ThumbnailView(item: assignment?.item, cornerRadius: 18)
            .frame(width: width, height: width * 9 / 16)
            .overlay {
                LinearGradient(colors: [.clear, .clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(assignment?.item.name ?? "No Wallpaper")
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    Text(heroSubtitle(assignment))
                        .font(.caption)
                        .opacity(0.85)
                }
                .foregroundStyle(.white)
                .shadow(radius: 4)
                .padding(12)
            }
            .overlay(alignment: .bottomTrailing) {
                if model.manager.hasVideo || model.settings.paused {
                    Button {
                        model.manager.setPaused(!model.settings.paused)
                    } label: {
                        Image(systemName: model.settings.paused ? "play.fill" : "pause.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .glass(in: Circle(), tint: .black.opacity(0.2), interactive: true)
                            .environment(\.colorScheme, .dark)
                    }
                    .buttonStyle(PressStyle())
                    .help(model.settings.paused ? "Resume" : "Pause")
                    .padding(10)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12))
            }
    }

    private func heroSubtitle(_ assignment: Assignment?) -> String {
        guard let assignment else { return "Choose a wallpaper below" }
        return "\(assignment.mode.title) · \(model.targetName)"
    }

    // MARK: - Bildschirm

    private var screenChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Chip(title: "All", symbol: "rectangle.on.rectangle", selected: model.settings.sameOnAll) {
                    model.setSameOnAll(true)
                }
                ForEach(model.screens) { screen in
                    Chip(title: screen.name, symbol: "display",
                         selected: !model.settings.sameOnAll && model.selectedScreenID == screen.id) {
                        model.selectedScreenID = screen.id
                        if model.settings.sameOnAll { model.setSameOnAll(false) }
                    }
                }
            }
        }
    }

    // MARK: - Darstellung

    private func modeButtons(_ assignment: Assignment) -> some View {
        let allowed = DisplayMode.allowed(for: assignment.item.kind)
        return HStack(spacing: 8) {
            ForEach(DisplayMode.allCases) { mode in
                let selected = assignment.mode == mode
                Button {
                    model.setMode(mode)
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: mode.symbol).font(.system(size: 17, weight: .medium))
                            .frame(height: 20)
                        Text(mode.title).font(.caption.weight(.medium))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .background(selected ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(.primary.opacity(0.07)),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(PressStyle())
                .disabled(!allowed.contains(mode))
                .opacity(allowed.contains(mode) ? 1 : 0.35)
                .help(allowed.contains(mode) ? mode.explanation : "Only for videos")
            }
        }
    }

    // MARK: - Hintergründe

    private var recentItems: [WallpaperItem] {
        var seen = Set<WallpaperItem>()
        return (model.settings.recents + model.settings.library)
            .filter { $0.exists && seen.insert($0).inserted }
            .prefix(10).map { $0 }
    }

    private var carousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(recentItems, id: \.self) { item in
                    let active = model.targetAssignment?.item == item
                    Button {
                        model.applyToTarget(item)
                    } label: {
                        ThumbnailView(item: item, cornerRadius: 9)
                            .frame(width: 92, height: 58)
                            .overlay {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(active ? Color.accentColor : .primary.opacity(0.1),
                                                  lineWidth: active ? 2.5 : 1)
                            }
                            .overlay(alignment: .bottomLeading) {
                                if item.kind != .image {
                                    Image(systemName: "play.fill").font(.system(size: 7, weight: .bold))
                                        .foregroundStyle(.white).padding(4)
                                        .background(.black.opacity(0.5), in: Circle()).padding(4)
                                }
                            }
                    }
                    .buttonStyle(PressStyle())
                    .help(item.name)
                }
                Button {
                    model.chooseFileForTarget()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 58, height: 58)
                        .background {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                        }
                }
                .buttonStyle(PressStyle())
                .help("Choose File…")
            }
            .padding(2)
        }
    }

    // MARK: - Wiedergabe

    private var toggles: some View {
        HStack(alignment: .top, spacing: 0) {
            RoundToggle(title: "Sound", symbol: model.settings.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                        isOn: !model.settings.muted, help: "Video sound") {
                model.manager.setMuted(!model.settings.muted)
            }
            RoundToggle(title: "Only Visible", symbol: "eye.fill",
                        isOn: model.settings.playback == .whenVisible,
                        help: "Only play when the desktop is visible") {
                model.manager.setPlaybackPolicy(model.settings.playback == .whenVisible ? .always : .whenVisible)
            }
            RoundToggle(title: "Only on Power", symbol: "bolt.fill", isOn: model.settings.onlyOnPower,
                        help: "Only play when the power adapter is connected") {
                model.manager.setOnlyOnPower(!model.settings.onlyOnPower)
            }
            RoundToggle(title: "Pause", symbol: "pause.fill", isOn: model.settings.paused,
                        help: "Pause All") {
                model.manager.setPaused(!model.settings.paused)
            }
        }
    }

    // MARK: - Abschnitt

    private func section<Content: View>(_ title: String, trailing: AnyView? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                trailing
            }
            content()
        }
    }
}

// MARK: - Bausteine

extension DisplayMode {
    var symbol: String {
        switch self {
        case .still: return "photo"
        case .animated: return "play.rectangle"
        case .interactive: return "cursorarrow.motionlines"
        }
    }
}

/// Leicht eindrückender Knopf ohne Rahmen.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// Rundes Symbol mit Hover-Fläche, für die Kopfzeile.
struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(hovering ? .primary : .secondary)
                .frame(width: 28, height: 28)
                .background(.primary.opacity(hovering ? 0.1 : 0), in: Circle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// Runder Schalter wie im Kontrollzentrum: Kreis mit Symbol, Beschriftung darunter.
struct RoundToggle: View {
    let title: String
    let symbol: String
    let isOn: Bool
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isOn ? Color.white : Color.primary)
                    .frame(width: 42, height: 42)
                    .background(isOn ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(.primary.opacity(0.1)),
                                in: Circle())
                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PressStyle())
        .help(help)
    }
}

/// Kapsel zur Auswahl eines Bildschirms.
struct Chip: View {
    let title: String
    let symbol: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.08)),
                            in: Capsule())
        }
        .buttonStyle(PressStyle())
    }
}
