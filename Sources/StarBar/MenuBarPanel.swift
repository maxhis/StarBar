import SwiftUI

@MainActor
final class MenuBarPanel: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let window = FloatingPanel()
    private let presentation = Presentation()
    private let monitor: Monitor?

    init(monitor: Monitor?) {
        self.monitor = monitor
        super.init()
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: .leftMouseDown)
        item.button?.setAccessibilityLabel("StarBar")
        if let monitor {
            observeIcon(monitor)
        } else {
            item.button?.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "StarBar")
        }
        window.dismiss = { [weak self] in self?.hide() }
        let host = NSHostingView(rootView: MenuSurface(monitor: monitor, presentation: presentation) { [weak self] in
            self?.hide()
        }.modifier(AppLanguageModifier()))
        host.sizingOptions = []
        window.contentView = host
    }

    private func observeIcon(_ monitor: Monitor) {
        let icon = withObservationTracking {
            monitor.icon
        } onChange: { [weak self, weak monitor] in
            Task { @MainActor in
                if let monitor { self?.observeIcon(monitor) }
            }
        }
        item.button?.image = icon.image
    }

    @objc private func toggle() {
        if presentation.open { hide(); return }
        guard let button = item.button, let bar = button.window, let screen = bar.screen else { return }
        let source = bar.convertToScreen(button.convert(button.bounds, to: nil))
        let height: CGFloat = monitor == nil ? 168 : (monitor?.config.products.isEmpty == true ? 286 : PanelStyle.height)
        let frame = Self.frame(source: source, visible: screen.visibleFrame, height: height)
        presentation.anchor = UnitPoint(x: (source.midX - frame.minX) / frame.width, y: 0)
        window.setFrame(frame, display: false)
        window.ignoresMouseEvents = false
        button.highlight(true)
        window.makeKeyAndOrderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .linear(duration: 0.1) :
                        .spring(duration: 0.34, bounce: 0.14)) {
            presentation.open = true
        }
    }

    // Keep the expansion centred on the actual button even near either screen edge.
    static func frame(source: NSRect, visible: NSRect, height: CGFloat) -> NSRect {
        let top = min(visible.maxY, source.minY) - 6
        let width = PanelStyle.width
        let x = min(max(visible.minX + 8, (source.midX - width / 2).rounded()), visible.maxX - width - 8)
        let h = min(height, top - visible.minY - 8)
        return NSRect(x: x, y: top - h, width: width, height: h)
    }

    func hide() {
        guard presentation.open else { return }
        item.button?.highlight(false)
        window.ignoresMouseEvents = true
        withAnimation(.easeIn(duration: 0.14)) {
            presentation.open = false
        } completion: { [weak self] in
            guard let self, !presentation.open else { return }
            window.orderOut(nil)
        }
    }
}

private final class FloatingPanel: NSPanel {
    var dismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        level = .popUpMenu
        hasShadow = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary]
    }

    override func resignKey() {
        super.resignKey()
        dismiss?()
    }

    override func cancelOperation(_ sender: Any?) { dismiss?() }
}

@MainActor @Observable private final class Presentation {
    var open = false
    var anchor = UnitPoint.top
}

private struct MenuSurface: View {
    let monitor: Monitor?
    let presentation: Presentation
    let dismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        Group {
            if let monitor {
                Panel(monitor: monitor, dismissMenu: dismiss)
            } else {
                VStack(spacing: 20) {
                    Text("Can’t open local data. Check your settings and available disk space.")
                    Button("Quit") { NSApp.terminate(nil) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if opaque {
                shape.fill(.background)
            } else if #available(macOS 26, *) {
                Color.clear.glassEffect(.regular, in: shape)
            } else {
                shape.fill(.regularMaterial).overlay(shape.strokeBorder(.white.opacity(0.25)))
            }
        }
        .scaleEffect(presentation.open || reduceMotion ? 1 : 0.72, anchor: presentation.anchor)
        .opacity(presentation.open ? 1 : 0)
    }
}
