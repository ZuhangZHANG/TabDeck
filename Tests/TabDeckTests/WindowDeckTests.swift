import AppKit
import DeckKit
import XCTest
@testable import TabDeck

final class WindowDeckTests: XCTestCase {
    private let size = CGSize(width: 1440, height: 900)
    private func window(_ id: CGWindowID, pid: pid_t = 7, title: String? = nil) -> PreviewWindow {
        PreviewWindow(pid: pid, id: id, layer: 0, size: CGSize(width: 640, height: 400),
                      onScreen: true, title: title)
    }

    func testDistinctWindowsFilterClosedForeignAndDuplicateIDs() {
        let card = Card(pid: 7, name: "Docs", icon: nil, tint: .blue, windowID: 11, windowCount: 3)
        let raw = [window(11), window(12), window(14, pid: 99), window(13), window(12), window(15)]
        let group = card.expanded(windows: raw, titles: [11: "Draft", 12: "Draft", 13: "", 14: "Other"],
                                  language: .english)
        XCTAssertEqual(group.map(\.windowID), [11,12,13])
        XCTAssertEqual(group.map(\.name), ["Draft · 1", "Draft · 2", "Window 3"])
        XCTAssertTrue(group.allSatisfy { $0.isWindow && $0.pid == 7 && $0.windowCount == 1 })
        XCTAssertEqual(card.expanded(windows: [window(15, title: "  表格  "), window(16)], titles: nil,
                                     language: .chinese).map(\.name), ["表格", "窗口 2"])
    }

    @MainActor private func deck() -> DeckView {
        let view = DeckView()
        view.frame = CGRect(origin: .zero, size: size)
        let apps = [Card(pid: 5, name: "Browser", icon: nil, tint: .red, windowID: 9),
                    Card(pid: 7, name: "Docs", icon: nil, tint: .blue, windowID: 11, windowCount: 2)]
        let items = [window(11, title: "One"), window(12, title: "Two")]
        view.windowsForApp = { $0.expanded(windows: items, titles: nil, language: .english) }
        view.changeMode(.flow)
        view.prepare(apps, index: 1, demo: false, deferReveal: true)
        return view
    }

    @MainActor func testEscapeRestoresParentAndReleasingChoosesSpecificWindow() async {
        let view = deck()
        defer { view.clear() }
        var groups: [String?] = []
        view.onWindowGroup = { groups.append($0) }
        var finished: [CGWindowID?] = []
        view.onFinish = { finished.append($0?.windowID) }
        view.expandWindows(at: 0)
        XCTAssertFalse(view.showingWindows)
        view.expandWindows(at: 1)
        XCTAssertEqual(view.style, .grid)
        XCTAssertEqual(view.cards.map(\.name), ["One", "Two"])
        view.step(1, wrap: true)
        view.escape()
        XCTAssertEqual(view.targetIndex, 1)
        XCTAssertEqual(view.style, .flow)
        XCTAssertEqual(view.cards.map(\.name), ["Browser", "Docs"])
        XCTAssertEqual(groups, ["Docs", nil])
        XCTAssertTrue(finished.isEmpty)
        view.beginShortcutSelection()
        view.expandWindows(at: 1)
        view.step(1, wrap: true)
        view.commitShortcut()
        XCTAssertEqual(finished, [12])
    }

