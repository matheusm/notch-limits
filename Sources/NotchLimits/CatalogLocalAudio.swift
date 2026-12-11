import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class CatalogLocalAudio: ObservableObject {
    static let shared = CatalogLocalAudio()
    static let speeds: [Float] = [0.75, 1, 1.25, 1.5, 2]

    @Published private(set) var title: String?
    @Published private(set) var error: String?
    @Published private(set) var speed: Float = 1
    @Published private(set) var active = false
    @Published private(set) var level: Double?
    @Published private(set) var lyricLine: String?
    @Published private(set) var hasLyrics = false
    private var player: AVAudioPlayer?
    private var panel: NSOpenPanel?
    private var lyrics: [CatalogLyricCue] = []

    func choose(beforeOpening: () -> Void, enabled: @escaping () -> Bool, chooseLyrics: Bool = false) {
        guard panel == nil else { return }
        beforeOpening()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = chooseLyrics ? [UTType(filenameExtension: "lrc") ?? .plainText] : [.audio]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        self.panel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] result in
            defer { self?.panel = nil }
            guard result == .OK, enabled(), let url = panel.url else { return }
            if chooseLyrics {
                self?.loadLyrics(url)
            } else {
                self?.load(url)
            }
        }
    }

    func load(_ url: URL) {
        do {
            try Self.requireLocalFile(url)
            let audio = try AVAudioPlayer(contentsOf: url)
            audio.enableRate = true
            audio.isMeteringEnabled = true
            audio.rate = speed
            player?.stop()
            player = audio
            active = false
            level = nil
            clearLyrics()
            title = url.deletingPathExtension().lastPathComponent
            error = nil
        } catch {
            self.error = tr(
                "This audio file couldn't be opened.",
                "Não foi possível abrir este arquivo de áudio.",
                "No se pudo abrir este archivo de audio."
            )
        }
    }

    func loadLyrics(_ url: URL) {
        do {
            guard player != nil else { return }
            try Self.requireLocalFile(url)
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            guard let bytes = try file.read(upToCount: 65_537), bytes.count <= 65_536,
                  let text = String(data: bytes, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
            let cues = catalogLyricCues(text)
            guard !cues.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            lyrics = cues
            hasLyrics = true
            error = nil
            refresh()
        } catch {
            self.error = tr(
                "Choose a UTF-8 .lrc file with timestamps, up to 64 KB.",
                "Escolha um arquivo .lrc UTF-8 com marcações de tempo, de até 64 KB.",
                "Elige un archivo .lrc UTF-8 con marcas de tiempo, de hasta 64 KB."
            )
        }
    }

    func clearLyrics() {
        lyrics = []
        lyricLine = nil
        hasLyrics = false
    }

    func toggle() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
        } else {
            if player.currentTime >= player.duration { player.currentTime = 0 }
            if !player.play() {
                error = tr("Couldn't start audio playback.", "Não foi possível reproduzir o áudio.", "No se pudo reproducir el audio.")
            } else {
                error = nil
            }
        }
        refresh()
    }

    func seek(by offset: TimeInterval) {
        guard let player, let position = mediaSeekPosition(player.currentTime, by: offset, duration: player.duration) else { return }
        player.currentTime = position
        refresh()
    }

    func setSpeed(_ rate: Float) {
        guard Self.speeds.contains(rate) else { return }
        speed = rate
        player?.rate = rate
    }

    func refresh() {
        let playing = player?.isPlaying == true
        if active != playing { active = playing }
        var next: Double?
        if playing, let player {
            player.updateMeters()
            let channelPowers = (0..<player.numberOfChannels).map { player.averagePower(forChannel: $0) }
            next = channelPowers.max().map { catalogAudioMeter(Double($0)) }
        }
        if level != next { level = next }
        let line = player.flatMap { catalogLyricLine(in: lyrics, at: $0.currentTime) }
        if lyricLine != line { lyricLine = line }
    }

    func stop() {
        panel?.cancel(nil)
        player?.stop()
        player = nil
        title = nil
        active = false
        level = nil
        clearLyrics()
        error = nil
        speed = 1
    }

    private static func requireLocalFile(_ url: URL) throws {
        guard url.isFileURL, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
    }
}

func catalogAudioMeter(_ decibels: Double) -> Double {
    guard decibels.isFinite else { return 0 }
    return max(0, min(1, (decibels + 60) / 60))
}
