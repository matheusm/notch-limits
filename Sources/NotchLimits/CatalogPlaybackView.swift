import SwiftUI

@MainActor
struct CatalogPlaybackView: View {
    @ObservedObject var player: CatalogMediaPlayer
    private let source: CatalogMediaSource
    private let beforeOpening: () -> Void

    init(player: CatalogMediaPlayer, source: CatalogMediaSource, beforeOpening: @escaping () -> Void) {
        self.player = player
        self.source = source
        self.beforeOpening = beforeOpening
    }

    var body: some View {
        Group {
            switch playbackState {
            case .loading, .lyrics:
                Text(tr("Checking playback…", "Consultando a reprodução…", "Consultando la reproducción…")).secondaryText()
            case .playing(let track):
                trackRow(track)
                if let volume = track.volume { appVolume(volume) }
                if let lyrics = player.lyrics { lyricsRow(lyrics) }
            case .unavailable(let failure):
                statusRow(failure)
            }
            if source == player.source, let feedback = player.feedback { WarningLine(feedback.message) }
            if source.bundleID != nil {
                Chip(tr("Refresh playback", "Atualizar reprodução", "Actualizar reproducción"), on: false) {
                    perform(.read)
                }
                .disabled(player.busy)
            }
        }
    }

    private var playbackState: CatalogMediaState {
        guard source.bundleID != nil else { return .unavailable(.unsupported) }
        return source == player.source ? player.state : .loading
    }

    private func appVolume(_ volume: Int32) -> some View {
        let label = tr("Player volume", "Volume da reprodução", "Volumen del reproductor")
        let percent = (Double(volume) / 100).formatted(.percent.precision(.fractionLength(0)).locale(uiLocale))
        return HStack(spacing: 4) {
            Text(label).secondaryText()
            Spacer()
            IconButton("minus", label: tr("Lower player volume", "Diminuir volume da reprodução", "Bajar volumen del reproductor")) {
                perform(.playerVolume(max(0, volume - 5)))
            }
            .disabled(volume == 0)
            Text(percent).font(Theme.control.monospacedDigit()).accessibilityLabel(label).accessibilityValue(percent)
            IconButton("plus", label: tr("Raise player volume", "Aumentar volume da reprodução", "Subir volumen del reproductor")) {
                perform(.playerVolume(min(100, volume + 5)))
            }
            .disabled(volume == 100)
        }
        .disabled(player.busy)
    }

    private func trackRow(_ track: CatalogTrack) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(Theme.title).lineLimit(1)
                if let subtitle = track.subtitle, !subtitle.isEmpty { Text(subtitle).secondaryText().lineLimit(1) }
            }
            Spacer(minLength: 4)
            if source == .music {
                let label = player.lyrics == nil ? tr("Show lyrics", "Mostrar letra", "Mostrar letra")
                    : tr("Hide lyrics", "Ocultar letra", "Ocultar letra")
                IconButton("quote.bubble", label: label) {
                    if player.lyrics == nil { perform(.lyrics) } else { player.closeLyrics() }
                }
            }
            playbackPrevious { perform(.previous) }
            playbackToggle(active: track.active) { perform(track.active ? .pause : .play) }
            playbackNext { perform(.next) }
        }
        .disabled(player.busy)
    }

    private func statusRow(_ failure: CatalogMediaFailure) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch failure {
            case .denied, .failed, .needsBundle:
                WarningLine(failure.message)
            default:
                Text(failure.message).secondaryText().fixedSize(horizontal: false, vertical: true)
            }
            if failure == .needsPermission {
                Chip(tr("Allow Automation", "Autorizar Automação", "Autorizar Automatización"), on: false) {
                    perform(.authorize)
                }
                .disabled(player.busy)
            }
        }
    }

    private func lyricsRow(_ result: Result<String, CatalogMediaFailure>) -> some View {
        Group {
            switch result {
            case .success(let text):
                ScrollView {
                    Text(text).font(Theme.body).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 70)
            case .failure(let error):
                Text(error.message).secondaryText().fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func perform(_ action: CatalogMediaAction) {
        guard source == player.source else { return }
        player.performManual(action, beforeAuthorization: beforeOpening)
    }
}

func playbackPrevious(action: @escaping () -> Void) -> some View {
    IconButton("backward.end.fill", label: tr("Previous track", "Faixa anterior", "Pista anterior"), action: action)
}

func playbackNext(action: @escaping () -> Void) -> some View {
    IconButton("forward.end.fill", label: tr("Next track", "Próxima faixa", "Siguiente pista"), action: action)
}

func playbackToggle(active: Bool, action: @escaping () -> Void) -> some View {
    let label = active ? tr("Pause", "Pausar", "Pausar") : tr("Play", "Reproduzir", "Reproducir")
    return IconButton(active ? "pause.fill" : "play.fill", label: label, action: action)
}
