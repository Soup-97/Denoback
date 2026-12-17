import Foundation
import Security

// MARK: - Datenmodelle des Servers

struct RemoteUser: Codable, Hashable {
    let id: String
    let email: String?
    let name: String?
    var avatar: String? = nil

    var displayName: String {
        if let name, !name.isEmpty { return name }
        return email ?? "Unknown"
    }
}

struct RemoteWallpaper: Decodable, Identifiable, Hashable {
    let id: String
    let collectionId: String
    let title: String
    let description: String?
    let tags: String?
    let kind: String
    /// static, animated oder interactive (ältere Einträge haben evtl. keine).
    let category: String?
    let file: String
    let thumbnail: String
    let author: String
    let downloads: Int?
    let topics: [String]?
    let colors: [String]?
    let width: Int?
    let height: Int?
    let created: String?
    let expand: Expand?

    struct Expand: Decodable { let author: RemoteUser? }

    var authorName: String { expand?.author?.displayName ?? "Unknown" }
    var topicSet: Set<WallpaperTopic> { Set((topics ?? []).compactMap(WallpaperTopic.init)) }
    var colorSet: Set<WallpaperColor> { Set((colors ?? []).compactMap(WallpaperColor.init)) }
    var isVideo: Bool { kind == "video" }
    var isScene: Bool { kind == "scene" }
    var mode: DisplayMode {
        DisplayMode(categoryValue: category) ?? (kind == "image" ? .still : .animated)
    }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.downloads == b.downloads }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct RemoteFavorite: Decodable {
    let id: String
    let wallpaper: String
    let expand: Expand?

    struct Expand: Decodable { let wallpaper: RemoteWallpaper? }
}

struct RecordList<T: Decodable>: Decodable {
    let page: Int
    let totalPages: Int
    let items: [T]
}

struct AuthResponse: Decodable {
    let token: String
    let record: RemoteUser
}

struct PocketBaseError: LocalizedError {
    let message: String
    /// HTTP status, or nil if the server could not be reached.
    var status: Int? = nil
    var errorDescription: String? { message }
}

// MARK: - Client

/// Schlanker Client für die PocketBase-REST-API.
final class PocketBase {
    let baseURL: URL
    var token: String?

    init?(urlString: String) {
        var trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard !trimmed.isEmpty, let url = URL(string: trimmed),
              let scheme = url.scheme, ["http", "https"].contains(scheme), url.host != nil else { return nil }
        baseURL = url
    }

    // MARK: Anmeldung

    func login(email: String, password: String) async throws -> AuthResponse {
        let data = try await send("POST", "/api/collections/users/auth-with-password",
                                  json: ["identity": email, "password": password])
        return try decode(AuthResponse.self, data)
    }

    func register(name: String, email: String, password: String) async throws {
        _ = try await send("POST", "/api/collections/users/records", json: [
            "name": name, "email": email, "password": password, "passwordConfirm": password,
            "acceptedTerms": Legal.termsVersion,
        ])
    }

    /// Sets the profile picture (JPEG) and returns the updated user.
    func setAvatar(userID: String, jpeg: Data) async throws -> RemoteUser {
        let boundary = "denoback-\(UUID().uuidString)"
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"avatar\"; filename=\"avatar.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8)
        body.append(jpeg)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var request = makeRequest("PATCH", "/api/collections/users/records/\(userID)")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try decode(RemoteUser.self, try await perform(request))
    }

    func removeAvatar(userID: String) async throws -> RemoteUser {
        try decode(RemoteUser.self, try await send("PATCH", "/api/collections/users/records/\(userID)",
                                                   json: ["avatar": ""]))
    }

    func avatarURL(_ user: RemoteUser) -> URL? {
        guard let avatar = user.avatar, !avatar.isEmpty else { return nil }
        var c = URLComponents(url: baseURL.appendingPathComponent("api/files/users/\(user.id)/\(avatar)"),
                              resolvingAgainstBaseURL: false)
        c?.queryItems = [URLQueryItem(name: "thumb", value: "128x128")]
        return c?.url
    }

