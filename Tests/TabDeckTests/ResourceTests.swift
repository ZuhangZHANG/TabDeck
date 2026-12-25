import AppKit
import XCTest
@testable import TabDeck

final class ResourceTests: XCTestCase {
    func testDriverFiltersOrdinaryTouchesButKeepsGestureEnd() {
        var gate = ContactGate(fingers: 3)
        for n in [1, 1, 2, 2, 1, 0] { XCTAssertFalse(gate.accepts(n,device: 1)) }
        XCTAssertTrue(gate.accepts(3,device: 1))
        XCTAssertFalse(gate.accepts(1,device: 2))
        XCTAssertTrue(gate.accepts(2,device: 1))
        XCTAssertTrue(gate.accepts(0,device: 1))
        XCTAssertFalse(gate.accepts(1,device: 1))
        gate = ContactGate(fingers: 4)
        XCTAssertFalse(gate.accepts(3,device: 1))
        XCTAssertTrue(gate.accepts(4,device: 1))
        XCTAssertTrue(gate.accepts(1,device: 1))
        XCTAssertFalse(gate.accepts(0,device: 1))
    }

    func testCaptureSizesPreserveAspect() {
        let window = CGSize(width: 1920, height: 1200)
        XCTAssertEqual(Previews.pixelSize(window,focused:true),CGSize(width:1280,height:800))
        XCTAssertEqual(Previews.pixelSize(window,focused:false),CGSize(width:704,height:440))
        let narrow = CGSize(width: 700, height: 1400)
        XCTAssertEqual(Previews.pixelSize(narrow,focused:false),CGSize(width:240,height:480))
    }

    @MainActor func testQuickSwitchDoesNotCreateThumbnails() async throws {
        let view = DeckView()
        view.frame = CGRect(x:0,y:0,width:1512,height:982)
        var batches = 0
        var lookups = 0
        view.onVisibility = { _ in batches += 1 }
        view.cachedPreview = { _ in lookups += 1; return nil }
        let cards = (1...20).map { Card(pid:Int32($0),name:"Test",icon:nil,tint:.blue) }
        view.prepare(cards,index:1,demo:false,deferReveal:true)
        view.step(1,wrap:true)
        view.commitShortcut()
        XCTAssertEqual(batches,0)
        XCTAssertEqual(lookups,0)
        view.prepare(cards,index:1,demo:false,deferReveal:true)
        view.step(1,wrap:true)
        view.revealHeldCards()
        XCTAssertEqual(view.selected,2)
        XCTAssertEqual(batches,1)
        XCTAssertEqual(lookups,8)
        view.clear()
    }

    @MainActor func testCardsDoNotPinHiddenPreviews() async throws {
        let view = DeckView()
        view.frame = CGRect(x:0,y:0,width:1512,height:982)
        let image = try XCTUnwrap(Samples.makeCards(miniature:true)[0].preview)
        view.cachedPreview = { _ in image }
        let cards = (1...36).map { Card(pid:Int32($0),name:"Test",icon:nil,tint:.blue) }
        view.prepare(cards,index:0,demo:false,interactive:true)
        for i in 0..<36 {
            view.setPosition(Double(i),instant:true)
            XCTAssertNotNil(view.cards[i].preview)
            XCTAssertLessThanOrEqual(view.cards.compactMap { $0.preview }.count, 8)
        }
        XCTAssertNil(view.cards.first?.preview)
        view.clear()
    }

    @MainActor func testIdlePurgeAndScrollCoalescing() async throws {
        let delivered = expectation(description: "Newest focus received")
        let image = try XCTUnwrap(Samples.makeCards(miniature:true)[0].preview)
        var calls = 0
        let previews = Previews(idleLifetime:25_000_000) { ids, deliver in
            calls += 1
            XCTAssertEqual(ids.first,36)
            deliver(36,image)
        }
        previews.setEnabled(true)
        for i in 1...36 {
            previews.refresh([CGWindowID(i)]) { _,_ in delivered.fulfill() }
        }
        await fulfillment(of:[delivered],timeout:2)
        previews.stop()
        XCTAssertNotNil(previews.image(for:36))
        try await Task.sleep(nanoseconds:120_000_000)
        XCTAssertNil(previews.image(for:36))
        XCTAssertEqual(calls,1)
    }
}
