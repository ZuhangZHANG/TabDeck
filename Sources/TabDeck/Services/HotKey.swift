import Carbon.HIToolbox
import AppKit

/// Install first. A failed registration never displaces a working shortcut.
final class ShortcutSlot {
    private(set) var current: Shortcut?
    private(set) var id: UInt32 = 0
    private var release: (() -> Void)?

    func bind(_ key: Shortcut, register: (Shortcut, UInt32) -> (() -> Void)?) -> Bool {
        if current == key { return true }
        let next = id &+ 1
        guard let remove = register(key,next) else { return false }
        let old = release
        release = remove
        id = next
        current = key
        old?()
        return true
    }
    deinit { release?() }
}

final class HotKey {
    private let slot = ShortcutSlot()
    private var handler: EventHandlerRef?
    var pressed: (() -> Void)?
    var released: (() -> Void)?

    init() {
        var events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let owner = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            guard result == noErr, id.signature == 0x4D44434B, id.id == owner.slot.id
                else { return OSStatus(eventNotHandledErr) }
            if GetEventKind(event) == kEventHotKeyReleased { owner.released?() }
            else { owner.pressed?() }
            return noErr
        }, 2, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func bind(_ value: Shortcut) -> Bool {
        guard handler != nil else { return false }
        return slot.bind(value) { key,id in
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(key.keyCode), UInt32(key.modifiers),
                EventHotKeyID(signature:0x4D44434B,id:id), GetApplicationEventTarget(), 0, &ref)
            guard status == noErr, let ref else { return nil }
            return { UnregisterEventHotKey(ref) }
        }
    }
    deinit { if let handler { RemoveEventHandler(handler) } }
}
