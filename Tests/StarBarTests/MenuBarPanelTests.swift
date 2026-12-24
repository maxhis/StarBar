import AppKit
import Testing
@testable import StarBar

@MainActor
struct MenuBarPanelTests {
    @Test func anchorsToButtonOnSecondaryDisplay() {
        let screen = NSRect(x: -1440, y: 100, width: 1440, height: 780)
        let button = NSRect(x: -812, y: 883, width: 24, height: 24)
        let frame = MenuBarPanel.frame(source: button, visible: screen, height: PanelStyle.height)
        #expect(frame.midX == button.midX)
        #expect(frame.maxY < screen.maxY)
        #expect(frame.height == PanelStyle.height)
    }

    @Test(arguments: [0, 776])
    func staysInsideShortScreenAtEitherEdge(x: Int) {
        let screen = NSRect(x: 0, y: 50, width: 800, height: 480)
        let button = NSRect(x: x, y: 530, width: 24, height: 24)
        let frame = MenuBarPanel.frame(source: button, visible: screen, height: PanelStyle.height)
        #expect(screen.contains(frame))
        #expect(frame.minX <= button.midX && button.midX <= frame.maxX)
        #expect(frame.width == PanelStyle.width)
        #expect(frame.height > 400)
    }
}
