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
        Button("修改回复…", systemImage: "pencil") { select(.edit) }
        if shop == .apple {
            Divider()
            Button("删除回复…", systemImage: "trash", role: .destructive) { select(.delete) }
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
    private var confirmTitle: String {
        switch action {
        case .create: "确认公开回复"
        case .edit: "确认修改回复"
        case .delete: "确认删除回复"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action == .delete ? "取消" : (previewing && !busy ? "修改" : "返回"), systemImage: "chevron.left") {
                    if previewing && !busy && action != .delete {
                        previewing = false
                        preview = nil
                        message = nil
                    } else { close() }
                }.disabled(busy && !previewing)
                Spacer()
                if let url = target.consoleURL { Link("商店后台 ↗", destination: url) }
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
                        Text("正在核实评论…").foregroundStyle(.secondary)
                    } else if preview == nil {
                        Button("重新核实", action: checkPreview)
                    } else if readOnly {
                        Text("只读模式").foregroundStyle(.secondary)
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
                    Text("处理中…").foregroundStyle(.secondary)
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
                message = ReplyIssue.changed.rawValue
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
                Text("删除这条开发者回复？").font(.headline)
                content(target.review.reply.body ?? "")
                Text("删除后无法恢复。用户评论会保留。").foregroundStyle(.secondary)
            } else if previewing {
                Divider()
                if action == .edit {
                    Text("原回复").font(.headline)
                    content(target.review.reply.body ?? "").foregroundStyle(.secondary)
                }
                Text(action == .edit ? "修改后" : "公开回复").font(.headline)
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
                Text(action == .edit ? "修改回复" : "回复").font(.headline)
                if readOnly { Text("只读模式，仅可预览").font(.caption).foregroundStyle(.secondary) }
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
            Label("已提交", systemImage: "clock").font(.headline)
            existingReply(body)
        case .published(let body):
            Label("已回复", systemImage: "checkmark.circle").font(.headline)
            existingReply(body)
        case .unknown: Text("回复状态未知").font(.headline)
        case .unverified:
            if !busy { Label("待核实", systemImage: "questionmark.circle").font(.headline) }
            if let change = row.pendingChange {
                Text(change.action == .delete ? "删除回复" : "修改回复").font(.headline)
                content(change.action == .delete ? change.original.body ?? "" : row.editDraft ?? "")
            }
        case .none: EmptyView()
        }
        if !text.isEmpty {
            Text("本地草稿").font(.headline)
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
            Button(editing ? "预览修改" : (readOnly ? "预览回复" : "下一步：确认回复"), action: checkPreview)
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .disabled(unsaved != nil || !ReplyPreview.valid(text, for: target.shop)
                          || (editing && text.trimmed == row.reply.body?.trimmed))
            Spacer()
            if unsaved != nil {
                Button("重新保存") { save(text) }
            } else if editing && row.editDraft != nil {
                Button("放弃修改") { save(row.reply.body ?? "") }
            } else if !editing && row.draft != nil {
                Text("草稿已保存").font(.caption).foregroundStyle(.secondary)
            }
        } else {
            if !text.isEmpty, row.reply != .unverified {
                Button("丢弃草稿", role: .destructive) { save("") }
            }
            Spacer()
            if case .published = row.reply {
                Button("完成", action: close)
            } else {
                Button("重新核实") { perform { try await monitor.verifyReply(for: item) } }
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
        message = stored ? nil : "草稿保存失败"
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        working = true
        message = nil
        Task {
            defer { working = false }
            do { try await action() }
            catch let error as ReplyIssue { message = error.rawValue }
            catch let error as Problem { message = error.rawValue }
            catch { message = "操作失败，请重新核实" }
        }
    }
}
