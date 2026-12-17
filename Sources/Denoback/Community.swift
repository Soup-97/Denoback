import AppKit
import QuickLookThumbnailing

enum CommunitySort: String, CaseIterable, Identifiable {
    case newest, popular, favorites

    var id: String { rawValue }
    var title: String {
        switch self {
        case .newest: return "New"
        case .popular: return "Popular"
        case .favorites: return "Favorites"
        }
    }
}

/// Zustand der Community-Funktionen: Konto, Galerie, Favoriten, Downloads, Uploads.
final class CommunityModel: ObservableObject {
    let manager: WallpaperManager

    @Published private(set) var client: PocketBase?
    @Published private(set) var user: RemoteUser?
    @Published private(set) var items: [RemoteWallpaper] = []
    @Published private(set) var mine: [RemoteWallpaper] = []
    @Published private(set) var favoriteIDs: [String: String] = [:]   // Wallpaper-ID → Favoriten-ID
    @Published private(set) var downloading: Set<String> = []
    @Published private(set) var isLoading = false
    @Published private(set) var canLoadMore = false
    @Published private(set) var uploadProgress: Double?
    @Published var errorMessage: String?
    @Published var query = ""
    @Published var sort: CommunitySort = .newest
    @Published var filter = DiscoverFilter()
    /// Lokaler Hintergrund, für den gerade das Hochladen-Fenster offen ist.
    @Published var uploadCandidate: WallpaperItem?
    /// Auswahl, welcher Bibliothekseintrag hochgeladen werden soll.
    @Published var showUploadPicker = false

