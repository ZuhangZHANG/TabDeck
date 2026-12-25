import AppKit
import DeckKit
import XCTest
@testable import TabDeck

final class HoverTests: XCTestCase {
    private let size = CGSize(width: 1440, height: 900)

    @MainActor private func opened(_ layout: DeckKit.Layout, cards: [Card]) -> DeckView {
        let view = DeckView()
        view.frame = CGRect(origin: .zero, size: size)
        view.changeMode(layout, animate: false)
        view.prepare(cards, index: 1, demo: true, deferReveal: true)
        view.revealHeldCards()
        view.sampleFrame(position: 1)
        return view
    }

    private func center(_ index: Int, mode: DeckKit.Layout) -> CGPoint {
        let rect = DeckGeometry(size: size, count: 7).rect(for: index, position: 1, mode: mode)
        return CGPoint(x: rect.midX, y: rect.midY)
    }

    @MainActor func testReleasePicksHoveredCardInEveryLayoutWithoutClickingOrReordering() async {
        let cards = Samples.makeCards(miniature: true)
        let geometry = DeckGeometry(size: size, count: cards.count)
        for mode in DeckKit.Layout.allCases {
            let view = opened(mode, cards: cards)
            let target: CGPoint
            switch mode {
            case .stack:
                let back = geometry.rect(for: 3, position: 1)
                let front = geometry.rect(for: 2, position: 1)
                target = CGPoint(x: (back.minX + front.minX)/2, y: back.midY)
            case .flow:
                // Aim at the exposed side of the cover, away from its nearer neighbour.
                let rect = geometry.rect(for: 3, position: 1, mode: .flow)
                target = CGPoint(x: rect.midX - rect.width * 0.17, y: rect.midY)
            case .grid:
                target = center(3, mode: mode)
            case .zoom:
                target = CGPoint(x: size.width * 0.5, y: size.height * 0.113)
            }
            var chosen: [pid_t] = []
            view.onFinish = { if let card = $0 { chosen.append(card.pid) } }
            view.pointerMoved(to: target)
            XCTAssertEqual(view.shortcutSelection, 3, "\(mode)")
            XCTAssertEqual(view.accessibilityValue() as? String, cards[3].name)
            XCTAssertEqual(view.targetIndex, 1)
            XCTAssertTrue(chosen.isEmpty)
            view.commitShortcut()
            view.commitShortcut()
            XCTAssertEqual(chosen, [cards[3].pid], "\(mode)")
            view.clear()
        }
    }

    @MainActor func testStationaryPointerJitterAndLeavingCardKeepKeyboardSelection() async {
        let cards = Samples.makeCards(miniature: true)
        let view = opened(.grid, cards: cards)
        let parked = center(5, mode: .grid)
        view.beginShortcutSelection(at: parked)
        view.pointerMoved(to: parked)
        view.pointerMoved(to: CGPoint(x: parked.x + 1, y: parked.y))
        XCTAssertEqual(view.shortcutSelection, 1)
        view.pointerMoved(to: center(4, mode: .grid))
        XCTAssertEqual(view.shortcutSelection, 4)
        view.pointerMoved(to: CGPoint(x: 12, y: 20))
        XCTAssertEqual(view.shortcutSelection, 1)
        var chosen: pid_t?
        view.onFinish = { chosen = $0?.pid }
        view.commitShortcut()
        XCTAssertEqual(chosen, cards[1].pid)
        view.clear()
    }

    @MainActor func testTabAfterHoverAndLaterPointerMovement() async {
        let cards = Samples.makeCards(miniature: true)
        for direction in [-1, 1] {
            let view = opened(.grid, cards: cards)
            let point = center(4, mode: .grid)
            view.pointerMoved(to: point)
            view.step(direction, wrap: true)
            view.pointerMoved(to: point)
            XCTAssertEqual(view.shortcutSelection, 4 + direction)
            view.pointerMoved(to: center(6, mode: .grid))
            var chosen: pid_t?
            view.onFinish = { chosen = $0?.pid }
            view.commitShortcut()
            XCTAssertEqual(chosen, cards[6].pid)
            view.clear()
        }
    }

