import SwiftUI

extension InboxItem {
    var consoleURL: URL? {
        URL(string: shop == .apple
            ? "https://appstoreconnect.apple.com/apps/\(product.apple)/distribution/ratingsResponses"
            : "https://play.google.com/console/")
    }
}

struct ReplyMenu: View {
    let shop: Shop
    let select: (ReplyAction) -> Void

    var body: some View {
        Button("Edit Reply…", systemImage: "pencil") { select(.edit) }
        if shop == .apple {
            Divider()
            Button("Delete Reply…", systemImage: "trash", role: .destructive) { select(.delete) }
        }
    }
}

struct ReplyEditor: View {
    let monitor: Monitor
    @State var target: InboxItem
    @State var action: ReplyAction = .create
    let close: () -> Void
    @State private var previewing = false
    @State private var preview: ReplyPreview?
    @State private var message: String?
    @State private var unsaved: String?
    @State private var working = false

    private var row: Review { monitor.feeds[target.source]?.reviews[target.review.id] ?? target.review }
    private var item: InboxItem { InboxItem(product: target.product, shop: target.shop, review: row) }
    private var busy: Bool { working || monitor.replyBusy.contains(target.id) }
    private var text: String {
        if action == .edit { return unsaved ?? row.editDraft ?? target.review.reply.body ?? "" }
        return unsaved ?? row.draft ?? ""
    }
    private var readOnly: Bool { CLI.readOnly(target.shop) }
    private var canEdit: Bool {
        action == .edit ? row.reply.body != nil : action == .create && row.reply == .none
    }
    private var backTitle: String {
        if action == .delete { return String(appLocalized: "Cancel") }
        return previewing && !busy ? String(appLocalized: "Edit") : String(appLocalized: "Back")
    }
    private var previewTitle: String {
        if action == .edit { return String(appLocalized: "Preview Changes") }
        return readOnly ? String(appLocalized: "Preview Reply") : String(appLocalized: "Review Reply")
    }
    private var confirmTitle: String {
        switch action {
        case .create: String(appLocalized: "Post Public Reply")
        case .edit: String(appLocalized: "Update Reply")
        case .delete: String(appLocalized: "Confirm Deletion")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(backTitle, systemImage: "chevron.left") {
                    if previewing && !busy && action != .delete {
                        previewing = false
                        preview = nil
                        message = nil
                    } else { close() }
                }.disabled(busy && !previewing)
                Spacer()
                if let url = target.consoleURL { Link("Console ↗", destination: url) }
            }.buttonStyle(.borderless).padding(.horizontal, 16).padding(.vertical, 12)
            ViewThatFits(in: .vertical) {
                reviewContent.fixedSize(horizontal: false, vertical: true)
                ScrollView { reviewContent }
            }
            if !previewing, canEdit {
                editor
            }
            Spacer(minLength: 0)
            if let message {
                Text(message).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.top, 10)
            }
            HStack {
                if previewing {
                    if busy {
                        ProgressView().controlSize(.small)
                        Text("Checking review…").foregroundStyle(.secondary)
                    } else if preview == nil {
                        Button("Check Again", action: checkPreview)
                    } else if readOnly {
                        Text("Read-only").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(confirmTitle, role: action == .delete ? .destructive : nil) {
                        guard let preview, !readOnly else { return }
                        previewing = false
                        self.preview = nil
                        perform {
                            do {
                                try await monitor.confirmReply(preview)
                                action = .create
                                if preview.action == .delete { close() }
                            } catch {
                                if action == .delete || !row.matches(preview.item.review) { action = .create }
                                throw error
                            }
                        }
                    }.buttonStyle(.borderedProminent)
                        .tint(action == .delete ? .red : .accentColor)
                        .disabled(busy || preview == nil || readOnly)
                } else if busy {
                    ProgressView().controlSize(.small)
                    Text("Working…").foregroundStyle(.secondary)
                } else {
                    actions
                }
            }.frame(maxWidth: .infinity).padding(.horizontal, 16).padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .panelSurface(radius: 21)
        .padding(10)
        .task(id: action) {
            if action == .delete && !previewing { checkPreview() }
        }
        .onChange(of: row) {
            guard !busy, previewing || action != .create else { return }
            let changed = preview.map { row.proposedText($0.action) != $0.text } ?? false
            if changed || !row.matches(preview?.item.review ?? target.review) {
                action = .create
                previewing = false
                self.preview = nil
                message = ReplyIssue.changed.message
            }
        }
    }

