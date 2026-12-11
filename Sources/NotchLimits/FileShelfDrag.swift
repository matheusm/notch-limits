import SwiftUI

struct FileShelfDropTarget: NSViewRepresentable {
    let enabled: Bool
    @Binding var targeting: Bool
    let receive: ([URL]) -> Bool

    func makeNSView(context: Context) -> FileShelfDropView {
        let view = FileShelfDropView()
        view.registerForDraggedTypes([.fileURL])
        return view
    }

    func updateNSView(_ view: FileShelfDropView, context: Context) {
        view.enabled = enabled
        view.target = { targeting = $0 }
        view.receive = receive
    }
}

final class FileShelfDropView: NSView {
    var enabled = false
    var target: (Bool) -> Void = { _ in }
    var receive: ([URL]) -> Bool = { _ in false }

    static func urls(from pasteboard: NSPasteboard) -> [URL] {
        (pasteboard.pasteboardItems ?? []).compactMap { item in
            item.string(forType: .fileURL).flatMap { URL(string: $0) }
        }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let accepts = enabled && sender.draggingSourceOperationMask.contains(.copy)
            && sender.draggingPasteboard.types?.contains(.fileURL) == true
        target(accepts)
        return accepts ? .copy : []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { target(false) }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        target(false)
        guard enabled, sender.draggingSourceOperationMask.contains(.copy) else { return false }
        return receive(Self.urls(from: sender.draggingPasteboard))
    }
}

struct FileShelfDragHandle: NSViewRepresentable {
    let file: () -> URL?

    func makeNSView(context: Context) -> FileShelfDragView { FileShelfDragView() }

    func updateNSView(_ view: FileShelfDragView, context: Context) {
        view.file = file
    }
}

final class FileShelfDragView: NSView, NSDraggingSource {
    var file: () -> URL? = { nil }
    private var initialEvent: NSEvent?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) { initialEvent = event }

    override func mouseUp(with event: NSEvent) { initialEvent = nil }

    override func mouseDragged(with event: NSEvent) {
        guard let initialEvent else { return }
        let origin = initialEvent.locationInWindow
        let current = event.locationInWindow
        guard hypot(origin.x - current.x, origin.y - current.y) >= 3 else { return }
        self.initialEvent = nil
        guard let file = file(), let icon = NSImage(systemSymbolName: "doc", accessibilityDescription: nil) else { return }
        let point = convert(origin, from: nil)
        let item = NSDraggingItem(pasteboardWriter: file as NSURL)
        item.setDraggingFrame(NSRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24), contents: icon)
        beginDraggingSession(with: [item], event: initialEvent, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // O destino pode importar o arquivo, mas não mover nem apagar o original.
        .copy
    }
}
