import Combine
import Foundation

@MainActor
final class FocusUtilityDocument: ObservableObject {
    struct Item: Identifiable, Codable {
        let id: UUID
        let title: String
        var done: Bool
    }

    struct Content: Codable {
        var version = 1
        var note = ""
        var tasks: [Item] = []
    }

    static let noteLimit = 8_192
    static let taskLimit = 30
    static let titleLimit = 256
    private static let fileLimit = 128 * 1_024

    @Published private var content = Content()
    @Published private(set) var failed = false
    private var loaded = false
    private let file: URL?

    var note: String { content.note }
    var tasks: [Item] { content.tasks }

    init(file: URL? = nil) {
        self.file = file
    }

    func load() {
        guard !loaded else { return }
        guard let file else {
            loaded = true
            return
        }
        do {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: Self.fileLimit + 1) ?? Data()
            guard data.count <= Self.fileLimit else {
                failed = true
                return
            }
            let decoded = try JSONDecoder().decode(Content.self, from: data)
            guard Self.valid(decoded) else {
                failed = true
                return
            }
            content = decoded
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // O primeiro uso não cria um arquivo vazio.
        } catch {
            failed = true
            return
        }
        loaded = true
        failed = false
    }

    @discardableResult
    func saveNote(_ text: String) -> Bool {
        var next = content
        next.note = text
        return save(next)
    }

    @discardableResult
    func addTask(_ text: String) -> Bool {
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        var next = content
        next.tasks.append(Item(id: UUID(), title: title, done: false))
        return save(next)
    }

    func toggleTask(_ id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        var next = content
        next.tasks[index].done.toggle()
        _ = save(next)
    }

    func removeTask(_ id: UUID) {
        var next = content
        next.tasks.removeAll { $0.id == id }
        _ = save(next)
    }

    private static func valid(_ value: Content) -> Bool {
        value.version == 1 && value.note.utf8.count <= noteLimit && value.tasks.count <= taskLimit
            && Set(value.tasks.map(\.id)).count == value.tasks.count
            && value.tasks.allSatisfy { !$0.title.isEmpty && $0.title.utf8.count <= titleLimit }
    }

    private func save(_ next: Content) -> Bool {
        guard loaded, Self.valid(next) else { return false }
        do {
            if let file {
                let directory = file.deletingLastPathComponent()
                try FileManager.default.createDirectory(
                    at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
                )
                let data = try JSONEncoder().encode(next)
                try data.write(to: file, options: .atomic)
            }
            content = next
            failed = false
            return true
        } catch {
            failed = true
            return false
        }
    }
}
