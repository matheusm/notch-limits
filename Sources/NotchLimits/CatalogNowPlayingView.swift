import SwiftUI

@MainActor
struct CatalogNowPlayingView: View {
    let snapshot: CatalogNowPlaying?
    let controlsEnabled: Bool
    let perform: (UUID, CatalogTransportAction) -> Void
    var feedback: CatalogMediaFailure?
    var focus: ActivityFocus?

    var body: some View {
        Group {
            if let snapshot, ContinuousClock.now < snapshot.validUntil {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Image(systemName: snapshot.symbol)
                            .font(Theme.icon)
                            .foregroundStyle(Theme.ring)
                            .accessibilityHidden(true)
                        track(snapshot)
                        Spacer(minLength: 0)
                        transport(snapshot.id)
                            .disabled(!controlsEnabled)
                    }
                    if let feedback { WarningLine(feedback.message) }
                    Separator()
                }
            }
        }
        .transaction { $0.animation = nil }
    }

    private func track(_ sample: CatalogNowPlaying) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(sample.title).font(Theme.title).lineLimit(1)
            if let artist = sample.artist { Text(artist).secondaryText().lineLimit(1) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tr("Now Playing", "Em reprodução", "En reproducción"))
        .accessibilityValue([sample.title, sample.artist].compactMap { $0 }.joined(separator: ", "))
    }

    private func transport(_ id: UUID) -> some View {
        HStack(spacing: 6) {
            playbackPrevious { perform(id, .previous) }
                .activityFocus(focus, .transport(.previous))
            playbackToggle(active: true) { perform(id, .pause) }
                .activityFocus(focus, .transport(.pause))
            playbackNext { perform(id, .next) }
                .activityFocus(focus, .transport(.next))
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}
