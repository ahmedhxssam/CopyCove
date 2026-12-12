import Carbon.HIToolbox

/// Registers only the chosen shortcut. No global keystroke monitor is installed.
final class GlobalShortcut {
    var onPress: (() -> Void)?

    private let identifier = EventHotKeyID(signature: OSType(0x4343_6F76), id: 1) // CCov
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?

    @discardableResult
    func register(alternate: Bool) -> Bool {
        unregister()
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let target = GetApplicationEventTarget()
        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
            var id = EventHotKeyID(signature: 0, id: 0)
            let result = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, numericCast(MemoryLayout<EventHotKeyID>.size), nil, &id
            )
            guard result == noErr, id.signature == shortcut.identifier.signature,
                  id.id == shortcut.identifier.id else { return OSStatus(eventNotHandledErr) }
            shortcut.onPress?()
            return noErr
        }, 1, &spec, context, &handler)
        guard status == noErr else { return false }

        let modifiers = alternate ? UInt32(controlKey | optionKey) : UInt32(cmdKey | shiftKey)
        let result = RegisterEventHotKey(UInt32(kVK_ANSI_V), modifiers, identifier, target, 0, &registration)
        guard result == noErr else {
            unregister()
            return false
        }
        return true
    }

    func unregister() {
        if let registration {
            UnregisterEventHotKey(registration)
            self.registration = nil
        }
        if let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
    }

    deinit { unregister() }
}
