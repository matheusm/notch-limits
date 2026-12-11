import SwiftUI

@MainActor
final class FileShelf: ObservableObject {
    static let preferenceKey = "showFileShelf"
    static let capacity = 5

    struct Item: Identifiable, Equatable {
        let url: URL
        var available = true
        var id: URL { url }
    }

    @Published private(set) var items: [Item] = []

    @discardableResult
    func add(_ urls: [URL]) -> Bool {
        var updated = items
        for url in urls {
            guard updated.count < Self.capacity else { break }
            guard url.isFileURL, [nil, "", "localhost"].contains(url.host), url.path.hasPrefix("/") else { continue }
            let file = URL(fileURLWithPath: url.path).resolvingSymlinksInPath().standardizedFileURL
            guard !updated.contains(where: { $0.url == file }), Self.isFile(file) else { continue }
            updated.append(Item(url: file))
        }
        guard updated != items else { return false }
        items = updated
        return true
    }

    func remove(_ url: URL) {
        items.removeAll { $0.url == url }
    }

    func refreshAvailability() {
        for item in items { _ = availableURL(item.url) }
    }

    func availableURL(_ url: URL) -> URL? {
        guard let index = items.firstIndex(where: { $0.url == url }) else { return nil }
        let available = Self.isFile(url)
        if items[index].available != available { items[index].available = available }
        return available ? url : nil
    }

    private static func isFile(_ url: URL) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.type] as? FileAttributeType == .typeRegular
    }
}
