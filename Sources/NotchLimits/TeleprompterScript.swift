import Foundation

struct TeleprompterScript {
    static let maxCharacters = 10_000
    let cues: [String]
    private(set) var position = 0
    var isPlaying = false

    init(_ text: String) {
        cues = text.prefix(Self.maxCharacters).split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    var currentCue: String? { cues.indices.contains(position) ? cues[position] : nil }
    var hasNext: Bool { position + 1 < cues.count }

    mutating func move(by amount: Int) {
        position = min(max(position + amount, 0), max(cues.count - 1, 0))
    }

    mutating func tick() {
        guard isPlaying else { return }
        if hasNext {
            move(by: 1)
        } else {
            isPlaying = false
        }
    }
}
