import Foundation

enum Shop: String, CaseIterable, Codable, Sendable {
    case apple = "App Store", play = "Google Play"
    var tool: String { self == .apple ? "asc" : "gplay" }
    var icon: String { self == .apple ? "apple.logo" : "play.fill" }
}

struct Product: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name = ""
    var apple = ""
    var region = "CN"
    var play = ""

    func listing(_ shop: Shop) -> String { shop == .apple ? apple : play }
    var shops: [Shop] { Shop.allCases.filter { !listing($0).isEmpty } }
    func key(_ shop: Shop) -> String { shop.tool + ":" + listing(shop) }
    var valid: Bool { !name.trimmed.isEmpty && validListings }
    var validListings: Bool {
        !shops.isEmpty &&
        (apple.isEmpty || (apple.wholeMatch(of: /[1-9][0-9]{0,18}/) != nil &&
                           region.wholeMatch(of: /[A-Z]{2}/) != nil)) &&
        (play.isEmpty || play.wholeMatch(of: /[a-zA-Z][\w]*(?:\.[a-zA-Z][\w]*)+/) != nil)
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

enum Alerts: String, CaseIterable, Codable, Sendable {
    // Preserve the raw values already stored in Monitor.store.
    case low = "仅一至二星", all = "全部评论", off = "关闭"

    var title: String {
        switch self {
        case .low: String(appLocalized: "1–2 Stars")
        case .all: String(appLocalized: "All Reviews")
        case .off: String(appLocalized: "Off")
        }
    }
}

struct Configuration: Equatable, Codable, Sendable {
    var products: [Product] = []
    var profile = ""
    var account = ""
    var bucket = ""
    var alerts: Alerts = .low

    var bucketName: String {
        let input = bucket.trimmed
        let path = input.hasPrefix("gs://") ? String(input.dropFirst(5)) : input
        return String(path.prefix(while: { $0 != "/" }))
    }

    var productProblem: String? {
        var seen = Set<String>()
        for p in products {
            guard p.valid else { return String(appLocalized: "Enter an app name and an App ID with region or an Android package name.") }
            for shop in p.shops {
                if !seen.insert(p.key(shop)).inserted { return String(appLocalized: "This store listing has already been added.") }
            }
        }
        return nil
    }

    var problem: String? {
        if let productProblem { return productProblem }
        if products.contains(where: { !$0.apple.isEmpty }) && profile.trimmed.isEmpty {
            return String(appLocalized: "Enter an asc account.")
        }
        if products.contains(where: { !$0.play.isEmpty }) && account.trimmed.isEmpty {
            return String(appLocalized: "Enter a gplay account.")
        }
        if !bucket.trimmed.isEmpty && bucketName.wholeMatch(of: /[a-z0-9][a-z0-9_.-]{1,220}[a-z0-9]/) == nil {
            return String(appLocalized: "Enter a Cloud Storage URI or bucket name.")
        }
        return nil
    }
}

enum Reply: Codable, Equatable, Sendable {
    case none, pending(String), published(String), unknown, unverified

    var body: String? {
        switch self {
        case .published(let text), .pending(let text): text
        default: nil
        }
    }
}

struct Review: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let stars: Int
    var title = ""
    let body: String
    let date: Date
    var territory: String?
    var version: String?
    var reply: Reply = .none
    var responseID: String?
    var draft: String?
    var editDraft: String?
    var pendingChange: PendingReplyChange?
    var unread = false
    var activity: Date?

    var text: String { [title, body].filter { !$0.isEmpty }.joined(separator: "\n") }
    func sameContent(as old: Review) -> Bool {
        stars == old.stars && title == old.title && body == old.body
    }
}

struct Rating: Codable, Equatable, Identifiable, Sendable {
    let day: Date
    let score: Double
    var count: Int?
    var id: Date { day }
}

// Represent both local storefront dates and CSV calendar dates as UTC midnight.
enum Day {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }
    static func local(_ date: Date) -> Date {
        calendar.date(from: Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date))!
    }
    static func parse(_ string: String) throws -> Date {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: .init(year: parts[0], month: parts[1], day: parts[2])),
              key(date) == string else { throw Problem.format }
        return date
    }
    static func key(_ date: Date) -> String {
        String(date.ISO8601Format().prefix(10))
    }
    static func month(_ date: Date) -> String { String(key(date).prefix(7)) }
    static func offset(_ date: Date, by value: Int) -> Date {
        calendar.date(byAdding: .day, value: value, to: date)!
    }
}

struct SyncState: Codable, Sendable {
    var lastSuccess: Date?
    var error: String?
    var retry: Date?
    var failures = 0
    var gap = false

    var errorMessage: String? {
        error.map { (Problem(rawValue: $0) ?? .failed).message }
    }

    func due(_ now: Date, interval: TimeInterval) -> Bool {
        if let retry { return now >= retry }
        return lastSuccess.map { now.timeIntervalSince($0) >= interval } ?? true
    }

    mutating func fail(_ problem: Problem, now: Date) {
        error = problem.rawValue
        failures += 1
        retry = problem == .auth || problem == .missing ? .distantFuture :
            now.addingTimeInterval(min(3600, 60 * pow(2, Double(min(6, failures - 1)))))
    }
}

struct Feed: Codable, Sendable {
    struct RegionScores: Codable, Sendable {
        let ratings: [Rating]
        let scores: SyncState
    }

