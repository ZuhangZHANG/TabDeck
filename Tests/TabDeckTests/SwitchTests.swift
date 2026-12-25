import AppKit
import XCTest
import Carbon.HIToolbox
@testable import TabDeck

final class SwitchTests: XCTestCase {
    func testHoldModifiersAndBareFunctionKey() throws {
        let tab = ShortcutHold(.optionTab)
        XCTAssertFalse(tab.shouldFinish(flags:.option,keyReleased:true))
        XCTAssertTrue(tab.shouldFinish(flags:[]))
        XCTAssertTrue(tab.reverse(UInt16(kVK_Tab),flags:[.option,.shift]))
        XCTAssertFalse(tab.reverse(UInt16(kVK_Tab),flags:[.option]))
        let space = ShortcutHold(.controlSpace)
        XCTAssertFalse(space.shouldFinish(flags:[.option,.control],keyReleased:true))
        XCTAssertFalse(space.shouldFinish(flags:.option))
        XCTAssertTrue(space.shouldFinish(flags:.capsLock))
        let up = ShortcutHold(.commandUp)
        XCTAssertFalse(up.shouldFinish(flags:.command))
        XCTAssertTrue(up.shouldFinish(flags:.shift))
        guard case .recorded(let fKey) = Shortcut.capture(code:UInt16(kVK_F17),flags:.function)
            else { return XCTFail() }
        let single = ShortcutHold(fKey)
        XCTAssertFalse(single.shouldFinish(flags:[]))
        XCTAssertTrue(single.shouldFinish(flags:[],keyReleased:true))
    }

    @MainActor func testRapidReleaseAndEscape() async {
        let view = DeckView()
        view.frame = CGRect(x:0,y:0,width:1280,height:800)
        var chosen: [String] = []
        view.onFinish = { card in chosen.append(card?.name ?? "cancel") }
        view.prepare(Samples.cards,index:1,demo:true,deferReveal:true)
        view.commitShortcut()
        view.commitShortcut()
        XCTAssertEqual(chosen,["备忘录"])
        view.prepare(Samples.cards,index:1,demo:true,deferReveal:true)
        view.step(1,wrap:true)
        view.step(1,wrap:true)
        view.commitShortcut()
        XCTAssertEqual(chosen.last,"日历")
        view.prepare(Samples.cards,index:1,demo:true,deferReveal:true)
        view.dismiss()
        view.commitShortcut()
        XCTAssertEqual(chosen.last,"cancel")
        view.clear()
    }

    func testWindowPriorityAndOtherSpaces() {
        func w(_ app:pid_t,_ n:UInt32,_ on:Bool,_ width:CGFloat=800,_ layer:Int=0) -> PreviewWindow {
            PreviewWindow(pid:app,id:n,layer:layer,size:CGSize(width:width,height:500),onScreen:on)
        }
        let windows = [w(4,41,false),w(4,42,true),w(4,43,true),w(4,44,true,80),
                       w(8,81,false),w(8,82,false,900),w(12,121,true,800,5)]
        let ids = PreviewWindow.select(windows,order:[121,44,43,42])
        XCTAssertEqual(ids,[4:43,8:82])
    }

    @MainActor func testNoCaptureWithoutConsentAndIgnoreLateResults() async throws {
        let start = expectation(description:"thumbnail requested")
        var pending: Previews.Delivery?
        let previews = Previews { ids,deliver in
            XCTAssertEqual(ids.first,17)
            pending = deliver
            start.fulfill()
        }
        var callbacks = 0
        previews.refresh([17]) { _,_ in XCTFail("capture disabled") }
        XCTAssertNil(pending)
        previews.setEnabled(true)
        previews.refresh([17]) { _,_ in callbacks += 1 }
        await fulfillment(of:[start],timeout:2)
        let image = try XCTUnwrap(Samples.cards.first?.preview)
        pending?(17,image)
        XCTAssertNotNil(previews.image(for:17))
        previews.setEnabled(false)
        pending?(17,image)
        XCTAssertEqual(callbacks,1)
        previews.setEnabled(true)
        XCTAssertNil(previews.image(for:17))
    }

    func testCustomHoldAndRelease() throws {
        guard case .recorded(let key) = Shortcut.capture(code: UInt16(kVK_ANSI_D),
                                                         flags:[.control,.command,.option])
        else { return XCTFail("Expected a recordable shortcut") }
        let held = ShortcutHold(key)
        XCTAssertFalse(held.shouldFinish(flags:[.command,.option],keyReleased:true))
        XCTAssertFalse(held.shouldFinish(flags:.control))
        XCTAssertTrue(held.shouldFinish(flags:.shift))
        XCTAssertTrue(held.reverse(UInt16(kVK_ANSI_D),flags:[.control,.command,.option,.shift]))
    }

    @MainActor func testFocusedCardGetsNewImageAndLateCaptureIsIgnored() async throws {
        var cards = Array(Samples.cards.prefix(3))
        let first = try XCTUnwrap(cards[0].preview)
        let second = try XCTUnwrap(cards[1].preview)
        for i in cards.indices { cards[i].preview = nil }
        let ready = expectation(description:"First page delivered")
        let refreshed = expectation(description:"Focus changed")
        var requests = [[pid_t]]()
        var last: Previews.Delivery?
        let previews = Previews { ids, deliver in
            requests.append(ids)
            last = deliver
            if requests.count == 1 {
                deliver(ids[0],first)
                ready.fulfill()
            } else if requests.count == 2 {
                deliver(ids[0],second)
                refreshed.fulfill()
            }
        }
        previews.setEnabled(true)
        let view = DeckView()
        view.frame = CGRect(x:0,y:0,width:1280,height:800)
        view.onVisibility = { [weak view] ids in
            previews.refresh(ids) { [weak view] pid, image in view?.replace(pid,with:image) }
        }
        view.prepare(cards,index:1,demo:false,interactive:true)
        await fulfillment(of:[ready],timeout:2)
        XCTAssertEqual(requests.first?.first,cards[1].pid)
        XCTAssertTrue(view.cards[1].preview === first)
        view.setPosition(2,instant:true)
        await fulfillment(of:[refreshed],timeout:2)
        XCTAssertEqual(requests.last?.first,cards[2].pid)
        XCTAssertTrue(view.cards[2].preview === second)
        previews.stop()
        last?(cards[2].pid,first)
        XCTAssertTrue(view.cards[2].preview === second)
        view.clear()
    }
}
