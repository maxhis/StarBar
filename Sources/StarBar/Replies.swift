import Foundation

enum ReplyIssue: Error {
    case busy, invalid, changed, expired, unknown, storage, uncertain

    var message: String {
        switch self {
        case .busy: String(appLocalized: "This review is already being processed.")
        case .invalid: String(appLocalized: "Check the reply text and length.")
        case .changed: String(appLocalized: "The review or reply has changed. Check the latest version.")
        case .expired: String(appLocalized: "The reply or account has changed. Confirm again.")
        case .unknown: String(appLocalized: "Couldn’t verify the reply status. Check again.")
        case .storage: String(appLocalized: "Couldn’t save locally. The operation stopped.")
        case .uncertain: String(appLocalized: "Submission unconfirmed. Check the status before trying again.")
        }
    }
}

enum ReplyAction: String, Codable, Sendable {
    case create, edit, delete
}

struct PendingReplyChange: Codable, Equatable, Sendable {
    let action: ReplyAction
    let original: Reply
}

struct ReplyPreview: Identifiable, Sendable {
    let id = UUID()
    let item: InboxItem
    let action: ReplyAction
    let account: String
    let text: String

    fileprivate init(item: InboxItem, action: ReplyAction, account: String, text: String) {
        self.item = item
        self.action = action
        self.account = account
        self.text = text
    }

    static func valid(_ text: String, for shop: Shop) -> Bool {
        !text.trimmed.isEmpty && !text.contains("\0") && (shop != .play || text.trimmed.count <= 350)
    }

    var arguments: [String] {
        if action == .delete {
            guard item.shop == .apple, let id = item.review.responseID, !id.trimmed.isEmpty else { return [] }
            return ["--profile", account, "reviews", "response", "delete", "--id", id, "--confirm"]
        }
        return switch item.shop {
        case .apple:
            ["--profile", account, "reviews", "respond", "--review-id", item.review.id, "--response", text]
        case .play:
            ["reviews", "reply", "--account", account, "--package", item.product.play,
             "--review-id", item.review.id, "--reply=\(text)", "--retry", "0"]
        }
    }

    func accepted(_ data: Data) -> Bool {
        struct Apple: Decodable {
            struct Response: Decodable { let id: String }
            let data: Response
        }
        struct Google: Decodable {
            struct Result: Decodable { let replyText: String }
            let result: Result
        }
        switch item.shop {
        case .apple: return (try? JSONDecoder().decode(Apple.self, from: data).data.id.isEmpty) == false
        case .play: return (try? JSONDecoder().decode(Google.self, from: data).result.replyText) == text
        }
    }
}

extension Review {
    func matches(_ expected: Review) -> Bool {
        sameContent(as: expected) && reply == expected.reply &&
            (expected.responseID == nil || responseID == expected.responseID)
    }

    func proposedText(_ action: ReplyAction) -> String {
        switch action {
        case .create: draft?.trimmed ?? ""
        case .edit: editDraft?.trimmed ?? ""
        case .delete: ""
        }
    }

    mutating func keepSubmission(from old: Review, direct: Bool = false) {
        editDraft = old.editDraft
        if let change = old.pendingChange {
            // A stale read of the previous reply cannot establish that a write failed.
            let confirmed = change.action == .delete
                ? direct && reply == .none
                : reply.body != nil && reply.body?.trimmed == editDraft?.trimmed
            if confirmed {
                editDraft = nil
            } else {
                pendingChange = change
                reply = .unverified
                responseID = old.responseID
            }
            return
        }
        switch (old.reply, reply) {
        case (.unverified, .none), (.pending, .none), (.unverified, .unknown), (.pending, .unknown):
            reply = old.reply
            responseID = old.responseID
        case (.unverified, .published(let text)), (.unverified, .pending(let text)):
            if draft?.trimmed == text.trimmed { draft = nil }
        default: break
        }
    }
}

extension Monitor {
    private func current(_ item: InboxItem) throws -> Review {
        guard config.products.contains(item.product),
              let review = feeds[item.source]?.reviews[item.review.id] else { throw ReplyIssue.expired }
        return review
    }

    private func saveReview(_ row: Review, for item: InboxItem) throws {
        guard var feed = feeds[item.source] else { throw ReplyIssue.expired }
        feed.reviews[item.review.id] = row
        guard commit([item.source: feed]) else { throw ReplyIssue.storage }
    }