    var reviews: [String: Review] = [:]
    var ratings: [Rating] = []
    var region = ""
    var comments = SyncState()
    var scores = SyncState()
    // Keep the active region in the original fields so existing snapshots still load.
    var otherRegions: [String: RegionScores]?
    var regionScan: SyncState?
    var emptyRegions: Set<String>?

    var ratedRegions: [String] {
        var counts = (otherRegions ?? [:]).compactMapValues { $0.ratings.last?.count }
        counts[region] = ratings.last?.count
        return counts.filter { !$0.key.isEmpty && $0.value > 0 && emptyRegions?.contains($0.key) != true }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map(\.key)
    }

    mutating func markEmpty(_ code: String) {
        if emptyRegions == nil { emptyRegions = [] }
        emptyRegions?.insert(code)
    }

    mutating func mergeRegions(_ result: [String: Rating], empty: Set<String>, now: Date) throws {
        let selected = region
        for (code, sample) in result {
            selectRegion(code)
            if scores.lastSuccess ?? .distantPast <= now {
                try update([sample], now: now)
            }
        }
        for code in empty {
            selectRegion(code)
            if scores.lastSuccess ?? .distantPast <= now {
                markEmpty(code)
                scores = SyncState(lastSuccess: now)
            }
        }
        selectRegion(selected)
        regionScan = SyncState(lastSuccess: now)
    }

    mutating func selectRegion(_ code: String) {
        guard code != region else { return }
        var saved = otherRegions ?? [:]
        if !region.isEmpty {
            saved[region] = RegionScores(ratings: ratings, scores: scores)
        }
        let restored = saved.removeValue(forKey: code)
        region = code
        ratings = restored?.ratings ?? []
        scores = restored?.scores ?? SyncState()
        otherRegions = saved.isEmpty ? nil : saved
    }

    mutating func merge(_ batch: [Review], now: Date, shop: Shop, alerts: Alerts,
                        history: Bool = false) -> [Review] {
        var events = [Review]()
        let baseline = comments.lastSuccess == nil
        var processed = Set<String>()
        for var review in batch where processed.insert(review.id).inserted {
            let old = reviews[review.id]
            review.draft = old?.draft
            // Never replace live data with an older monthly export.
            if history && old != nil { continue }
            if shop == .play, let old, old.date > review.date { continue }
            let changed = old.map { !review.sameContent(as: $0) } ?? true
            let newActivity = changed && !baseline && !history
            review.unread = newActivity || (old?.unread ?? false)
            review.activity = newActivity ? max(now, review.date) : old?.activity ?? review.date
            if let old { review.keepSubmission(from: old) }
            reviews[review.id] = review
            let low = review.stars <= 2 && (old?.stars ?? 5) > 2
            if newActivity && (alerts == .all || (alerts == .low && low)) { events.append(review) }
        }
        if !history {
            let missed = shop == .play && (comments.lastSuccess.map { now.timeIntervalSince($0) > 604800 } ?? false)
            comments = SyncState(lastSuccess: now, gap: comments.gap || missed)
        }
        return events
    }

    mutating func update(_ batch: [Rating], now: Date) throws {
        guard !batch.isEmpty else { throw Problem.noData }
        emptyRegions?.remove(region)
        var rows = Dictionary(uniqueKeysWithValues: ratings.map { ($0.day, $0) })
        for rating in batch { rows[rating.day] = rating }
        let cutoff = Day.offset(rows.keys.max()!, by: -89)
        ratings = rows.values.filter { $0.day >= cutoff }.sorted { $0.day < $1.day }
        scores = SyncState(lastSuccess: now)
    }

    var trend: [Rating] {
        guard let last = ratings.last else { return [] }
        return ratings.filter { $0.day >= Day.offset(last.day, by: -29) }
    }

    var delta: Double? {
        guard let latest = ratings.last else { return nil }
        let target = Day.offset(latest.day, by: -7)
        let closest = ratings.min { abs($0.day.timeIntervalSince(target)) < abs($1.day.timeIntervalSince(target)) }
        guard let closest, abs(closest.day.timeIntervalSince(target)) <= 86400 else { return nil }
        return latest.score - closest.score
    }
}

enum Problem: String, Error, Sendable {
    // Preserve the raw values already stored in Monitor.store.
    case blocked = "当前环境仅允许读取"
    case rejected = "提交被拒绝，请检查回复内容和账号权限"
    case missing = "未找到命令行工具"
    case auth = "请检查账号或访问权限"
    case timeout = "请求超时"
    case network = "网络连接失败，请稍后重试"
    case format = "数据格式异常"
    case failed = "读取失败"
    case noData = "暂无有效评分"
    case report = "请检查存储桶和报表权限"

    var message: String {
        switch self {
        case .blocked: String(appLocalized: "Read-only mode is enabled.")
        case .rejected: String(appLocalized: "The store rejected the reply. Check the text and account permissions.")
        case .missing: String(appLocalized: "Command-line tool not found.")
        case .auth: String(appLocalized: "Check your account and access permissions.")
        case .timeout: String(appLocalized: "Request timed out.")
        case .network: String(appLocalized: "Network unavailable. Try again later.")
        case .format: String(appLocalized: "Unexpected data format.")
        case .failed: String(appLocalized: "Couldn’t load data.")
        case .noData: String(appLocalized: "No valid ratings yet.")
        case .report: String(appLocalized: "Check the bucket and report permissions.")
        }
    }
}