    private var reviewContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(target.product.name).font(.headline)
                Spacer()
                Label(target.shop.rawValue, systemImage: target.shop.icon).foregroundStyle(.secondary)
            }
            HStack {
                ReviewStars(stars: row.stars)
                Text(row.date, style: .date).foregroundStyle(.secondary)
            }.font(.callout)
            VStack(alignment: .leading, spacing: 4) {
                if !row.title.isEmpty { content(row.title).font(.headline) }
                if !row.body.isEmpty { content(row.body).lineSpacing(2) }
            }.textSelection(.enabled)
            if action == .delete {
                Divider()
                Text("Delete this reply?").font(.headline)
                content(target.review.reply.body ?? "")
                Text("This can’t be undone. The review will remain.").foregroundStyle(.secondary)
            } else if previewing {
                Divider()
                if action == .edit {
                    Text("Original Reply").font(.headline)
                    content(target.review.reply.body ?? "").foregroundStyle(.secondary)
                }
                Text(action == .edit ? String(appLocalized: "Updated Reply") : String(appLocalized: "Public Reply")).font(.headline)
                content(preview?.text ?? text.trimmed)
            } else if row.reply != .none && action != .edit {
                status
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
    }

    private func content(_ value: String) -> some View {
        Text(verbatim: value).fixedSize(horizontal: false, vertical: true)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(action == .edit ? String(appLocalized: "Edit Reply") : String(appLocalized: "Reply")).font(.headline)
                if readOnly { Text("Read-only · Preview only").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                if target.shop == .play {
                    let length = text.trimmed.count
                    Text("\(length) / 350").monospacedDigit().font(.caption)
                        .foregroundStyle(length > 350 ? Color.red : .secondary)
                }
            }
            TextEditor(text: Binding(get: { text }, set: save))
                .font(.body).scrollContentBackground(.hidden).padding(10).frame(minHeight: 116, maxHeight: 210)
                .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(.primary.opacity(0.10)))
                .disabled(busy)
        }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 14)
    }

    @ViewBuilder private var status: some View {
        Divider()
        switch row.reply {
        case .pending(let body):
            Label("Submitted", systemImage: "clock").font(.headline)
            existingReply(body)
        case .published(let body):
            Label("Replied", systemImage: "checkmark.circle").font(.headline)
            existingReply(body)
        case .unknown: Text("Reply status unknown").font(.headline)
        case .unverified:
            if !busy { Label("Unverified", systemImage: "questionmark.circle").font(.headline) }
            if let change = row.pendingChange {
                Text(change.action == .delete ? String(appLocalized: "Delete Reply") : String(appLocalized: "Edit Reply")).font(.headline)
                content(change.action == .delete ? change.original.body ?? "" : row.editDraft ?? "")
            }
        case .none: EmptyView()
        }
        if !text.isEmpty {
            Text("Local Draft").font(.headline)
            content(text).textSelection(.enabled)
        }
    }

    private func existingReply(_ body: String) -> some View {
        content(body).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            .contextMenu {
                ReplyMenu(shop: item.shop) { choice in
                    target = item
                    message = nil
                    unsaved = nil
                    action = choice
                }.disabled(busy)
            }
    }

    @ViewBuilder private var actions: some View {
        if canEdit {
            let editing = action == .edit
            Button(previewTitle, action: checkPreview)
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .disabled(unsaved != nil || !ReplyPreview.valid(text, for: target.shop)
                          || (editing && text.trimmed == row.reply.body?.trimmed))
            Spacer()
            if unsaved != nil {
                Button("Retry Save") { save(text) }
            } else if editing && row.editDraft != nil {
                Button("Discard Changes") { save(row.reply.body ?? "") }
            } else if !editing && row.draft != nil {
                Text("Draft saved").font(.caption).foregroundStyle(.secondary)
            }
        } else {
            if !text.isEmpty, row.reply != .unverified {
                Button("Discard Draft", role: .destructive) { save("") }
            }
            Spacer()
            if case .published = row.reply {
                Button("Done", action: close)
            } else {
                Button("Check Again") { perform { try await monitor.verifyReply(for: item) } }
            }
        }
    }

    private func checkPreview() {
        guard !busy else { return }
        let selected = action == .create ? item : target
        let requested = action
        previewing = true
        perform {
            do {
                preview = try await monitor.prepareReply(for: selected, action: requested)
            } catch {
                if error is ReplyIssue {
                    previewing = false
                    action = .create
                }
                throw error
            }
        }
    }

    private func save(_ value: String) {
        let stored = monitor.saveDraft(value, for: target, editing: action == .edit)
        unsaved = stored ? nil : value
        message = stored ? nil : String(appLocalized: "Couldn’t save the draft.")
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        working = true
        message = nil
        Task {
            defer { working = false }
            do { try await action() }
            catch let error as ReplyIssue { message = error.message }
            catch let error as Problem { message = error.message }
            catch { message = String(appLocalized: "Something went wrong. Check the reply status again.") }
        }
    }
}
