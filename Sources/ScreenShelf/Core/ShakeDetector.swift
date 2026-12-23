import AppKit

/// "Shake the mouse while dragging a file and the shelf appears."
/// Listens only to drags in other apps (events arrive only while the button is held)
/// and does nothing when idle. Turned on in Settings.
@MainActor
final class ShakeDetector {
    static let shared = ShakeDetector()

    var onShake: () -> Void = {}

    private var monitor: Any?
    private var direction: CGFloat = 0
    private var reversals: [Date] = []

    func setEnabled(_ enabled: Bool) {
        if enabled, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { event in
                MainActor.assumeIsolated {
                    ShakeDetector.shared.handle(event)
                }
            }
        } else if !enabled, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            reset()
        }
    }

    private func handle(_ event: NSEvent) {
        if event.type == .leftMouseUp {
            reset()
            return
        }
        let dx = event.deltaX
        guard abs(dx) > 4 else { return }
        let sign: CGFloat = dx > 0 ? 1 : -1
        if direction != 0, sign != direction {
            // Direction change: count how many happened in the last 0.6 s.
            let now = Date()
            reversals.append(now)
            reversals.removeAll { now.timeIntervalSince($0) > 0.6 }
            if reversals.count >= 4 {
                reset()
                onShake()
                return
            }
        }
        direction = sign
    }

    private func reset() {
        direction = 0
        reversals = []
    }
}
