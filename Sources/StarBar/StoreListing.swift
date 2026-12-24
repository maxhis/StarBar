import Foundation

struct StoreListing: Equatable, Sendable {
    let apple: String
    let region: String
    let play: String

    init(_ product: Product) {
        apple = product.apple
        region = product.region
        play = product.play
    }

    func name() async -> String? {
        if !apple.isEmpty, let data = try? await appleData(),
           let name = Self.appleApp(data, id: apple)?.trackName?.trimmed, !name.isEmpty {
            return name
        }
        guard !Task.isCancelled, !play.isEmpty, let data = try? await playData() else { return nil }
        return Self.playName(data, package: play)
    }

    struct AppleApp: Decodable {
        let trackId: Int
        let trackName: String?
        let artworkUrl100: URL?
    }

    static func appleApp(_ data: Data, id: String) -> AppleApp? {
        struct Lookup: Decodable { let results: [AppleApp] }
        let lookup = try? JSONDecoder().decode(Lookup.self, from: data)
        return lookup?.results.first { String($0.trackId) == id }
    }

    static func playName(_ data: Data, package: String) -> String? {
        struct App: Decodable {
            let name: String
            let url: URL
        }
        let html = String(decoding: data, as: UTF8.self)
        // The structured name excludes the localized Google Play page title suffix.
        for script in html.matches(of: #/<script[^>]*type="application/ld\+json"[^>]*>([\s\S]*?)</script>/#) {
            guard let app = try? JSONDecoder().decode(App.self, from: Data(script.1.utf8)),
                  let url = URLComponents(url: app.url, resolvingAgainstBaseURL: false),
                  url.host == "play.google.com",
                  url.queryItems?.first(where: { $0.name == "id" })?.value == package,
                  !app.name.trimmed.isEmpty else { continue }
            return app.name.trimmed
        }
        return nil
    }

    func appleData() async throws -> Data {
        try await Self.get("https://itunes.apple.com/lookup?id=\(apple)&country=\(region.lowercased())")
    }

    func playData() async throws -> Data {
        let language = Locale.preferredLanguages.first ?? "en"
        return try await Self.get("https://play.google.com/store/apps/details?id=\(play)&hl=\(language)&gl=US")
    }

    static func get(_ address: String) async throws -> Data {
        guard let url = URL(string: address) else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 8))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
