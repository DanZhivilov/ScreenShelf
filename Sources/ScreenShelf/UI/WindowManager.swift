import AppKit
import SwiftUI

/// Regular windows (welcome, settings) for an app without a Dock icon.
@MainActor
final class WindowManager {
    static let shared = WindowManager()

    private var windows: [String: NSWindow] = [:]
    private var guards: [String: CloseGuard] = [:]
    private var keyHandlers: [String: (NSEvent) -> Bool] = [:]
    /// How to refresh the titles of an open window after a language switch.
    private var retitlers: [String: () -> Void] = [:]

    /// SwiftUI redraws window content itself, while titles and tab labels belong to AppKit.
    func languageChanged() {
        retitlers.values.forEach { $0() }
    }

    func show<Content: View>(id: String, title: Phrase?, size: CGSize,
                             resizable: Bool = false,
                             toolbar: Bool = false,
                             shouldClose: (() -> Bool)? = nil,
                             onKey: ((NSEvent) -> Bool)? = nil,
                             onClose: (() -> Void)? = nil,
                             @ViewBuilder content: () -> Content) {
        if let window = windows[id] {
            bringToFront(window)
            return
        }
        let hosting = NSHostingController(rootView: content())
        if toolbar {
            // SwiftUI's .toolbar and .searchable go to the real window toolbar.
            hosting.sceneBridgingOptions = [.toolbars, .title]
        }
        let window = NSWindow(contentViewController: hosting)
        window.title = title?.text ?? ""
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        if resizable {
            window.styleMask.formUnion([.resizable, .miniaturizable])
        }
        window.titlebarAppearsTransparent = !toolbar
        if toolbar { window.toolbarStyle = .unified }
        window.setContentSize(size)
        if let title {
            retitlers[id] = { [weak window] in window?.title = title.text }
        }
        present(window, id: id, shouldClose: shouldClose, onKey: onKey, onClose: onClose)
    }

    /// Settings window: tabs in the toolbar, as in system apps.
    func showTabs(id: String, title: Phrase, tabs: [(title: Phrase, item: NSTabViewItem)],
                  onClose: (() -> Void)? = nil) {
        if let window = windows[id] {
            bringToFront(window)
            return
        }
        let controller = NSTabViewController()
        controller.tabStyle = .toolbar
        func labelTabs() {
            for tab in tabs {
                tab.item.label = tab.title.text
                tab.item.viewController?.title = tab.title.text
            }
        }
        labelTabs()
        controller.tabViewItems = tabs.map(\.item)
        let window = NSWindow(contentViewController: controller)
        window.title = tabs.first?.title.text ?? title.text
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        retitlers[id] = { [weak window, weak controller] in
            guard let window, let controller else { return }
            labelTabs()
            // The title is the name of the open tab, as in system apps.
            let index = controller.selectedTabViewItemIndex
            window.title = tabs.indices.contains(index) ? tabs[index].title.text : title.text
        }
        present(window, id: id, onClose: onClose)
    }

