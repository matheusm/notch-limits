import AppKit
import Foundation
import Testing
@testable import NotchLimits

@Suite("Workstation tools")
struct CatalogWorkstationTests {
    @Test func browserAndShortcutsRoutesPreserveLiteralInput() throws {
        let text = "a+b & ç/你好"
        for url in [WorkstationRoute.search(text), WorkstationRoute.translate(text, to: .pt), WorkstationRoute.shortcut(text)] {
            let url = try #require(url)
            let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            #expect(parts.queryItems?.contains { $0.value == text } == true)
            #expect(parts.percentEncodedQuery?.contains("%2B") == true)
        }
        #expect(WorkstationRoute.search(" ") == nil)
        #expect(WorkstationRoute.shortcut(" ") == nil)
        #expect(WorkstationRoute.translate(text, to: .pt)?.host == "translate.google.com")
        #expect(WorkstationRoute.shortcut(text)?.scheme == "shortcuts")
    }

    @Test func customActionsAndFavoritesRoundTripAndRemoveTogether() throws {
        let snippet = try #require(WorkstationAction.custom(kind: .snippet, title: " Welcome ", value: " Hello\n"))
        var library = WorkstationLibrary()
        library.save(snippet)
        library.toggleFavorite(snippet)
        let restored = WorkstationLibrary(data: library.data)
        #expect(restored.favorites == [snippet])
        #expect(restored.actions.first?.title == "Welcome")
        #expect(restored.actions.first?.value == " Hello\n")
        library.remove(snippet)
        #expect(library.actions.isEmpty && library.favorites.isEmpty)
        #expect(WorkstationAction.custom(kind: .home, title: "Home", value: " ") == nil)
        #expect(WorkstationAction.custom(kind: .shortcut, title: "Home", value: "Exact name ")?.value == "Exact name ")
    }

    @Test func matchingIsAccentInsensitiveAndFindsAllTerms() {
        #expect(WorkstationSearch.matches("rápido", query: "rapido"))
        #expect(WorkstationSearch.matches("quick web search", query: "search web"))
        #expect(!WorkstationSearch.matches("quick web search", query: "web app"))
    }

    @Test func conversionSupportsLocalizedNumbersAndRejectsInvalidInput() throws {
        let locale = Locale(identifier: "pt_BR")
        let result = try #require(WorkstationConversion.distance.convert("1,5", reversed: false, locale: locale))
        #expect(abs(result - 0.932057) < 0.001)
        let freezing = try #require(WorkstationConversion.temperature.convert("32", reversed: true, locale: locale))
        #expect(abs(freezing) < 0.001)
        #expect(WorkstationConversion.mass.convert("12kg", reversed: false, locale: locale) == nil)
    }

    @Test func tilingChoosesTheDisplayWithTheMostWindowAreaAndUsesItsInsets() {
        let main = CGRect(x: 0, y: 0, width: 1500, height: 900)
        let external = CGRect(x: -1200, y: -300, width: 1200, height: 800)
        let leftDisplay = TilingDisplay(bounds: external, visible: external.insetBy(dx: 20, dy: 10))
        let mainDisplay = TilingDisplay(bounds: main, visible: main)
        let window = CGRect(x: -500, y: 0, width: 600, height: 300)
        #expect(WindowTile.right.frame(for: window, displays: [mainDisplay, leftDisplay])
            == CGRect(x: -600, y: -290, width: 580, height: 780))
        #expect(WindowTile.left.frame(for: window, displays: []) == nil)
    }

    @Test func applicationDiscoveryFindsBundlesAndSkipsNestedPackages() throws {
        let fixture = TempDir()
        let root = URL(fileURLWithPath: fixture.path)
        let location = root.appendingPathComponent("Fixture.app/Contents")
        let nested = location.appendingPathComponent("Resources/Nested.app/Contents")
        try makeApp(location, identifier: "org.example.fixture")
        try makeApp(nested, identifier: "org.example.nested")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Invalid.app"), withIntermediateDirectories: true)
        let results = WorkstationPlatform.applications(in: [root, root])
        #expect(results.map(\.title) == ["Fixture"])
    }

    @Test func sampleColorsRoundToTheNearestSRGBChannel() {
        #expect(WorkstationPlatform.hex(NSColor(srgbRed: 0.5, green: 1, blue: 0, alpha: 1)) == "#80FF00")
    }

    private func makeApp(_ location: URL, identifier: String) throws {
        let binary = location.appendingPathComponent("MacOS/Fixture")
        try FileManager.default.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
        let plist = ["CFBundleIdentifier": identifier, "CFBundleExecutable": "Fixture", "CFBundlePackageType": "APPL"]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: location.appendingPathComponent("Info.plist"))
        try Data().write(to: binary)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
    }
}
