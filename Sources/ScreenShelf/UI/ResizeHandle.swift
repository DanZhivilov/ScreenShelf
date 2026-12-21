import AppKit
import SwiftUI

/// Значок ручки (только картинка). Мышь и курсор обрабатывает
/// ResizeCornerView — отдельный слой AppKit поверх SwiftUI.
struct ResizeHandle: View {
    @Environment(AppState.self) private var state

    var body: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(.secondary)
            .opacity(state.shelf.hovering ? 0.9 : 0)
            .frame(width: 24, height: 24)
            .allowsHitTesting(false)
    }
}

/// Уголок для изменения размера. Лежит поверх SwiftUI прямо в окне,
/// поэтому SwiftUI не перебивает курсор.
final class ResizeCornerView: NSView {
    var onDrag: () -> Void = {}
    var onEnd: () -> Void = {}
    var onDoubleClick: () -> Void = {}
    var onHover: () -> Void = {}

    private var dragging = false
    private var trackingArea: NSTrackingArea?

    private static let cursor = NSCursor.frameResize(position: .topLeft, directions: .all)

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: Self.cursor)
    }

    override func cursorUpdate(with event: NSEvent) { Self.cursor.set() }

    override func mouseEntered(with event: NSEvent) {
        Self.cursor.set()
        onHover()
    }

    override func mouseMoved(with event: NSEvent) { Self.cursor.set() }

    override func mouseExited(with event: NSEvent) {
        if !dragging { NSCursor.arrow.set() }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2 {
            onDoubleClick()
            return
        }
        dragging = true
        Self.cursor.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragging else { return }
        Self.cursor.set()
        onDrag()
    }

    override func mouseUp(with event: NSEvent) {
        guard dragging else { return }
        dragging = false
        onEnd()
        Self.cursor.set()
    }
}
