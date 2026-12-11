import SwiftUI

private enum UsesLiquidGlassKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var usesLiquidGlass: Bool {
        get { self[UsesLiquidGlassKey.self] }
        set { self[UsesLiquidGlassKey.self] = newValue }
    }
}

extension View {
    func glassChrome<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        modifier(GlassChrome(shape: shape, interactive: interactive))
    }
}

private struct GlassChrome<S: InsettableShape>: ViewModifier {
    let shape: S
    let interactive: Bool
    @Environment(\.usesLiquidGlass) private var usesLiquidGlass
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), usesLiquidGlass, !reduceTransparency {
            content.glassEffect(.regular.interactive(interactive && !reduceMotion), in: shape)
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content.background(Theme.controlWell, in: shape)
            .overlay { shape.strokeBorder(Theme.surfaceLine, lineWidth: 1) }
    }
}

struct SettingsBackdrop: View {
    @Environment(\.usesLiquidGlass) private var usesLiquidGlass

    var body: some View {
        Group {
            if usesLiquidGlass {
                DesktopBlur().overlay(Color.black.opacity(0.30))
            } else {
                Theme.ground
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct DesktopBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let effect = NSVisualEffectView()
        effect.material = .windowBackground
        effect.blendingMode = .behindWindow
        effect.state = .followsWindowActiveState
        return effect
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
