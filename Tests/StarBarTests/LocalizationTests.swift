import Foundation
import Testing
@testable import StarBar

struct LocalizationTests {
    @Test func languageSelectionKeepsTheSystemRegion() {
        #expect(AppLanguage.system.locale == Locale.autoupdatingCurrent)
        #expect(AppLanguage.english.locale.language.languageCode == "en")
        #expect(AppLanguage.chinese.locale.language.script == "Hans")
        #expect(AppLanguage.english.locale.region == Locale.current.region)
        #expect(AppLanguage.chinese.locale.region == Locale.current.region)
    }

    @Test func existingNotificationPreferencesKeepTheirStoredValues() throws {
        for (value, expected) in [("仅一至二星", Alerts.low), ("全部评论", .all), ("关闭", .off)] {
            let data = try JSONEncoder().encode(value)
            let saved = try JSONDecoder().decode(Alerts.self, from: data)
            #expect(saved == expected)
            #expect(try JSONEncoder().encode(saved) == data)
        }
    }

    @Test func cachedErrorsUseTheCurrentLanguage() throws {
        let json = Data(#"{"error":"请求超时","failures":1,"gap":false}"#.utf8)
        let saved = try JSONDecoder().decode(SyncState.self, from: json)
        #expect(saved.errorMessage == String(localized: "Request timed out."))
        #expect(saved.error == "请求超时")
        #expect(SyncState().errorMessage == nil)
    }
}
