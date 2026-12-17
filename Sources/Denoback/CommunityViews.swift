import AppKit
import SwiftUI

// MARK: - Entdecken

struct DiscoverPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var community: CommunityModel

    @State private var showsFilters = false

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
            .task(id: ReloadKey(sort: community.sort, filter: community.filter)) { await community.reload() }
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

    private struct ReloadKey: Equatable {
        let sort: CommunitySort
        let filter: DiscoverFilter
    }

    /// Categories as a row of chips, with the other filters behind a button.
    private var categoryFilter: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                FilterChip(title: "All", symbol: "square.grid.2x2", selected: community.filter.category == nil) {
                    community.filter.category = nil
                }
                ForEach(DisplayMode.allCases) { mode in
                    FilterChip(title: mode.title, symbol: mode.symbol, selected: community.filter.category == mode) {
                        community.filter.category = community.filter.category == mode ? nil : mode
                    }
                }
                Spacer()
                if community.filter.count > 0 {
                    Button("Clear Filters") { withAnimation { community.filter.clearExtras() } }
                        .buttonStyle(.link).font(.callout)
                }
                FilterChip(title: community.filter.count > 0 ? "Filters (\(community.filter.count))" : "Filters",
                           symbol: "line.3.horizontal.decrease", selected: showsFilters || community.filter.count > 0) {
                    showsFilters.toggle()
                }
            }
            if showsFilters { FilterPanel(filter: $community.filter).transition(.opacity) }
        }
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

    private var isUnfiltered: Bool { community.query.isEmpty && community.filter == DiscoverFilter() }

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
                isUnfiltered ? "Nothing Here Yet" : "No Results",
                systemImage: community.sort == .favorites ? "heart" : "photo.on.rectangle",
                description: Text(isUnfiltered
                                  ? "Be the first to share a wallpaper: click “Share” above."
                                  : "Try a different search term or fewer filters."))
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
    @State private var reporting = false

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
                .overlay(alignment: .bottomLeading) {
                    if hovering && !isMine {
                        Button { report() } label: {
                            Image(systemName: "flag.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .glass(in: Circle(), tint: .black.opacity(0.2), interactive: true)
                                .environment(\.colorScheme, .dark)
                        }
                        .buttonStyle(PressStyle())
                        .help("Report")
                        .accessibilityLabel("Report")
                        .padding(8)
                    }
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
                    AvatarView(user: wallpaper.expand?.author, url: community.avatarURL(wallpaper.expand?.author), size: 16)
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
        .sheet(isPresented: $reporting) { ReportSheet(wallpaper: wallpaper, community: community) }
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
            if !isMine {
                Divider()
                Button("Report…") { report() }
            }
        }
    }

    private var isMine: Bool { community.user?.id == wallpaper.author }

    /// Reports need an account. Everyone else finds the contact address in the legal notice.
    private func report() {
        if community.isLoggedIn { reporting = true } else { NSWorkspace.shared.open(Legal.notice) }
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
    @State private var toEdit: RemoteWallpaper?
    @State private var acceptsTerms = false
    @State private var confirmsAccountDeletion = false
    @State private var changingAvatar = false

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
        .sheet(item: $toEdit) { EditSharedSheet(wallpaper: $0, community: community) }
        .alert("Delete your account?", isPresented: $confirmsAccountDeletion) {
            Button("Delete Account", role: .destructive) { Task { await community.deleteAccount() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your account, the wallpapers you shared and your favorites will be deleted from the server. This can’t be undone. Files on this Mac stay.")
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

                    if registering {
                        Toggle(isOn: $acceptsTerms) {
                            Text("I’m at least 16 and accept the [Terms of Use](\(Legal.terms.absoluteString)). I’ve read the [Privacy Policy](\(Legal.privacy.absoluteString)).")
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .toggleStyle(.checkbox)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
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
                    .disabled(busy || email.isEmpty || password.isEmpty || (registering && (name.isEmpty || !acceptsTerms)))
                    .padding(.top, 4)
                }
                .padding(22)
                .glassCard()
                LegalLinks()
            }
            .frame(maxWidth: 400)
            .padding(Design.pagePadding)
            .padding(.top, 24)
            .frame(maxWidth: .infinity)
        }
    }

    private func submit() {
        guard !busy, !registering || acceptsTerms else { return }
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
                    Button { chooseAvatar() } label: {
                        AvatarView(user: user, url: community.avatarURL(user), size: 64)
                            .overlay {
                                if changingAvatar {
                                    Circle().fill(.black.opacity(0.45))
                                    ProgressView().controlSize(.small)
                                }
                            }
                    }
                    .buttonStyle(PressStyle())
                    .disabled(changingAvatar)
                    .help("Change Picture")
                    .accessibilityLabel("Change Picture")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.displayName).font(.title3.weight(.semibold))
                        Text(user.email ?? "–").font(.callout).foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Button(hasAvatar(user) ? "Change Picture…" : "Add Picture…") { chooseAvatar() }
                            if hasAvatar(user) {
                                Button("Remove") { changeAvatar { await community.removeAvatar() } }
                            }
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                        .disabled(changingAvatar)
                        .padding(.top, 2)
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

            HStack {
                LegalLinks()
                Spacer()
                Button("Delete Account…", role: .destructive) { confirmsAccountDeletion = true }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            .padding(.horizontal, 6)
            .padding(.top, 8)
        }
        .task { await community.loadMine() }
    }

    private func hasAvatar(_ user: RemoteUser) -> Bool { !(user.avatar ?? "").isEmpty }

    private func chooseAvatar() {
        guard let file = AvatarImage.choose() else { return }
        changeAvatar { await community.setAvatar(from: file) }
    }

    private func changeAvatar(_ action: @escaping () async -> Void) {
        changingAvatar = true
        Task { await action(); changingAvatar = false }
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
                .overlay(alignment: .topLeading) {
                    Button { toEdit = w } label: {
                        Image(systemName: "pencil").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .glass(in: Circle(), tint: .black.opacity(0.2), interactive: true)
                            .environment(\.colorScheme, .dark)
                    }
                    .buttonStyle(PressStyle())
                    .help("Edit Details")
                    .accessibilityLabel("Edit Details")
                    .padding(8)
                }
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
    @State private var details = WallpaperDetails()
    @State private var hasRights = false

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
                DetailsForm(details: $details, kind: item.kind) { ThumbnailView(item: item, cornerRadius: 14) }

                Toggle(isOn: $hasRights) {
                    Text("I own the rights to this content (\(item.kind.title), including all images in it) and allow others to use it as a wallpaper. I accept the [Terms of Use](\(Legal.terms.absoluteString)).")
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
                            let ok = await community.upload(item, details: details)
                            if ok { dismiss() }
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .glassButton(prominent: true)
                    .disabled(!hasRights || !details.isValid
                              || community.uploadProgress != nil)
                }
            }
        }
        .padding(24)
        .frame(width: 600)
        .onAppear {
            details.title = item.name
            details.category = item.kind == .scene
                ? (ScenePackage.load(item.url)?.suggestedMode ?? .animated)
                : .defaultMode(for: item.kind)
            community.errorMessage = nil
        }
        .task {
            let colors = await CommunityModel.suggestedColors(for: item)
            if details.colors.isEmpty { details.colors = colors }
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