    private func loadLatest(_ item: InboxItem, validating: Bool = false) async throws -> Review {
        let before = try current(item)
        var latest: Review
        switch item.shop {
        case .apple:
            latest = try await AppleStore(command: command, profile: config.profile).review(item.review.id)
        case .play:
            latest = try await PlayStore(command: command, account: config.account, bucket: config.bucketName)
                .review(item.review.id, package: item.product.play)
        }
        let old = try current(item)
        guard old.matches(before) else { throw ReplyIssue.changed }
        let changed = !latest.sameContent(as: old)
        latest.draft = old.draft
        latest.unread = changed || old.unread
        latest.activity = changed ? .now : old.activity
        // A different response has replaced the target while the result was uncertain.
        if let change = old.pendingChange, let body = latest.reply.body,
           latest.responseID != old.responseID || body != change.original.body,
           change.action != .edit || body.trimmed != old.editDraft?.trimmed {
            latest.editDraft = old.editDraft
            try saveReview(latest, for: item)
            throw ReplyIssue.changed
        }
        let remote = latest.reply
        latest.keepSubmission(from: old, direct: true)
        try saveReview(latest, for: item)
        if validating && remote != latest.reply { throw ReplyIssue.changed }
        return latest
    }

    private func validate(_ item: InboxItem, action: ReplyAction) async throws -> Review {
        let cached = try current(item)
        guard cached.matches(item.review) else { throw ReplyIssue.changed }
        switch action {
        case .create:
            guard cached.reply == .none else { throw ReplyIssue.changed }
        case .edit:
            guard let previous = cached.reply.body else { throw ReplyIssue.changed }
            guard cached.proposedText(action) != previous.trimmed else { throw ReplyIssue.invalid }
        case .delete:
            guard item.shop == .apple else { throw Problem.blocked }
            guard cached.reply.body != nil else { throw ReplyIssue.changed }
        }
        if action != .delete && !ReplyPreview.valid(cached.proposedText(action), for: item.shop) {
            throw ReplyIssue.invalid
        }
        let latest = try await loadLatest(item, validating: true)
        guard latest.reply != .unknown else { throw ReplyIssue.unknown }
        guard latest.matches(cached) else { throw ReplyIssue.changed }
        if action != .create && item.shop == .apple && latest.responseID?.trimmed.isEmpty != false {
            throw ReplyIssue.unknown
        }
        return latest
    }

    func prepareReply(for item: InboxItem, action: ReplyAction = .create) async throws -> ReplyPreview {
        guard replyBusy.insert(item.id).inserted else { throw ReplyIssue.busy }
        defer { replyBusy.remove(item.id) }
        previews[item.id] = nil
        let row = try await validate(item, action: action)
        let checked = InboxItem(product: item.product, shop: item.shop, review: row)
        let account = item.shop == .apple ? config.profile : config.account
        let preview = ReplyPreview(item: checked, action: action, account: account, text: row.proposedText(action))
        previews[item.id] = preview.id
        return preview
    }

    func confirmReply(_ preview: ReplyPreview) async throws {
        let item = preview.item
        guard previews[item.id] == preview.id else { throw ReplyIssue.expired }
        guard replyBusy.insert(item.id).inserted else { throw ReplyIssue.busy }
        defer { replyBusy.remove(item.id) }
        previews[item.id] = nil
        // A second read catches changes while the confirmation was on screen.
        var row = try await validate(item, action: preview.action)
        guard row.proposedText(preview.action) == preview.text else { throw ReplyIssue.expired }
        // Persist before crossing the process boundary, even if the app is quit mid-request.
        if preview.action != .create {
            row.pendingChange = PendingReplyChange(action: preview.action, original: row.reply)
        }
        row.reply = .unverified
        try saveReview(row, for: item)
        let result: Data
        do {
            result = try await command.post(preview)
        } catch let error as Problem where [.blocked, .missing, .auth, .rejected].contains(error) {
            var current = try current(item)
            if current.reply == .unverified {
                current.reply = item.review.reply
                current.pendingChange = nil
                try saveReview(current, for: item)
            }
            throw error
        } catch {
            throw ReplyIssue.uncertain
        }
        if preview.action == .create && preview.accepted(result) {
            var current = try current(item)
            if current.reply == .unverified {
                current.reply = .pending(preview.text)
                current.draft = nil
                try saveReview(current, for: item)
            }
        }
        do { _ = try await loadLatest(item) }
        catch ReplyIssue.changed { throw ReplyIssue.changed }
        catch { /* Keep the persisted receipt or unverified state for later checks. */ }
        if try current(item).reply == .unverified { throw ReplyIssue.uncertain }
    }

    func verifyReply(for item: InboxItem) async throws {
        guard replyBusy.insert(item.id).inserted else { throw ReplyIssue.busy }
        defer { replyBusy.remove(item.id) }
        previews[item.id] = nil
        switch try await loadLatest(item).reply {
        case .unverified: throw ReplyIssue.uncertain
        case .unknown: throw ReplyIssue.unknown
        default: break
        }
    }
}
