import Foundation
import Observation

struct InboxItem: Identifiable, Sendable {
    let product: Product
    let shop: Shop
    let review: Review
    var source: String { product.key(shop) }
    var id: String { source + ":" + review.id }
}

@MainActor @Observable final class Monitor {
    static let commentsInterval: TimeInterval = 900
    private let store: LocalStore
    let command: any Command
    var replyBusy = Set<String>()
    @ObservationIgnored var previews = [String: UUID]()
    private(set) var config: Configuration
    private(set) var feeds: [String: Feed]
    private(set) var refreshing = false
    private var loadingRatings: Set<String> = []
    private(set) var scanningRegions: Set<String> = []
    private(set) var importing = false
    var storageError: String?
    var notify: ([InboxItem]) -> Void = { _ in }
    @ObservationIgnored private var timer: Task<Void, Never>?

    init(store: LocalStore, command: any Command = CLI.shared) throws {
        self.store = store
        self.command = command
        (config, feeds) = try store.load()
    }

    var inbox: [InboxItem] {
        var list = [InboxItem]()
        for product in config.products {
            for shop in product.shops {
                if let feed = feeds[product.key(shop)] {
                    list += feed.reviews.values.map { InboxItem(product: product, shop: shop, review: $0) }
                }
            }
        }
        return list.sorted {
            let a = $0.review.activity ?? $0.review.date
            let b = $1.review.activity ?? $1.review.date
            if a != b { return a > b }
            if $0.review.date != $1.review.date { return $0.review.date > $1.review.date }
            return $0.id < $1.id
        }
    }

    var icon: MenuBarIcon {
        var unread = false
        for feed in feeds.values {
            for review in feed.reviews.values where review.unread {
                if review.stars <= 2 { return .lowRating }
                unread = true
            }
        }
        return unread ? .unread : .allRead
    }

    func configure(_ value: Configuration) throws {
        guard value.problem == nil, !refreshing, !importing, replyBusy.isEmpty else { throw Problem.format }
        var next = [String: Feed]()
        for product in value.products {
            for shop in product.shops {
                let key = product.key(shop)
                var feed = feeds[key] ?? Feed()
                if shop == .apple { feed.selectRegion(product.region) }
                next[key] = feed
            }
        }
        try store.save(next, configuration: value)
        previews.removeAll()
        config = value
        feeds = next
    }

    @discardableResult func commit(_ changes: [String: Feed]) -> Bool {
        do {
            try store.save(changes)
            feeds.merge(changes) { _, new in new }
            storageError = nil
            return true
        } catch {
            storageError = String(appLocalized: "Couldn’t save local data.")
            return false
        }
    }

    func markRead(_ items: [InboxItem]) {
        var updates = [String: Feed]()
        for item in items where item.review.unread {
            let key = item.source
            if updates[key] == nil { updates[key] = feeds[key] }
            updates[key]?.reviews[item.review.id]?.unread = false
        }
        if !updates.isEmpty { commit(updates) }
    }

    @discardableResult
    func saveDraft(_ text: String, for item: InboxItem, editing: Bool = false) -> Bool {
        guard !replyBusy.contains(item.id), var feed = feeds[item.source],
              let row = feed.reviews[item.review.id], row.reply != .unverified else { return false }
        if editing {
            guard row.reply.body != nil, row.matches(item.review) else { return false }
            feed.reviews[row.id]?.editDraft = text == row.reply.body ? nil : text
        } else {
            guard row.reply == .none || text.isEmpty else { return false }
            feed.reviews[row.id]?.draft = text.isEmpty ? nil : text
        }
        previews[item.id] = nil
        return commit([item.source: feed])
    }