    private func present(_ window: NSWindow, id: String,
                         shouldClose: (() -> Bool)? = nil,
                         onKey: ((NSEvent) -> Bool)? = nil,
                         onClose: (() -> Void)? = nil) {
        window.isReleasedWhenClosed = false
        window.center()
        windows[id] = window
        if let shouldClose {
            let closeGuard = CloseGuard(shouldClose)
            guards[id] = closeGuard
            window.delegate = closeGuard
        }
        keyHandlers[id] = onKey

        let observer = ObserverToken()
        observer.token = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self, weak window] _ in
            MainActor.assumeIsolated {
                self?.windows[id] = nil
                self?.guards[id] = nil
                self?.keyHandlers[id] = nil
                self?.retitlers[id] = nil
                // The observer is no longer needed, so remove it to avoid piling up.
                if let token = observer.token {
                    NotificationCenter.default.removeObserver(token)
                    observer.token = nil
                }
                onClose?()
                // Release the window content (editor images and so on) right after closing.
                DispatchQueue.main.async {
                    window?.contentViewController = nil
                }
            }
        }

        // Open on the current desktop, not where the window was last time.
        window.collectionBehavior.insert(.moveToActiveSpace)
        // Resizable windows can go full screen themselves, the rest may appear over a full-screen app.
        if !window.styleMask.contains(.resizable) {
            window.collectionBehavior.insert(.fullScreenAuxiliary)
        }
        bringToFront(window)
    }

    /// The user asked for this window, so it must appear above everything. An app without a Dock icon
    /// may not get focus right after a menu click, so the window floats until the user has worked
    /// with it and switched away. After that it is a regular window and doesn't get in the way.
    private func bringToFront(_ window: NSWindow) {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.level = .floating
        NSApp.comeForward()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        // The menu gives focus back to the previous app when it closes, so ask once more after that.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak window] in
            guard let window, window.isVisible, !window.isKeyWindow, NSApp.modalWindow == nil else { return }
            NSApp.comeForward()
            window.makeKeyAndOrderFront(nil)
        }
    }

    func selectTab(_ index: Int, id: String) {
        guard let tabs = windows[id]?.contentViewController as? NSTabViewController,
              tabs.tabViewItems.indices.contains(index) else { return }
        tabs.selectedTabViewItemIndex = index
    }

    /// Close at once, without questions.
    func close(id: String) {
        windows[id]?.close()
    }

    /// Close as with the red button: the window may ask first (see shouldClose).
    func requestClose(id: String) {
        windows[id]?.performClose(nil)
    }

    func window(id: String) -> NSWindow? { windows[id] }

    func show(_ window: NSWindow) { bringToFront(window) }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let key = NSApp.keyWindow,
              let id = windows.first(where: { $0.value === key })?.key else { return false }
        return keyHandlers[id]?(event) ?? false
    }

    // MARK: ⌘Q and ⌘W

    private var keyMonitor: Any?

    /// ⌘Q and ⌘W close only the ScreenShelf window (settings, editor, shelf),
    /// not the whole app. To quit completely, use Quit in the menu bar icon's menu.
    /// Keys are matched by position (Q/W), so they work on a Russian layout too.
    func installCloseShortcuts() {
        guard keyMonitor == nil else { return }
        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: nil, queue: .main
        ) { [weak self] note in
            let id = (note.object as? NSWindow).map(ObjectIdentifier.init)
            // A closing menu takes focus for a moment too, so check where it ended up.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                MainActor.assumeIsolated {
                    guard let window = self?.windows.values.first(where: { ObjectIdentifier($0) == id }),
                          !window.isKeyWindow else { return }
                    window.level = .normal
                }
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let isQuit = event.keyCode == 12   // Q
            let isClose = event.keyCode == 13  // W
            guard modifiers == .command, isQuit || isClose else {
                let handled = MainActor.assumeIsolated { WindowManager.shared.handleKey(event) }
                return handled ? nil : event
            }
            let closed = MainActor.assumeIsolated { WindowManager.shared.closeFrontWindow() }
            // ⌘Q never quits the whole app; ⌘W without our window works as usual.
            return (closed || isQuit) ? nil : event
        }
    }

    /// Closes the ScreenShelf window that has focus.
    @discardableResult
    func closeFrontWindow() -> Bool {
        guard let key = NSApp.keyWindow else { return false }
        if key is ShelfPanel {
            AppState.shared.shelf.hide()
            return true
        }
        if windows.values.contains(where: { $0 === key }) {
            key.performClose(nil)
            return true
        }
        return false
    }
}

/// Asks the window whether it can close (red button, ⌘W, ⌘Q).
private final class CloseGuard: NSObject, NSWindowDelegate {
    private let shouldClose: () -> Bool

    init(_ shouldClose: @escaping () -> Bool) {
        self.shouldClose = shouldClose
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { shouldClose() }
}

/// Holds the observer token so it can be removed from the handler itself.
private final class ObserverToken {
    var token: NSObjectProtocol?
}

extension NSApplication {
    /// Takes focus even when another app is active. Call only when the user asked for a window.
    func comeForward() {
        activate()
        NSRunningApplication.current.activate(options: [.activateAllWindows])
    }
}
