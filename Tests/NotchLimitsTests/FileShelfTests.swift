import AppKit
import Testing
@testable import NotchLimits

@MainActor
@Suite struct FileShelfTests {
    @Test func acceptsOnlyExplicitLocalFileURLs() throws {
        let dir = TempDir()
        let file = URL(fileURLWithPath: dir.write("notes 01.txt", "draft"))
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let text = NSPasteboardItem()
        text.setString(file.absoluteString, forType: .string)
        let remote = NSPasteboardItem()
        remote.setString("file://server/share/notes.txt", forType: .fileURL)
        let web = NSPasteboardItem()
        web.setString("https://example.com/notes.txt", forType: .fileURL)
        let malformed = NSPasteboardItem()
        malformed.setString("file:notes.txt", forType: .fileURL)
        let missing = URL(fileURLWithPath: dir.path + "/absent.txt")
        let directory = URL(fileURLWithPath: dir.path, isDirectory: true)
        #expect(pasteboard.writeObjects([text, remote, web, malformed, missing as NSURL, directory as NSURL, file as NSURL]))

        let shelf = FileShelf()
        #expect(shelf.add(FileShelfDropView.urls(from: pasteboard)))
        #expect(shelf.items.map(\.url) == [file.resolvingSymlinksInPath()])
    }

    @Test func ignoresDuplicatePathsAndKeepsTheFirstFiveFiles() throws {
        let dir = TempDir()
        let files = (1...6).map { URL(fileURLWithPath: dir.write("file-\($0).txt", "\($0)")).resolvingSymlinksInPath() }
        let alias = URL(fileURLWithPath: dir.path + "/alias.txt")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: files[0])
        let shelf = FileShelf()

        #expect(shelf.add([files[0], alias] + files))
        #expect(shelf.items.map(\.url) == Array(files.prefix(5)))
        #expect(!shelf.add([files[0], files[5]]))
        shelf.remove(files[0])
        #expect(try String(contentsOf: files[0], encoding: .utf8) == "1")
        #expect(shelf.add([files[5]]))
        #expect(shelf.items.map(\.url) == Array(files.dropFirst()))
    }

    @Test func rechecksFilesBeforeProvidingTheirURL() throws {
        let dir = TempDir()
        let file = URL(fileURLWithPath: dir.write("notes.txt", "draft")).resolvingSymlinksInPath()
        let shelf = FileShelf()
        #expect(shelf.add([file]))
        #expect(shelf.availableURL(file) == file)
        try FileManager.default.removeItem(at: file)
        #expect(shelf.availableURL(file) == nil)
        #expect(shelf.items.first?.available == false)
        dir.write("notes.txt", "restored")
        shelf.refreshAvailability()
        #expect(shelf.items.first?.available == true)
    }
}
