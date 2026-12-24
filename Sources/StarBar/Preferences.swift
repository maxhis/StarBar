import SwiftUI
import ServiceManagement
import UserNotifications

struct Preferences: View {
    private enum Tab: String, CaseIterable {
        case apps = "应用", accounts = "数据源", general = "通用"

        var symbol: String {
            switch self {
            case .apps: "square.grid.2x2.fill"
            case .accounts: "externaldrive.connected.to.line.below.fill"
            case .general: "gearshape.fill"
            }
        }
    }

    let monitor: Monitor
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var active = Tab.apps
    @State private var addedID: UUID?
    @State private var detecting = false
    @State private var draft: Configuration
    @State private var manualNames = Set<UUID>()
    @State private var detection = [Shop: Result<String, Problem>]()
    @State private var historyStart = Calendar.current.date(byAdding: .month, value: -2, to: Date()) ?? Date()
    @State private var imported = ""
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var permission = UNAuthorizationStatus.notDetermined
    @State private var error: String?
    @State private var confirmRemoval = false

    init(monitor: Monitor) {
        self.monitor = monitor
        _draft = State(initialValue: monitor.config)
    }

    var body: some View {
        VStack(spacing: 15) {
            PanelSegments(values: Tab.allCases, selection: $active, height: 34) { tab in
                Label(tab.rawValue, systemImage: tab.symbol)
            }
            .background {
                if #available(macOS 26, *), !opaque {
                    Color.clear.glassEffect(.regular, in: Capsule())
                } else {
                    Capsule().fill(.background)
                }
            }
            Group {
                switch active {
                case .apps: apps
                case .accounts: accounts
                case .general: general
                }
            }
            footer
        }
        .padding(18)
        .frame(width: 536)
        .background {
            LinearGradient(colors: [PanelStyle.gold.opacity(0.075), .clear, PanelStyle.jade.opacity(0.07)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .navigationTitle("StarBar 设置")
        .onChange(of: monitor.config.products) { previous, current in
            // Preserve unsaved edits if a region changes in the menu bar.
            for index in draft.products.indices {
                let edited = draft.products[index]
                if let old = previous.first(where: { $0.id == edited.id }),
                   let new = current.first(where: { $0.id == edited.id }),
                   edited.apple == new.apple, edited.region == old.region, old.region != new.region {
                    draft.products[index].region = new.region
                }
            }
        }
        .alert("移除应用及本地缓存？", isPresented: $confirmRemoval) {
            Button("取消", role: .cancel) { }
            Button("移除", role: .destructive) { save() }
        } message: { Text("移除或替换商店标识会清除对应的本地评论与评分记录。") }
        .task {
            draft = monitor.config
            manualNames.removeAll()
            if draft.products.isEmpty { draft.products.append(Product()) }
            await detect()
            if Bundle.main.bundleIdentifier != nil {
                permission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if active == .apps {
                Button {
                    guard draft.productProblem == nil else { return }
                    let product = Product()
                    draft.products.append(product)
                    addedID = product.id
                } label: {
                    Label("添加应用", systemImage: "plus").fontWeight(.medium)
                        .padding(.horizontal, 12).frame(height: 32)
                }
                .buttonStyle(PanelButtonStyle()).panelSurface(radius: 16)
                .disabled(draft.productProblem != nil)
            }
            if let hint = error ?? draft.problem {
                Text(hint).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button {
                draft = monitor.config
                dismiss()
            } label: {
                Text("取消").frame(width: 62, height: 32)
            }
            .buttonStyle(PanelButtonStyle()).panelSurface(radius: 16)
            .keyboardShortcut(.cancelAction)
            Button {
                if monitor.config.products.contains(where: { product in
                    product.shops.contains { shop in !draft.products.contains { $0.key(shop) == product.key(shop) } }
                }) {
                    confirmRemoval = true
                } else { save() }
            } label: {
                Text("保存").fontWeight(.semibold).frame(width: 62, height: 32)
                    .foregroundStyle(scheme == .dark ? Color.black : .white)
                    .background(scheme == .dark ? Color.white : Color(white: 0.15), in: Capsule())
            }
            .buttonStyle(PanelButtonStyle())
            .keyboardShortcut(.defaultAction)
            .disabled(draft.problem != nil || monitor.refreshing || monitor.importing || !monitor.replyBusy.isEmpty)
        }
        .font(.system(size: 13))
    }

    private var apps: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 12) {
                    ForEach($draft.products) { $product in
                        let id = product.id
                        let saved = monitor.config.products.first { $0.id == id }
                        let listing = saved == nil && !manualNames.contains(id) ? StoreListing(product) : nil
                        AppFields(product: $product, saved: saved, automatic: listing != nil) {
                            if saved == nil { manualNames.insert(id) }
                        } remove: {
                            draft.products.removeAll { $0.id == id }
                            manualNames.remove(id)
                        }
                        .id(id)
                        .onChange(of: listing) { _, source in
                            if source != nil { product.name = "" }
                        }
                        .task(id: listing) {
                            guard let listing, product.validListings else { return }
                            await fillName(for: id, from: listing)
                        }
                    }
                    if draft.products.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "star.fill").font(.largeTitle).foregroundStyle(PanelStyle.gold.gradient)
                            Text("暂无应用").foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, minHeight: 160).panelSurface()
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: draft.products.count > 1 ? AppFields.height * 2 + 12 : AppFields.height)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .onChange(of: addedID) { _, id in
                if let id {
                    withAnimation(reduceMotion ? nil : PanelStyle.motion) { proxy.scrollTo(id, anchor: .bottom) }
                }
            }
        }
    }

    private func fillName(for id: UUID, from listing: StoreListing) async {
        do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
        guard draft.products.first(where: { $0.id == id })?.name.isEmpty == true,
              let name = await listing.name(), !Task.isCancelled,
              !manualNames.contains(id), !monitor.config.products.contains(where: { $0.id == id }),
              let index = draft.products.firstIndex(where: { $0.id == id }),
              StoreListing(draft.products[index]) == listing, draft.products[index].name.isEmpty else { return }
        draft.products[index].name = name
    }

    private var accounts: some View {
        VStack(spacing: 12) {
            VStack(spacing: 10) {
                HStack {
                    Text("本机账号").font(.headline)
                    Spacer()
                    if detecting { ProgressView().controlSize(.small) }
                    Button("重新检测", systemImage: "arrow.clockwise") { Task { await detect() } }
                        .buttonStyle(.borderless).disabled(detecting)
                }
                ForEach(Shop.allCases, id: \.self) { shop in
                    accountField(shop, account: shop == .apple ? $draft.profile : $draft.account)
                }
            }
            .padding(16).panelSurface()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Google Play 报表").font(.headline)
                    Text("可选").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Text("存储桶").frame(width: 112, alignment: .leading)
                    TextField("存储桶", text: $draft.bucket, prompt: Text("gs://…/stats/ratings/")).settingsField()
                }
                Text("填写 Play Console 下载报告页的 Cloud Storage URI。保存后可导入历史评论，默认标为已读。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    DatePicker("导入起始日期", selection: $historyStart, in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.compact)
                    Spacer()
                    if monitor.importing { ProgressView().controlSize(.small) }
                    Button("导入历史评论") {
                        Task {
                            imported = ""
                            imported = await monitor.importHistory(from: Day.local(historyStart))
                        }
                    }.buttonStyle(.borderless)
                    .disabled(monitor.importing || draft != monitor.config || draft.bucketName.isEmpty ||
                               !draft.products.contains { !$0.play.isEmpty })
                }
                if !imported.isEmpty { Text(imported).font(.caption).foregroundStyle(.secondary) }
            }
            .padding(16).panelSurface()
        }
    }

    private func accountField(_ shop: Shop, account: Binding<String>) -> some View {
        let match = (try? detection[shop]?.get()) == account.wrappedValue.trimmed
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                StoreLabel(shop: shop, title: shop.tool + " 账号")
                HStack {
                    TextField(shop.tool + " 账号", text: account, prompt: Text("账号名称"))
                    if match {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(PanelStyle.jade)
                            .accessibilityLabel("与本机默认账号一致").help("与本机默认账号一致")
                    }
                }.settingsField()
            }
            if !match, let result = detection[shop] {
                Group {
                    switch result {
                    case .success(let name): Text("本机默认账号：\(name)").foregroundStyle(.secondary)
                    case .failure(let error): Text(error.rawValue).foregroundStyle(.red)
                    }
                }.font(.caption).padding(.leading, 120).textSelection(.enabled)
            }
        }
    }

    private var general: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("评论通知", systemImage: "bell.fill")
                        .labelStyle(SettingsLabelStyle(color: PanelStyle.gold))
                    Spacer()
                    PanelSegments(values: Alerts.allCases, selection: $draft.alerts) { Text($0.rawValue) }
                        .frame(width: 292)
                }
                if permission == .notDetermined {
                    Button("允许系统通知") {
                        Task {
                            do {
                                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                                permission = granted ? .authorized : .denied
                            } catch { self.error = "通知授权失败" }
                        }
                    }.buttonStyle(.borderless).padding(.leading, 40)
                } else if permission == .denied {
                    Link("在系统设置中开启通知", destination: URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                        .padding(.leading, 40)
                }
            }
            .padding(16).panelSurface()
            HStack {
                Label("登录时启动", systemImage: "power")
                    .labelStyle(SettingsLabelStyle(color: PanelStyle.jade))
                Spacer()
                Toggle("登录时启动", isOn: $login).labelsHidden().toggleStyle(.switch)
            }
            .padding(16).panelSurface()
        }
    }

    private func detect() async {
        guard !detecting else { return }
        detecting = true
        defer { detecting = false }
        for shop in Shop.allCases {
            do {
                let name = try await CLI.shared.defaultAccount(shop)
                detection[shop] = .success(name)
                if shop == .apple && draft.profile.isEmpty { draft.profile = name }
                if shop == .play && draft.account.isEmpty { draft.account = name }
            } catch {
                detection[shop] = .failure(error as? Problem ?? .failed)
            }
        }
    }

    private func save() {
        do {
            draft.account = draft.account.trimmed
            draft.profile = draft.profile.trimmed
            draft.bucket = draft.bucketName
            if login && SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            } else if !login && SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
            try monitor.configure(draft)
            error = nil
            dismiss()
            Task {
                await monitor.refresh(force: true)
                await monitor.refreshRegions()
            }
        } catch { self.error = "保存失败，请检查登录项和本地存储。" }
    }
}

