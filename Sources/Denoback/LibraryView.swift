import AppKit
import SwiftUI

struct LibraryView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var community: CommunityModel
    @State private var dropTargeted = false

    private let columns = [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 20)]

    var body: some View {
        Group {
            if model.settings.library.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    PageTitle(title: "Library", subtitle: "Your videos, images and scenes.") { addButton }
                        .padding(Design.pagePadding)
                    emptyState
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        PageTitle(title: "Library",
                                  subtitle: "Click to set the wallpaper for \(model.targetName).") { addButton }
                        LazyVGrid(columns: columns, spacing: 22) {
                            ForEach(model.settings.library, id: \.self) { item in
                                LibraryTile(item: item, model: model)
                            }
                        }
                    }
                    .padding(Design.pagePadding)
                }
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: Design.cardRadius, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 7]))
                    .background(Color.accentColor.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: Design.cardRadius, style: .continuous))
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            !model.add(urls).isEmpty
        } isTargeted: { dropTargeted = $0 }
    }

    private var addButton: some View {
        HStack(spacing: 8) {
            Button {
                model.openEditor(nil)
            } label: {
                Label("Create", systemImage: "wand.and.stars")
            }
            .keyboardShortcut("n")
            .glassButton()
            .help("Build your own wallpaper in the editor")
            Button {
                model.chooseFilesForLibrary()
            } label: {
                Label("Add", systemImage: "plus")
            }
            .keyboardShortcut("o")
            .glassButton(prominent: true)
        }
        .controlSize(.large)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.stack")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
                .frame(width: 92, height: 92)
                .glass(in: Circle())
            Text("No Wallpapers Yet").font(.title2.weight(.semibold))
            Text("Drag videos, images or whole folders here, click “Add”,\nor build your own with “Create”.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LibraryTile: View {
    let item: WallpaperItem
    @ObservedObject var model: AppModel
    @State private var hovering = false

    var body: some View {
        let active = model.isActive(item)
        VStack(alignment: .leading, spacing: 10) {
            ThumbnailView(item: item)
                .aspectRatio(16 / 10, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    if item.kind != .image { GlassBadge(text: nil, symbol: item.kind.symbol).padding(8) }
                }
                .overlay(alignment: .topTrailing) {
                    if active { GlassBadge(text: "Active", symbol: "checkmark").padding(8) }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: Design.tileRadius, style: .continuous)
                        .strokeBorder(active ? Color.accentColor : .white.opacity(hovering ? 0.35 : 0.1),
                                      lineWidth: active ? 3 : 1)
                }
                .shadow(color: .black.opacity(hovering ? 0.3 : 0.15), radius: hovering ? 14 : 8, y: hovering ? 8 : 4)
                .scaleEffect(hovering ? 1.025 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.75), value: hovering)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.callout.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.caption).foregroundStyle(active ? Color.accentColor : .secondary).lineLimit(1)
            }
            .padding(.horizontal, 4)
        }
        .opacity(item.exists ? 1 : 0.5)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if item.exists { model.applyToTarget(item) } }
        .help(item.exists ? "Click to use as wallpaper" : item.path)
        .contextMenu { menu }
    }

    private var detail: String {
        let names = model.screenNames(for: item)
        if !names.isEmpty { return "Active on " + names.joined(separator: ", ") }
        return item.kind.title
    }

    @ViewBuilder private var menu: some View {
        Button("Use on All Displays") { model.apply(item, screenID: nil) }
            .disabled(!item.exists)
        if model.multipleScreens {
            Menu("Only on Display") {
                ForEach(model.screens) { screen in
                    Button(screen.name) { model.apply(item, screenID: screen.id) }
                }
            }
            .disabled(!item.exists)
        }
        if item.kind == .scene {
            Button("Edit in Editor…") { model.openEditor(item) }
                .disabled(!item.exists)
        }
        if item.kind == .image {
            Button("Use as Lock Screen") { model.manager.setLockScreenImage(item) }
                .disabled(!item.exists)
        }
        Button("Upload…") { model.community.uploadCandidate = item }
            .disabled(!item.exists)
        Divider()
        Button("Show in Finder") { model.reveal(item) }
            .disabled(!item.exists)
        Button("Remove from Library", role: .destructive) { model.remove(item) }
    }
}
