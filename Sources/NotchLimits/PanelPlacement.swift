import Foundation

struct PanelScreen {
    let frame: CGRect
    let visibleFrame: CGRect
    let notch: CGRect?
    var id: String?

    static func hardwareNotch(frame: CGRect, safeTop: CGFloat, left: CGRect?, right: CGRect?) -> CGRect? {
        guard safeTop > 0, let left, let right, right.minX > left.maxX else { return nil }
        return CGRect(x: left.maxX, y: frame.maxY - safeTop, width: right.minX - left.maxX, height: safeTop)
    }
}

enum PanelPlacement: Equatable {
    case hardware(CGRect)
    case floating(CGPoint)

    var topCenter: CGPoint {
        switch self {
        case .hardware(let rect): CGPoint(x: rect.midX, y: rect.maxY)
        case .floating(let point): point
        }
    }

    func availableHeight(on screens: [PanelScreen], maximum: CGFloat) -> CGFloat {
        let top = topCenter
        let screen = screens.first { screen in
            top.x >= screen.frame.minX && top.x < screen.frame.maxX
                && top.y > screen.frame.minY && top.y <= screen.frame.maxY
        }
        guard let screen else { return maximum }
        return min(maximum, top.y - screen.visibleFrame.minY)
    }

    /// AppKit returns the primary display first, independent of which window has focus.
    static func select(
        screens: [PanelScreen], showNotch: Bool, showFloating: Bool, menuBarHeight: CGFloat, preferredID: String = ""
    ) -> Self? {
        guard let primary = screens.first else { return nil }
        if !preferredID.isEmpty, let preferred = screens.first(where: { $0.id == preferredID }) {
            if let notch = preferred.notch { return showNotch ? .hardware(notch) : nil }
            return showFloating ? .floating(floatingAnchor(preferred, menuBarHeight: menuBarHeight)) : nil
        }
        // Between secondary camera housings, use global coordinates instead of AppKit's enumeration order.
        let notch = primary.notch ?? screens.dropFirst().compactMap(\.notch).min {
            ($0.minX, $0.minY, $0.width, $0.height) < ($1.minX, $1.minY, $1.width, $1.height)
        }
        if let notch { return showNotch ? .hardware(notch) : nil }
        guard showFloating else { return nil }
        return .floating(floatingAnchor(primary, menuBarHeight: menuBarHeight))
    }

    private static func floatingAnchor(_ screen: PanelScreen, menuBarHeight: CGFloat) -> CGPoint {
        let top = min(screen.visibleFrame.maxY, screen.frame.maxY - menuBarHeight) - 8
        return CGPoint(x: screen.frame.midX, y: top)
    }
}
