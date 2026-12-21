import AppKit
import QuartzCore

/// Полочка вырастает из правого нижнего угла и уходит туда же.
/// Пружина без отскока, по кадрам экрана; живёт только пока идёт анимация.
@MainActor
final class ShelfMotion: NSObject {
    private weak var panel: NSPanel?
    private let view: NSView
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval = 0
    /// 0 — спрятана, 1 — на месте.
    private var progress: CGFloat = 0
    private var velocity: CGFloat = 0
    private var target: CGFloat = 1
    private var completion: (() -> Void)?

    private static let hiddenScale: CGFloat = 0.86

    init(panel: NSPanel, view: NSView) {
        self.panel = panel
        self.view = view
        super.init()
        apply()
    }

    func animate(to target: CGFloat, completion: (() -> Void)? = nil) {
        self.target = target
        self.completion = completion
        guard link == nil else { return } // уже едем — просто разворачиваемся с той же скоростью
        lastTime = 0
        let link = view.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let step = lastTime == 0 ? link.duration : min(now - lastTime, 1.0 / 30)
        lastTime = now
        // Критическое затухание: уходит чуть быстрее, чем появляется.
        let omega = 2 * CGFloat.pi / (target == 1 ? 0.34 : 0.24)
        let offset = progress - target
        let decay = exp(-omega * CGFloat(step))
        let momentum = (velocity + omega * offset) * CGFloat(step)
        progress = target + (offset + momentum) * decay
        velocity = (velocity - omega * momentum) * decay

        if abs(progress - target) < 0.002, abs(velocity) < 0.05 {
            progress = target
            velocity = 0
            link.invalidate()
            self.link = nil
        }
        apply()
        if self.link == nil {
            let done = completion
            completion = nil
            done?()
        }
    }

    private func apply() {
        guard let panel, let layer = view.layer else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let scale = reduceMotion ? 1 : Self.hiddenScale + (1 - Self.hiddenScale) * progress
        // Масштаб относительно правого нижнего угла, где бы ни была опорная точка слоя.
        let anchor = CGPoint(x: layer.anchorPoint.x * layer.bounds.width, y: layer.anchorPoint.y * layer.bounds.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DScale(
            CATransform3DMakeTranslation((layer.bounds.width - anchor.x) * (1 - scale), -anchor.y * (1 - scale), 0),
            scale, scale, 1
        )
        CATransaction.commit()
        panel.alphaValue = min(1, max(0, progress * 1.4))
        panel.invalidateShadow()
    }
}
