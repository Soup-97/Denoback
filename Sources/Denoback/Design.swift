import AppKit
import SwiftUI

// Gemeinsame Bausteine für den Glas-Look. Ab macOS 26 echtes Liquid Glass,
// davor dieselben Formen mit Material, damit die App auf macOS 14/15 gleich aufgebaut bleibt.

enum Design {
    static let cardRadius: CGFloat = 22
    static let tileRadius: CGFloat = 16
    static let pagePadding: CGFloat = 28
    static let maxContentWidth: CGFloat = 820
}

// MARK: - Glas

extension View {
    /// Glasfläche in beliebiger Form.
    @ViewBuilder func glass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            self.background(.regularMaterial, in: shape)
                .background(tint.map { AnyShapeStyle($0.opacity(0.25)) } ?? AnyShapeStyle(.clear), in: shape)
                .overlay(shape.stroke(.white.opacity(0.12), lineWidth: 0.5))
        }
    }

    /// Runde Glaskarte für Abschnitte.
    func glassCard(radius: CGFloat = Design.cardRadius) -> some View {
        glass(in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// Glasknopf; `prominent` färbt ihn in der Akzentfarbe.
    @ViewBuilder func glassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.glass) }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            } else {
                self.buttonStyle(.bordered).buttonBorderShape(.capsule)
            }
        }
    }
}

/// Fasst mehrere Glasflächen zusammen, damit sie gemeinsam gezeichnet werden und ineinanderfließen.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

// MARK: - Hintergrund

/// Weich gezeichnetes Bild des aktuellen Hintergrunds hinter dem ganzen Fenster.
/// Gibt dem Glas etwas, das durchscheint, und zeigt auf einen Blick, was gerade läuft.
struct Backdrop: View {
    let item: WallpaperItem?
    @Environment(\.colorScheme) private var scheme
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 70, opaque: true)
                    .saturation(1.4)
                    .opacity(scheme == .dark ? 0.55 : 0.45)
                    .transition(.opacity)
            } else {
                LinearGradient(colors: [.indigo.opacity(0.35), .teal.opacity(0.25), .purple.opacity(0.3)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            // Dämpft das Bild, damit Text auf dem Glas gut lesbar bleibt.
            (scheme == .dark ? Color.black : Color.white).opacity(scheme == .dark ? 0.35 : 0.4)
        }
        .clipped()
        .animation(.easeInOut(duration: 0.6), value: image)
        .task(id: item) {
            image = item.flatMap(Thumbnails.cached)
            if let item { image = await Thumbnails.image(for: item) }
        }
    }
}

// MARK: - Seitengerüst

/// Große Überschrift mit Untertitel und optionalen Knöpfen rechts.
struct PageTitle<Accessory: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 30, weight: .bold, design: .rounded))
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            accessory
        }
    }
}

extension PageTitle where Accessory == EmptyView {
    init(title: String, subtitle: String) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Scrollbare Seite mit großer Überschrift und Karten darunter.
struct PageScaffold<Accessory: View, Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageTitle(title: title, subtitle: subtitle) { accessory }
                    .padding(.bottom, 4)
                content
            }
            .padding(Design.pagePadding)
            .frame(maxWidth: Design.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollContentBackground(.hidden)
    }
}

extension PageScaffold where Accessory == EmptyView {
    init(title: String, subtitle: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, subtitle: subtitle, accessory: { EmptyView() }, content: content)
    }
}

// MARK: - Karten und Zeilen

/// Glaskarte mit optionaler Überschrift und Fußnote.
struct Card<Content: View>: View {
    var title: String?
    var footer: String?
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title.uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 6)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(padding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard()
            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
            }
        }
    }
}

/// Farbiges, abgerundetes Symbol wie in den Systemeinstellungen.
struct IconBadge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

/// Einstellungszeile: Symbol, Titel, Erklärung, Bedienelement rechts.
struct SettingRow<Trailing: View>: View {
    let symbol: String
    let color: Color
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            IconBadge(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.vertical, 6)
    }
}

/// Feine Trennlinie zwischen Zeilen einer Karte, eingerückt bis hinter das Symbol.
struct RowDivider: View {
    var body: some View {
        Divider().opacity(0.6).padding(.leading, 44).padding(.vertical, 4)
    }
}

/// Große Auswahlkachel (Symbol über Text), z. B. für Darstellung oder Sperrbildschirm.
struct OptionTile: View {
    let symbol: String
    let title: String
    var subtitle: String?
    let selected: Bool
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 22, weight: .medium)).frame(height: 26)
                Text(title).font(.callout.weight(.semibold))
                if let subtitle {
                    Text(subtitle).font(.caption2).multilineTextAlignment(.center)
                        .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
                        .lineLimit(2)
                }
            }
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: subtitle == nil ? 84 : 104)
            .background {
                RoundedRectangle(cornerRadius: Design.tileRadius, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(.primary.opacity(0.06)))
            }
            .overlay {
                RoundedRectangle(cornerRadius: Design.tileRadius, style: .continuous)
                    .strokeBorder(.white.opacity(selected ? 0.25 : 0.06))
            }
            .contentShape(RoundedRectangle(cornerRadius: Design.tileRadius, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: selected)
    }
}

/// Eingabefeld in einer weichen, runden Fläche.
struct SoftField<Field: View>: View {
    let symbol: String
    @ViewBuilder var field: Field

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 18)
            field.textFieldStyle(.plain)
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Kleines Etikett auf Glas, z. B. „Video“ oder „Aktiv“ über einem Vorschaubild.
struct GlassBadge: View {
    let text: String?
    let symbol: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
            if let text { Text(text) }
        }
        .font(.caption2.weight(.bold))
        .foregroundStyle(.white)
        .padding(.horizontal, text == nil ? 7 : 9)
        .padding(.vertical, 5)
        .glass(in: Capsule(), tint: .black.opacity(0.25))
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Seitenleiste

extension Page {
    var tint: Color {
        switch self {
        case .screens: return .blue
        case .library: return .orange
        case .discover: return .teal
        case .playback: return .pink
        case .performance: return .mint
        case .lockScreen: return .indigo
        case .account: return .green
        case .general: return .gray
        }
    }

    /// Gruppen der Seitenleiste.
    static let groups: [(String, [Page])] = [
        ("Wallpapers", [.screens, .library, .discover]),
        ("Settings", [.playback, .performance, .lockScreen, .general]),
        ("Community", [.account]),
    ]
}

// MARK: - Fenster

enum AppWindows {
    /// Solange ein Fenster von Denoback offen ist, erscheint die App im Dock;
    /// wenn das letzte zugeht, lebt sie wieder nur in der Menüleiste.
    static func didClose(_ closing: NSWindow?) {
        let othersOpen = NSApp.windows.contains { w in
            w !== closing && w.isVisible && (w.windowController is MainWindowController
                                              || w.windowController is SceneEditorController)
        }
        if !othersOpen { NSApp.setActivationPolicy(.accessory) }
    }
}
