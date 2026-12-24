import SwiftUI

struct ReviewRow: View {
    @Environment(\.locale) private var locale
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
                                .accessibilityLabel("Unread")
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
                        if let region = review.territory { Text(locale.localizedString(forRegionCode: region) ?? region) }
                        if let version = review.version, !version.isEmpty { Text("v" + version) }
                        Spacer()
                        switch review.reply {
                        case .none:
                            if review.draft == nil { Text("Unanswered") }
                            else { Label("Draft", systemImage: "pencil.line") }
                        case .published: Label("Replied", systemImage: "arrowshape.turn.up.left.fill")
                        case .pending: Text("Submitted")
                        case .unknown: Text("Reply status unknown")
                        case .unverified: Text("Unverified")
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
                    Button(review.draft == nil ? String(appLocalized: "Reply") : String(appLocalized: "Resume Reply")) { respond(.create) }
                case .unverified, .unknown:
                    Button("Verify Status") { respond(.create) }
                case .pending:
                    Button("View Status") { respond(.create) }
                case .published:
                    if review.draft != nil { Button("View Draft") { respond(.create) } }
                }
                if review.editDraft != nil, review.reply.body != nil {
                    Button("Resume Edit") { respond(.edit) }
                }
                Button("Copy Review", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(review.text, forType: .string)
                }
                Spacer()
                if let link = item.consoleURL {
                    Link("Console ↗", destination: link)
                }
            }.buttonStyle(.borderless).font(.callout)
        }
    }
}
