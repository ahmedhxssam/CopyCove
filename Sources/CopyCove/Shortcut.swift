import Carbon.HIToolbox

protocol QueueShortcutBinding: AnyObject {
    var onPress: (() -> Void)? { get set }
    func registerForQueue() -> Bool
    func unregister()
}

/// Both shortcuts share one Carbon handler on the application's main event
/// target. Only explicitly registered hotkeys are received, never raw typing.
final class GlobalShortcut: QueueShortcutBinding {
    var onPress: (() -> Void)?

    private static let signature = OSType(0x4343_6F76) // CCov
    private static var handler: EventHandlerRef?
    private static var routes: [UInt32: (UInt32) -> Void] = [:]

    private let identifier: EventHotKeyID
    private var registration: EventHotKeyRef?
    private var held = false

    init(id: UInt32 = 1) {
        identifier = EventHotKeyID(signature: Self.signature, id: id)
    }

    @discardableResult
    func register(alternate: Bool) -> Bool {
        register(modifiers: alternate ? UInt32(controlKey | optionKey) : UInt32(cmdKey | shiftKey))
    }

    @discardableResult
    func registerForQueue() -> Bool {
        register(modifiers: UInt32(controlKey | shiftKey))
    }

    private func register(modifiers: UInt32) -> Bool {
        unregister()
        guard Self.routes[identifier.id] == nil else { return false }
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_V), modifiers, identifier,
                                         GetApplicationEventTarget(), 0, &registration)
        guard status == noErr, registration != nil else { return false }
        guard Self.installHandler() else {
            unregister()
            return false
        }
        Self.routes[identifier.id] = { [weak self] kind in
            guard let self else { return }
            if kind == UInt32(kEventHotKeyReleased) {
                held = false
            } else if !held {
                // A held key must never drain more than one queued clip.
                held = true
                onPress?()
            }
        }
        return true
    }

    private static func installHandler() -> Bool {
        if handler != nil { return true }
        let specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID(signature: 0, id: 0)
            let result = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, numericCast(MemoryLayout<EventHotKeyID>.size), nil, &id
            )
            guard result == noErr, id.signature == GlobalShortcut.signature,
                  let route = GlobalShortcut.routes[id.id] else { return OSStatus(eventNotHandledErr) }
            route(GetEventKind(event))
            return noErr
        }, numericCast(specs.count), specs, nil, &handler)
        return status == noErr
    }

    func unregister() {
        guard let registration else { return }
        Self.routes.removeValue(forKey: identifier.id)
        UnregisterEventHotKey(registration)
        self.registration = nil
        held = false
        if Self.routes.isEmpty, let handler = Self.handler {
            RemoveEventHandler(handler)
            Self.handler = nil
        }
    }

    deinit { unregister() }
}