private struct AppFields: View {
    static let height: CGFloat = 160
    @Binding var product: Product
    let saved: Product?
    let automatic: Bool
    let editName: () -> Void
    let remove: () -> Void
    @State private var icon: NSImage?

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(nsImage: icon ?? AppIcon.placeholder)
                    .resizable().frame(width: 30, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 7)).accessibilityHidden(true)
                TextField("应用名称", text: Binding(
                    get: { product.name },
                    set: { name in editName(); product.name = name }
                ), prompt: Text(automatic ? "应用名称 · 自动获取或手动填写" : "应用名称"))
                .textFieldStyle(.plain).font(.system(size: 15, weight: .semibold))
                .help("编辑应用名称")
                Button(role: .destructive, action: remove) {
                    Image(systemName: "trash").frame(width: 30, height: 30)
                }.buttonStyle(PanelButtonStyle()).foregroundStyle(.secondary)
                    .accessibilityLabel("移除应用").help("移除应用")
            }
            HStack {
                StoreLabel(shop: .apple, title: "Apple App ID")
                TextField("Apple App ID", text: $product.apple, prompt: Text("数字 ID")).settingsField()
                if !product.apple.isEmpty {
                    Text("评分地区").font(.system(size: 12, weight: .medium)).padding(.leading, 5)
                    TextField("评分地区", text: $product.region, prompt: Text("CN / US"))
                        .settingsField().frame(width: 76)
                        .onChange(of: product.region) { product.region = product.region.uppercased() }
                }
            }
            HStack {
                StoreLabel(shop: .play, title: "Google Play")
                TextField("Google Play", text: $product.play, prompt: Text("Android 包名")).settingsField()
            }
        }
        .padding(.horizontal, 16).frame(height: Self.height).panelSurface()
        .task(id: saved?.iconKey) {
            guard let saved, let data = await AppIcon.load(for: saved), !Task.isCancelled else { return }
            icon = NSImage(data: data)
        }
    }
}

private struct StoreLabel: View {
    let shop: Shop
    let title: String

    var body: some View {
        Label(title, systemImage: shop.icon)
            .labelStyle(SettingsLabelStyle(color: shop == .apple ? PanelStyle.gold : PanelStyle.jade, size: 24))
            .frame(width: 112, alignment: .leading)
    }
}

private struct SettingsLabelStyle: LabelStyle {
    let color: Color
    var size: CGFloat = 32

    func makeBody(configuration: LabelStyleConfiguration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.font(.system(size: size * 0.46, weight: .medium))
                .frame(width: size, height: size)
                .background(color.opacity(0.19), in: RoundedRectangle(cornerRadius: size * 0.32))
            configuration.title.font(.system(size: 12, weight: .medium))
        }
    }
}

private extension View {
    func settingsField() -> some View {
        textFieldStyle(.plain).padding(.horizontal, 10).frame(height: 32)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
    }
}
