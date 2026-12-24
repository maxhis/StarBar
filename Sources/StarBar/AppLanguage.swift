import SwiftUI

enum AppLanguage: String {
    case system
    case chinese = "zh-Hans"
    case english = "en"

    static let key = "appLanguage"

    static var current: AppLanguage {
        UserDefaults.standard.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .system
    }

    var locale: Locale {
        guard self != .system else { return .autoupdatingCurrent }
        var components = Locale.Components(locale: .current)
        components.languageComponents = Locale.Language.Components(identifier: rawValue)
        components.languageComponents.region = Locale.current.region
        return Locale(components: components)
    }
}

extension String {
    // Foundation messages (including notifications) don't inherit the SwiftUI locale.
    init(appLocalized resource: LocalizedStringResource) {
        var resource = resource
        resource.locale = AppLanguage.current.locale
        self.init(localized: resource)
    }
}

struct AppLanguageModifier: ViewModifier {
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system

    func body(content: Content) -> some View {
        content
            .environment(\.locale, language.locale)
            .id(language)
    }
}
