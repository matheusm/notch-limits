import SwiftUI

enum NotchAppearance: String, CaseIterable {
    case liquidGlass, classic

    static let preferenceKey = "notchAppearance"
    static let defaultChoice = Self.liquidGlass

    static var glassAvailable: Bool {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }

    func resolved(glassAvailable: Bool, reduceTransparency: Bool) -> Self {
        glassAvailable && !reduceTransparency ? self : .classic
    }

    var label: String {
        switch self {
        case .liquidGlass: tr("Liquid Glass", "Liquid Glass", "Liquid Glass")
        case .classic: tr("Classic black", "Preto clássico", "Negro clásico")
        }
    }
}

struct NotchBackdrop: View {
    let shape: NotchSilhouette
    let appearance: NotchAppearance
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    var body: some View {
        #if compiler(>=6.2)
        let resolved = appearance.resolved(glassAvailable: NotchAppearance.glassAvailable, reduceTransparency: reduceTransparency)
        if #available(macOS 26.0, *), resolved == .liquidGlass {
            Color.clear.glassEffect(.regular, in: shape)
                .overlay { shape.fill(Theme.ground).opacity(Self.glassShadeOpacity(progress: shape.progress)) }
        } else {
            classicBackground
        }
        #else
        classicBackground
        #endif
    }

    static func glassShadeOpacity(progress: CGFloat) -> Double {
        0.8 * (1 - Double(progress))
    }

    private var classicBackground: some View {
        shape.fill(Theme.ground)
            .shadow(color: .black.opacity(0.45 * shape.progress), radius: 16, y: 8)
    }
}

struct NotchAppearanceSettings: View {
    @Binding var appearance: NotchAppearance
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if NotchAppearance.glassAvailable {
            SettingsGroup {
                Tag(tr("Appearance", "Aparência", "Apariencia")).accessibilityAddTraits(.isHeader)
                HStack(spacing: 6) {
                    ForEach(NotchAppearance.allCases, id: \.self) { option in
                        Chip(option.label, on: option == appearance) { appearance = option }
                    }
                }
                if reduceTransparency && appearance == .liquidGlass {
                    Text(tr("Reduce Transparency is on. The notch and Settings use Classic black.",
                            "Reduzir Transparência está ativado. O notch e os Ajustes usam Preto clássico.",
                            "Reducir transparencia está activado. El notch y Ajustes usan Negro clásico."))
                        .secondaryText()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
