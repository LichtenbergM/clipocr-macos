import AppKit
import Carbon

@MainActor
final class GlobalShortcut {
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var identifier: UInt32 = 0
    private(set) var current: Shortcut?
    var onPress: (() -> Void)?

    /// Keep a working registration until Carbon has accepted the replacement.
    func register(_ shortcut: Shortcut) -> Bool {
        if current == shortcut { return true }
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let context, let event else { return OSStatus(eventNotHandledErr) }
                var key = EventHotKeyID()
                let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                               EventParamType(typeEventHotKeyID), nil,
                                               MemoryLayout<EventHotKeyID>.size, nil, &key)
                guard result == noErr, key.signature == 0x434F4352 else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
                let pressed = key.id
                DispatchQueue.main.async {
                    if owner.identifier == pressed { owner.onPress?() }
                }
                return noErr
            }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { return false }
        }
        let next = EventHotKeyID(signature: 0x434F4352, id: identifier &+ 1)
        var newReference: EventHotKeyRef?
        guard RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, next,
                                  GetApplicationEventTarget(), 0, &newReference) == noErr else { return false }
        if let reference { UnregisterEventHotKey(reference) }
        identifier = next.id
        reference = newReference
        current = shortcut
        return true
    }

    func stop() {
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
        reference = nil
        handler = nil
        current = nil
        onPress = nil
    }
}
