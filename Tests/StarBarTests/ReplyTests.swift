import Foundation
import Testing
@testable import StarBar

private struct NoNetwork: Command {
    func read(_ shop: Shop, _ args: [String]) async throws -> Data {
        throw Problem.failed
    }
}

@MainActor
struct ReplyTests {
    let product = Product(name: "Demo", apple: "123", play: "dev.example.demo")

    private func seed(_ store: LocalStore) throws {
        let row = Review(id: "abc", stars: 4, body: "Original", date: .now)
        let feed = Feed(reviews: [row.id: row])
        let settings = Configuration(products: [product], profile: "apple-demo", account: "play-demo")
        try store.save([product.key(.apple): feed, product.key(.play): feed], configuration: settings)
    }

    @Test func draftSurvivesRestartAndDoesNotLeakBetweenShops() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Monitor.store")
        let store = try LocalStore(url: url)
        try seed(store)
        let monitor = try Monitor(store: store, command: NoNetwork())
        let item = try #require(monitor.inbox.first { $0.shop == .play })
        monitor.saveDraft("Draft\nmessage", for: item)
        let next = try Monitor(store: LocalStore(url: url), command: NoNetwork())
        #expect(next.inbox.first(where: { $0.shop == .play })?.review.draft == "Draft\nmessage")
        #expect(next.inbox.first(where: { $0.shop == .apple })?.review.draft == nil)
        #expect(next.inbox.allSatisfy { !$0.review.unread })
    }
}

