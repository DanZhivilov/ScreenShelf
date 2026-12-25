import Carbon
import SwiftUI

enum HotKeyPreset: String, CaseIterable, Identifiable {
    case optionShiftS
    case controlOptionS
    case controlShiftS
    case optionShiftSpace

    var id: String { rawValue }

    var title: String {
        switch self {
        case .optionShiftS: return "⌥⇧S"
        case .controlOptionS: return "⌃⌥S"
        case .controlShiftS: return "⌃⇧S"
        case .optionShiftSpace: return tr("⌥⇧Пробел", "⌥⇧Space")
        }
    }

    var keyCode: UInt32 {
        switch self {
        case .optionShiftSpace: return UInt32(kVK_Space)
        default: return UInt32(kVK_ANSI_S)
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .optionShiftS, .optionShiftSpace: return UInt32(optionKey | shiftKey)
        case .controlOptionS: return UInt32(controlKey | optionKey)
        case .controlShiftS: return UInt32(controlKey | shiftKey)
        }
    }
}

extension HotKeyPreset {
    /// The same keys for the menu, which draws them the way macOS does.
    var menuShortcut: KeyboardShortcut {
        switch self {
        case .optionShiftS: KeyboardShortcut("s", modifiers: [.option, .shift])
        case .controlOptionS: KeyboardShortcut("s", modifiers: [.control, .option])
        case .controlShiftS: KeyboardShortcut("s", modifiers: [.control, .shift])
        case .optionShiftSpace: KeyboardShortcut(.space, modifiers: [.option, .shift])
        }
    }
}

/// Ready-made key codes, so the rest of the code doesn't need Carbon.
enum HotKeyCombo {
    static let cKey = UInt32(kVK_ANSI_C)
    static let optionShift = UInt32(optionKey | shiftKey)
}

/// Global hot key through Carbon: doesn't need the Accessibility permission.
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    fileprivate let action: @MainActor () -> Void
    /// Hot key number, unique so that handlers don't fire for each other.
    fileprivate let id: UInt32

    init?(id: UInt32 = 1, keyCode: UInt32, modifiers: UInt32, action: @escaping @MainActor () -> Void) {
        self.action = action
        self.id = id

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
                var pressed = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &pressed
                )
                // Someone else's hot key: pass it on to its own handler.
                guard status == noErr, pressed.id == hotKey.id else { return OSStatus(eventNotHandledErr) }
                Task { @MainActor in
                    hotKey.action()
                }
                return noErr
            },
            1,
            &eventType,
            selfPointer,
            &handlerRef
        )
        guard installStatus == noErr else { return nil }

        let hotKeyID = EventHotKeyID(signature: OSType(0x5353_484B), id: id)
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
        guard status == noErr else { return nil }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
