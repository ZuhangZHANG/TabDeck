import AppKit
import Carbon.HIToolbox
import XCTest
import DeckKit
@testable import TabDeck

/// CGEvent instances stay inside the test. No event is posted to other apps.
@MainActor
private final class TestKeySource: CommandTabSource {
    var running = false
    var available = true
    var starts = 0
    var filter: ((CGEventType, CGEvent) -> Bool)?

    func start(_ filter: @escaping (CGEventType, CGEvent) -> Bool) -> Bool {
        starts += 1
        running = available
        if running { self.filter = filter }
        return running
    }
    func stop() {
        running = false
        filter = nil
    }
    func send(_ type: CGEventType, _ key: Int = kVK_Tab,
              _ flags: CGEventFlags = .maskCommand, repeatKey: Bool = false) -> Bool {
        guard let filter else { return false }
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: type != .keyUp) else {
            XCTFail("Cannot create in-memory keyboard event")
            return false
        }
        event.flags = flags
        event.setIntegerValueField(.keyboardEventKeycode, value: Int64(key))
        event.setIntegerValueField(.keyboardEventAutorepeat, value: repeatKey ? 1 : 0)
        XCTAssertEqual(event.getIntegerValueField(.keyboardEventKeycode), Int64(key))
        return filter(type, event)
    }
}

final class CommandTabTests: XCTestCase {
    @MainActor private func drain() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    @MainActor func testOptInDeniedGrantedRevokedAndDisabled() async {
        let source = TestKeySource()
        var trusted = false
        var checks = [Bool]()
        let command = CommandTab(source: source) { prompt in checks.append(prompt); return trusted }
        command.configure(enabled: false)
        command.refresh()
        XCTAssertEqual(command.state, .off)
        XCTAssertTrue(checks.isEmpty)
        command.configure(enabled: true, prompt: true)
        XCTAssertEqual(checks, [true])
        XCTAssertEqual(command.state, .needsAccess)
        XCTAssertEqual(source.starts, 0)
        XCTAssertFalse(source.send(.keyDown))
        trusted = true
        command.refresh()
        command.refresh()
        XCTAssertEqual(command.state, .active)
        XCTAssertEqual(source.starts, 1)
        XCTAssertEqual(checks, [true, false, false])
        trusted = false
        XCTAssertFalse(source.send(.keyDown))
        XCTAssertEqual(command.state, .needsAccess)
        XCTAssertFalse(source.running)
        trusted = true
        command.refresh()
        command.configure(enabled: false)
        XCTAssertFalse(source.running)
        XCTAssertFalse(source.send(.keyDown))
        XCTAssertFalse(command.state.requested)
    }

    @MainActor func testForwardReverseReleaseAndTabUpAfterCommand() async {
        let source = TestKeySource()
        let command = CommandTab(source: source) { _ in true }
        var actions = [CommandTabRouter.Action]()
        command.onAction = { actions.append($0) }
        command.configure(enabled: true)
        XCTAssertTrue(source.send(.keyDown))
        XCTAssertTrue(source.send(.keyUp))
        XCTAssertFalse(source.send(.flagsChanged, kVK_Shift, [.maskShift, .maskCommand]))
        XCTAssertTrue(source.send(.keyDown, kVK_Tab, [.maskShift, .maskCommand, .maskAlphaShift]))
        XCTAssertFalse(source.send(.flagsChanged, kVK_Shift, .maskCommand))
        XCTAssertFalse(source.send(.flagsChanged, kVK_Command, []))
        XCTAssertTrue(source.send(.keyUp, kVK_Tab, []))
        XCTAssertFalse(source.send(.flagsChanged, kVK_Command, []))
        await drain()
        XCTAssertEqual(actions, [.step(.forward), .step(.backward), .release])
        XCTAssertFalse(command.shouldPollRelease)
        XCTAssertFalse(source.send(.keyUp, kVK_Tab, []))
    }

    @MainActor func testEscapeCannotCommitAndRepeatDoesNotReopen() async {
        let source = TestKeySource()
        let command = CommandTab(source: source) { _ in true }
        var actions = [CommandTabRouter.Action]()
        command.onAction = { actions.append($0) }
        command.configure(enabled: true)
        XCTAssertFalse(source.send(.keyDown, kVK_Escape))
        XCTAssertTrue(source.send(.keyDown))
        XCTAssertTrue(source.send(.keyDown, kVK_Escape))
        XCTAssertTrue(source.send(.keyUp, kVK_Escape))
        XCTAssertTrue(source.send(.keyDown, repeatKey: true))
        XCTAssertTrue(source.send(.keyUp))
        XCTAssertFalse(source.send(.flagsChanged, kVK_Command, []))
        await drain()
        XCTAssertEqual(actions, [.step(.forward), .cancel])
        XCTAssertFalse(command.shouldPollRelease)
    }

