import Testing
import Foundation
@testable import StarBar

private let product = Product(name: "Test", apple: "123", play: "dev.example.app")
private let settings = Configuration(products: [product], profile: "A", account: "G")
private let epoch = Date(timeIntervalSince1970: 1_780_029_089)

private func applePage(_ id: String, _ stars: Int, next: Bool = false) -> String {
    let link = next ? #""next":"https://api.appstoreconnect.apple.com/v1/apps/123/customerReviews?cursor=x""# : ""
    return """
    {"data":[{"id":"\(id)","attributes":{"createdDate":"2026-05-29T04:31:29Z",
    "territory":"USA","rating":\(stars),"title":"hello","body":"world"},
    "relationships":{"response":{"data":null}}}],"links":{\(link)}}
    """
}

private actor Stub: Command {
    var first = applePage("1", 5)
    var second: String?
    var calls = 0
    var offline = false
    var play = #"{"reviews":[]}"#
    var report = #"{"appId":123,"byCountry":[{"appId":123,"country":"US","ratingCount":2,"averageRating":5},{"appId":123,"country":"CN","ratingCount":8,"averageRating":4.5}]}"#
    func removeUS() { report = #"{"appId":123,"byCountry":[{"appId":123,"country":"CN","ratingCount":8,"averageRating":4.5}]}"# }
    func reset(_ page: String, next: String? = nil) { first = page; second = next }
    func disconnect() { offline = true }
    func addPlayReview() {
        play = """
        {"reviews":[{"reviewId":"1","comments":[{"userComment":{"starRating":1,
        "lastModified":{"seconds":"1780029089","nanos":990000000},"text":"new"}}]}]}
        """
    }
    func read(_ shop: Shop, _ args: [String]) throws -> Data {
        calls += 1
        if offline { throw Problem.timeout }
        if shop == .play {
            guard args.starts(with: ["reviews", "list"]) else { throw Problem.report }
            return Data(play.utf8)
        }
        if args.contains("ratings") {
            if args.contains("--all") { return Data(report.utf8) }
            if args.last == "us" {
                if !report.contains("US") {
                    return Data(#"{"appId":123,"country":"US","ratingCount":0,"averageRating":0}"#.utf8)
                }
                return Data(#"{"appId":123,"country":"US","averageRating":5,"ratingCount":2}"#.utf8)
            }
            return Data(#"{"appId":123,"country":"CN","averageRating":4.5,"ratingCount":8}"#.utf8)
        }
        if args.contains("--next") {
            guard let second else { throw Problem.timeout }
            return Data(second.utf8)
        }
        return Data(first.utf8)
    }
}

@MainActor
struct MonitorTests {
    @Test func unreadLowRatingsTakePriorityUntilRead() throws {
        let monitor = try Monitor(store: LocalStore(), command: Stub())
        try monitor.configure(settings)
        var feed = Feed()
        for stars in [2, 3] {
            let id = String(stars)
            feed.reviews[id] = Review(id: id, stars: stars, body: "test", date: epoch, unread: true)
        }
        #expect(monitor.commit([product.key(.apple): feed]))
        #expect(monitor.icon == .lowRating)
        monitor.markRead(monitor.inbox.filter { $0.review.stars == 2 })
        #expect(monitor.icon == .unread)
        monitor.markRead(monitor.inbox)
        #expect(monitor.icon == .allRead)
    }

    @Test func ratedRegionsAreCachedAndOnlyConfirmedZeroRemovesOne() async throws {
        let store = try LocalStore()
        let stub = Stub()
        let monitor = try Monitor(store: store, command: stub)
        try monitor.configure(settings)
        await monitor.refreshRegions(now: epoch)
        #expect(monitor.feeds["asc:123"]?.ratedRegions == ["CN", "US"])
        await monitor.selectRegion("US", for: product.id, now: epoch)
        #expect(monitor.feeds["asc:123"]?.ratings.last?.count == 2)
        let next = try Monitor(store: store, command: stub)
        await next.refreshRegions(now: epoch.addingTimeInterval(3600))
        #expect(await stub.calls == 1)
        #expect(next.feeds["asc:123"]?.ratedRegions == ["CN", "US"])
        await stub.removeUS()
        await next.refreshRegions(now: epoch.addingTimeInterval(86400))
        #expect(next.feeds["asc:123"]?.ratedRegions == ["CN"])
        await stub.disconnect()
        await next.refreshRegions(now: epoch.addingTimeInterval(172800))
        #expect(next.feeds["asc:123"]?.ratedRegions == ["CN"])
    }

    @Test func firstLoadEditsAndRestart() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "test.store")
        let stub = Stub()
        var notifications = [[InboxItem]]()
        do {
            let monitor = try Monitor(store: LocalStore(url: url), command: stub)
            try monitor.configure(settings)
            monitor.notify = { notifications.append($0) }
            await monitor.refresh(now: epoch)
            #expect(monitor.inbox.count == 1)
            #expect(monitor.icon == .allRead)
            #expect(notifications.isEmpty)
            await stub.reset(applePage("1", 1))
            for _ in 0..<3 { await monitor.refresh(force: true, now: epoch) }
            #expect(monitor.icon == .lowRating)
            #expect(notifications.count == 1)
        }
        let reopened = try Monitor(store: LocalStore(url: url), command: stub)
        reopened.notify = { notifications.append($0) }
        #expect(reopened.inbox.first?.review.unread == true)
        await reopened.refresh(force: true, now: epoch)
        #expect(notifications.count == 1)
        reopened.markRead(reopened.inbox)
        await stub.disconnect()
        await reopened.refresh(force: true, now: epoch)
        #expect(reopened.inbox.first?.review.unread == false)
        #expect(reopened.feeds["asc:123"]?.ratings.first?.count == 8)
        #expect(reopened.feeds["asc:123"]?.comments.error != nil)
        #expect(reopened.inbox.count == 1)
    }

    @Test func interruptedPageAndIndependentPlay() async throws {
        let stub = Stub()
        let monitor = try Monitor(store: LocalStore(), command: stub)
        try monitor.configure(settings)
        var deliveries = [[InboxItem]]()
        monitor.notify = { deliveries.append($0) }
        await monitor.refresh(now: epoch)
        await stub.reset(applePage("2", 1, next: true))
        await stub.addPlayReview()
        let later = epoch.addingTimeInterval(901)
        await monitor.refresh(now: later)
        #expect(monitor.feeds["asc:123"]?.comments.lastSuccess == epoch)
        #expect(monitor.inbox.count == 2)
        #expect(deliveries.count == 1)
        #expect(deliveries.first?.first?.shop == .play)
        await stub.reset(applePage("2", 1, next: true), next: applePage("3", 2))
        await monitor.refresh(force: true, now: later)
        #expect(deliveries.count == 2)
        #expect(deliveries.last?.count == 2)
        #expect(monitor.inbox.count == 4)
        monitor.markRead(monitor.inbox.filter { $0.shop == .apple })
        #expect(monitor.inbox.filter(\.review.unread).count == 1)
    }

    @Test func wakeOnlyRunsDueWork() async throws {
        let stub = Stub()
        let monitor = try Monitor(store: LocalStore(), command: stub)
        try monitor.configure(settings)
        await monitor.refresh(now: epoch)
        await monitor.refresh(now: epoch.addingTimeInterval(899))
        #expect(await stub.calls == 3)
        await monitor.refresh(now: epoch.addingTimeInterval(900))
        #expect(await stub.calls == 5)
        let wake = epoch.addingTimeInterval(700000)
        await monitor.refresh(now: wake)
        await monitor.refresh(now: wake)
        #expect(await stub.calls == 8)
        #expect(monitor.feeds[product.key(.play)]?.comments.gap == true)
    }

    @Test func missingReportDoesNotBlockReviews() async throws {
        let stub = Stub()
        let monitor = try Monitor(store: LocalStore(), command: stub)
        var configured = settings
        configured.bucket = "reports"
        try monitor.configure(configured)
        await monitor.refresh(now: epoch)
        await stub.addPlayReview()
        await monitor.refresh(now: epoch.addingTimeInterval(901))
        let play = try #require(monitor.feeds[product.key(.play)])
        #expect(play.scores.error == Problem.report.rawValue)
        #expect(play.comments.error == nil)
        #expect(play.reviews.count == 1)
        #expect(monitor.inbox.count == 2)
    }

    @Test func filterAndMarkReadStayWithinProduct() throws {
        let other = Product(name: "Second", apple: "456")
        var config = settings
        config.products.append(other)
        var feed = Feed()
        feed.reviews["1"] = Review(id: "1", stars: 2, body: "text", date: epoch, unread: true)
        let store = try LocalStore()
        try store.save([product.key(.apple): feed, other.key(.apple): feed], configuration: config)
        let monitor = try Monitor(store: store)
        let visible = Filter.low.items(in: monitor.inbox, product: other.id, focus: [], expanded: nil)
        #expect(visible.count == 1)
        monitor.markRead(visible)
        let remaining = monitor.inbox.filter { Filter.unread.accepts($0.review) }
        #expect(remaining.map(\.product.id) == [product.id])
        #expect(monitor.inbox.count == 2)
    }

    @Test func quickRegionSwitchFetchesOnlyMissingScoresAndPersistsSelection() async throws {
        let store = try LocalStore()
        let stub = Stub()
        let monitor = try Monitor(store: store, command: stub)
        try monitor.configure(settings)
        await monitor.refresh(now: epoch)
        let item = try #require(monitor.inbox.first)
        monitor.saveDraft("Draft", for: item)
        let originalCalls = await stub.calls
        await monitor.selectRegion("US", for: product.id, now: epoch)
        #expect(monitor.feeds["asc:123"]?.ratings.last?.count == 2)
        let reopened = try Monitor(store: store, command: stub)
        #expect(reopened.config.products.first?.region == "US")
        await reopened.selectRegion("CN", for: product.id, now: epoch)
        #expect(reopened.feeds["asc:123"]?.ratings.last?.count == 8)
        #expect(reopened.inbox.first?.review.draft == "Draft")
        #expect(await stub.calls == originalCalls + 1)
        await stub.disconnect()
        await reopened.selectRegion("JP", for: product.id, now: epoch)
        #expect(reopened.feeds["asc:123"]?.scores.error == Problem.timeout.rawValue)
        await reopened.selectRegion("US", for: product.id, now: epoch)
        #expect(reopened.feeds["asc:123"]?.scores.error == nil)
        #expect(reopened.feeds["asc:123"]?.ratings.last?.count == 2)
    }

    @Test func changingRegionPreservesEachRatingBaseline() async throws {
        let monitor = try Monitor(store: LocalStore(), command: Stub())
        try monitor.configure(settings)
        await monitor.refresh()
        var new = settings
        new.products[0].region = "US"
        try monitor.configure(new)
        #expect(monitor.feeds["asc:123"]?.ratings.isEmpty == true)
        #expect(monitor.inbox.count == 1)
        try monitor.configure(settings)
        #expect(monitor.feeds["asc:123"]?.ratings.last?.count == 8)
        try monitor.configure(Configuration())
        #expect(monitor.feeds.isEmpty)
    }

    @Test func delayedScoreDoesNotReplaceTheCurrentRegion() async throws {
        let started = AsyncStream.makeStream(of: Void.self)
        let release = AsyncStream.makeStream(of: Void.self)
        struct DelayedRatings: Command {
            let started: AsyncStream<Void>.Continuation
            let release: AsyncStream<Void>

            func read(_ shop: Shop, _ args: [String]) async throws -> Data {
                if args.last == "us" {
                    started.finish()
                    for await _ in release {}
                }
                return try await Stub().read(shop, args)
            }
        }
        let command = DelayedRatings(started: started.continuation, release: release.stream)
        let monitor = try Monitor(store: LocalStore(), command: command)
        try monitor.configure(settings)
        let pending = Task { await monitor.selectRegion("US", for: product.id, now: epoch) }
        for await _ in started.stream {}
        await monitor.selectRegion("CN", for: product.id, now: epoch)
        release.continuation.finish()
        await pending.value
        #expect(monitor.feeds["asc:123"]?.region == "CN")
        #expect(monitor.feeds["asc:123"]?.ratings.last?.count == 8)
    }
}

struct FeedTests {
    @Test func replyOnlyAndHistory() {
        var feed = Feed()
        var entry = Review(id: "r", stars: 4, body: "old", date: epoch)
        _ = feed.merge([entry], now: epoch, shop: .play, alerts: .all)
        entry.reply = .published("Thanks")
        #expect(feed.merge([entry], now: epoch, shop: .play, alerts: .all).isEmpty)
        #expect(feed.reviews["r"]?.unread == false)
        let edited = Review(id: "r", stars: 2, body: "new", date: epoch.addingTimeInterval(1))
        #expect(feed.merge([edited, edited], now: epoch, shop: .play, alerts: .low).count == 1)
        let old = Review(id: "old", stars: 1, body: "old", date: epoch)
        #expect(feed.merge([entry, old], now: epoch, shop: .play, alerts: .all, history: true).isEmpty)
        #expect(feed.reviews["r"]?.body == "new")
        #expect(feed.reviews["r"]?.unread == true)
        #expect(feed.reviews["old"]?.unread == false)
    }

    @Test func dailyScoreAndTrend() throws {
        var feed = Feed()
        let today = try Day.parse("2026-12-21")
        let rows = (-100...0).map { Rating(day: Day.offset(today, by: $0), score: 4.923) }
        try feed.update(rows, now: epoch)
        try feed.update([Rating(day: today, score: 4.8666)], now: epoch)
        #expect(feed.ratings.count == 90)
        #expect(feed.trend.count == 30)
        let delta = try #require(feed.delta)
        #expect(abs(delta + 0.0564) < 0.0001)
        #expect(throws: Problem.noData) { try feed.update([], now: epoch) }
        #expect(feed.ratings.last?.score == 4.8666)
    }
}
