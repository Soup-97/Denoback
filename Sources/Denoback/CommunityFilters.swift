import AppKit
import AVFoundation
import ImageIO
import SwiftUI

// MARK: - Values (the raw values must match the server, see server/pb_migrations)

enum WallpaperTopic: String, CaseIterable, Identifiable {
    case nature, space, city, animals, abstract, minimal, anime, gaming, vehicles, seasonal, other

    var id: String { rawValue }
    var title: String { self == .anime ? "Anime & Cartoon" : rawValue.capitalized }
    var symbol: String {
        switch self {
        case .nature: return "leaf"
        case .space: return "moon.stars"
        case .city: return "building.2"
        case .animals: return "pawprint"
        case .abstract: return "scribble.variable"
        case .minimal: return "circle"
        case .anime: return "face.smiling"
        case .gaming: return "gamecontroller"
        case .vehicles: return "car"
        case .seasonal: return "snowflake"
        case .other: return "square.grid.2x2"
        }
    }
}

enum WallpaperColor: String, CaseIterable, Identifiable {
    case red, orange, yellow, green, blue, purple, pink, brown, black, gray, white

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var color: Color {
        switch self {
        case .red: return Color(red: 0.88, green: 0.16, blue: 0.15)
        case .orange: return Color(red: 0.96, green: 0.55, blue: 0.13)
        case .yellow: return Color(red: 0.97, green: 0.82, blue: 0.2)
        case .green: return Color(red: 0.25, green: 0.7, blue: 0.34)
        case .blue: return Color(red: 0.16, green: 0.45, blue: 0.92)
        case .purple: return Color(red: 0.5, green: 0.27, blue: 0.83)
        case .pink: return Color(red: 0.98, green: 0.56, blue: 0.76)
        case .brown: return Color(red: 0.5, green: 0.33, blue: 0.2)
        case .black: return Color(white: 0.06)
        case .gray: return Color(white: 0.5)
        case .white: return .white
        }
    }

    /// Closest color name for one pixel (components 0…1).
    static func closest(red r: Double, green g: Double, blue b: Double) -> WallpaperColor {
        let high = max(r, g, b), low = min(r, g, b), delta = high - low
        if high < 0.16 { return .black }
        let saturation = delta / high
        if saturation < 0.14 { return high > 0.82 ? .white : (high < 0.25 ? .black : .gray) }
        var hue: Double
        if high == r { hue = (g - b) / delta } else if high == g { hue = 2 + (b - r) / delta } else { hue = 4 + (r - g) / delta }
        hue *= 60
        if hue < 0 { hue += 360 }
        switch hue {
        case ..<14, 346...: return saturation < 0.5 && high > 0.75 ? .pink : .red
        case ..<42: return high < 0.62 ? .brown : .orange
        case ..<68: return high < 0.4 ? .brown : .yellow
        case ..<168: return .green
        case ..<255: return .blue
        case ..<292: return .purple
        default: return .pink
        }
    }

    /// The colors that cover most of a picture, at most three.
    static func dominant(in image: CGImage) -> Set<WallpaperColor> {
        let width = 64, height = 40
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return [] }
        var counts: [WallpaperColor: Int] = [:]
        for i in stride(from: 0, to: pixels.count, by: 4) {
            counts[closest(red: Double(pixels[i]) / 255, green: Double(pixels[i + 1]) / 255,
                           blue: Double(pixels[i + 2]) / 255), default: 0] += 1
        }
        let sorted = counts.sorted { ($0.value, $0.key.rawValue) > ($1.value, $1.key.rawValue) }
        let enough = sorted.filter { Double($0.value) >= 0.15 * Double(width * height) }
        return Set((enough.isEmpty ? Array(sorted.prefix(1)) : enough).prefix(3).map(\.key))
    }
}

enum WallpaperResolution: String, CaseIterable, Identifiable {
    case any, fullHD, ultraHD

    var id: String { rawValue }
    var title: String {
        switch self {
        case .any: return "Any"
        case .fullHD: return "Full HD or better"
        case .ultraHD: return "4K or better"
        }
    }
    /// Smallest width and height in pixels.
    var minimum: (width: Int, height: Int)? {
        switch self {
        case .any: return nil
        case .fullHD: return (1920, 1080)
        case .ultraHD: return (3840, 2160)
        }
    }
}

// MARK: - Filter

struct DiscoverFilter: Equatable {
    /// Only one category (nil = all).
    var category: DisplayMode?
    var topics: Set<WallpaperTopic> = []
    var colors: Set<WallpaperColor> = []
    var resolution: WallpaperResolution = .any