    @MainActor func testUnrelatedKeysAndShortcutRecorderPassThrough() async {
        let source = TestKeySource()
        let command = CommandTab(source: source) { _ in true }
        command.onAction = { _ in XCTFail("Unexpected switch") }
        command.configure(enabled: true)
        for flags: CGEventFlags in [[], .maskAlternate, .maskShift, .maskControl,
                                    [.maskCommand,.maskAlternate], [.maskCommand,.maskControl],
                                    [.maskCommand,.maskSecondaryFn]] {
            XCTAssertFalse(source.send(.keyDown, kVK_Tab, flags))
            XCTAssertFalse(source.send(.keyUp, kVK_Tab, flags))
        }
        for key in 0...127 where key != kVK_Tab {
            XCTAssertFalse(source.send(.keyDown, key))
            XCTAssertFalse(source.send(.keyUp, key))
        }
        command.canStart = { false }
        XCTAssertFalse(source.send(.keyDown))
        XCTAssertFalse(source.send(.keyUp))
        await drain()
    }

    @MainActor func testSuspendStopAndTimeoutInvalidateQueuedSteps() async {
        let source = TestKeySource()
        let command = CommandTab(source: source) { _ in true }
        command.onAction = { _ in XCTFail("Stale shortcut after shutdown") }
        command.configure(enabled: true)
        XCTAssertTrue(source.send(.keyDown))
        command.suspend()
        XCTAssertFalse(source.running)
        command.resume(enabled: true)
        XCTAssertTrue(source.running)
        XCTAssertTrue(source.send(.keyDown))
        XCTAssertFalse(source.send(.tapDisabledByTimeout))
        await drain()
        XCTAssertEqual(command.state, .active)
        XCTAssertFalse(source.send(.tapDisabledByUserInput))
        command.refresh()
        XCTAssertFalse(source.running)
        XCTAssertEqual(command.state, .unavailable)
        source.available = false
        command.configure(enabled: true)
        XCTAssertEqual(command.state, .unavailable)
        source.available = true
        command.configure(enabled: true)
        XCTAssertTrue(source.send(.keyDown))
        XCTAssertFalse(source.send(.tapDisabledByTimeout))
        command.configure(enabled: false)
        await drain()
        XCTAssertFalse(source.running)
        XCTAssertEqual(command.state, .off)
    }

    @MainActor func testReverseFirstAndFastCommitUseActualDeckTargets() async {
        let view = DeckView()
        view.frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let cards = Samples.cards
        let source = TestKeySource()
        let command = CommandTab(source: source) { _ in true }
        var results = [String]()
        view.onFinish = { results.append($0?.name ?? "cancel") }
        command.onAction = { action in
            switch action {
            case let .step(direction):
                if view.cards.isEmpty {
                    view.prepare(cards, index: direction.initialIndex(count: cards.count),
                                 demo: true, deferReveal: true)
                } else { view.step(direction.rawValue, wrap: true) }
            case .release: view.commitShortcut()
            case .cancel: view.dismiss()
            }
        }
        command.configure(enabled: true)
        XCTAssertTrue(source.send(.keyDown, kVK_Tab, [.maskShift, .maskCommand]))
        XCTAssertTrue(source.send(.keyUp, kVK_Tab, []))
        await drain()
        XCTAssertEqual(results, [cards.last!.name])
        view.clear()
        for _ in 1...3 {
            XCTAssertTrue(source.send(.keyDown))
            XCTAssertTrue(source.send(.keyUp))
        }
        XCTAssertTrue(source.send(.keyDown, kVK_Tab, [.maskShift, .maskCommand]))
        XCTAssertFalse(source.send(.flagsChanged, kVK_Command, []))
        await drain()
        XCTAssertEqual(results, [cards.last!.name, cards[2].name])
        view.clear()
        let hold = ShortcutHold(.commandTab)
        XCTAssertFalse(hold.shouldFinish(flags: [.command, .shift], keyReleased: true))
        XCTAssertTrue(hold.shouldFinish(flags: .shift))
        XCTAssertFalse(Shortcut.presets.contains(.commandTab))
        XCTAssertNil(Shortcut(stored: Shortcut.commandTab.stored))
    }

    @MainActor func testCommandReleaseAcceptsPointerWithoutClick() async {
        let view = DeckView()
        view.frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let cards = Samples.makeCards(miniature: true)
        let source = TestKeySource()
        let command = CommandTab(source: source) { _ in true }
        var chosen: pid_t?
        view.onFinish = { chosen = $0?.pid }
        view.changeMode(.grid, animate: false)
        command.onAction = { action in
            switch action {
            case let .step(direction):
                view.prepare(cards, index: direction.initialIndex(count: cards.count), demo: true, deferReveal: true)
                view.revealHeldCards()
                view.sampleFrame(position: 1)
            case .release: view.commitShortcut()
            case .cancel: view.dismiss()
            }
        }
        command.configure(enabled: true)
        XCTAssertTrue(source.send(.keyDown))
        XCTAssertTrue(source.send(.keyUp))
        await drain()
        let rect = DeckGeometry(size: view.bounds.size, count: cards.count).rect(for: 5, position: 1, mode: .grid)
        view.pointerMoved(to: CGPoint(x: rect.midX, y: rect.midY))
        XCTAssertNil(chosen)
        XCTAssertFalse(source.send(.flagsChanged, kVK_Command, []))
        await drain()
        XCTAssertEqual(chosen, cards[5].pid)
        view.clear()
    }
}
