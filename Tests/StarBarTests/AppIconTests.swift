import Foundation
import Testing
@testable import StarBar

struct AppIconTests {
    @Test func appleNameUsesOnlyTheRequestedApp() {
        let data = Data(#"{"results":[{"trackId":12,"trackName":"One"},{"trackId":34,"trackName":"另一个应用"}]}"#.utf8)
        #expect(StoreListing.appleApp(data, id: "34")?.trackName == "另一个应用")
        #expect(StoreListing.appleApp(data, id: "56") == nil)
    }

    @Test func playNameUsesMatchingPackageAndDecodesEscapes() {
        let data = Data(#"""
        <title>Different title - Apps on Google Play</title>
        <script type="application/ld+json" nonce="abc">
        {"name":" A \u0026 B ","url":"https://play.google.com/store/apps/details/app?id\u003dtest.demo\u0026hl\u003den"}
        </script>
        """#.utf8)
        #expect(StoreListing.playName(data, package: "test.demo") == "A & B")
        #expect(StoreListing.playName(data, package: "test.demo2") == nil)
        #expect(StoreListing.playName(Data(), package: "test.demo") == nil)
    }

    @Test func appleMatchesTheConfiguredStoreID() {
        let lookup = Data(#"""
        {"results":[
            {"trackId":1,"artworkUrl100":"https://images.mzstatic.com/one.png"},
            {"trackId":2,"artworkUrl100":"https://images.mzstatic.com/two.png"},
            {"trackId":3,"artworkUrl100":"https://images.mzstatic.com.invalid/three.png"}
        ]}
        """#.utf8)
        #expect(AppIcon.appleURL(lookup, id: "2")?.lastPathComponent == "two.png")
        #expect(AppIcon.appleURL(lookup, id: "3") == nil)
        #expect(AppIcon.appleURL(lookup, id: "4") == nil)
    }

    @Test func playRequestsSmallArtworkAndToleratesMissingMetadata() {
        let page = Data(#"<meta property="og:image" content="https://play-lh.googleusercontent.com/abc-DE_f=s0-br30">"#.utf8)
        #expect(AppIcon.playURL(page)?.absoluteString == "https://play-lh.googleusercontent.com/abc-DE_f=s100")
        #expect(AppIcon.playURL(Data("<html></html>".utf8)) == nil)
    }
}
