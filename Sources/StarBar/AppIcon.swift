import AppKit

extension Product {
    var iconKey: String { key(apple.isEmpty ? .play : .apple) }
}

enum AppIcon {
    private static let directory = URL.cachesDirectory.appending(path: "StarBar/Icons", directoryHint: .isDirectory)

    // Keep the last working artwork when a store is unavailable.
    static func load(for product: Product) async -> Data? {
        guard product.valid else { return nil }
        let file = directory.appendingPathComponent(product.iconKey)
        let cached = try? Data(contentsOf: file)
        if let cached, let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
           date.timeIntervalSinceNow > -7 * 86400 { return cached }
        do {
            let listing = StoreListing(product)
            let url: URL?
            if !product.apple.isEmpty {
                let data = try await listing.appleData()
                url = appleURL(data, id: product.apple)
            } else {
                let data = try await listing.playData()
                url = playURL(data)
            }
            guard let url else { return cached }
            let data = try await StoreListing.get(url.absoluteString)
            guard data.count <= 1_000_000, NSImage(data: data)?.isValid == true else { return cached }
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            return data
        } catch { return cached }
    }

    static func appleURL(_ data: Data, id: String) -> URL? {
        guard let url = StoreListing.appleApp(data, id: id)?.artworkUrl100,
              url.scheme == "https", url.host?.hasSuffix(".mzstatic.com") == true else { return nil }
        return url
    }

    static func playURL(_ data: Data) -> URL? {
        let html = String(decoding: data, as: UTF8.self)
        guard let match = html.firstMatch(of: #/<meta\s+property="og:image"\s+content="(https://play-lh\.googleusercontent\.com/[\w-]+)(?:=[^"]*)?"/#) else { return nil }
        return URL(string: "\(match.1)=s100")
    }

    @MainActor static func thumbnail(_ data: Data) -> NSImage? {
        guard let image = NSImage(data: data) else { return nil }
        return NSImage(size: .init(width: 16, height: 16), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: 3.5, yRadius: 3.5).addClip()
            image.draw(in: rect)
            return true
        }
    }

    @MainActor static let placeholder = NSImage(systemSymbolName: "app", accessibilityDescription: nil)!
}
