import Foundation
import Testing
@testable import StarBar

private struct Fixture: Command {
    let text: String
    func read(_ shop: Shop, _ args: [String]) async throws -> Data {
        Data(text.utf8)
    }
}

struct StoreTests {
    @Test func storefrontFlags() {
        #expect(Storefront.flag("CN") == "🇨🇳")
        #expect(Storefront.flag("us") == "🇺🇸")
        #expect(Storefront.flag("TR") == "🇹🇷")
        #expect(Storefront.flag("CA") == "🇨🇦")
        #expect(Storefront.flag("") == "🌐")
    }

    @Test func appleRegionsRequirePositiveRatingsAndMatchingApp() async throws {
        let raw = """
        {"appId":123,"byCountry":[
          {"appId":123,"country":"ca","ratingCount":1,"averageRating":5},
          {"appId":123,"country":"JP","ratingCount":0,"averageRating":0},
          {"appId":123,"country":"US","ratingCount":2,"averageRating":4.5}
        ]}
        """
        let apple = AppleStore(command: Fixture(text: raw), profile: "a")
        let scores = try await apple.regionalRatings("123", at: .now)
        #expect(scores.keys.sorted() == ["CA", "US"])
        #expect(scores["US"]?.count == 2)
        await #expect(throws: Problem.format) { try await apple.regionalRatings("456", at: .now) }
    }

    @Test func appleResponseStates() async throws {
        let fields = #""attributes":{"rating":3,"title":"Title","body":"Text","createdDate":"2026-11-12T22:13:35-08:00"}"#
        let raw = """
        {"links":{},"data":[
          {"id":"1",\(fields),"relationships":{"response":{"data":null}}},
          {"id":"2",\(fields),"relationships":{"response":{"data":{"id":"a"}}}},
          {"id":"3",\(fields),"relationships":{"response":{"data":{"id":"b"}}}},
          {"id":"4",\(fields),"relationships":{"response":{"data":{"id":""}}}},
          {"id":"5",\(fields),"relationships":{"response":{"data":{"id":"c"}}}},
          {"id":"6",\(fields)}
        ],"included":[
          {"id":"a","attributes":{"state":"PUBLISHED","responseBody":"A"}},
          {"id":"b","attributes":{"state":"PENDING_PUBLISH","responseBody":"B"}}
        ]}
        """
        let rows = try await AppleStore(command: Fixture(text: raw), profile: "a").reviews("1", known: [])
        #expect(rows.map(\.reply) == [.none, .published("A"), .pending("B"), .none, .unknown, .unknown])
        #expect(rows.filter { Filter.waiting.accepts($0) }.map(\.id) == ["1", "4"])
    }

    @Test func playHistorySkipsStarsAndRetainsIDs() async throws {
        let raw = """
        {"reviews":[
         {"packageName":"pkg","starRating":"1","reviewSubmitDateAndTime":"2024-01-01T00:00:00Z"},
         {"packageName":"pkg","starRating":"5","reviewSubmitDateAndTime":"2024-02-01T00:00:00Z",
          "reviewText":"test","reviewLink":"https://example.org/?reviewId=a-b&key=value",
          "developerReplyText":"okay"}
        ]}
        """
        let store = PlayStore(command: Fixture(text: raw), account: "a", bucket: "bucket")
        let rows = try await store.history("pkg", from: .distantPast, until: .now)
        #expect(rows.map(\.id) == ["a-b"])
        #expect(rows.first?.reply == .published("okay"))
    }

    @Test func playLiveReviewThread() async throws {
        let raw = """
        {"reviews":[{"reviewId":"test","comments":[
        {"userComment":{"starRating":2,"text":"Hello","lastModified":{"seconds":"1780029089"}}},
        {"developerComment":{"text":"Thanks"}}]}]}
        """
        let store = PlayStore(command: Fixture(text: raw), account: "a", bucket: "")
        let reviews = try await store.reviews("pkg")
        #expect(reviews.first?.reply == .published("Thanks"))
        #expect(reviews.first?.territory == nil)
        #expect(reviews.filter { Filter.low.accepts($0) }.count == 1)
    }

    @Test func playCumulativeOnly() async throws {
        let raw = """
        {"rows":[
          {"date":"2026-12-20","packageName":"pkg","totalAverageRating":"4.8666","dailyAverageRating":"0.0"},
          {"date":"2026-12-21","packageName":"pkg","totalAverageRating":"","dailyAverageRating":"5.0"}
        ]}
        """
        let store = PlayStore(command: Fixture(text: raw), account: "a", bucket: "bucket")
        let rows = try await store.ratings("pkg", at: .now)
        #expect(rows.map(\.score) == [4.8666])
        #expect(rows.first?.count == nil)
        await #expect(throws: Problem.format) { try await store.ratings("wrong", at: .now) }
    }

    @Test func eitherStoreCanBeConfiguredIndependently() {
        var apple = Product(apple: "6484265823")
        var play = Product(play: "dev.oio.xbangon")
        #expect(apple.validListings && play.validListings)
        #expect(!apple.valid && !play.valid)
        apple.name = "Custom iOS name"
        play.name = "Custom Android name"
        #expect(Configuration(products: [apple], profile: "apple").problem == nil)
        #expect(Configuration(products: [play], account: "google").problem == nil)
        #expect(apple.shops == [.apple])
        #expect(play.shops == [.play])
    }

    @Test func addingProductsRequiresCompleteDistinctListingsButNotAccounts() {
        var draft = Configuration()
        #expect(draft.productProblem == nil)
        draft.products.append(Product())
        #expect(draft.productProblem != nil)
        draft.products[0].apple = "123"
        #expect(draft.productProblem != nil)
        draft.products[0].name = "A"
        #expect(draft.productProblem == nil)
        #expect(draft.problem != nil)
        draft.products.append(Product(name: "B", apple: "123"))
        #expect(draft.productProblem != nil)
        draft.products[1].apple = "456"
        #expect(draft.productProblem == nil)
        draft.products[0].region = ""
        #expect(draft.productProblem != nil)
        draft.products.removeFirst()
        #expect(draft.productProblem == nil)
    }

    @Test func configurationValidation() {
        let app = Product(name: "A", play: "dev.example.app")
        var config = Configuration(products: [app], account: "example", bucket: "gs://pubsite_prod_example/stats/ratings/")
        #expect(config.bucketName == "pubsite_prod_example")
        #expect(config.problem == nil)
        config.products.append(Product(name: "B", play: app.play))
        #expect(config.problem != nil)
        #expect(!Product(name: "test", apple: "--bad").valid)
    }
}
