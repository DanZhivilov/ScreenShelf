import AppKit

/// «Встряхни мышку, перетаскивая файл, — появится полочка».
/// Слушает только перетаскивания в других приложениях (события приходят лишь пока зажата кнопка),
/// в простое ничего не делает. Включается в настройках.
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
            // Смена направления — считаем, сколько их было за последние 0.6 с.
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