    /// Number of extra filters in use, without the category.
    var count: Int { topics.count + colors.count + (resolution == .any ? 0 : 1) }

    mutating func clearExtras() { self = DiscoverFilter(category: category) }

    /// Filter rules for the server. Within a group one match is enough; every group must match.
    var rules: [String] {
        var rules: [String] = []
        if let category { rules.append("category = \"\(category.categoryValue)\"") }
        if !topics.isEmpty { rules.append(Self.anyOf("topics", topics.map(\.rawValue))) }
        if !colors.isEmpty { rules.append(Self.anyOf("colors", colors.map(\.rawValue))) }
        if let min = resolution.minimum {
            rules.append("kind = \"scene\" || (width >= \(min.width) && height >= \(min.height))")
        }
        return rules
    }

    private static func anyOf(_ field: String, _ values: [String]) -> String {
        values.sorted().map { "\(field):each ?= \"\($0)\"" }.joined(separator: " || ")
    }

    /// The same rules for lists that are already loaded (favorites).
    func matches(_ w: RemoteWallpaper) -> Bool {
        if let category, w.mode != category { return false }
        if !topics.isEmpty, topics.isDisjoint(with: w.topicSet) { return false }
        if !colors.isEmpty, colors.isDisjoint(with: w.colorSet) { return false }
        if let min = resolution.minimum, !w.isScene {
            return (w.width ?? 0) >= min.width && (w.height ?? 0) >= min.height
        }
        return true
    }
}

// MARK: - Details of a shared wallpaper

/// Everything the creator can set, both when uploading and later.
struct WallpaperDetails: Equatable {
    static let maxChoices = 3

    var title = ""
    var tags = ""
    var description = ""
    var category: DisplayMode = .still
    var topics: Set<WallpaperTopic> = []
    var colors: Set<WallpaperColor> = []

    init() {}

    init(_ w: RemoteWallpaper) {
        title = w.title
        tags = w.tags ?? ""
        description = w.description ?? ""
        category = w.mode
        topics = w.topicSet
        colors = w.colorSet
    }

    var isValid: Bool {
        title.trimmingCharacters(in: .whitespaces).count >= 2 && !topics.isEmpty
    }
}

extension WallpaperItem {
    /// Size in pixels as it appears on screen. Nil for scenes, which fit every display.
    func pixelSize() async -> (width: Int, height: Int)? {
        switch kind {
        case .scene:
            return nil
        case .image:
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = info[kCGImagePropertyPixelWidth] as? Int,
                  let height = info[kCGImagePropertyPixelHeight] as? Int else { return nil }
            let turned = (info[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
            return turned ? (height, width) : (width, height)
        case .video:
            guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
                  let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) else { return nil }
            let shown = CGRect(origin: .zero, size: size).applying(transform)
            return (Int(abs(shown.width).rounded()), Int(abs(shown.height).rounded()))
        }
    }
}

// MARK: - Views

/// Places views in rows and wraps to the next line.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, arrange(subviews, width: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + row))
    }
}

