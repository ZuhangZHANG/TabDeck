import AppKit
import Carbon.HIToolbox
import XCTest
@testable import TabDeck

final class ShortcutTests: XCTestCase {
    @MainActor func testCaptureAndPersistence() async throws {
        let flags: NSEvent.ModifierFlags = [.option,.control,.capsLock,.shift]
        let result = Shortcut.capture(code:UInt16(kVK_ANSI_D), flags:flags)
        guard case .recorded(let custom) = result else { return XCTFail("Expected a custom shortcut") }
        XCTAssertEqual(custom.modifiers,optionKey|controlKey|shiftKey)
        XCTAssertEqual(Shortcut(stored:custom.stored),custom)
        XCTAssertTrue(custom.title.hasPrefix("⌃⌥⇧ "))
        XCTAssertTrue(custom.matches(UInt16(kVK_ANSI_D), flags:flags.subtracting(.capsLock)))
        XCTAssertFalse(custom.matches(UInt16(kVK_ANSI_D), flags:flags.union(.command)))
        XCTAssertFalse(custom.matches(UInt16(kVK_ANSI_J), flags:flags))
        XCTAssertEqual(Shortcut.modifierTitle([.command,.function,.option]),"⌥⌘")
        XCTAssertNil(Shortcut(stored:[-3,999]))
        XCTAssertNil(Shortcut(stored:[120]))
        let suite = "TabDeckTests." + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName:suite))
        defer { preferences.removePersistentDomain(forName:suite) }
        preferences.set(2,forKey:"shortcut")
        XCTAssertEqual(Shortcut.preferred(preferences), .commandUp)
        preferences.set(custom.stored,forKey:"shortcutBinding")
        XCTAssertEqual(Shortcut.preferred(preferences),custom)
    }

    @MainActor func testSafetyAndEscape() async throws {
        for (code,flags) in [(kVK_ANSI_A,NSEvent.ModifierFlags()),(kVK_ANSI_K,.shift),
                             (kVK_ANSI_Q,.command),(kVK_Tab,.command)] {
            guard case .invalid = Shortcut.capture(code:UInt16(code),flags:flags) else {
                return XCTFail("Ordinary typing and reserved commands must be protected")
            }
        }
        XCTAssertEqual(Shortcut.capture(code:UInt16(kVK_Escape), flags:.option),.cancel)
        guard case .recorded(let function) = Shortcut.capture(code:UInt16(kVK_F16), flags:.function)
            else { return XCTFail("Function key support") }
        XCTAssertEqual(function.title,"F16")
        let prefs = Preferences()
        prefs.shortcut = .optionTab
        prefs.startRecording()
        prefs.record(code:UInt16(kVK_ANSI_T),flags:[])
        XCTAssertTrue(prefs.recording)
        XCTAssertNotNil(prefs.shortcutError)
        prefs.record(code:UInt16(kVK_Escape),flags:[])
        XCTAssertNil(prefs.shortcutError)
        XCTAssertFalse(prefs.recording)
        XCTAssertEqual(prefs.shortcut,.optionTab)
        prefs.startRecording()
        prefs.heldModifiers = "⌥"
        prefs.cancelRecording()
        XCTAssertEqual(prefs.heldModifiers,"")
        XCTAssertFalse(prefs.recording)
        XCTAssertEqual(prefs.shortcut,.optionTab)
    }

    func testRegistrationConflictPreservesActiveKey() {
        var released: [UInt32] = []
        do {
            let slot = ShortcutSlot()
            XCTAssertTrue(slot.bind(.optionTab) { _,id in { released.append(id) } })
            XCTAssertTrue(slot.bind(.optionTab) { _,_ in XCTFail("duplicate registration"); return nil })
            XCTAssertFalse(slot.bind(.commandUp) { _,_ in nil })
            XCTAssertEqual(slot.current,.optionTab)
            XCTAssertEqual(slot.id,1)
            XCTAssertTrue(released.isEmpty)
            XCTAssertTrue(slot.bind(.controlSpace) { _,id in { released.append(id) } })
            XCTAssertEqual(slot.current,.controlSpace)
            XCTAssertEqual(released,[1])
        }
        XCTAssertEqual(released,[1,2])
    }
}
