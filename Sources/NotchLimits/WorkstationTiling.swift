import AppKit
import ApplicationServices

struct TilingDisplay {
    let bounds: CGRect
    let visible: CGRect

    static func visibleDisplays() -> [Self] {
        let screens = NSScreen.screens
        guard let primaryTop = screens.first?.frame.maxY else { return [] }
        func quartz(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
        }
        return screens.map { Self(bounds: quartz($0.frame), visible: quartz($0.visibleFrame)) }
    }
}

enum WindowTile: CaseIterable {
    case left, right, fill

    var title: String {
        switch self {
        case .left: tr("Left half", "Metade esquerda", "Mitad izquierda")
        case .right: tr("Right half", "Metade direita", "Mitad derecha")
        case .fill: tr("Fill display", "Preencher tela", "Llenar pantalla")
        }
    }

    func frame(for window: CGRect, displays: [TilingDisplay]) -> CGRect? {
        let display = displays.max { intersection(window, $0.bounds) < intersection(window, $1.bounds) }
        guard let display, intersection(window, display.bounds) > 0 else { return nil }
        let area = display.visible
        let halfWidth = floor(area.width / 2)
        switch self {
        case .left: return CGRect(x: area.minX, y: area.minY, width: halfWidth, height: area.height)
        case .right: return CGRect(x: area.minX + halfWidth, y: area.minY, width: area.width - halfWidth, height: area.height)
        case .fill: return area
        }
    }

    private func intersection(_ window: CGRect, _ display: CGRect) -> CGFloat {
        let overlap = window.intersection(display)
        return overlap.isNull ? 0 : overlap.width * overlap.height
    }

    static func requestPermission() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    func apply(to pid: pid_t, displays: [TilingDisplay]) -> String? {
        guard AXIsProcessTrusted() else {
            return tr(
                "Allow Accessibility to tile windows.",
                "Permita Acessibilidade para organizar janelas.",
                "Permite Accesibilidad para organizar ventanas."
            )
        }
        guard let window = Self.focusedWindow(pid: pid), let current = Self.readFrame(window) else {
            return tr(
                "No focused window in the previous app.",
                "Nenhuma janela em foco no app anterior.",
                "No hay ninguna ventana enfocada en la app anterior."
            )
        }
        guard let target = frame(for: current, displays: displays), Self.canEditFrame(window) else {
            return Self.unavailable
        }
        guard Self.writeFrame(target, to: window), let result = Self.readFrame(window), Self.close(target, result) else {
            _ = Self.writeFrame(current, to: window)
            return Self.unavailable
        }
        return nil
    }

    private static var unavailable: String {
        tr(
            "This window could not fit the requested layout.",
            "Esta janela não coube na disposição selecionada.",
            "Esta ventana no se pudo ajustar al diseño elegido."
        )
    }

    private static func focusedWindow(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let raw = attribute(kAXFocusedWindowAttribute, in: app), CFGetTypeID(raw) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeBitCast(raw, to: AXUIElement.self)
    }

    private static func attribute(_ key: String, in window: AXUIElement) -> CFTypeRef? {
        var raw: CFTypeRef?
        return AXUIElementCopyAttributeValue(window, key as CFString, &raw) == .success ? raw : nil
    }

    private static func canEditFrame(_ window: AXUIElement) -> Bool {
        [kAXPositionAttribute, kAXSizeAttribute].allSatisfy { key in
            var settable = DarwinBoolean(false)
            return AXUIElementIsAttributeSettable(window, key as CFString, &settable) == .success && settable.boolValue
        }
    }

    private static func readFrame(_ window: AXUIElement) -> CGRect? {
        guard let position = attribute(kAXPositionAttribute, in: window), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = attribute(kAXSizeAttribute, in: window), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(position, to: AXValue.self), .cgPoint, &point),
              AXValueGetValue(unsafeBitCast(size, to: AXValue.self), .cgSize, &extent) else { return nil }
        return CGRect(origin: point, size: extent)
    }

    private static func writeFrame(_ rect: CGRect, to window: AXUIElement) -> Bool {
        var point = rect.origin
        var size = rect.size
        guard let position = AXValueCreate(.cgPoint, &point), let extent = AXValueCreate(.cgSize, &size) else { return false }
        let moved = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position) == .success
        guard moved, AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent) == .success else { return false }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position) == .success
    }

    private static func close(_ target: CGRect, _ result: CGRect) -> Bool {
        abs(target.minX - result.minX) <= 2 && abs(target.minY - result.minY) <= 2
            && abs(target.width - result.width) <= 2 && abs(target.height - result.height) <= 2
    }
}