    @MainActor func testOpeningMotionAndCancellationNeverLeakIntoNextQuickTap() async {
        let cards = Samples.makeCards(miniature: true)
        let view = DeckView()
        view.frame = CGRect(origin: .zero, size: size)
        view.changeMode(.grid, animate: false)
        var results = [pid_t]()
        view.onFinish = { results.append($0?.pid ?? 0) }
        view.prepare(cards, index: 1, demo: true, deferReveal: true)
        view.pointerMoved(to: center(4, mode: .grid))
        view.revealHeldCards()
        view.sampleFrame(position: 1, progress: 0.88)
        XCTAssertEqual(view.shortcutSelection, 4)
        view.dismiss()
        view.commitShortcut()
        XCTAssertFalse(results.contains(cards[4].pid))
        view.clear()
        view.prepare(cards, index: 1, demo: true, deferReveal: true)
        view.pointerMoved(to: center(5, mode: .grid))
        view.commitShortcut()
        XCTAssertEqual(results.last, cards[1].pid)
        view.clear()
    }

    @MainActor func testMenuPreviewHoverDoesNotArmShortcut() async {
        let cards = Samples.makeCards(miniature: true)
        let view = DeckView()
        view.frame = CGRect(origin: .zero, size: size)
        view.changeMode(.grid, animate: false)
        view.prepare(cards, index: 1, demo: true)
        view.sampleFrame(position: 1)
        view.pointerMoved(to: center(3, mode: .grid))
        XCTAssertEqual(view.shortcutSelection, 1)
        view.beginShortcutSelection(at: center(3, mode: .grid))
        view.pointerMoved(to: center(4, mode: .grid))
        XCTAssertEqual(view.shortcutSelection, 4)
        view.setPosition(2, instant: true)
        XCTAssertEqual(view.shortcutSelection, 2)
        view.clear()
    }

    @MainActor func testMouseMoveThenModifierReleaseForPresetAndCustomKeys() async throws {
        let cards = Samples.makeCards(miniature: true)
        let custom = try XCTUnwrap(Shortcut(stored: [2, 6656]))
        for key in Shortcut.presets + [custom] {
            let view = opened(.grid, cards: cards)
            let hold = ShortcutHold(key)
            var chosen: pid_t?
            view.onFinish = { chosen = $0?.pid }
            // Deliver only to this offscreen view, never to the system event queue.
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: .mouseMoved, location: center(6, mode: .grid), modifierFlags: hold.heldFlags,
                timestamp: 1, windowNumber: 0, context: nil, eventNumber: 1, clickCount: 0, pressure: 0))
            view.mouseMoved(with: event)
            XCTAssertFalse(hold.shouldFinish(flags: hold.heldFlags, keyReleased: true))
            XCTAssertNil(chosen)
            if hold.shouldFinish(flags: []) { view.commitShortcut() }
            XCTAssertEqual(chosen, cards[6].pid, key.title)
            view.clear()
        }
    }

    @MainActor func testLayoutChangesKeepTheHighlightedCardOnRelease() async {
        let cards = Samples.makeCards(miniature: true)
        for mode in [DeckKit.Layout.stack, .flow, .zoom] {
            let view = opened(.grid, cards: cards)
            view.pointerMoved(to: center(4, mode: .grid))
            XCTAssertEqual(view.shortcutSelection, 4)
            view.changeMode(mode)
            XCTAssertEqual(view.shortcutSelection, 4)
            XCTAssertEqual(view.selected, 4)
            var picked: pid_t?
            view.onFinish = { picked = $0?.pid }
            view.commitShortcut()
            XCTAssertEqual(picked, cards[4].pid)
            view.clear()
        }
    }

    @MainActor func testGridArrowKeysStayPutAtRowBoundaries() async throws {
        let view = opened(.grid, cards: Samples.makeCards(miniature: true))
        defer { view.clear() }
        func arrow(_ code: UInt16) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                           timestamp: 0, windowNumber: 0, context: nil, characters: "",
                                           charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
        }
        view.setPosition(2, instant: true)
        view.keyDown(with: try arrow(126))
        XCTAssertEqual(view.targetIndex, 2)
        view.setPosition(4, instant: true)
        view.keyDown(with: try arrow(125))
        XCTAssertEqual(view.targetIndex, 4)
        view.keyDown(with: try arrow(126))
        XCTAssertLessThan(view.targetIndex, 4)
    }
}