    func start() {
        timer?.cancel()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                await self?.refreshRegions()
                let delay = self?.nextDelay() ?? 900
                try? await Task.sleep(for: .seconds(delay), tolerance: .seconds(5))
            }
        }
    }

    private func nextDelay() -> TimeInterval {
        var earliest = Date.distantFuture
        for product in config.products {
            for shop in product.shops {
                guard let feed = feeds[product.key(shop)] else { continue }
                var checks = [(feed.comments, Self.commentsInterval)]
                if shop == .apple || !config.bucketName.isEmpty {
                    checks.append((feed.scores, Self.ratingInterval(shop)))
                }
                for (status, interval) in checks {
                    let next = status.retry ?? status.lastSuccess?.addingTimeInterval(interval) ?? .now
                    earliest = min(earliest, next)
                }
            }
        }
        return max(60, min(900, earliest.timeIntervalSinceNow))
    }

    private static func ratingInterval(_ shop: Shop) -> TimeInterval { shop == .apple ? 21600 : 86400 }

    var canSelectRegion: Bool { !refreshing && !importing && replyBusy.isEmpty }

    func refreshRegions(now: Date = .now) async {
        let apple = AppleStore(command: command, profile: config.profile)
        for product in config.products where !product.apple.isEmpty {
            let key = product.key(.apple)
            guard !Task.isCancelled, let original = feeds[key],
                  original.regionScan?.due(now, interval: 86400) != false,
                  scanningRegions.insert(key).inserted else { continue }
            defer { scanningRegions.remove(key) }
            do {
                var result = try await apple.regionalRatings(product.apple, at: now)
                var empty = Set<String>()
                // A missing row may be a failed storefront lookup. Verify it before hiding it.
                for code in original.ratedRegions where result[code] == nil {
                    var target = product
                    target.region = code
                    do {
                        result[code] = try await apple.ratings(target, at: now).first
                    } catch Problem.noData {
                        empty.insert(code)
                    } catch { continue }
                }
                guard var current = feeds[key] else { continue }
                try current.mergeRegions(result, empty: empty, now: now)
                commit([key: current])
            } catch {
                guard var current = feeds[key] else { continue }
                var scan = current.regionScan ?? SyncState()
                scan.fail(error as? Problem ?? .failed, now: now)
                current.regionScan = scan
                commit([key: current])
            }
        }
    }

    func selectRegion(_ code: String, for id: UUID, now: Date = .now) async {
        guard canSelectRegion, let index = config.products.firstIndex(where: { $0.id == id }),
              !config.products[index].apple.isEmpty, config.products[index].region != code else { return }
        var next = config
        next.products[index].region = code
        do {
            try configure(next)
            storageError = nil
        } catch {
            storageError = String(appLocalized: "Couldn’t save the rating region.")
            return
        }
        let product = next.products[index]
        if let feed = feeds[product.key(.apple)],
           feed.scores.error != nil || feed.scores.due(now, interval: Self.ratingInterval(.apple)) {
            await loadRatings(product, shop: .apple, now: now)
        }
    }

    func loadingAppleRatings(for product: Product) -> Bool {
        loadingRatings.contains(product.key(.apple) + ":" + product.region)
    }

    private func loadRatings(_ product: Product, shop: Shop, now: Date) async {
        let key = product.key(shop)
        let request = key + ":" + (shop == .apple ? product.region : "")
        guard loadingRatings.insert(request).inserted else { return }
        defer { loadingRatings.remove(request) }
        do {
            let batch = try await shop == .apple
                ? AppleStore(command: command, profile: config.profile).ratings(product, at: now)
                : PlayStore(command: command, account: config.account, bucket: config.bucketName).ratings(product.play, at: now)
            guard var current = feeds[key], config.products.contains(product) else { return }
            try current.update(batch, now: now)
            commit([key: current])
        } catch {
            guard var current = feeds[key], config.products.contains(product) else { return }
            if shop == .apple, error as? Problem == .noData { current.markEmpty(product.region) }
            current.scores.fail(error as? Problem ?? .failed, now: now)
            commit([key: current])
        }
    }

    func refresh(force: Bool = false, now: Date = .now) async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        async let apple = sync(.apple, force: force, now: now)
        async let play = sync(.play, force: force, now: now)
        let events = await apple + play
        if !events.isEmpty { notify(events) }
    }

    private func sync(_ shop: Shop, force: Bool, now: Date) async -> [InboxItem] {
        let apple = AppleStore(command: command, profile: config.profile)
        let play = PlayStore(command: command, account: config.account, bucket: config.bucketName)
        var events = [InboxItem]()
        for product in config.products where product.shops.contains(shop) {
            let key = product.key(shop)
            guard let state = feeds[key] else { continue }
            if force || state.comments.due(now, interval: Self.commentsInterval) {
                do {
                    let batch = try await shop == .apple
                        ? apple.reviews(product.apple, known: Set(state.reviews.keys))
                        : play.reviews(product.play)
                    // Re-read after every suspension to preserve edits made while refreshing.
                    var current = feeds[key] ?? state
                    // A single-review check may have finished after this list request started.
                    let fresh = batch.filter { row in
                        guard let before = state.reviews[row.id], let after = current.reviews[row.id] else { return true }
                        return before.responseID == after.responseID && before.matches(after)
                    }
                    let new = current.merge(fresh, now: now, shop: shop, alerts: config.alerts)
                    if commit([key: current]) {
                        events += new.map { InboxItem(product: product, shop: shop, review: $0) }
                    }
                } catch {
                    var current = feeds[key] ?? state
                    current.comments.fail(error as? Problem ?? .failed, now: now)
                    commit([key: current])
                }
            }
            guard shop == .apple || !config.bucketName.isEmpty,
                  force || state.scores.due(now, interval: Self.ratingInterval(shop)) else { continue }
            await loadRatings(product, shop: shop, now: now)
        }
        return events
    }

    func importHistory(from: Date, until: Date = .now) async -> String {
        guard !importing, !config.bucketName.isEmpty else { return String(appLocalized: "Connect a ratings report first.") }
        importing = true
        defer { importing = false }
        let play = PlayStore(command: command, account: config.account, bucket: config.bucketName)
        var messages = [String]()
        for product in config.products where !product.play.isEmpty {
            do {
                let batch = try await play.history(product.play, from: from, until: until)
                let key = product.key(.play)
                guard var current = feeds[key] else { continue }
                let previous = current.reviews.count
                _ = current.merge(batch, now: until, shop: .play, alerts: .off, history: true)
                guard commit([key: current]) else { throw Problem.failed }
                let count = current.reviews.count - previous
                let added = String(appLocalized: "\(count) new reviews")
                messages.append("\(product.name) · \(added)")
            } catch {
                messages.append("\(product.name) · \((error as? Problem ?? .failed).message)")
            }
        }
        return messages.joined(separator: "\n")
    }
}
