import SwiftUI

@MainActor
struct CatalogLocalAudioView: View {
    @ObservedObject private var audio: CatalogLocalAudio
    let beforeOpening: () -> Void
    let enabled: () -> Bool

    init(audio: CatalogLocalAudio?, beforeOpening: @escaping () -> Void, enabled: @escaping () -> Bool) {
        self.audio = audio ?? .shared
        self.beforeOpening = beforeOpening
        self.enabled = enabled
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                if let title = audio.title {
                    Text(title).font(Theme.title).lineLimit(1)
                    Spacer(minLength: 4)
                    skipBack
                    playbackToggle(active: audio.active, action: audio.toggle)
                    skipForward
                    speedPicker
                    lyricsButton
                    openButton
                } else {
                    Chip(tr("Choose audio file", "Escolher arquivo de áudio", "Elegir archivo de audio"), on: false, action: choose)
                }
            }
            if let level = audio.level { levelMeter(level) }
            if let line = audio.lyricLine, !line.isEmpty { Text(line).font(Theme.body).lineLimit(2) }
            if let error = audio.error { WarningLine(error) }
        }
        .task {
            repeat {
                audio.refresh()
                try? await Task.sleep(for: .milliseconds(250))
            } while !Task.isCancelled
        }
    }

    private var openButton: some View {
        IconButton("folder", label: tr("Choose audio file", "Escolher arquivo de áudio", "Elegir archivo de audio"), action: choose)
    }

    private var lyricsButton: some View {
        let label = audio.hasLyrics ? tr("Clear timed lyrics", "Limpar letra sincronizada", "Quitar letra sincronizada")
            : tr("Choose timed lyrics", "Escolher letra sincronizada", "Elegir letra sincronizada")
        return IconButton("quote.bubble", label: label) {
            if audio.hasLyrics {
                audio.clearLyrics()
            } else {
                audio.choose(beforeOpening: beforeOpening, enabled: enabled, chooseLyrics: true)
            }
        }
    }

    private var skipBack: some View {
        IconButton("gobackward.15", label: tr("Back 15 seconds", "Voltar 15 segundos", "Retroceder 15 segundos")) {
            audio.seek(by: -15)
        }
    }

    private var skipForward: some View {
        IconButton("goforward.15", label: tr("Forward 15 seconds", "Avançar 15 segundos", "Avanzar 15 segundos")) {
            audio.seek(by: 15)
        }
    }

    private var speedPicker: some View {
        let label = tr("Playback speed", "Velocidade de reprodução", "Velocidad de reproducción")
        return Menu {
            Picker(label, selection: Binding(get: { audio.speed }, set: { audio.setSpeed($0) })) {
                ForEach(CatalogLocalAudio.speeds, id: \.self) { speed in
                    Text(speedLabel(speed)).tag(speed)
                }
            }
        } label: {
            Text(speedLabel(audio.speed))
                .font(Theme.control.monospacedDigit())
                .padding(.horizontal, 5).padding(.vertical, 3)
                .background(Theme.fill, in: Capsule())
        }
        .catalogMediaMenu(label)
        .accessibilityValue(speedLabel(audio.speed))
    }

    private func choose() {
        audio.choose(beforeOpening: beforeOpening, enabled: enabled)
    }

    private func levelMeter(_ level: Double) -> some View {
        GeometryReader { geometry in
            Capsule().fill(Theme.track).overlay(alignment: .leading) {
                Capsule().fill(Theme.ring).frame(width: geometry.size.width * level)
            }
        }
        .frame(height: 3)
        .accessibilityLabel(tr("Local audio level", "Nível de áudio local", "Nivel de audio local"))
    }

    private func speedLabel(_ speed: Float) -> String {
        speed.formatted(.number.precision(.fractionLength(0...2)).locale(uiLocale)) + "×"
    }
}
