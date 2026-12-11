import Foundation

enum WorkstationKind: String, Codable, CaseIterable {
    case app, snippet, shortcut, home

    var title: String {
        switch self {
        case .app: tr("App", "App", "App")
        case .snippet: tr("Text snippet", "Trecho de texto", "Fragmento de texto")
        case .shortcut: tr("Apple Shortcut", "Atalho da Apple", "Atajo de Apple")
        case .home: tr("Home shortcut", "Atalho da Casa", "Atajo de Casa")
        }
    }

    var symbol: String {
        switch self {
        case .app: "app"
        case .snippet: "doc.on.clipboard"
        case .shortcut: "square.stack"
        case .home: "house"
        }
    }
}

struct WorkstationAction: Codable, Equatable, Identifiable {
    let id: String
    let kind: WorkstationKind
    let title: String
    let value: String

    static func custom(kind: WorkstationKind, title: String, value: String, id: String = UUID().uuidString) -> Self? {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard kind != .app, !name.isEmpty, name.count <= 80, !trimmed.isEmpty, value.count <= 8_000 else { return nil }
        return Self(id: id, kind: kind, title: name, value: value)
    }

    static func application(_ url: URL) -> Self? {
        guard url.isFileURL, url.pathExtension.lowercased() == "app", Bundle(url: url)?.executableURL != nil else { return nil }
        let name = (try? url.resourceValues(forKeys: [.localizedNameKey]).localizedName) ?? url.lastPathComponent
        let title = name.lowercased().hasSuffix(".app") ? String(name.dropLast(4)) : name
        let path = url.resolvingSymlinksInPath().path
        return Self(id: path, kind: .app, title: title, value: path)
    }
}

struct WorkstationLibrary: Codable {
    static let enabledKey = "workstationEnabled"
    static let dataKey = "workstationActionsV1"
    static let actionLimit = 64
    static let favoriteLimit = 6

    private(set) var actions: [WorkstationAction] = []
    private var favoriteIDs: [String] = []

    init() {}

    init(data: Data) {
        self = (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
    var favorites: [WorkstationAction] { favoriteIDs.compactMap { id in actions.first { $0.id == id } } }

    @discardableResult
    mutating func save(_ action: WorkstationAction) -> Bool {
        if let index = actions.firstIndex(where: { $0.id == action.id }) {
            actions[index] = action
        } else {
            guard actions.count < Self.actionLimit else { return false }
            actions.append(action)
        }
        return true
    }

    mutating func remove(_ action: WorkstationAction) {
        actions.removeAll { $0.id == action.id }
        favoriteIDs.removeAll { $0 == action.id }
    }

    func isFavorite(_ action: WorkstationAction) -> Bool { favoriteIDs.contains(action.id) }

    @discardableResult
    mutating func toggleFavorite(_ action: WorkstationAction) -> Bool {
        if let index = favoriteIDs.firstIndex(of: action.id) {
            favoriteIDs.remove(at: index)
        } else {
            guard favoriteIDs.count < Self.favoriteLimit, save(action) else { return false }
            favoriteIDs.append(action.id)
        }
        return true
    }
}

enum WorkstationSearch {
    static func matches(_ label: String, query: String) -> Bool {
        query.split(whereSeparator: \.isWhitespace).allSatisfy {
            label.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}

enum WorkstationRoute {
    static func search(_ input: String) -> URL? {
        url(host: "duckduckgo.com", items: ["q": input], required: "q")
    }

    static func translate(_ input: String, to language: Lang) -> URL? {
        url(
            host: "translate.google.com",
            items: ["sl": "auto", "tl": language.rawValue, "text": input, "op": "translate"],
            required: "text"
        )
    }

    static func shortcut(_ name: String) -> URL? {
        url(scheme: "shortcuts", host: "run-shortcut", items: ["name": name], required: "name")
    }

    private static func url(scheme: String = "https", host: String, items: [String: String], required: String) -> URL? {
        guard let input = items[required]?.trimmingCharacters(in: .whitespacesAndNewlines), !input.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.path = scheme == "https" ? "/" : ""
        components.queryItems = items.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
}
