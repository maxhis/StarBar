import SwiftUI
import Testing
@testable import StarBar

@MainActor
struct PreferencesTests {
    @Test(arguments: [0, 1, 2, 3])
    func switchingTabsKeepsWindowSize(productCount: Int) throws {
        let monitor = try Monitor(store: LocalStore())
        let products = (0..<productCount).map { Product(name: "Sample", apple: String($0 + 1)) }
        try monitor.configure(Configuration(products: products, profile: "example"))
        let sizes = Preferences.Tab.allCases.map { tab in
            NSHostingView(rootView: Preferences(monitor: monitor, initialTab: tab)).fittingSize
        }
        #expect(sizes.allSatisfy { $0 == sizes.first })
    }
}