    @MainActor func testRightClickAndBacktickOpenWindowsWithoutLosingAppSelection() async throws {
        let view = deck()
        defer { view.clear() }
        view.revealHeldCards()
        let cell = DeckGeometry(size: size, count: 2).rect(for: 1, position: 1, mode: .flow)
        let click = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown, location: CGPoint(x: cell.midX, y: cell.midY), modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 0))
        func backtick(repeated: Bool) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                           timestamp: 0, windowNumber: 0, context: nil, characters: "",
                                           charactersIgnoringModifiers: "", isARepeat: repeated, keyCode: 50))
        }
        // Backtick also works before the opening animation has settled.
        view.keyDown(with: try backtick(repeated: false))
        XCTAssertTrue(view.showingWindows)
        view.keyDown(with: try backtick(repeated: true))
        XCTAssertTrue(view.showingWindows)
        view.keyDown(with: try backtick(repeated: false))
        XCTAssertFalse(view.showingWindows)
        XCTAssertEqual(view.targetIndex, 1)
        view.rightMouseDown(with: click)
        XCTAssertTrue(view.showingWindows)
        XCTAssertEqual(view.style, .grid)
    }

    @MainActor func testTwoWindowsFromSameProcessReceiveIndependentPreviews() async throws {
        let view = deck()
        defer { view.clear() }
        let cards = Samples.makeCards(miniature: true)
        let one = try XCTUnwrap(cards[0].preview), two = try XCTUnwrap(cards[1].preview)
        let done = expectation(description: "Both window images delivered")
        done.expectedFulfillmentCount = 2
        let previews = Previews { ids, deliver in
            XCTAssertEqual(ids, [11, 12])
            deliver(12, two)
            deliver(11, one)
        }
        defer { previews.clear() }
        previews.setEnabled(true)
        view.onTargets = { previews.setTargets($0) }
        view.onVisibility = { [weak view] ids in
            previews.refresh(ids) { id, image in
                view?.replace(id, with: image)
                done.fulfill()
            }
        }
        view.expandWindows(at: 1)
        await fulfillment(of: [done], timeout: 2)
        XCTAssertTrue(view.cards[0].preview === one)
        XCTAssertTrue(view.cards[1].preview === two)
        XCTAssertTrue(previews.image(for: 11) === one)
        XCTAssertTrue(previews.image(for: 12) === two)
        previews.drop(7)
        XCTAssertNil(previews.image(for: 11))
        XCTAssertNil(previews.image(for: 12))
    }

    @MainActor func testLongWindowTitlesFitNarrowGridCellsAndRecoverWhenEnlarged() async throws {
        let card = Card(pid: 7, name: String(repeating: "Report ", count: 15) + "· 2",
                        icon: nil, tint: .blue, windowID: 11, isWindow: true)
        let node = CardNode(card, host: CALayer(), scale: 2)
        node.size(CGSize(width: 640, height: 400), small: false)
        let text = try XCTUnwrap(node.label.sublayers?.compactMap { $0 as? CATextLayer }.first)
        let fullWidth = text.frame.width
        let grid = DeckGeometry(size: size, count: 12)
        for mode in [DeckKit.Layout.grid, .zoom] {
            let cell = grid.rect(for: 0, position: 0, mode: mode)
            node.position(cell, index: 0, z: 0, exposure: cell.minX...cell.maxX, alpha: 1,
                          caption: 1, style: mode, mini: false)
            XCTAssertEqual(text.opacity, 1)
            XCTAssertEqual(text.truncationMode, .middle)
            XCTAssertGreaterThan(text.frame.width, 0)
            XCTAssertLessThanOrEqual(node.label.convert(text.frame, to: node.label.superlayer).maxX, cell.maxX)
            if mode == .grid { XCTAssertLessThan(text.frame.width, fullWidth) }
            else { XCTAssertEqual(text.frame.width, fullWidth, accuracy: 0.01) }
        }
    }

    @MainActor func testWindowBadgeHitAreaAndNarrowStack() async {
        let card = Card(pid: 7, name: "Docs", icon: nil, tint: .blue, windowID: 11, windowCount: 2)
        let node = CardNode(card, host: CALayer(), scale: 2)
        let rect = CGRect(x: 50, y: 100, width: 640, height: 400)
        node.size(rect.size, small: false)
        for mode in DeckKit.Layout.allCases {
            node.position(rect, index: 0, z: 0, exposure: rect.minX...rect.maxX, alpha: 1,
                          caption: 1, style: mode, mini: false)
            XCTAssertTrue(node.windowButtonContains(CGPoint(x: rect.maxX - 44, y: rect.maxY - 26)), "\(mode)")
            XCTAssertFalse(node.windowButtonContains(CGPoint(x: rect.midX, y: rect.midY)))
        }
        node.position(rect, index: 0, z: -1, exposure: rect.minX...(rect.minX+48), alpha: 1,
                      caption: 1, style: .stack, mini: false)
        XCTAssertFalse(node.windowButtonContains(CGPoint(x: rect.maxX - 44, y: rect.maxY - 26)))
    }
}
