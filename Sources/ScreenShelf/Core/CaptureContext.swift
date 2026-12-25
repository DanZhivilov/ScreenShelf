import AppKit
import CoreGraphics

/// A window on the screen: whose it is and where. Titles are left out on purpose:
/// macOS gives them only with the Screen Recording permission, which ScreenShelf doesn't ask for.
struct ScreenWindow: Equatable, Sendable {
    var app: AppInfo
    /// Points from the top left corner of the main display.
    var bounds: CGRect
    /// The shelf and other windows of ScreenShelf.
    var isOwn = false
}

extension ScreenWindow {
    /// Windows from front to back at this moment.
    @MainActor
    static func current(includingOwn: Bool) -> [ScreenWindow] {
        let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] ?? []
        let ownPID = Int(ProcessInfo.processInfo.processIdentifier)
        var apps: [Int: AppInfo] = [:]
        return list.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? Int,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  let boundsInfo = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo as CFDictionary),
                  bounds.width > 1, bounds.height > 1 else { return nil }
            let isOwn = pid == ownPID
            // Menus, the Dock and overlays of other apps live on other layers.
            guard isOwn ? includingOwn : layer == 0 else { return nil }
            if apps[pid] == nil {
                let app = NSRunningApplication(processIdentifier: pid_t(pid))
                let bundleID = app?.bundleIdentifier ?? ""
                let name = app?.localizedName ?? info[kCGWindowOwnerName as String] as? String
                apps[pid] = AppInfo(short: AppNames.short(bundleID: bundleID, name: name), bundleID: bundleID)
            }
            guard let app = apps[pid] else { return nil }
            return ScreenWindow(app: app, bounds: bounds, isOwn: isOwn)
        }
    }
}

/// What part of the screen a screenshot shows. macOS writes it into the file itself.
struct CaptureArea: Equatable, Sendable {
    enum Kind: String, Sendable {
        case display, window, selection
    }

    var kind: Kind
    /// Points from the top left corner of the main display.
    var rect: CGRect

    static func read(_ url: URL) -> CaptureArea? {
        guard let numbers = attribute("kMDItemScreenCaptureGlobalRect", of: url) as? [Double], numbers.count == 4,
              numbers[2] > 1, numbers[3] > 1 else { return nil }
        let kind = (attribute("kMDItemScreenCaptureType", of: url) as? String).flatMap(Kind.init(rawValue:))
        return CaptureArea(kind: kind ?? .selection,
                           rect: CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]))
    }

    private static func attribute(_ name: String, of url: URL) -> Any? {
        let key = "com.apple.metadata:" + name
        let size = getxattr(url.path, key, nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(url.path, key, $0.baseAddress, size, 0, 0) }
        guard read == size else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil)
    }
}

/// The window a screenshot is about, and what covers it.
struct MainWindow: Equatable, Sendable {
    var app: AppInfo
    var bounds: CGRect
    /// Windows in front, including the shelf. Their text belongs to them.
    var covers: [CGRect]

    /// Whole screen: the active app's window. A part of the screen: the window that fills most of it.
    static func find(in area: CaptureArea, windows: [ScreenWindow], frontApp: AppInfo?) -> MainWindow? {
        func visible(_ index: Int) -> CGFloat {
            visibleArea(of: windows[index].bounds.intersection(area.rect), under: windows[..<index].map(\.bounds))
        }
        func make(_ index: Int) -> MainWindow {
            let window = windows[index]
            return MainWindow(app: window.app, bounds: window.bounds,
                              covers: windows[..<index].map(\.bounds).filter { $0.intersects(window.bounds) })
        }
        let candidates = windows.indices.filter {
            !windows[$0].isOwn && windows[$0].bounds.intersects(area.rect)
        }
        if area.kind == .display, let frontApp,
           let front = candidates.first(where: {
               windows[$0].app.bundleID == frontApp.bundleID
                   && windows[$0].bounds.width >= 200 && windows[$0].bounds.height >= 150
           }) {
            return make(front)
        }
        let areas = candidates.map { (index: $0, area: visible($0)) }
        guard let best = areas.max(by: { $0.area < $1.area }) else { return nil }
        // Mostly the desktop: no window is the main one.
        guard best.area >= area.rect.width * area.rect.height * (area.kind == .display ? 0.2 : 0.5) else { return nil }
        return make(best.index)
    }

    /// A coarse grid is enough to compare windows.
    private static func visibleArea(of rect: CGRect, under covers: [CGRect]) -> CGFloat {
        guard !rect.isNull, !rect.isEmpty else { return 0 }
        let steps = 24
        var seen = 0
        for row in 0..<steps {
            for column in 0..<steps {
                let point = CGPoint(x: rect.minX + rect.width * (CGFloat(column) + 0.5) / CGFloat(steps),
                                    y: rect.minY + rect.height * (CGFloat(row) + 0.5) / CGFloat(steps))
                if !covers.contains(where: { $0.contains(point) }) { seen += 1 }
            }
        }
        return rect.width * rect.height * CGFloat(seen) / CGFloat(steps * steps)
    }
}