struct FilterChip: View {
    let title: String
    var symbol: String?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.3)) { action() }
        } label: {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol) }
                Text(title).fixedSize()
            }
            .font(.callout.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background {
                Capsule().fill(selected ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(.primary.opacity(0.07)))
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Chips for topics. `limit` stops choosing more than that many.
struct TopicPicker: View {
    @Binding var selection: Set<WallpaperTopic>
    var limit: Int?

    var body: some View {
        FlowLayout {
            ForEach(WallpaperTopic.allCases) { topic in
                let selected = selection.contains(topic)
                let full = !selected && selection.count >= (limit ?? .max)
                FilterChip(title: topic.title, symbol: topic.symbol, selected: selected) {
                    if selected { selection.remove(topic) } else { selection.insert(topic) }
                }
                .disabled(full)
                .opacity(full ? 0.45 : 1)
            }
        }
    }
}

/// Round color swatches.
struct ColorSwatches: View {
    @Binding var selection: Set<WallpaperColor>
    var limit: Int?

    var body: some View {
        HStack(spacing: 8) {
            ForEach(WallpaperColor.allCases) { item in
                let selected = selection.contains(item)
                let full = !selected && selection.count >= (limit ?? .max)
                Button {
                    if selected { selection.remove(item) } else { selection.insert(item) }
                } label: {
                    Circle().fill(item.color)
                        .overlay { Circle().strokeBorder(.gray.opacity(0.5)) }
                        .overlay {
                            if selected {
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(item == .white || item == .yellow ? .black : .white)
                            }
                        }
                        .frame(width: 24, height: 24)
                        .padding(3)
                        .overlay { if selected { Circle().strokeBorder(Color.accentColor, lineWidth: 2) } }
                        .contentShape(Circle())
                }
                .buttonStyle(PressStyle())
                .disabled(full)
                .opacity(full ? 0.35 : 1)
                .help(item.title)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// Extra filters that open below the categories in Discover.
struct FilterPanel: View {
    @Binding var filter: DiscoverFilter

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("Topic") { TopicPicker(selection: $filter.topics) }
            row("Color") { ColorSwatches(selection: $filter.colors) }
            row("Resolution") {
                HStack(spacing: 8) {
                    ForEach(WallpaperResolution.allCases) { value in
                        FilterChip(title: value.title, selected: filter.resolution == value) { filter.resolution = value }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                .frame(width: 80, height: 28, alignment: .leading)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Title, tags and filters of a wallpaper. Used when uploading and when editing later.
struct DetailsForm<Preview: View>: View {
    @Binding var details: WallpaperDetails
    let kind: WallpaperKind
    @ViewBuilder var preview: Preview

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                preview.frame(width: 200, height: 140)
                VStack(spacing: 10) {
                    SoftField(symbol: "textformat") { TextField("Title", text: $details.title) }
                    SoftField(symbol: "number") { TextField("Tags, e.g. sea, calm, sunset", text: $details.tags) }
                    SoftField(symbol: "text.alignleft") {
                        TextField("Description (optional)", text: $details.description)
                    }
                }
            }
            section("Category") {
                HStack(spacing: 8) {
                    let allowed = DisplayMode.allowed(for: kind)
                    ForEach(DisplayMode.allCases) { mode in
                        FilterChip(title: mode.title, symbol: mode.symbol, selected: details.category == mode) {
                            details.category = mode
                        }
                        .disabled(!allowed.contains(mode))
                        .opacity(allowed.contains(mode) ? 1 : 0.45)
                        .help(allowed.contains(mode) ? mode.explanation : "Only for videos and scenes")
                    }
                }
            }
            section("Topic", hint: "Choose 1 to \(WallpaperDetails.maxChoices)") {
                TopicPicker(selection: $details.topics, limit: WallpaperDetails.maxChoices)
            }
            section("Colors", hint: "Up to \(WallpaperDetails.maxChoices)") {
                ColorSwatches(selection: $details.colors, limit: WallpaperDetails.maxChoices)
            }
            Text("People use these filters in “Discover” to find your wallpaper.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func section<Content: View>(_ title: String, hint: String? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title).font(.callout.weight(.semibold))
                if let hint { Text(hint).font(.caption).foregroundStyle(.secondary) }
            }
            content()
        }
    }
}

/// Changes the details of a wallpaper that is already shared.
struct EditSharedSheet: View {
    let wallpaper: RemoteWallpaper
    @ObservedObject var community: CommunityModel
    @Environment(\.dismiss) private var dismiss
    @State private var details: WallpaperDetails
    @State private var busy = false

    init(wallpaper: RemoteWallpaper, community: CommunityModel) {
        self.wallpaper = wallpaper
        self.community = community
        _details = State(initialValue: WallpaperDetails(wallpaper))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Edit Details").font(.system(size: 22, weight: .bold, design: .rounded))
            DetailsForm(details: $details, kind: WallpaperKind(rawValue: wallpaper.kind) ?? .image) {
                Color.primary.opacity(0.08)
                    .overlay {
                        AsyncImage(url: community.thumbnailURL(wallpaper)) { image in
                            image.resizable().scaledToFill()
                        } placeholder: { ProgressView().controlSize(.small) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            if let error = community.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).glassButton()
                Button("Save") {
                    busy = true
                    Task {
                        if await community.update(wallpaper, details: details) { dismiss() }
                        busy = false
                    }
                }
                .keyboardShortcut(.defaultAction)
                .glassButton(prominent: true)
                .disabled(busy || !details.isValid)
            }
        }
        .padding(24)
        .frame(width: 600)
        .onAppear { community.errorMessage = nil }
        .task {
            // Wallpapers shared before colors existed get a suggestion.
            guard details.colors.isEmpty, let url = community.thumbnailURL(wallpaper),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = NSBitmapImageRep(data: data)?.cgImage, details.colors.isEmpty else { return }
            details.colors = WallpaperColor.dominant(in: image)
        }
    }
}
