import Foundation

struct AppleStore: Sendable {
    let command: any Command
    let profile: String

    private struct Summary: Decodable {
        let appId: Int
        let country: String
        let averageRating: Double?
        let ratingCount: Int?

        func rating(at now: Date) throws -> Rating? {
            guard let count = ratingCount, count >= 0 else { throw Problem.format }
            guard count > 0 else { return nil }
            guard let score = averageRating, (1...5).contains(score) else { throw Problem.format }
            return Rating(day: Day.local(now), score: score, count: count)
        }
    }

    func ratings(_ product: Product, at now: Date) async throws -> [Rating] {
        let summary: Summary = try await command.json(.apple, [
            "reviews", "ratings", "--app", product.apple, "--country", product.region.lowercased()
        ])
        guard String(summary.appId) == product.apple, summary.country.uppercased() == product.region else {
            throw Problem.format
        }
        guard let rating = try summary.rating(at: now) else { throw Problem.noData }
        return [rating]
    }

    func regionalRatings(_ id: String, at now: Date) async throws -> [String: Rating] {
        struct Report: Decodable {
            let appId: Int
            let byCountry: [Summary]?
            let totalCount: Int?
        }
        let report: Report = try await command.json(.apple, [
            "reviews", "ratings", "--app", id, "--all", "--workers", "5"
        ])
        guard String(report.appId) == id, report.byCountry != nil || report.totalCount == 0 else {
            throw Problem.format
        }
        var result = [String: Rating]()
        for row in report.byCountry ?? [] {
            let code = row.country.uppercased()
            guard row.appId == report.appId, code.wholeMatch(of: /[A-Z]{2}/) != nil else { throw Problem.format }
            result[code] = try row.rating(at: now)
        }
        return result
    }

    func reviews(_ id: String, known: Set<String>) async throws -> [Review] {
        let prefix = ["--profile", profile, "reviews", "list"]
        var args = ["--app", id, "--sort", "-createdDate", "--limit", "50", "--include-response"]
        var seen = Set<String>(), result = [Review]()
        while true {
            let page: Page = try await command.json(.apple, prefix + args)
            let batch = try page.decode()
            result += batch
            guard let next = page.links.next, !batch.contains(where: { known.contains($0.id) }) else { break }
            guard next.hasPrefix("https://api.appstoreconnect.apple.com/v1/apps/\(id)/customerReviews?"),
                  seen.insert(next).inserted else { throw Problem.format }
            args = ["--next", next]
        }
        return result
    }

    func review(_ id: String) async throws -> Review {
        struct Single: Decodable { let data: Page.Item }
        struct Response: Decodable { let data: Page.Response }
        let prefix = ["--profile", profile, "reviews"]
        let item: Single = try await command.json(.apple, prefix + ["view", "--id", id])
        guard !id.isEmpty, item.data.id == id else { throw Problem.format }
        let response: Response = try await command.json(.apple, prefix + ["response", "for-review", "--review-id", id])
        if let related = item.data.relationships?.response?.data?.id, !related.isEmpty,
           related != response.data.id {
            return try item.data.review(reply: .unknown)
        }
        return try item.data.review(reply: response.data.reply, responseID: response.data.id)
    }

    private struct Page: Decodable {
        struct Item: Decodable {
            struct Fields: Decodable {
                let rating: Int
                let title, body, createdDate: String
                let territory: String?
            }
            struct Relationships: Decodable {
                struct Response: Decodable {
                    struct Reference: Decodable { let id: String }
                    let data: Reference?
                }
                let response: Response?
            }
            let id: String
            let attributes: Fields
            let relationships: Relationships?

            func review(reply: Reply, responseID: String? = nil) throws -> Review {
                let a = attributes
                guard !id.isEmpty, (1...5).contains(a.rating) else { throw Problem.format }
                return Review(id: id, stars: a.rating, title: a.title, body: a.body,
                              date: try .timestamp(a.createdDate), territory: a.territory, reply: reply,
                              responseID: responseID?.isEmpty == false ? responseID : nil)
            }
        }
        struct Response: Decodable {
            struct Fields: Decodable { let state, responseBody: String? }
            let id: String
            let attributes: Fields
            let type: String?

            var reply: Reply {
                // asc 5.14 returns a zero-valued object for an absent response.
                if id.isEmpty {
                    return type == "" && attributes.responseBody == "" && attributes.state == nil ? .none : .unknown
                }
                let text = attributes.responseBody ?? ""
                switch attributes.state {
                case "PUBLISHED": return .published(text)
                case "PENDING_PUBLISH", "PENDING": return .pending(text)
                default: return .unknown
                }
            }
        }
        struct Links: Decodable { let next: String? }
        let data: [Item]
        let included: [Response]?
        let links: Links

        func decode() throws -> [Review] {
            let responses = Dictionary((included ?? []).map { ($0.id, $0.reply) }, uniquingKeysWith: { a, _ in a })
            return try data.map { item in
                var reply = Reply.unknown
                if let relation = item.relationships?.response {
                    if let ref = relation.data, !ref.id.isEmpty {
                        reply = responses[ref.id] ?? .unknown
                    } else { reply = .none }
                }
                return try item.review(reply: reply, responseID: item.relationships?.response?.data?.id)
            }
        }
    }
}
