import SwiftUI

struct ReviewRow: View {
    let item: InboxItem
    let expanded: Bool
    let respond: (ReplyAction) -> Void
    let select: () -> Void
    private var review: Review { item.review }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: select) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        ReviewStars(stars: review.stars)
                        if review.unread {
                            Circle().fill(.blue).frame(width: 6, height: 6)
                                .accessibilityLabel("未读")
                        }
                        Spacer()
                        Text(review.date, style: .date).font(.caption).foregroundStyle(.secondary)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(expanded ? -180 : 0)).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        if !review.title.isEmpty {
                            Text(verbatim: review.title).font(.system(size: 14, weight: .semibold))
                                .lineLimit(expanded ? nil : 1)
                        }
                        if !review.body.isEmpty {
                            Text(verbatim: review.body).font(.system(size: 13))
                                .lineSpacing(2).lineLimit(expanded ? nil : 2)
                        }
                    }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 5) {
                        Image(systemName: item.shop.icon)
                        Text(item.shop.rawValue)
                        if let region = review.territory { Text(Locale.current.localizedString(forRegionCode: region) ?? region) }
                        if let version = review.version, !version.isEmpty { Text("v" + version) }
                        Spacer()
                        switch review.reply {
                        case .none:
                            if review.draft == nil { Text("未回复") }
                            else { Label("草稿", systemImage: "pencil.line") }
                        case .published: Label("已回复", systemImage: "arrowshape.turn.up.left.fill")
                        case .pending: Text("已提交")
                        case .unknown: Text("回复状态未知")
                        case .unverified: Text("待核实")
                        }
                    }.font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 11)
            }.buttonStyle(PanelButtonStyle(radius: 14))
            if expanded {
                details.padding(.horizontal, 12).padding(.bottom, 11)
            }
        }
        .background(.primary.opacity(expanded ? 0.045 : 0), in: RoundedRectangle(cornerRadius: 15))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch review.reply {
            case .published(let text), .pending(let text):
                Text(verbatim: text).foregroundStyle(.secondary).padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                    .contextMenu { ReplyMenu(shop: item.shop, select: respond) }
            default: EmptyView()
            }
            HStack {
                switch review.reply {
                case .none:
                    Button(review.draft == nil ? "回复" : "继续回复") { respond(.create) }
                case .unverified, .unknown:
                    Button("核实状态") { respond(.create) }
                case .pending:
                    Button("查看状态") { respond(.create) }
                case .published:
                    if review.draft != nil { Button("查看草稿") { respond(.create) } }
                }
                if review.editDraft != nil, review.reply.body != nil {
                    Button("继续修改") { respond(.edit) }
                }
                Button("复制评论", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(review.text, forType: .string)
                }
                Spacer()
                if let link = item.consoleURL {
                    Link("商店后台 ↗", destination: link)
                }
            }.buttonStyle(.borderless).font(.callout)
        }
    }
}
