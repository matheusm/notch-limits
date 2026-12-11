import SwiftUI

struct SettingsFrame: ViewModifier {
    let appearance: NotchAppearance
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let frame = RoundedRectangle(cornerRadius: 16)
        let resolved = appearance.resolved(glassAvailable: NotchAppearance.glassAvailable, reduceTransparency: reduceTransparency)
        content.background(SettingsBackdrop())
            .clipShape(frame)
            .overlay { frame.strokeBorder(Theme.surfaceLine, lineWidth: 1).allowsHitTesting(false) }
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .environment(\.usesLiquidGlass, resolved == .liquidGlass)
    }
}

struct SettingsPaneHeader: View {
    let section: SettingsSection

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(section.title)
                .font(.system(size: 22, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(Theme.body)
                .foregroundStyle(Theme.ring)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var detail: String {
        switch section {
        case .accounts:
            tr("Choose which accounts appear and how quota readings are kept.",
               "Escolha quais contas aparecem e como as leituras de cota são guardadas.",
               "Elige qué cuentas aparecen y cómo se guardan las lecturas de cuotas.")
        case .notch:
            tr("Choose where the panel appears and how to open it.",
               "Escolha onde o painel aparece e como abri-lo.",
               "Elige dónde aparece el panel y cómo abrirlo.")
        case .pomodoro:
            tr("Set your focus intervals, breaks, and reminders.",
               "Defina seus intervalos de foco, pausas e lembretes.",
               "Configura tus intervalos de concentración, descansos y recordatorios.")
        case .clipboard:
            tr("Manage clipboard history, files, and writing tools.",
               "Gerencie o histórico da área de transferência, arquivos e ferramentas de texto.",
               "Gestiona el historial del portapapeles, los archivos y las herramientas de texto.")
        case .tools:
            tr("Choose which tools are available from the panel.",
               "Escolha quais ferramentas ficam disponíveis no painel.",
               "Elige qué herramientas están disponibles desde el panel.")
        }
    }
}

struct SettingsGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .panelSurface()
    }
}

struct SettingsSwitch: View {
    let title: String
    let isOn: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.usesLiquidGlass) private var usesLiquidGlass

    @ViewBuilder
    var body: some View {
        if #available(macOS 26.0, *), usesLiquidGlass {
            Toggle(isOn: Binding(get: { isOn }, set: { if $0 != isOn { action() } })) {
                Text(title).font(Theme.panelHeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .frame(minHeight: 26)
        } else {
            capsule
        }
    }

    private var capsule: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(Theme.panelHeading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Capsule()
                    .fill(isOn ? Theme.selection : Theme.controlWell)
                    .overlay { Capsule().strokeBorder(Theme.surfaceLine, lineWidth: 1) }
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(isOn ? .white : Theme.ring)
                            .frame(width: 12, height: 12)
                            .padding(3)
                    }
                    .frame(width: 32, height: 18)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.white)
            .frame(minHeight: 26)
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? tr("On", "Ativado", "Activado") : tr("Off", "Desativado", "Desactivado"))
    }
}

struct SettingsChrome: View {
    @Binding var section: SettingsSection
    let openQuotas: () -> Void
    @Environment(\.usesLiquidGlass) private var usesLiquidGlass

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tr("Settings", "Ajustes", "Ajustes")).font(Theme.panelHeading)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    openQuotas()
                } label: {
                    Label(tr("Open quotas", "Abrir cotas", "Abrir cuotas"), systemImage: "arrow.up.right.square")
                        .font(Theme.body.weight(.medium))
                        .foregroundStyle(Theme.ring)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .glassChrome(in: Capsule(), interactive: true)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("u", modifiers: .command)
                .help(tr("Open quotas (⌘U)", "Abrir cotas (⌘U)", "Abrir cuotas (⌘U)"))
            }
            .padding(.leading, 68)
            .frame(height: 36)
            SectionNavigation(selection: $section, title: { $0.title }, symbol: { $0.symbol })
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background {
            if usesLiquidGlass {
                Rectangle().fill(.regularMaterial)
            } else {
                Theme.surface.background(Theme.ground)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.surfaceLine).frame(height: 1) }
    }
}