    /// Öffnet nach der Auswahl das Hochladen-Fenster (kurz warten, bis das erste Blatt zu ist).
    func pickForUpload(_ item: WallpaperItem) {
        showUploadPicker = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.uploadCandidate = item }
    }

    private var page = 1
    private var serverURL = ""

    init(manager: WallpaperManager) {
        self.manager = manager
        connect()
    }

    var isConfigured: Bool { client != nil }
    var isLoggedIn: Bool { user != nil }
    private var tokenAccount: String { "token:\(serverURL)" }

    /// Baut die Verbindung zum fest eingebauten Server auf und meldet ggf. automatisch an.
    private func connect() {
        serverURL = AppSettings.serverURL
        client = PocketBase(urlString: serverURL)
        user = nil
        items = []
        mine = []
        favoriteIDs = [:]
        guard let client else { return }
        let account = tokenAccount
        Task { @MainActor in
            // After an update macOS may ask for permission to read the keychain. Wait for the answer
            // in the background, so the wallpaper and the rest of the app keep working.
            let saved = await withCheckedContinuation { done in
                DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: Keychain.get(account)) }
            }
            guard let saved, self.user == nil else { return }
            client.token = saved
            await self.restoreSession(client)
        }
    }

    /// Signs in with the saved token. Without a connection it keeps the token and tries again later.
    @MainActor
    private func restoreSession(_ client: PocketBase) async {
        var pause = 5.0
        while user == nil {
            do {
                let auth = try await client.refresh()
                if user == nil { signedIn(auth) }
                return
            } catch {
                guard user == nil else { return }
                if let status = (error as? PocketBaseError)?.status, [401, 403, 404].contains(status) {
                    Keychain.set(nil, for: tokenAccount)
                    client.token = nil
                    return
                }
                try? await Task.sleep(for: .seconds(pause))
                pause = min(pause * 2, 300)
            }
        }
    }

    // MARK: - Konto

    @MainActor
    func login(email: String, password: String) async {
        guard let client else { return }
        await run {
            self.signedIn(try await client.login(email: email, password: password))
        }
    }

    @MainActor
    func register(name: String, email: String, password: String) async {
        guard let client else { return }
        await run {
            try await client.register(name: name, email: email, password: password)
            self.signedIn(try await client.login(email: email, password: password))
        }
    }

    func avatarURL(_ user: RemoteUser?) -> URL? { user.flatMap { client?.avatarURL($0) } }

    @MainActor
    func setAvatar(from file: URL) async {
        guard let client, let user else { return }
        await run {
            guard let jpeg = await Task.detached(operation: { AvatarImage.jpeg(from: file) }).value else {
                throw PocketBaseError(message: "This picture can't be opened.")
            }
            self.user = try await client.setAvatar(userID: user.id, jpeg: jpeg)
        }
    }

    @MainActor
    func removeAvatar() async {
        guard let client, let user else { return }
        await run { self.user = try await client.removeAvatar(userID: user.id) }
    }

    @MainActor
    func deleteAccount() async {
        guard let client, let user else { return }
        let deleted = await run { try await client.deleteAccount(userID: user.id) }
        guard deleted else { return }
        logout()
        await reload()
    }

    @MainActor
    func report(_ w: RemoteWallpaper, reason: ReportReason, details: String) async -> Bool {
        guard let client, let user else { return false }
        return await run {
            do {
                try await client.report(userID: user.id, wallpaperID: w.id, reason: reason.rawValue,
                                        details: details.trimmingCharacters(in: .whitespacesAndNewlines))
            } catch let error as PocketBaseError where error.message.localizedCaseInsensitiveContains("unique") {
                throw PocketBaseError(message: "You have already reported this wallpaper.")
            }
        }
    }

    func logout() {
        Keychain.set(nil, for: tokenAccount)
        client?.token = nil
        user = nil
        mine = []
        favoriteIDs = [:]
        if sort == .favorites { items = [] }
    }

    @MainActor
    private func signedIn(_ auth: AuthResponse) {
        client?.token = auth.token
        Keychain.set(auth.token, for: tokenAccount)
        user = auth.record
        Task { await loadFavorites(); await loadMine() }
    }

    // MARK: - Galerie

    @MainActor
    func reload() async {
        page = 1
        await load(reset: true)
    }

    @MainActor
    func loadMore() async {
        guard canLoadMore, !isLoading else { return }
        page += 1
        await load(reset: false)
    }

    @MainActor
    private func load(reset: Bool) async {
        guard let client else { return }
        isLoading = true
        defer { isLoading = false }
        await run {
            if self.sort == .favorites {
                guard self.isLoggedIn else { self.items = []; self.canLoadMore = false; return }
                let favorites = try await client.favorites()
                self.favoriteIDs = Dictionary(favorites.map { ($0.wallpaper, $0.id) }, uniquingKeysWith: { a, _ in a })
                self.items = favorites.compactMap(\.expand?.wallpaper)
                    .filter { self.matchesQuery($0) && self.filter.matches($0) }
                self.canLoadMore = false
                return
            }
            let list = try await client.wallpapers(
                filter: Self.serverFilter(query: self.query, filter: self.filter),
                sort: self.sort == .popular ? "-downloads,-created" : "-created",
                page: self.page)
            self.items = reset ? list.items : self.items + list.items
            self.canLoadMore = list.page < list.totalPages
        }
    }

    static func serverFilter(query: String, filter: DiscoverFilter) -> String? {
        let parts = [searchFilter(query)].compactMap { $0 } + filter.rules
        return parts.isEmpty ? nil : parts.map { "(\($0))" }.joined(separator: " && ")
    }

    /// Sucht in Titel und Tags. Anführungszeichen werden entfernt, damit der Filter gültig bleibt.
    static func searchFilter(_ query: String) -> String? {
        let words = query
            .replacingOccurrences(of: "\"", with: " ")
            .replacingOccurrences(of: "'", with: " ")
            .replacingOccurrences(of: "\\", with: " ")
            .split(separator: " ").prefix(5)
        guard !words.isEmpty else { return nil }
        return words.map { "(title ~ \"\($0)\" || tags ~ \"\($0)\")" }.joined(separator: " && ")
    }

    private func matchesQuery(_ w: RemoteWallpaper) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return true }
        return w.title.lowercased().contains(q) || (w.tags ?? "").lowercased().contains(q)
    }

    func thumbnailURL(_ w: RemoteWallpaper, large: Bool = false) -> URL? {
        client?.fileURL(w, w.thumbnail, thumb: large ? "960x600" : "480x300")
    }

    // MARK: - Favoriten

    func isFavorite(_ w: RemoteWallpaper) -> Bool { favoriteIDs[w.id] != nil }

    @MainActor
    func loadFavorites() async {
        guard let client, isLoggedIn else { return }
        if let favorites = try? await client.favorites() {
            favoriteIDs = Dictionary(favorites.map { ($0.wallpaper, $0.id) }, uniquingKeysWith: { a, _ in a })
        }
    }

    @MainActor
    func toggleFavorite(_ w: RemoteWallpaper) async {
        guard let client, let user else { return }
        await run {
            if let favID = self.favoriteIDs[w.id] {
                self.favoriteIDs[w.id] = nil
                try await client.removeFavorite(id: favID)
                if self.sort == .favorites { self.items.removeAll { $0.id == w.id } }
            } else {
                self.favoriteIDs[w.id] = try await client.addFavorite(userID: user.id, wallpaperID: w.id)
            }
        }
    }

    // MARK: - Herunterladen

    private static var downloadsFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Denoback/Community", isDirectory: true)
    }

    private func localURL(_ w: RemoteWallpaper) -> URL {
        if w.isScene {
            return Self.downloadsFolder.appendingPathComponent(
                "\(w.id)/\(ScenePackage.sanitized(w.title)).\(ScenePackage.fileExtension)", isDirectory: true)
        }
        return Self.downloadsFolder.appendingPathComponent("\(w.id)-\(w.file)")
    }

    func isDownloaded(_ w: RemoteWallpaper) -> Bool {
        FileManager.default.fileExists(atPath: localURL(w).path)
    }

    /// Lädt herunter (falls nötig), legt in die Bibliothek und setzt auf Wunsch als Hintergrund.
    @MainActor
    func download(_ w: RemoteWallpaper, apply screenID: String?? = nil) async {
        guard let client, !downloading.contains(w.id) else { return }
        let destination = localURL(w)
        if !isDownloaded(w) {
            downloading.insert(w.id)
            defer { downloading.remove(w.id) }
            let ok = await run {
                if w.isScene {
                    let zip = FileManager.default.temporaryDirectory.appendingPathComponent("\(w.id).zip")
                    defer { try? FileManager.default.removeItem(at: zip) }
                    try await client.download(client.fileURL(w, w.file), to: zip)
                    _ = try ScenePackage.unzip(zip, into: destination)
                } else {
                    try await client.download(client.fileURL(w, w.file), to: destination)
                }
            }
            guard ok else { return }
            await client.countDownload(id: w.id)
        }
        guard let item = WallpaperItem(url: destination) else { return }
        manager.addToLibrary([item])
        if let screenID { manager.setWallpaper(item, screenID: screenID, mode: w.mode) }
        objectWillChange.send()
    }

    // MARK: - Hochladen

    @MainActor
    func loadMine() async {
        guard let client, let user else { return }
        if let list = try? await client.wallpapers(filter: "author = \"\(user.id)\"", sort: "-created", page: 1) {
            mine = list.items
        }
    }

    @MainActor
    func delete(_ w: RemoteWallpaper) async {
        guard let client else { return }
        await run {
            try await client.deleteWallpaper(id: w.id)
            self.mine.removeAll { $0.id == w.id }
            self.items.removeAll { $0.id == w.id }
        }
    }

    @MainActor
    func update(_ w: RemoteWallpaper, details: WallpaperDetails) async -> Bool {
        guard let client else { return false }
        return await run {
            try await client.updateWallpaper(id: w.id, fields: [
                "title": details.title, "tags": details.tags, "description": details.description,
                "category": details.category.categoryValue,
                "topics": details.topics.map(\.rawValue).sorted(), "colors": details.colors.map(\.rawValue).sorted(),
            ])
            await self.loadMine()
            await self.reload()
        }
    }

    /// Colors to suggest for a wallpaper from the library.
    static func suggestedColors(for item: WallpaperItem) async -> Set<WallpaperColor> {
        guard let data = await jpegThumbnail(for: item), let image = NSBitmapImageRep(data: data)?.cgImage else { return [] }
        return WallpaperColor.dominant(in: image)
    }

    @MainActor
    func upload(_ item: WallpaperItem, details: WallpaperDetails) async -> Bool {
        guard let client, let user else { return false }
        uploadProgress = 0
        defer { uploadProgress = nil }
        return await run {
            guard let thumbnail = await Self.jpegThumbnail(for: item) else {
                throw PocketBaseError(message: "Could not create a preview image.")
            }
            // Szenen sind Ordner und gehen als ZIP auf den Server.
            let file = item.kind == .scene ? try ScenePackage.zip(item.url) : item.url
            defer { if item.kind == .scene { try? FileManager.default.removeItem(at: file) } }
            var fields = [
                ("title", details.title), ("tags", details.tags), ("description", details.description),
                ("kind", item.kind.rawValue), ("category", details.category.categoryValue), ("author", user.id),
            ]
            fields += details.topics.map { ("topics", $0.rawValue) } + details.colors.map { ("colors", $0.rawValue) }
            if let size = await item.pixelSize() {
                fields += [("width", String(size.width)), ("height", String(size.height))]
            }
            try await client.upload(
                fields: fields,
                file: file, thumbnail: thumbnail,
                progress: { self.uploadProgress = $0 })
            await self.loadMine()
            if self.sort == .newest { await self.reload() }
        }
    }

    private static func jpegThumbnail(for item: WallpaperItem) async -> Data? {
        if item.kind == .scene {
            let preview = item.url.appendingPathComponent(ScenePackage.previewName)
            guard let image = NSImage(contentsOf: preview),
                  let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            let width = 960, height = 600
            guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let scaled = ctx.makeImage() else { return nil }
            return NSBitmapImageRep(cgImage: scaled).representation(using: .jpeg, properties: [.compressionFactor: 0.82])
        }
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url, size: CGSize(width: 960, height: 600), scale: 1, representationTypes: .thumbnail)
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else {
            return nil
        }
        return NSBitmapImageRep(cgImage: rep.cgImage).representation(using: .jpeg, properties: [.compressionFactor: 0.82])
    }

    // MARK: - Fehler

    /// Führt eine Aktion aus und zeigt Fehler an. Gibt zurück, ob sie geklappt hat.
    @MainActor @discardableResult
    private func run(_ action: () async throws -> Void) async -> Bool {
        errorMessage = nil
        do {
            try await action()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