private actor SimulatedStore: Command {
    var deliveries = [[String]]()
    var replyText: String?
    var responseID = "r"
    func replaceID() { responseID = "new-id" }

    enum Behavior { case timeout, denied, accepted, normal, readError, inconsistent }
    var behavior = Behavior.normal
    var readFailures: [Problem] = []
    var playReads = 0
    func failReads(_ failures: [Problem]) { readFailures = failures }
    func set(_ value: Behavior) { behavior = value }

    func post(_ reply: ReplyPreview) async throws -> Data {
        deliveries.append(reply.arguments)
        switch behavior {
        case .timeout: throw Problem.timeout
        case .denied: throw Problem.auth
        case .accepted: return Data(#"{"data":{"id":"123"}}"#.utf8)
        default: break
        }
        replyText = reply.action == .delete ? nil : reply.text
        return Data("{}".utf8)
    }
    var body = "Original"
    var stars = 4
    var unknown = false

    func change(body: String = "Original", stars: Int = 4, reply: String? = nil, unknown: Bool = false) {
        self.body = body
        self.stars = stars
        self.replyText = reply
        self.unknown = unknown
    }

    func read(_ shop: Shop, _ args: [String]) throws -> Data {
        if behavior == .readError { throw Problem.failed }
        if shop == .apple {
            if args == ["--profile", "apple-demo", "reviews", "view", "--id", "abc"] {
                let relation = behavior == .inconsistent ? #""relationships":{"response":{"data":{"id":"existing"}}},"# : ""
                return Data("""
                    {"data":{"id":"abc",\(relation)"attributes":{"createdDate":"2026-05-29T04:31:29Z",
                    "rating":\(stars),"title":"","body":"\(body)"}}}
                    """.utf8)
            }
            if args == ["--profile", "apple-demo", "reviews", "response", "for-review", "--review-id", "abc"] {
                if unknown { return Data(#"{"data":{"id":"r","attributes":{"state":"OTHER"}}}"#.utf8) }
                if let replyText {
                    return Data("""
                        {"data":{"type":"customerReviewResponses","id":"\(responseID)",
                        "attributes":{"state":"PENDING_PUBLISH","responseBody":"\(replyText)"}}}
                        """.utf8)
                }
                return Data(#"{"data":{"type":"","id":"","attributes":{"responseBody":""}}}"#.utf8)
            }
        } else if args == ["reviews", "view", "abc", "--account", "play-demo", "--package", "dev.example.demo",
                           "--timeout", "6s"] {
            playReads += 1
            if !readFailures.isEmpty { throw readFailures.removeFirst() }
            let reply = replyText.map { ",{\"developerComment\":{\"text\":\"\($0)\"}}" } ?? ""
            return Data("""
                {"reviewId":"abc","comments":[{"userComment":{"starRating":\(stars),
                "text":"\(body)","lastModified":{"seconds":"1780029089"}}}\(reply)]}
                """.utf8)
        }
        throw Problem.failed
    }
}

extension ReplyTests {
    @Test(arguments: Shop.allCases)
    func singleReviewReadsCurrentState(_ shop: Shop) async throws {
        let remote = SimulatedStore()
        func fetch() async throws -> Review {
            if shop == .apple {
                return try await AppleStore(command: remote, profile: "apple-demo").review("abc")
            }
            return try await PlayStore(command: remote, account: "play-demo", bucket: "").review("abc", package: product.play)
        }
        let original = try await fetch()
        #expect(original.reply == .none)
        await remote.change(body: "Updated", stars: 2, reply: "Hello")
        let latest = try await fetch()
        #expect(latest.body == "Updated")
        #expect(latest.stars == 2)
        #expect(latest.reply == (shop == .apple ? .pending("Hello") : .published("Hello")))
    }
}

extension ReplyTests {
    @Test(arguments: Shop.allCases)
    func previewIsReadOnlyAndOneConfirmationPublishesOnce(_ shop: Shop) async throws {
        let store = try LocalStore()
        try seed(store)
        let remote = SimulatedStore()
        let monitor = try Monitor(store: store, command: remote)
        let item = try #require(monitor.inbox.first { $0.shop == shop })
        monitor.saveDraft("  Thanks!  ", for: item)
        let preview = try await monitor.prepareReply(for: item)
        #expect(await remote.deliveries.isEmpty)
        #expect(preview.text == "Thanks!")
        try await monitor.confirmReply(preview)
        await #expect(throws: ReplyIssue.self) { try await monitor.confirmReply(preview) }
        let expected = shop == .apple
            ? ["--profile", "apple-demo", "reviews", "respond", "--review-id", "abc", "--response", "Thanks!"]
            : ["reviews", "reply", "--account", "play-demo", "--package", "dev.example.demo", "--review-id", "abc", "--reply=Thanks!", "--retry", "0"]
        #expect(await remote.deliveries == [expected])
        let final = try #require(monitor.inbox.first { $0.id == item.id }?.review)
        #expect(final.reply == (shop == .apple ? .pending("Thanks!") : .published("Thanks!")))
        #expect(final.draft == nil)
        #expect(!Filter.waiting.accepts(final))
    }
}

extension ReplyTests {
    private func start(_ shop: Shop, _ remote: SimulatedStore) throws -> (LocalStore, Monitor, InboxItem) {
        let store = try LocalStore()
        try seed(store)
        let monitor = try Monitor(store: store, command: remote)
        let item = try #require(monitor.inbox.first { $0.shop == shop })
        #expect(monitor.saveDraft("Thanks", for: item))
        return (store, monitor, item)
    }

    @Test(arguments: Shop.allCases)
    func changedDuringConfirmation(_ shop: Shop) async throws {
        let remote = SimulatedStore()
        let (_, monitor, item) = try start(shop, remote)
        let preview = try await monitor.prepareReply(for: item)
        await remote.change(stars: 2)
        await #expect(throws: ReplyIssue.changed) { try await monitor.confirmReply(preview) }
        let updated = try #require(monitor.inbox.first { $0.id == item.id })
        #expect(updated.review.stars == 2 && updated.review.unread)
        let next = try await monitor.prepareReply(for: updated)
        await remote.change(stars: 2, reply: "Another reply")
        await #expect(throws: ReplyIssue.changed) { try await monitor.confirmReply(next) }
        #expect(monitor.feeds[item.source]?.reviews["abc"]?.draft == "Thanks")
        #expect(!monitor.saveDraft("Overwrite", for: updated))
        #expect(await remote.deliveries.isEmpty)
    }

    @Test func unavailableStateAndStalePreviewBlockSubmission() async throws {
        let remote = SimulatedStore()
        let (_, monitor, item) = try start(.apple, remote)
        let preview = try await monitor.prepareReply(for: item)
        monitor.saveDraft("New draft", for: item)
        await #expect(throws: ReplyIssue.expired) { try await monitor.confirmReply(preview) }
        await remote.set(.readError)
        await #expect(throws: Problem.failed) { try await monitor.prepareReply(for: item) }
        await remote.set(.normal)
        await remote.change(unknown: true)
        await #expect(throws: ReplyIssue.unknown) { try await monitor.prepareReply(for: item) }
        #expect(monitor.feeds[item.source]?.reviews["abc"]?.draft == "New draft")
        #expect(await remote.deliveries.isEmpty)
    }

    @Test(arguments: Shop.allCases)
    func timeoutSurvivesRestartAndOnlyAllowsVerification(_ shop: Shop) async throws {
        let remote = SimulatedStore()
        let (store, monitor, item) = try start(shop, remote)
        let preview = try await monitor.prepareReply(for: item)
        await remote.set(.timeout)
        await #expect(throws: ReplyIssue.uncertain) { try await monitor.confirmReply(preview) }
        let next = try Monitor(store: store, command: remote)
        await #expect(throws: ReplyIssue.uncertain) { try await next.verifyReply(for: item) }
        await #expect(throws: ReplyIssue.changed) { try await next.prepareReply(for: item) }
        #expect(next.feeds[item.source]?.reviews["abc"]?.draft == "Thanks")
        await remote.change(reply: "Thanks")
        try await next.verifyReply(for: item)
        #expect(next.feeds[item.source]?.reviews["abc"]?.draft == nil)
        #expect(await remote.deliveries.count == 1)
    }

    @Test func denialPreservesDraftAndReceiptSurvivesDelayedRead() async throws {
        let remote = SimulatedStore()
        let (_, monitor, item) = try start(.apple, remote)
        let preview = try await monitor.prepareReply(for: item)
        await remote.set(.denied)
        await #expect(throws: Problem.auth) { try await monitor.confirmReply(preview) }
        #expect(monitor.feeds[item.source]?.reviews["abc"]?.draft == "Thanks")
        await remote.set(.accepted)
        let next = try await monitor.prepareReply(for: item)
        try await monitor.confirmReply(next)
        let row = try #require(monitor.feeds[item.source]?.reviews["abc"])
        #expect(row.reply == .pending("Thanks"))
        #expect(row.draft == nil)
    }

    @Test func replyLength() {
        let full = String(repeating: "好", count: 350)
        #expect(!ReplyPreview.valid("\n  ", for: .apple))
        #expect(ReplyPreview.valid(full, for: .play))
        #expect(!ReplyPreview.valid(full + "!", for: .play))
        #expect(ReplyPreview.valid(full + "!", for: .apple))
    }
}

extension ReplyTests {
    @Test func distinguishRefusalFromUnknownOutcome() {
        let denied = Data("Error: reviews respond failed: FORBIDDEN_ERROR: Access denied".utf8)
        #expect(CLI.postFailure(.apple, status: 1, output: Data(), diagnostic: denied) == .auth)
        let invalid = Data(#"{"error":{"code":"INVALID_ARGUMENT"}}"#.utf8)
        let ambiguous = Data(#"{"error":{"code":"API_ERROR"}}"#.utf8)
        #expect(CLI.postFailure(.play, status: 30, output: invalid, diagnostic: Data()) == .rejected)
        #expect(CLI.postFailure(.play, status: 30, output: ambiguous, diagnostic: Data()) == .failed)
        #expect(CLI.postFailure(.play, status: 50, output: Data(), diagnostic: Data()) == .failed)
    }

    @Test func malformedOrMismatchedReceiptIsNotProofOfSuccess() async throws {
        let remote = SimulatedStore()
        let (_, monitor, item) = try start(.play, remote)
        let preview = try await monitor.prepareReply(for: item)
        #expect(!preview.accepted(Data(#"{"result":{"replyText":"different"}}"#.utf8)))
        #expect(preview.accepted(Data(#"{"result":{"replyText":"Thanks"}}"#.utf8)))
        #expect(!preview.accepted(Data("{}".utf8)))
        var next = monitor.config
        next.account = "new-account"
        try monitor.configure(next)
        await #expect(throws: ReplyIssue.expired) { try await monitor.confirmReply(preview) }
        #expect(await remote.deliveries.isEmpty)
    }
}

extension ReplyTests {
    @Test func contradictoryAppleStateCannotBePreviewed() async throws {
        let remote = SimulatedStore()
        let (_, monitor, item) = try start(.apple, remote)
        await remote.set(.inconsistent)
        await #expect(throws: ReplyIssue.unknown) { try await monitor.prepareReply(for: item) }
        #expect(await remote.deliveries.isEmpty)
    }

    @Test func concurrentConfirmationsCanOnlyPostOnce() async throws {
        let remote = SimulatedStore()
        let (_, monitor, item) = try start(.play, remote)
        let preview = try await monitor.prepareReply(for: item)
        let a = Task { try? await monitor.confirmReply(preview) }
        let b = Task { try? await monitor.confirmReply(preview) }
        let successes = await [a.value, b.value].compactMap { $0 }.count
        #expect(successes == 1)
        #expect(await remote.deliveries.count == 1)
    }
}

extension ReplyTests {
    @Test(arguments: [Problem.timeout, .network])
    func playPreviewRecoversFromOneTransientReadFailure(_ failure: Problem) async throws {
        let remote = SimulatedStore()
        let (_, monitor, item) = try start(.play, remote)
        await remote.failReads([failure])
        let preview = try await monitor.prepareReply(for: item)
        #expect(preview.text == "Thanks")
        #expect(await remote.playReads == 2)
        #expect(await remote.deliveries.isEmpty)
    }

    @Test func playPreviewStopsAfterTwoTimeoutsAndNeverRetriesAuth() async throws {
        let remote = SimulatedStore()
        let (_, monitor, item) = try start(.play, remote)
        await remote.failReads([.timeout, .timeout])
        await #expect(throws: Problem.timeout) { try await monitor.prepareReply(for: item) }
        #expect(await remote.playReads == 2)
        #expect(monitor.replyBusy.isEmpty)
        #expect(monitor.feeds[item.source]?.reviews[item.review.id]?.draft == "Thanks")
        #expect(monitor.previews[item.id] == nil)
        await remote.failReads([.auth])
        await #expect(throws: Problem.auth) { try await monitor.prepareReply(for: item) }
        #expect(await remote.playReads == 3)
        #expect(await remote.deliveries.isEmpty)
    }
}

extension ReplyTests {
    private func existing(_ shop: Shop, _ remote: SimulatedStore) async throws -> (LocalStore, Monitor, InboxItem) {
        let store = try LocalStore()
        try seed(store)
        let monitor = try Monitor(store: store, command: remote)
        await remote.change(reply: "Old")
        let initial = try #require(monitor.inbox.first { $0.shop == shop })
        try await monitor.verifyReply(for: initial)
        let item = try #require(monitor.inbox.first { $0.shop == shop })
        return (store, monitor, item)
    }

    @Test(arguments: Shop.allCases)
    func editsRequireConfirmationAndUseTheOriginalReview(_ shop: Shop) async throws {
        let remote = SimulatedStore()
        let (_, monitor, item) = try await existing(shop, remote)
        #expect(monitor.saveDraft("Old", for: item, editing: true))
        await #expect(throws: ReplyIssue.invalid) { try await monitor.prepareReply(for: item, action: .edit) }
        #expect(monitor.saveDraft("Updated", for: item, editing: true))
        let preview = try await monitor.prepareReply(for: item, action: .edit)
        #expect(await remote.deliveries.isEmpty)
        try await monitor.confirmReply(preview)
        let expected = shop == .apple
            ? ["--profile", "apple-demo", "reviews", "respond", "--review-id", "abc", "--response", "Updated"]
            : ["reviews", "reply", "--account", "play-demo", "--package", "dev.example.demo", "--review-id", "abc", "--reply=Updated", "--retry", "0"]
        #expect(await remote.deliveries == [expected])
        let updated = try #require(monitor.feeds[item.source]?.reviews["abc"])
        #expect(updated.reply == (shop == .apple ? .pending("Updated") : .published("Updated")))
        #expect(updated.editDraft == nil)
    }
}

extension ReplyTests {
    @Test func onlyAppleCanDeleteAndItUsesTheResponseID() async throws {
        let remote = SimulatedStore()
        let (_, monitor, item) = try await existing(.apple, remote)
        let preview = try await monitor.prepareReply(for: item, action: .delete)
        #expect(await remote.deliveries.isEmpty)
        try await monitor.confirmReply(preview)
        await #expect(throws: ReplyIssue.expired) { try await monitor.confirmReply(preview) }
        #expect(await remote.deliveries == [["--profile", "apple-demo", "reviews", "response", "delete", "--id", "r", "--confirm"]])
        let original = try #require(monitor.feeds[item.source]?.reviews["abc"])
        #expect(original.body == "Original" && original.reply == .none && original.responseID == nil)
        #expect(Filter.waiting.accepts(original))
        let play = SimulatedStore()
        let (_, google, other) = try await existing(.play, play)
        await #expect(throws: Problem.blocked) { try await google.prepareReply(for: other, action: .delete) }
        #expect(await play.deliveries.isEmpty)
    }

    @Test(arguments: [ReplyAction.edit, .delete])
    func changingAppleResponseIdInvalidatesConfirmation(_ action: ReplyAction) async throws {
        let remote = SimulatedStore()
        let (_, monitor, item) = try await existing(.apple, remote)
        monitor.saveDraft("Updated", for: item, editing: true)
        let preview = try await monitor.prepareReply(for: item, action: action)
        await remote.replaceID()
        await #expect(throws: ReplyIssue.changed) { try await monitor.confirmReply(preview) }
        #expect(await remote.deliveries.isEmpty)
    }

    @Test(arguments: [ReplyAction.edit, .delete])
    func uncertainChangesOnlyRecheckAfterRestart(_ action: ReplyAction) async throws {
        let remote = SimulatedStore()
        let (store, monitor, item) = try await existing(.apple, remote)
        if action == .edit { monitor.saveDraft("Updated", for: item, editing: true) }
        let preview = try await monitor.prepareReply(for: item, action: action)
        await remote.set(.timeout)
        await #expect(throws: ReplyIssue.uncertain) { try await monitor.confirmReply(preview) }
        let next = try Monitor(store: store, command: remote)
        await #expect(throws: ReplyIssue.uncertain) { try await next.verifyReply(for: item) }
        await remote.change(reply: action == .edit ? "Updated" : nil)
        try await next.verifyReply(for: item)
        let row = try #require(next.feeds[item.source]?.reviews["abc"])
        #expect(row.reply == (action == .edit ? .pending("Updated") : .none))
        #expect(await remote.deliveries.count == 1)
    }
}

extension ReplyTests {
    @Test(arguments: Shop.allCases)
    func editRejectsRemoteChangesAndPreservesTheDraft(_ shop: Shop) async throws {
        let remote = SimulatedStore()
        let (_, monitor, item) = try await existing(shop, remote)
        monitor.saveDraft("Updated", for: item, editing: true)
        let preview = try await monitor.prepareReply(for: item, action: .edit)
        await remote.change(reply: "From console")
        await #expect(throws: ReplyIssue.changed) { try await monitor.confirmReply(preview) }
        let row = try #require(monitor.feeds[item.source]?.reviews["abc"])
        #expect(row.reply.body == "From console" && row.editDraft == "Updated")
        #expect(await remote.deliveries.isEmpty)
    }

    @Test(arguments: [ReplyAction.edit, .delete])
    func explicitRefusalRestoresExistingResponse(_ action: ReplyAction) async throws {
        let remote = SimulatedStore()
        let (store, monitor, item) = try await existing(.apple, remote)
        monitor.saveDraft("Proposed", for: item, editing: true)
        let preview = try await monitor.prepareReply(for: item, action: action)
        await remote.set(.denied)
        await #expect(throws: Problem.auth) { try await monitor.confirmReply(preview) }
        let next = try Monitor(store: store, command: remote)
        let row = try #require(next.feeds[item.source]?.reviews["abc"])
        #expect(row.reply == .pending("Old"))
        #expect(row.editDraft == "Proposed" && row.pendingChange == nil)
        #expect(row.responseID == "r")
    }

    @Test func deletionMustNotTargetAReplacementAfterTimeout() async throws {
        let remote = SimulatedStore()
        let (_, monitor, item) = try await existing(.apple, remote)
        let preview = try await monitor.prepareReply(for: item, action: .delete)
        await remote.set(.timeout)
        await #expect(throws: ReplyIssue.uncertain) { try await monitor.confirmReply(preview) }
        await remote.replaceID()
        await remote.change(reply: "Replacement")
        await #expect(throws: ReplyIssue.changed) { try await monitor.verifyReply(for: item) }
        let row = try #require(monitor.feeds[item.source]?.reviews["abc"])
        #expect(row.reply.body == "Replacement" && row.responseID == "new-id")
        #expect(await remote.deliveries.count == 1)
    }
}
