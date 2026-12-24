import SwiftUI

enum Filter: CaseIterable {
    case all, unread, low, waiting

    var title: String {
        switch self {
        case .all: String(appLocalized: "All")
        case .unread: String(appLocalized: "Unread")
        case .low: String(appLocalized: "Low Ratings")
        case .waiting: String(appLocalized: "Unanswered")
        }
    }

    func items(in list: [InboxItem], product: UUID, focus: [String], expanded: String?) -> [InboxItem] {
        list.filter {
            (focus.isEmpty || focus.contains($0.id)) &&
            product == $0.product.id &&
            (accepts($0.review) || expanded == $0.id)
        }
    }

    func accepts(_ review: Review) -> Bool {
        switch self {
        case .all: true
        case .unread: review.unread
        case .low: review.stars <= 2
        case .waiting: review.reply == .none
        }
    }
}

struct Panel: View {
    let monitor: Monitor
    let dismissMenu: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selected: UUID?
    @State private var icons: [String: NSImage] = [:]
    @State private var filter = Filter.all
    @State private var expanded: String?
    @State private var replyingTo: (item: InboxItem, action: ReplyAction)?
    @State private var focus: [String]
    @Environment(\.openSettings) private var openSettings

    init(monitor: Monitor, focus: [String] = [], dismissMenu: @escaping () -> Void = {}) {
        self.monitor = monitor
        self.dismissMenu = dismissMenu
        let target = focus.first.flatMap { id in monitor.inbox.first { $0.id == id }?.product.id }
        _selected = State(initialValue: target ?? monitor.config.products.first?.id)
        _focus = State(initialValue: focus)
        _expanded = State(initialValue: focus.count == 1 ? focus[0] : nil)
    }

    var body: some View {
        Group {
            if let route = replyingTo, monitor.config.products.contains(route.item.product) {
                ReplyEditor(monitor: monitor, target: route.item, action: route.action) {
                    if filter == .waiting { expanded = nil }
                    replyingTo = nil
                }
                .id(route.item.id)
                .transition(.opacity.combined(with: .offset(x: reduceMotion ? 0 : 24)))
            } else {
                inboxPanel
            }
        }
        .animation(reduceMotion ? nil : PanelStyle.motion, value: replyingTo != nil)
    }

    private var inboxPanel: some View {
        let active = monitor.config.products.first { $0.id == selected } ?? monitor.config.products.first
        let items = active.map {
            filter.items(in: monitor.inbox, product: $0.id, focus: focus, expanded: expanded)
        } ?? []
        return VStack(spacing: 0) {
            toolbar
            if let product = active {
                GeometryReader { proxy in
                    ScrollView {
                        VStack(spacing: 10) {
                            Ratings(product: product, monitor: monitor)
                                .id(product.id)
                            if let message = monitor.storageError { Text(message).foregroundStyle(.red) }
                            if !focus.isEmpty {
                                Button("Show All Reviews") { focus = []; expanded = nil }
                            }
                            reviewList(items, minimumHeight: max(0, proxy.size.height - 114))
                        }
                    }
                    .scrollIndicators(.hidden)
                    .clipShape(RoundedRectangle(cornerRadius: 21))
                }
                .padding(.horizontal, 10)
                .id(product.id)
                footer(items)
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 46)).foregroundStyle(PanelStyle.gold.gradient)
                    Text("Add Your First App").font(.title3.bold())
                    Button("Open Settings", action: settings).buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .panelSurface(radius: 21).padding([.horizontal, .bottom], 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: monitor.config.products.map(\.iconKey)) {
            for product in monitor.config.products {
                if let data = await AppIcon.load(for: product), !Task.isCancelled {
                    icons[product.iconKey] = AppIcon.thumbnail(data)
                }
                if Task.isCancelled { return }
            }
        }
        .onChange(of: selected) { expanded = nil; focus = [] }
        .onChange(of: filter) { expanded = nil }
        .onChange(of: monitor.config.products.map(\.id)) { _, products in
            if !products.contains(where: { $0 == selected }) { selected = products.first }
            expanded = nil
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            ProductPicker(products: monitor.config.products, icons: icons, selection: $selected)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                if monitor.refreshing {
                    ProgressView().controlSize(.small).frame(width: 34, height: 34)
                } else {
                    PanelIconButton(title: String(appLocalized: "Refresh"), symbol: "arrow.clockwise") {
                        Task { await monitor.refresh(force: true) }
                    }.keyboardShortcut("r")
                }
                PanelIconButton(title: String(appLocalized: "Settings"), symbol: "gearshape", action: settings)
                    .keyboardShortcut(",")
            }.padding(.horizontal, 2).panelSurface(radius: 17)
        }
        .padding(.horizontal, 14).frame(height: 62)
    }

    private func reviewList(_ items: [InboxItem], minimumHeight: CGFloat) -> some View {
        VStack(spacing: 4) {
            PanelSegments(values: Filter.allCases, selection: $filter) { Text($0.title) }
            if items.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: filter == .unread ? "checkmark.circle" : "tray")
                        .font(.system(size: 28, weight: .light))
                    Text(filter == .unread ? String(appLocalized: "No unread reviews") : String(appLocalized: "No reviews yet"))
                }.foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: max(138, minimumHeight - 57))
            }
            LazyVStack(spacing: 1) {
                ForEach(items) { item in
                    ReviewRow(item: item, expanded: expanded == item.id, respond: { replyingTo = (item, $0) }) {
                        withAnimation(reduceMotion ? nil : PanelStyle.motion) {
                            if expanded == item.id { expanded = nil }
                            else {
                                expanded = item.id
                                monitor.markRead([item])
                            }
                        }
                    }
                }
            }.id(filter)
        }
        .padding(7).frame(minHeight: minimumHeight, alignment: .top).panelSurface(radius: 21)
    }

    private func footer(_ items: [InboxItem]) -> some View {
        let unread = items.filter(\.review.unread)
        return HStack {
            Button {
                withAnimation(reduceMotion ? nil : PanelStyle.motion) {
                    monitor.markRead(unread)
                    expanded = nil
                }
            } label: {
                Label(unread.isEmpty ? String(appLocalized: "All read") : String(appLocalized: "Mark All as Read (\(unread.count))"),
                      systemImage: "checkmark.circle")
                    .padding(.horizontal, 9).frame(height: 28)
            }
            .buttonStyle(PanelButtonStyle()).disabled(unread.isEmpty)
            Spacer()
            PanelIconButton(title: String(appLocalized: "Quit StarBar"), symbol: "power") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 13).frame(height: 43)
    }

    private func settings() {
        dismissMenu()
        NSApp.activate(ignoringOtherApps: true)
        openSettings()
    }
}
