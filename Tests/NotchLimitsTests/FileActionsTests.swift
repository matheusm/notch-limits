import AppKit
import Testing
@testable import NotchLimits

@Suite struct FileActionsTests {
    @Test func cleanupPreservesTheRawQueryOrderEncodingAndFragment() {
        let input = "https://example.test/p?x=a+b&x=%2f&flag&empty=&%75tm_source=x&&FbClId=123#keep?utm_medium=x"
        #expect(FileActions.cleanLink(input) == "https://example.test/p?x=a+b&x=%2f&flag&empty=&#keep?utm_medium=x")
        #expect(FileActions.cleanLink("https://example.test/?utm_campaign=x#top") == "https://example.test/#top")
        #expect(FileActions.cleanLink("https://example.test/?utm_custom=x&ref=4") == "https://example.test/?utm_custom=x&ref=4")
        #expect(FileActions.cleanLink("file:///tmp/a?utm_source=x") == nil)
    }

    @Test func exportNeverReplacesAnExistingFile() throws {
        let folder = TempDir()
        let destination = URL(fileURLWithPath: folder.write("output.txt", "original"))
        #expect(throws: (any Error).self) { try FileActions.save(Data("new".utf8), to: destination) }
        #expect(try String(contentsOf: destination, encoding: .utf8) == "original")
    }

    @Test func zipRoundTripPreservesFilesAndRejectsExistingOutput() throws {
        let folder = TempDir()
        let root = URL(fileURLWithPath: folder.path)
        let source = URL(fileURLWithPath: folder.write("source/notes & ideas.txt", "sample"))
        let archive = root.appendingPathComponent("archive.zip")
        let extraction = root.appendingPathComponent("extracted")
        try FileActions.createZIP([source], at: archive)
        try FileActions.extractZIP(archive, to: extraction)
        let result = extraction.appendingPathComponent(source.lastPathComponent)
        #expect(try String(contentsOf: result, encoding: .utf8) == "sample")
        #expect(throws: (any Error).self) { try FileActions.extractZIP(archive, to: extraction) }
        #expect(try String(contentsOf: result, encoding: .utf8) == "sample")
        #expect(try String(contentsOf: source, encoding: .utf8) == "sample")
    }

    @Test func zipExtractionRejectsSymbolicLinksInTheResult() throws {
        let folder = TempDir()
        let root = URL(fileURLWithPath: folder.path)
        let original = URL(fileURLWithPath: folder.write("original.txt", "unchanged"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("pointer"), withDestinationURL: original)
        let runner = Process()
        runner.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        runner.currentDirectoryURL = root
        runner.arguments = ["-qy", "link.zip", "pointer"]
        try runner.run()
        runner.waitUntilExit()
        try #require(runner.terminationStatus == 0)
        let target = root.appendingPathComponent("extracted")
        #expect(throws: (any Error).self) { try FileActions.extractZIP(root.appendingPathComponent("link.zip"), to: target) }
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(try String(contentsOf: original, encoding: .utf8) == "unchanged")
    }

    @Test @MainActor func clipboardReuseReadsPlainTextAndSkipsPrivateItems() {
        let normal = ClipboardPasteboard(
            changeCount: { 1 },
            readItem: { ClipboardPasteboardItem(types: [.string, .rtf]) { Data("\u{feff}Line 1\nLine 2".utf8) } },
            writeText: { _ in false }
        )
        let concealed = ClipboardPasteboard(
            changeCount: { 1 },
            readItem: {
                ClipboardPasteboardItem(types: [.string, .init("org.nspasteboard.ConcealedType")]) {
                    Issue.record("A concealed item was read")
                    return nil
                }
            },
            writeText: { _ in false }
        )
        #expect(FileActions.clipboardText(from: normal) == "\u{feff}Line 1\nLine 2")
        #expect(FileActions.clipboardText(from: concealed) == nil)
    }

    @Test func downloadAcceptsOnlyCredentialFreeHTTPSAndSameOriginRedirects() throws {
        let origin = try #require(FileActions.downloadURL(" https://example.test/report.pdf "))
        #expect(FileActions.downloadName(for: origin) == "report.pdf")
        #expect(FileActions.downloadURL("https://user:secret@example.test/file") == nil)
        #expect(FileActions.downloadURL("http://example.test/file") == nil)
        #expect(FileActionsDownloadPolicy.permitsRedirect(from: origin, to: URL(string: "https://example.test/x")!))
        #expect(!FileActionsDownloadPolicy.permitsRedirect(from: origin, to: URL(string: "https://another.test/x")!))
        #expect(!FileActionsDownloadPolicy.permitsRedirect(from: origin, to: URL(string: "https://example.test:8000/x")!))
    }

    @Test func rejectsEjectingTheStartupVolume() {
        #expect(throws: (any Error).self) { try FileActions.ejectableVolume(containing: URL(fileURLWithPath: "/")) }
    }

    @Test func captureRectangleUsesTopLeftCoordinatesAndStaysOnDisplay() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let region = FileActionsCapture.selection(from: CGPoint(x: 90, y: 30), to: CGPoint(x: -4, y: 79), in: bounds)
        #expect(region == CGRect(x: 0, y: 30, width: 90, height: 49))
    }
}
