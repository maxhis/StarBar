import SwiftUI
import UserNotifications

// A Settings-only scene can open at launch on macOS 15 and later.
// SceneBuilder cannot express an availability branch with an else clause.
@main
enum StarBarApp {
    @MainActor static func main() {
        if #available(macOS 15, *) {
            MenuApp.main()
        } else {
            SonomaMenuApp.main()
        }
    }
}

@available(macOS 15, *)
private struct MenuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene { delegate.preferences.defaultLaunchBehavior(.suppressed) }
}

private struct SonomaMenuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene { delegate.preferences }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private let monitor = try? Monitor(store: .disk())
    private var menu: MenuBarPanel?
    private var detail: NSWindow?

    var preferences: some Scene {
        Settings {
            if let monitor {
                Preferences(monitor: monitor)
                    .modifier(AppLanguageModifier())
                    .onAppear { self.menu?.hide() }
            }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu = MenuBarPanel(monitor: monitor)
        guard let monitor else { return }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wake),
            name: NSWorkspace.didWakeNotification, object: nil)
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
            monitor.notify = { [weak self] events in self?.post(events) }
        }
        monitor.start()
    }

    @objc private func wake() {
        Task { await monitor?.refresh() }
    }

    private func post(_ events: [InboxItem]) {
        guard let first = events.first else { return }
        let content = UNMutableNotificationContent()
        if events.count == 1 {
            content.title = "\(first.product.name) · \(first.shop.rawValue) · \(ReviewStars.description(first.review.stars))"
            content.body = String(first.review.text.prefix(160))
        } else {
            let low = events.filter { $0.review.stars <= 2 }.count
            content.title = String(appLocalized: "\(events.count) reviews updated")
            content.body = low > 0 ? String(appLocalized: "\(low) reviews with 1 or 2 stars") : String(appLocalized: "View the latest reviews")
        }
        content.userInfo = ["items": events.prefix(30).map(\.id)]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse) async {
        let ids = response.notification.request.content.userInfo["items"] as? [String] ?? []
        await show(ids)
    }

    private func show(_ ids: [String]) {
        guard let monitor else { return }
        let items = monitor.inbox.filter { ids.contains($0.id) }
        if items.count == 1 { monitor.markRead(items) }
        let window = detail ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable],
                                        backing: .buffered, defer: false)
        window.title = "StarBar"
        window.isReleasedWhenClosed = false
        let panel = Panel(monitor: monitor, focus: items.map(\.id))
            .modifier(AppLanguageModifier())
            .frame(width: PanelStyle.width, height: PanelStyle.height)
            .background(Color(nsColor: .windowBackgroundColor))
        let host = NSHostingView(rootView: panel)
        window.contentView = host
        window.setContentSize(host.fittingSize)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        detail = window
    }
}
