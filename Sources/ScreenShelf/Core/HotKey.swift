import Carbon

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
        case .optionShiftSpace: return "⌥⇧Пробел"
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

/// Глобальный хоткей через Carbon: не требует разрешения «Универсальный доступ».
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    fileprivate let action: @MainActor () -> Void

    init?(keyCode: UInt32, modifiers: UInt32, action: @escaping @MainActor () -> Void) {
        self.action = action

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData -> OSStatus in
                guard let userData else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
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

        let hotKeyID = EventHotKeyID(signature: OSType(0x5353_484B), id: 1)
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
        guard status == noErr else { return nil }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