    /// Deletes the account. The server removes its wallpapers, favorites and reports with it.
    func deleteAccount(userID: String) async throws {
        _ = try await send("DELETE", "/api/collections/users/records/\(userID)")
    }

    func report(userID: String, wallpaperID: String, reason: String, details: String) async throws {
        _ = try await send("POST", "/api/collections/reports/records", json: [
            "reporter": userID, "wallpaper": wallpaperID, "reason": reason, "details": details,
        ])
    }

    func refresh() async throws -> AuthResponse {
        try decode(AuthResponse.self, try await send("POST", "/api/collections/users/auth-refresh"))
    }

    // MARK: Hintergründe

    func wallpapers(filter: String?, sort: String, page: Int) async throws -> RecordList<RemoteWallpaper> {
        var query = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "perPage", value: "60"),
            URLQueryItem(name: "sort", value: sort),
            URLQueryItem(name: "expand", value: "author"),
        ]
        if let filter, !filter.isEmpty { query.append(URLQueryItem(name: "filter", value: filter)) }
        let data = try await send("GET", "/api/collections/wallpapers/records", query: query)
        return try decode(RecordList<RemoteWallpaper>.self, data)
    }

    func favorites() async throws -> [RemoteFavorite] {
        let data = try await send("GET", "/api/collections/favorites/records", query: [
            URLQueryItem(name: "perPage", value: "500"),
            URLQueryItem(name: "sort", value: "-created"),
            URLQueryItem(name: "expand", value: "wallpaper.author"),
        ])
        return try decode(RecordList<RemoteFavorite>.self, data).items
    }

    func addFavorite(userID: String, wallpaperID: String) async throws -> String {
        struct Created: Decodable { let id: String }
        let data = try await send("POST", "/api/collections/favorites/records",
                                  json: ["user": userID, "wallpaper": wallpaperID])
        return try decode(Created.self, data).id
    }

    func removeFavorite(id: String) async throws {
        _ = try await send("DELETE", "/api/collections/favorites/records/\(id)")
    }

    func deleteWallpaper(id: String) async throws {
        _ = try await send("DELETE", "/api/collections/wallpapers/records/\(id)")
    }

    func updateWallpaper(id: String, fields: [String: Any]) async throws {
        _ = try await send("PATCH", "/api/collections/wallpapers/records/\(id)", json: fields)
    }

    func countDownload(id: String) async {
        _ = try? await send("POST", "/api/denoback/wallpapers/\(id)/download")
    }

    func fileURL(_ w: RemoteWallpaper, _ filename: String, thumb: String? = nil) -> URL {
        var c = URLComponents(url: baseURL.appendingPathComponent("api/files/\(w.collectionId)/\(w.id)/\(filename)"),
                              resolvingAgainstBaseURL: false)!
        if let thumb { c.queryItems = [URLQueryItem(name: "thumb", value: thumb)] }
        return c.url!
    }

    /// Lädt eine Datei samt Vorschaubild hoch. Die Anfrage wird in eine Temp-Datei geschrieben,
    /// damit auch große Videos nicht komplett im Speicher liegen.
    func upload(fields: [(String, String)], file: URL, thumbnail: Data,
                progress: @escaping (Double) -> Void) async throws {
        let boundary = "denoback-\(UUID().uuidString)"
        let bodyURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(boundary).multipart")
        defer { try? FileManager.default.removeItem(at: bodyURL) }

        FileManager.default.createFile(atPath: bodyURL.path, contents: nil)
        let out = try FileHandle(forWritingTo: bodyURL)
        func write(_ s: String) { out.write(Data(s.utf8)) }
        for (key, value) in fields {
            write("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n")
        }
        write("--\(boundary)\r\nContent-Disposition: form-data; name=\"thumbnail\"; filename=\"thumbnail.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n")
        out.write(thumbnail)
        write("\r\n")
        let name = file.lastPathComponent.replacingOccurrences(of: "\"", with: "")
        write("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\nContent-Type: \(Self.mimeType(for: file))\r\n\r\n")
        let input = try FileHandle(forReadingFrom: file)
        while let chunk = try input.read(upToCount: 4 << 20), !chunk.isEmpty { out.write(chunk) }
        try input.close()
        write("\r\n--\(boundary)--\r\n")
        try out.close()

        var request = makeRequest("POST", "/api/collections/wallpapers/records")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let delegate = UploadProgress(progress)
        let (data, response) = try await URLSession.shared.upload(for: request, fromFile: bodyURL, delegate: delegate)
        try check(data, response)
    }

    func download(_ url: URL, to destination: URL) async throws {
        let (temp, response) = try await URLSession.shared.download(from: url)
        try check(Data(), response)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temp, to: destination)
    }

    // MARK: Hilfen

    private func makeRequest(_ method: String, _ path: String, query: [URLQueryItem] = []) -> URLRequest {
        var c = URLComponents(url: baseURL.appendingPathComponent(String(path.dropFirst())), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { c.queryItems = query }
        var request = URLRequest(url: c.url!)
        request.httpMethod = method
        request.timeoutInterval = 30
        if let token { request.setValue(token, forHTTPHeaderField: "Authorization") }
        return request
    }

    private func send(_ method: String, _ path: String, query: [URLQueryItem] = [],
                      json: [String: Any]? = nil) async throws -> Data {
        var request = makeRequest(method, path, query: query)
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
        }
        return try await perform(request)
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw PocketBaseError(message: "Can't reach the server (\(baseURL.host ?? baseURL.absoluteString)).")
        }
        try check(data, response)
        return data
    }

    private func check(_ data: Data, _ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard !(200..<300).contains(http.statusCode) else { return }
        struct Body: Decodable {
            let message: String?
            let data: [String: Field]?
            struct Field: Decodable { let message: String? }
        }
        let body = try? JSONDecoder().decode(Body.self, from: data)
        // Feldfehler (z. B. „email: Ungültig“) sind aussagekräftiger als die allgemeine Meldung.
        if let fields = body?.data, !fields.isEmpty {
            let text = fields.sorted { $0.key < $1.key }
                .map { "\($0.key): \($0.value.message ?? "invalid")" }.joined(separator: "\n")
            throw PocketBaseError(message: text, status: http.statusCode)
        }
        switch http.statusCode {
        case 401, 403: throw PocketBaseError(message: body?.message ?? "Not allowed. Please sign in again.", status: http.statusCode)
        case 404: throw PocketBaseError(message: "Not found. Is the server address correct?", status: http.statusCode)
        case 413: throw PocketBaseError(message: "File is too large for the server.", status: http.statusCode)
        default: throw PocketBaseError(message: body?.message ?? "Server error (\(http.statusCode)).", status: http.statusCode)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch {
            throw PocketBaseError(message: "Unexpected response from the server.")
        }
    }

    static func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mp4": return "video/mp4"
        case "mov": return "video/quicktime"
        case "m4v": return "video/x-m4v"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "heic": return "image/heic"
        case "heif": return "image/heif"
        case "webp": return "image/webp"
        case "zip": return "application/zip"
        default: return "application/octet-stream"
        }
    }
}

private final class UploadProgress: NSObject, URLSessionTaskDelegate {
    let onProgress: (Double) -> Void
    init(_ onProgress: @escaping (Double) -> Void) { self.onProgress = onProgress }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend > 0 else { return }
        let value = Double(totalBytesSent) / Double(totalBytesExpectedToSend)
        DispatchQueue.main.async { self.onProgress(value) }
    }
}

// MARK: - Schlüsselbund

/// Speichert das Anmelde-Token im macOS-Schlüsselbund statt in den Einstellungen.
enum Keychain {
    private static let service = "app.denoback.Denoback"

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String?, for account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard let value else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}
