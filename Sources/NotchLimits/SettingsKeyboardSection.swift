import SwiftUI

@MainActor
struct SettingsKeyboardSection: View {
    @ObservedObject var shortcut: QuotaShortcut

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Tag(tr("Keyboard", "Teclado", "Teclado"))
            let label = tr("Global quota shortcut", "Atalho global de cotas", "Atajo global de cuotas")
            HStack(spacing: 6) {
                SettingsSwitch(title: label, isOn: shortcut.isOn) {
                    shortcut.setOn(!shortcut.isOn)
                }
                .accessibilityLabel("\(label), \(shortcut.key.spokenChord)")
                shortcutKeyMenu
            }
            if let failure = shortcut.failure {
                WarningLine(failure == .inUse
                    ? tr(
                        "That shortcut is already in use. Choose another combination.",
                        "Esse atalho já está em uso. Escolha outra combinação.",
                        "Ese atajo ya se está usando. Elige otra combinación."
                    )
                    : tr(
                        "The keyboard shortcut couldn’t be enabled. Try again.",
                        "Não foi possível ativar o atalho de teclado. Tente de novo.",
                        "No se pudo activar el atajo de teclado. Inténtalo de nuevo."
                    ))
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var shortcutKeyMenu: some View {
        let label = tr("Choose global shortcut", "Escolher atalho global", "Elegir atajo global")
        return Menu {
            ForEach(QuotaShortcutKey.allCases, id: \.self) { option in
                Button { shortcut.select(option) } label: {
                    if option == shortcut.key {
                        Label(option.chord, systemImage: "checkmark").accessibilityLabel(option.spokenChord)
                    } else {
                        Text(option.chord).accessibilityLabel(option.spokenChord)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(shortcut.key.chord).font(Theme.body.monospacedDigit())
                Image(systemName: "chevron.down").font(Theme.icon).accessibilityHidden(true)
            }
            .foregroundStyle(Theme.ring)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .panelSurface(radius: 7)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(label)
        .accessibilityValue(shortcut.key.spokenChord)
        .help(label)
    }
}
