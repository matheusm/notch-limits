import AppKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

@MainActor
enum FileActionsCapture {
    nonisolated static func selection(from start: CGPoint, to end: CGPoint, in bounds: CGRect) -> CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(start.x - end.x),
            height: abs(start.y - end.y)
        ).intersection(bounds)
    }

    static func saveRegion(to destination: URL) async throws -> Bool {
        guard let region = try await selectRegion() else { return false }
        let image = try await region.capture()
        try Task.checkCancellation()
        try await Task.detached(priority: .userInitiated) { try save(image, to: destination) }.value
        return true
    }

    static func selectRegion() async throws -> Region? {
        try checkPermission()
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        else { throw FileActionError.unavailable }
        guard let rect = await CaptureSelection.select(on: screen) else { return nil }
        let filter = try await displayFilter(for: screen)
        return Region(filter: filter, rect: rect.integral)
    }

    static func displayFilter(for screen: NSScreen) async throws -> SCContentFilter {
        try checkPermission()
        guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { throw FileActionError.unavailable }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID.uint32Value }) else {
            throw FileActionError.unavailable
        }
        let ownApp = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        return SCContentFilter(display: display, excludingApplications: ownApp, exceptingWindows: [])
    }

    static var permissionHint: String {
        tr(
            "Allow Screen Recording in System Settings, then reopen this app if required.",
            "Permita Gravação de Tela nos Ajustes do Sistema e reabra o app se necessário.",
            "Permite Grabación de pantalla en Ajustes del Sistema y reabre la app si se solicita."
        )
    }

    static func checkPermission() throws {
        guard CGPreflightScreenCaptureAccess() else {
            throw NSError(domain: "NotchLimits.ScreenCapture", code: 1, userInfo: [NSLocalizedDescriptionKey: permissionHint])
        }
    }

    nonisolated static func save(_ image: CGImage, to destination: URL) throws {
        try FileActions.publish(to: destination) { staging in
            guard let writer = CGImageDestinationCreateWithURL(staging as CFURL, UTType.png.identifier as CFString, 1, nil)
            else { throw FileActionError.output }
            CGImageDestinationAddImage(writer, image, nil)
            guard CGImageDestinationFinalize(writer) else { throw FileActionError.output }
        }
    }

    struct Region {
        fileprivate let filter: SCContentFilter
        fileprivate let rect: CGRect

        var width: Int { max(1, Int(rect.width * CGFloat(filter.pointPixelScale))) }
        var height: Int { max(1, Int(rect.height * CGFloat(filter.pointPixelScale))) }

        @MainActor func capture() async throws -> CGImage {
            try FileActionsCapture.checkPermission()
            let config = SCStreamConfiguration()
            config.sourceRect = rect
            config.width = width
            config.height = height
            config.showsCursor = false
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        }
    }
}

@MainActor
private final class CaptureSelection: NSView {
    private var start: CGPoint?
    private var region = CGRect.zero
    private var complete: ((CGRect?) -> Void)?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    static func select(on screen: NSScreen) async -> CGRect? {
        let panel = CaptureSelectionPanel(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        let view = CaptureSelection(frame: CGRect(origin: .zero, size: screen.frame.size))
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else { return continuation.resume(returning: nil) }
                panel.contentView = view
                panel.backgroundColor = .clear
                panel.isOpaque = false
                panel.hasShadow = false
                panel.level = .screenSaver
                panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
                panel.isReleasedWhenClosed = false
                let label = tr(
                    "Drag to select a region. Esc cancels.",
                    "Arraste para selecionar uma área. Esc cancela.",
                    "Arrastra para seleccionar una región. Esc cancela."
                )
                view.setAccessibilityLabel(label)
                view.complete = { region in
                    panel.orderOut(nil)
                    continuation.resume(returning: region)
                }
                panel.cancelSelection = { [weak view] in view?.finish(nil) }
                panel.makeKeyAndOrderFront(nil)
                panel.makeFirstResponder(view)
                AccessibilityNotification.Announcement(label).post()
            }
        } onCancel: {
            Task { @MainActor in view.finish(nil) }
        }
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let end = convert(event.locationInWindow, from: nil)
        region = FileActionsCapture.selection(from: start, to: end, in: bounds)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        if region.width >= 2, region.height >= 2 { finish(region) }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { finish(nil) }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.38).setFill()
        NSBezierPath(rect: bounds).fill()
        NSColor.white.setStroke()
        NSBezierPath(rect: region).stroke()
    }

    private func finish(_ region: CGRect?) {
        let completion = complete
        complete = nil
        completion?(region)
    }
}

private final class CaptureSelectionPanel: NSPanel {
    var cancelSelection: (() -> Void)?
    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        cancelSelection?()
    }
}
