import AppKit
import SwiftUI

/// Card area: click selects, double-click opens, dragging takes several files at once.
struct FileDragSource: NSViewRepresentable {
    var urls: () -> [URL]
    var onClick: (_ clickCount: Int) -> Void

    func makeNSView(context: Context) -> DragSourceView {
        let view = DragSourceView()
        view.urls = urls
        view.onClick = onClick
        return view
    }

    func updateNSView(_ view: DragSourceView, context: Context) {
        view.urls = urls
        view.onClick = onClick
    }
}

final class DragSourceView: NSView, NSDraggingSource {
    var urls: () -> [URL] = { [] }
    var onClick: (Int) -> Void = { _ in }

    private var downEvent: NSEvent?
    private var didDrag = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downEvent = event
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didDrag, let down = downEvent else { return }
        let dx = event.locationInWindow.x - down.locationInWindow.x
        let dy = event.locationInWindow.y - down.locationInWindow.y
        guard hypot(dx, dy) > 4 else { return }
        didDrag = true

        let list = urls()
        guard !list.isEmpty else { return }
        let origin = convert(down.locationInWindow, from: nil)
        let items: [NSDraggingItem] = list.enumerated().map { index, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            let offset = CGFloat(min(index, 4)) * 6
            item.setDraggingFrame(
                NSRect(x: origin.x - 24 + offset, y: origin.y - 24 - offset, width: 48, height: 48),
                contents: icon
            )
            return item
        }
        beginDraggingSession(with: items, event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        if !didDrag {
            onClick(event.clickCount)
        }
        downEvent = nil
        didDrag = false
    }

    // The mouse leaves the shelf, but the file is still on its way.
    func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        AppState.shared.shelf.hold("drag")
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        AppState.shared.shelf.release("drag")
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Copy instead of move: the screenshot stays in its folder.
        context == .outsideApplication ? .copy : []
    }
}
