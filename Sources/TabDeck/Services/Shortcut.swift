import Carbon.HIToolbox
import AppKit

/// Only a hardware key code and the four supported modifier bits are persisted.
struct Shortcut: Hashable {
    let keyCode: Int
    let modifiers: Int

    // This identity is only used for holding/releasing the opt-in event tap.
    // It never enters the Carbon preset list or the shortcut recorder.
    static let commandTab = Shortcut(kVK_Tab, cmdKey)
    static let optionTab = Shortcut(kVK_Tab, optionKey)
    static let controlSpace = Shortcut(kVK_Space, controlKey | optionKey)
    static let commandUp = Shortcut(kVK_UpArrow, cmdKey | shiftKey)
    static let presets: [Shortcut] = [.optionTab, .controlSpace, .commandUp]
    private static let bits: [(NSEvent.ModifierFlags, Int, String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"),
        (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")
    ]
    private static let functions = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20
    ]
    private static let symbols = [
        kVK_Return:"↩", kVK_Tab:"Tab", kVK_Space:"Space", kVK_Delete:"⌫", kVK_ForwardDelete:"⌦",
        kVK_UpArrow:"↑", kVK_DownArrow:"↓", kVK_LeftArrow:"←", kVK_RightArrow:"→",
        kVK_Home:"↖", kVK_End:"↘", kVK_PageUp:"⇞", kVK_PageDown:"⇟",
        kVK_ANSI_KeypadEnter:"⌤", kVK_ANSI_KeypadClear:"Clear",
        kVK_ANSI_Keypad0:"Num 0", kVK_ANSI_Keypad1:"Num 1", kVK_ANSI_Keypad2:"Num 2",
        kVK_ANSI_Keypad3:"Num 3", kVK_ANSI_Keypad4:"Num 4", kVK_ANSI_Keypad5:"Num 5",
        kVK_ANSI_Keypad6:"Num 6", kVK_ANSI_Keypad7:"Num 7", kVK_ANSI_Keypad8:"Num 8",
        kVK_ANSI_Keypad9:"Num 9", kVK_ANSI_KeypadPlus:"Num +", kVK_ANSI_KeypadMinus:"Num −",
        kVK_ANSI_KeypadMultiply:"Num ×", kVK_ANSI_KeypadDivide:"Num ÷",
        kVK_ANSI_KeypadEquals:"Num =", kVK_ANSI_KeypadDecimal:"Num ."
    ]
    private init(_ code: Int, _ modifiers: Int) {
        self.keyCode = code
        self.modifiers = modifiers
    }
    var stored: [Int] { [keyCode, modifiers] }
    init?(stored: [Int]?) {
        guard let pair = stored, pair.count == 2, (0...127).contains(pair[0]),
              pair[1] & ~(controlKey | optionKey | shiftKey | cmdKey) == 0 else { return nil }
        self.init(pair[0], pair[1])
        if problem != nil { return nil }
    }
    static func preferred(_ defaults: UserDefaults) -> Shortcut {
        if let key = Shortcut(stored: defaults.array(forKey:"shortcutBinding") as? [Int]) { return key }
        let old = defaults.integer(forKey:"shortcut")
        return presets.indices.contains(old) ? presets[old] : .optionTab
    }
    static func modifierTitle(_ flags: NSEvent.ModifierFlags) -> String {
        bits.compactMap { flags.contains($0.0) ? $0.2 : nil }.joined()
    }
    private static func mask(_ flags: NSEvent.ModifierFlags) -> Int {
        bits.reduce(0) { $0 | (flags.contains($1.0) ? $1.1 : 0) }
    }
    func matches(_ code: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        keyCode == Int(code) && modifiers == Self.mask(flags)
    }

    enum Capture: Equatable { case cancel, invalid(Phrase), recorded(Shortcut) }
    static func capture(code: UInt16, flags: NSEvent.ModifierFlags) -> Capture {
        if code == kVK_Escape { return .cancel }
        let key = Shortcut(Int(code), mask(flags))
        if let error = key.problem { return .invalid(error) }
        return .recorded(key)
    }
    private var problem: Phrase? {
        if Self.functions.contains(keyCode) { return nil }
        if modifiers & (cmdKey | optionKey | controlKey) == 0 { return .modifierRequired }
        if keyCode == kVK_Tab && (modifiers == cmdKey || modifiers == (cmdKey | shiftKey)) {
            return .useSwitcher
        }
        if (modifiers == cmdKey && [kVK_ANSI_Q,kVK_ANSI_W,kVK_ANSI_Comma,kVK_ANSI_H].contains(keyCode))
            || (keyCode == kVK_Tab && modifiers & cmdKey != 0) {
            return .reserved
        }
        if keyCode == kVK_Escape || keyName == nil { return .unsupported }
        return nil
    }
    var title: String {
        let prefix = Self.bits.compactMap { modifiers & $0.1 != 0 ? $0.2 : nil }.joined()
        return (prefix.isEmpty ? "" : prefix + " ") + (keyName ?? "?")
    }

    private var keyName: String? {
        if let name = Self.symbols[keyCode] { return name }
        if let f = Self.functions.firstIndex(of:keyCode) { return "F" + String(f+1) }
        guard (0...127).contains(keyCode) else { return nil }
        // Translate without the pressed modifiers, including when a Chinese IME is active.
        if let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
           let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) {
            let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
            if let bytes = CFDataGetBytePtr(data) {
                let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to:UCKeyboardLayout.self)
                var dead: UInt32 = 0
                var chars = [UniChar](repeating:0,count:8)
                var length = 0
                let result = UCKeyTranslate(layout,UInt16(keyCode),UInt16(kUCKeyActionDisplay),0,
                    UInt32(LMGetKbdType()),OptionBits(kUCKeyTranslateNoDeadKeysMask),&dead,8,&length,&chars)
                if result == noErr, length > 0, chars[0] >= 33, chars[0] < 0xf700 {
                    return String(utf16CodeUnits:chars,count:length).uppercased()
                }
            }
        }
        // A process without a WindowServer may not have a keyboard input source.
        let us = ["A","S","D","F","H","G","Z","X","C","V","§","B","Q","W","E","R","Y","T",
                  "1","2","3","4","6","5","=","9","7","-","8","0","]","O","U","[","I","P",
                  "","L","J","'","K",";","\\",",","/","N","M",".","","","`"]
        return us.indices.contains(keyCode) && !us[keyCode].isEmpty ? us[keyCode] : nil
    }
}

/// Only shortcuts start a hold. Opening the menu or swiping never arms it.
struct ShortcutHold {
    let shortcut: Shortcut
    let heldFlags: NSEvent.ModifierFlags

    init(_ shortcut: Shortcut) {
        self.shortcut = shortcut
        var required = NSEvent.ModifierFlags()
        if shortcut.modifiers & controlKey != 0 { required.insert(.control) }
        if shortcut.modifiers & optionKey != 0 { required.insert(.option) }
        if shortcut.modifiers & cmdKey != 0 { required.insert(.command) }
        // Shift can be released independently when used to reverse direction.
        if required.isEmpty && shortcut.modifiers & shiftKey != 0 { required.insert(.shift) }
        heldFlags = required
    }

    func shouldFinish(flags: NSEvent.ModifierFlags, keyReleased: Bool = false) -> Bool {
        if heldFlags.isEmpty { return keyReleased }
        return flags.intersection(heldFlags).isEmpty
    }

    func reverse(_ code: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        flags.contains(.shift) && shortcut.modifiers & shiftKey == 0
            && shortcut.matches(code, flags:flags.subtracting(.shift))
    }
}
