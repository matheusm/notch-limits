import SwiftUI

struct NotchSilhouette: Shape {
    let compact: CGSize
    let expandedWidth: CGFloat
    let floating: Bool
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func outline(in rect: CGRect) -> CGRect {
        let width = compact.width + (min(expandedWidth, rect.width) - compact.width) * progress
        let height = compact.height + (rect.height - compact.height) * progress
        return CGRect(x: rect.midX - width / 2, y: rect.minY, width: width, height: height)
    }

    func path(in rect: CGRect) -> Path {
        let top: CGFloat = floating ? 16 : 0
        let compactRadius: CGFloat = floating ? 16 : 10
        let bottom = compactRadius + (24 - compactRadius) * progress
        return UnevenRoundedRectangle(
            topLeadingRadius: top,
            bottomLeadingRadius: bottom,
            bottomTrailingRadius: bottom,
            topTrailingRadius: top
        ).path(in: outline(in: rect))
    }
}

struct NotchMotionContent: AnimatableModifier {
    var progress: CGFloat
    let expanded: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var opacity: Double {
        let crossover: CGFloat = 0.3
        let value = expanded ? (progress - crossover) / (1 - crossover) : 1 - progress / crossover
        return Double(min(1, max(0, value)))
    }

    func body(content: Content) -> some View {
        content.opacity(opacity)
    }
}

@MainActor
final class NotchViewport: NSView {
    private let canvas: NSView
    var canvasSize: CGSize {
        didSet { alignCanvas() }
    }

    init(canvas: NSView, canvasSize: CGSize) {
        self.canvas = canvas
        self.canvasSize = canvasSize
        super.init(frame: .zero)
        addSubview(canvas)
        alignCanvas()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        alignCanvas()
    }

    private func alignCanvas() {
        // O AppKit recorta a janela compacta sem reenquadrar o conteúdo SwiftUI.
        let origin = CGPoint(x: bounds.midX - canvasSize.width / 2, y: bounds.maxY - canvasSize.height)
        let frame = CGRect(origin: origin, size: canvasSize)
        if canvas.frame != frame { canvas.frame = frame }
    }
}
