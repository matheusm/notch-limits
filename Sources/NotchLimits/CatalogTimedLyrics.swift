import Foundation

struct CatalogLyricCue {
    let time: TimeInterval
    let line: String
}

func catalogLyricCues(_ contents: String) -> [CatalogLyricCue] {
    contents.split(whereSeparator: \.isNewline).flatMap(catalogLyricCues(for:)).sorted { $0.time < $1.time }
}

private func catalogLyricCues(for row: Substring) -> [CatalogLyricCue] {
    var row = row
    var times: [TimeInterval] = []
    while row.first == "[", let closing = row.firstIndex(of: "]") {
        let timestamp = row[row.index(after: row.startIndex)..<closing]
        let parts = timestamp.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Double(parts[1]),
              minutes >= 0, (0..<60).contains(seconds) else { break }
        times.append(Double(minutes) * 60 + seconds)
        row = row[row.index(after: closing)...]
    }
    let line = row.trimmingCharacters(in: .whitespaces)
    return times.map { CatalogLyricCue(time: $0, line: line) }
}

func catalogLyricLine(in cues: [CatalogLyricCue], at position: TimeInterval) -> String? {
    cues.last { $0.time <= position }?.line
}
