import AppKit
import QuickLookThumbnailing

/// Erzeugt Vorschaubilder für Bilder und Videos über Quick Look und hält sie im Speicher.
enum Thumbnails {
    private static let cache = NSCache<NSString, NSImage>()

    static func cached(_ item: WallpaperItem) -> NSImage? {
        cache.object(forKey: item.path as NSString)
    }

    static func forget(_ item: WallpaperItem) {
        cache.removeObject(forKey: item.path as NSString)
    }

    static func image(for item: WallpaperItem) async -> NSImage? {
        if let hit = cached(item) { return hit }
        guard item.exists else { return nil }
        if item.kind == .scene {
            // Szenen bringen ihr Vorschaubild mit.
            let preview = item.url.appendingPathComponent(ScenePackage.previewName)
            guard let image = NSImage(contentsOf: preview) else { return nil }
            cache.setObject(image, forKey: item.path as NSString)
            return image
        }
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: CGSize(width: 320, height: 200),
            scale: NSScreen.main?.backingScaleFactor ?? 2,
            representationTypes: .thumbnail)
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else {
            return nil
        }
        let image = rep.nsImage
        cache.setObject(image, forKey: item.path as NSString)
        return image
    }
}
