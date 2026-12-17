import AppKit
import SwiftUI

// MARK: - Entdecken

struct DiscoverPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var community: CommunityModel

    private let columns = [GridItem(.adaptive(minimum: 200, maximum: 260), spacing: 18)]

    var body: some View {
        if !community.isConfigured {
            unavailable
        } else {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle(title: "Discover", subtitle: "Wallpapers from the community.") {
                    Button {
                        community.showUploadPicker = true
                    } label: { Label("Share", systemImage: "square.and.arrow.up") }
                    .glassButton(prominent: true)
                    .controlSize(.large)
                    .help("Upload a wallpaper from your library")
                }
                toolbar
                categoryFilter
                if let error = community.errorMessage { ErrorBanner(text: error) { community.errorMessage = nil } }
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding([.horizontal, .top], Design.pagePadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .task(id: "\(community.sort.rawValue)-\(community.category?.rawValue ?? "alle")") { await community.reload() }
        }
    }

    private var unavailable: some View {
        VStack(spacing: 14) {
            Image(systemName: "network.slash")
                .font(.system(size: 36, weight: .light)).foregroundStyle(.secondary)
                .frame(width: 88, height: 88).glass(in: Circle())
            Text("Community Unavailable").font(.title2.weight(.semibold))
            Text("This version of Denoback was built without a community server.").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Kategorien: Alle · Standbild · Animiert · Interaktiv.
    private var categoryFilter: some View {
        HStack(spacing: 8) {
            filterChip(title: "All", symbol: "square.grid.2x2", selected: community.category == nil) {
                community.category = nil
            }
            ForEach(DisplayMode.allCases) { mode in
                filterChip(title: mode.title, symbol: mode.symbol, selected: community.category == mode) {
                    community.category = community.category == mode ? nil : mode
                }
            }
        }
    }

    private func filterChip(title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.spring(response: 0.3)) { action() }
        } label: {
            Label(title, systemImage: symbol)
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
    }

    /// Schwebende Glasleiste: Suche, Sortierung, Neu laden.
    private var toolbar: some View {
        GlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search titles or tags", text: $community.query)
                        .textFieldStyle(.plain)
                        .onSubmit { Task { await community.reload() } }
                        // Sucht beim Tippen nach einer kurzen Pause von selbst.
                        .task(id: community.query) {
                            try? await Task.sleep(for: .milliseconds(450))
                            guard !Task.isCancelled else { return }
                            await community.reload()
                        }
                    if !community.query.isEmpty {
                        Button {
                            community.query = ""
                            Task { await community.reload() }
                        } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                        .help("Clear Search")
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 38)
                .glass(in: Capsule())

                HStack(spacing: 2) {
                    ForEach(CommunitySort.allCases) { sort in
                        let selected = community.sort == sort
                        Button {
                            withAnimation(.spring(response: 0.3)) { community.sort = sort }
                        } label: {
                            Text(sort.title)
                                .font(.callout.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .padding(.horizontal, 14)
                                .frame(height: 30)
                                .background {
                                    if selected { Capsule().fill(Color.accentColor.gradient) }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(4)
                .glass(in: Capsule())

                Button {
                    Task { await community.reload() }
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .contentShape(Circle())
                }
                .buttonStyle(PressStyle())
                .glass(in: Circle(), interactive: true)
                .help("Reload")
            }
        }
    }

    @ViewBuilder private var content: some View {
        if community.sort == .favorites && !community.isLoggedIn {
            ContentUnavailableView {
                Label("Not Signed In", systemImage: "heart")
            } description: {
                Text("Sign in to collect favorites.")
            } actions: {
                Button("Sign In") { model.page = .account }
            }
        } else if community.items.isEmpty && community.errorMessage != nil {
            ContentUnavailableView {
                Label("No Connection", systemImage: "wifi.exclamationmark")
            } description: {
                Text("The community server can't be reached right now. Please try again later.")
            } actions: {
                Button("Try Again") { Task { await community.reload() } }
            }
        } else if community.items.isEmpty && community.isLoading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if community.items.isEmpty {
            ContentUnavailableView(
                community.query.isEmpty ? "Nothing Here Yet" : "No Results",
                systemImage: community.sort == .favorites ? "heart" : "photo.on.rectangle",
                description: Text(community.query.isEmpty
                                  ? "Be the first to share a wallpaper: click “Share” above."
                                  : "Try a different search term."))
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 22) {
                    ForEach(community.items) { w in
                        RemoteTile(wallpaper: w, model: model, community: community)
                    }
                }
                .padding(.top, 6)
                .padding(.bottom, Design.pagePadding)
                if community.canLoadMore {
                    Button("Load More") { Task { await community.loadMore() } }
                        .padding(.bottom, 24)
                }
            }
        }
    }
}

struct RemoteTile: View {
    let wallpaper: RemoteWallpaper
    @ObservedObject var model: AppModel
    @ObservedObject var community: CommunityModel
    @State private var hovering = false

    var body: some View {
        let downloaded = community.isDownloaded(wallpaper)
        let busy = community.downloading.contains(wallpaper.id)
        VStack(alignment: .leading, spacing: 8) {
            Color.primary.opacity(0.08)
                .aspectRatio(16 / 10, contentMode: .fit)
                .overlay {
                    AsyncImage(url: community.thumbnailURL(wallpaper)) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else if phase.error != nil {
                            Image(systemName: "photo").foregroundStyle(.tertiary)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Design.tileRadius, style: .continuous))
                .overlay(alignment: .topLeading) {
                    GlassBadge(text: wallpaper.mode.title, symbol: wallpaper.mode.symbol).padding(8)
                }
                .overlay(alignment: .topTrailing) {
                    Button {
                        Task { await community.toggleFavorite(wallpaper) }
                    } label: {
                        Image(systemName: community.isFavorite(wallpaper) ? "heart.fill" : "heart")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(community.isFavorite(wallpaper) ? .pink : .white)
                            .frame(width: 32, height: 32)
                            .glass(in: Circle(), tint: .black.opacity(0.2), interactive: true)
                            .environment(\.colorScheme, .dark)
                    }
                    .buttonStyle(PressStyle())
                    .disabled(!community.isLoggedIn)
                    .help(community.isLoggedIn ? "Favorite" : "Sign in to save favorites")
                    .padding(8)
                    .opacity(hovering || community.isFavorite(wallpaper) ? 1 : 0)
                }
                .overlay(alignment: .bottomTrailing) {
                    if hovering || busy {
                        Button {
                            Task { await community.download(wallpaper, apply: .some(model.targetScreenID)) }
                        } label: {
                            Group {
                                if busy { ProgressView().controlSize(.small) } else {
                                    Label(downloaded ? "Use" : "Download & Use",
                                          systemImage: downloaded ? "checkmark" : "arrow.down")
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .foregroundStyle(.white)
                            .glass(in: Capsule(), tint: .accentColor, interactive: true)
                        }
                        .buttonStyle(PressStyle())
                        .disabled(busy)
                        .padding(8)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: Design.tileRadius, style: .continuous)
                        .strokeBorder(.white.opacity(hovering ? 0.35 : 0.1))
                }
                .shadow(color: .black.opacity(hovering ? 0.3 : 0.15), radius: hovering ? 14 : 8, y: hovering ? 8 : 4)
                .scaleEffect(hovering ? 1.025 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.75), value: hovering)

            VStack(alignment: .leading, spacing: 2) {
                Text(wallpaper.title).font(.callout.weight(.semibold)).lineLimit(1)
                HStack(spacing: 4) {
                    Text("by \(wallpaper.authorName)")
                    Text("·")
                    Image(systemName: "arrow.down.circle")
                    Text("\(wallpaper.downloads ?? 0)")
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 4)
        }
        .onHover { hovering = $0 }
        .help(wallpaper.description ?? wallpaper.title)
        .contextMenu {
            Button("Download") { Task { await community.download(wallpaper) } }
                .disabled(downloaded)
            Button("Use as Wallpaper") {
                Task { await community.download(wallpaper, apply: .some(model.targetScreenID)) }
            }
            Divider()
            Button(community.isFavorite(wallpaper) ? "Remove from Favorites" : "Add to Favorites") {
                Task { await community.toggleFavorite(wallpaper) }
            }
            .disabled(!community.isLoggedIn)
        }
    }
}

struct ErrorBanner: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(text).font(.callout).textSelection(.enabled)
            Spacer()
            Button(action: dismiss) { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .padding(12)
        .glass(in: RoundedRectangle(cornerRadius: 14, style: .continuous), tint: .orange.opacity(0.3))
    }
}

// MARK: - Konto

struct AccountPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var community: CommunityModel
    @State private var registering = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var toDelete: RemoteWallpaper?

    var body: some View {
        Group {
            if !community.isConfigured {
                PageScaffold(title: "Account", subtitle: "Share and collect favorites.") {
                    Card { Text("This version of Denoback was built without a community server.").foregroundStyle(.secondary) }
                }
            } else if let user = community.user {
                signedIn(user)
            } else {
                signInForm
            }
        }
        .alert("Delete “\(toDelete?.title ?? "")”?", isPresented: Binding(
            get: { toDelete != nil }, set: { if !$0 { toDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let w = toDelete { Task { await community.delete(w) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The wallpaper will be removed from the server. Others won’t be able to download it anymore.")
        }
    }

    @ViewBuilder private var errorText: some View {
        if let error = community.errorMessage {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.orange)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Anmelden/Registrieren als zentrierte Glaskarte.
    private var signInForm: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.white, Color.accentColor.gradient)
                    .frame(width: 84, height: 84)
                    .glass(in: Circle())
                VStack(spacing: 4) {
                    Text(registering ? "Create Account" : "Sign In to Denoback")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                    Text("Share your own wallpapers and collect favorites.")
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 12) {
                    Picker("", selection: $registering.animation(.spring(response: 0.3))) {
                        Text("Sign In").tag(false)
                        Text("Register").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .padding(.bottom, 4)

                    if registering {
                        SoftField(symbol: "person") { TextField("Name (how others see you)", text: $name) }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    SoftField(symbol: "envelope") {
                        TextField("Email", text: $email).textContentType(.username)
                    }
                    SoftField(symbol: "key") {
                        SecureField(registering ? "Password (at least 8 characters)" : "Password", text: $password)
                            .textContentType(registering ? .newPassword : .password)
                            .onSubmit(submit)
                    }

                    errorText

                    Button(action: submit) {
                        Group {
                            if busy { ProgressView().controlSize(.small) } else {
                                Text(registering ? "Create Account" : "Sign In").font(.body.weight(.semibold))
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .glassButton(prominent: true)
                    .controlSize(.extraLarge)
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy || email.isEmpty || password.isEmpty || (registering && name.isEmpty))
                    .padding(.top, 4)
                }
                .padding(22)
                .glassCard()
            }
            .frame(maxWidth: 400)
            .padding(Design.pagePadding)
            .padding(.top, 24)
            .frame(maxWidth: .infinity)
        }
    }

    private func submit() {
        busy = true
        Task {
            if registering {
                await community.register(name: name, email: email, password: password)
            } else {
                await community.login(email: email, password: password)
            }
            busy = false
            if community.isLoggedIn { password = "" }
        }
    }

    private func signedIn(_ user: RemoteUser) -> some View {
        PageScaffold(title: "Account", subtitle: "Your profile and shared wallpapers.") {
            Card(padding: 16) {
                HStack(spacing: 14) {
                    Text(String(user.displayName.prefix(1)).uppercased())
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(Color.accentColor.gradient, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.displayName).font(.title3.weight(.semibold))
                        Text(user.email ?? "–").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Sign Out") { community.logout() }.glassButton().controlSize(.large)
                }
                errorText.padding(.top, community.errorMessage == nil ? 0 : 10)
            }

            HStack(alignment: .firstTextBaseline) {
                Text("MY WALLPAPERS")
                    .font(.caption.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
                Spacer()
                Button {
                    community.showUploadPicker = true
                } label: { Label("Upload…", systemImage: "square.and.arrow.up") }
                .glassButton()
            }
            .padding(.horizontal, 6)
            .padding(.top, 4)

            if community.mine.isEmpty {
                Card {
                    HStack(spacing: 12) {
                        IconBadge(symbol: "square.and.arrow.up", color: .teal)
                        Text("Nothing shared yet. Upload a wallpaper from your library.")
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 18)], spacing: 18) {
                    ForEach(community.mine) { w in mineTile(w) }
                }
            }
        }
        .task { await community.loadMine() }
    }

    private func mineTile(_ w: RemoteWallpaper) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.primary.opacity(0.08)
                .aspectRatio(16 / 10, contentMode: .fit)
                .overlay {
                    AsyncImage(url: community.thumbnailURL(w)) { image in
                        image.resizable().scaledToFill()
                    } placeholder: { ProgressView().controlSize(.small) }
                }
                .clipShape(RoundedRectangle(cornerRadius: Design.tileRadius, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Button { toDelete = w } label: {
                        Image(systemName: "trash").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .glass(in: Circle(), tint: .red.opacity(0.5), interactive: true)
                            .environment(\.colorScheme, .dark)
                    }
                    .buttonStyle(PressStyle())
                    .help("Delete from Server")
                    .padding(8)
                }
                .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(w.title).font(.callout.weight(.semibold)).lineLimit(1)
                Label("\(w.downloads ?? 0) Downloads", systemImage: "arrow.down.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
        }
    }
}

// MARK: - Hochladen

struct UploadSheet: View {
    let item: WallpaperItem
    @ObservedObject var model: AppModel
    @ObservedObject var community: CommunityModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var tags = ""
    @State private var description = ""
    @State private var hasRights = false
    @State private var category: DisplayMode = .still

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Share Wallpaper").font(.system(size: 22, weight: .bold, design: .rounded))

            if !community.isConfigured || !community.isLoggedIn {
                Text(community.isConfigured
                     ? "You need to be signed in to upload."
                     : "No server is configured.")
                    .foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }
                    Button("Go to Account") { dismiss(); model.page = .account }.keyboardShortcut(.defaultAction)
                }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    ThumbnailView(item: item, cornerRadius: 14).frame(width: 200, height: 125)
                    VStack(spacing: 10) {
                        SoftField(symbol: "textformat") { TextField("Title", text: $title) }
                        SoftField(symbol: "number") { TextField("Tags, e.g. nature, sea, calm", text: $tags) }
                        SoftField(symbol: "text.alignleft") {
                            TextField("Description (optional)", text: $description)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Category").font(.callout.weight(.semibold))
                    HStack(spacing: 8) {
                        let allowed = DisplayMode.allowed(for: item.kind)
                        ForEach(DisplayMode.allCases) { mode in
                            OptionTile(symbol: mode.symbol, title: mode.title,
                                       subtitle: allowed.contains(mode) ? mode.shortExplanation : "Only for videos and scenes",
                                       selected: category == mode, enabled: allowed.contains(mode)) { category = mode }
                        }
                    }
                    Text("Others can filter by this in “Discover”.").font(.caption).foregroundStyle(.secondary)
                }

                Toggle(isOn: $hasRights) {
                    Text("I own the rights to this content (\(item.kind.title), including all images in it) and allow others to use it as a wallpaper.")
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let error = community.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }

                HStack {
                    if let progress = community.uploadProgress {
                        ProgressView(value: progress).frame(maxWidth: 200)
                        Text("\(Int(progress * 100)) %").font(.caption).monospacedDigit()
                    }
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .glassButton()
                        .disabled(community.uploadProgress != nil)
                    Button("Upload") {
                        Task {
                            let ok = await community.upload(item, title: title, tags: tags, description: description,
                                                            category: category)
                            if ok { dismiss() }
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .glassButton(prominent: true)
                    .disabled(!hasRights || title.trimmingCharacters(in: .whitespaces).count < 2
                              || community.uploadProgress != nil)
                }
            }
        }
        .padding(24)
        .frame(width: 560)
        .onAppear {
            title = item.name
            category = item.kind == .scene
                ? (ScenePackage.load(item.url)?.suggestedMode ?? .animated)
                : .defaultMode(for: item.kind)
            community.errorMessage = nil
        }
    }
}

// MARK: - Auswahl zum Hochladen

/// Zeigt die lokale Bibliothek; ein Klick wählt den Eintrag zum Hochladen.
struct UploadPicker: View {
    @ObservedObject var model: AppModel
    @ObservedObject var community: CommunityModel
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 180), spacing: 14)]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("What would you like to share?").font(.system(size: 22, weight: .bold, design: .rounded))
            let items = model.settings.library.filter(\.exists)
            if items.isEmpty {
                Text("Your library is empty. Add videos or images under “Library” first.")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(items) { item in
                            Button {
                                community.pickForUpload(item)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ThumbnailView(item: item, cornerRadius: 12).aspectRatio(16 / 10, contentMode: .fit)
                                    Text(item.name).font(.callout.weight(.medium)).lineLimit(1)
                                }
                            }
                            .buttonStyle(PressStyle())
                            .accessibilityLabel(item.name)
                        }
                    }
                    .padding(2)
                }
                .frame(minHeight: 160, maxHeight: 360)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).glassButton()
            }
        }
        .padding(24)
        .frame(width: 560)
    }
}
