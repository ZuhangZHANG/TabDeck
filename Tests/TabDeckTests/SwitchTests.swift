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
        let ids = PreviewWindow.groups(windows,order:[121,44,43,42,82])
        XCTAssertEqual(ids.mapValues { $0.map(\.id) }, [4: [43, 42], 8: [82]])
    }

    func testLastWindowClosedAndReopenedWithoutQuitting() {
        // Window titles are unavailable without Screen Recording permission.
        func info(_ id: UInt32, layer: Int = 0, alpha: CGFloat = 1, width: CGFloat = 800) -> [String: Any] {
            [kCGWindowOwnerPID as String: NSNumber(value: 17),
             kCGWindowNumber as String: NSNumber(value: id),
             kCGWindowLayer as String: NSNumber(value: layer),
             kCGWindowBounds as String: CGRect(x: 0, y: 0, width: width, height: 500).dictionaryRepresentation,
             kCGWindowAlpha as String: NSNumber(value: Double(alpha)),
             kCGWindowIsOnscreen as String: true]
        }
        func targets(_ rows: [[String: Any]]) -> [pid_t: CGWindowID] {
            let windows = rows.compactMap(PreviewWindow.init(info:))
            return PreviewWindow.groups(windows, order: windows.map(\.id)).compactMapValues { $0.first?.id }
        }
        let helpers = [info(20, layer: 3), info(21, alpha: 0), info(22, width: 30), [:]]
        XCTAssertEqual(targets([info(41), info(42)] + helpers), [17: 41])
        XCTAssertEqual(targets([info(42)] + helpers), [17: 42])
        XCTAssertTrue(targets(helpers).isEmpty)
        // TextEdit retains the normal-sized, fully opaque surface after Cmd-W.
        var closed = info(42)
        closed.removeValue(forKey: kCGWindowIsOnscreen as String)
        XCTAssertTrue(PreviewWindow.groups([closed].compactMap(PreviewWindow.init(info:)), order: []).isEmpty)
        XCTAssertEqual(targets([info(43)] + helpers), [17: 43])
    }

    func testOffscreenSurfacesNeedAnOpenWindowOrAPlaceOnAnotherSpace() {
        let windows = (1...5).map { pid in
            PreviewWindow(pid: pid_t(pid), id: UInt32(pid * 10), layer: 0,
                          size: CGSize(width: 600, height: 400), onScreen: pid == 1)
        }
        var checked = Set<pid_t>()
        let ids = PreviewWindow.groups(windows, order: [10, 20]) { pid in
            checked.insert(pid)
            return pid == 4 || pid == 5 // Confirmed minimized window or hidden app.
        }
        XCTAssertEqual(checked, [3, 4, 5])
        XCTAssertEqual(ids.compactMapValues { $0.first?.id }, [1: 10, 2: 20, 4: 40, 5: 50])
    }

    func testShortcutDoesNotSkipFirstCardWhenFrontAppHasNoWindow() {
        let forward = CommandTabRouter.Direction.forward
        XCTAssertEqual(forward.initialIndex(count: 3, firstIsCurrent: false), 0)
        XCTAssertEqual(forward.initialIndex(count: 3, firstIsCurrent: true), 1)
        XCTAssertEqual(forward.initialIndex(count: 1, firstIsCurrent: true), 0)
        XCTAssertEqual(CommandTabRouter.Direction.backward.initialIndex(count: 3, firstIsCurrent: false), 2)
    }

    @MainActor func testClosedAndReplacedWindowsCannotReuseCachedPreviews() async throws {
        let image = try XCTUnwrap(Samples.makeCards(miniature: true).first?.preview)
        let ready = expectation(description: "Initial previews")
        var late: Previews.Delivery?
        let previews = Previews { ids, deliver in
            late = deliver
            for pid in ids { deliver(pid, image) }
            ready.fulfill()
        }
        previews.setEnabled(true)
        func card(_ pid: pid_t, _ id: CGWindowID) -> Card {
            Card(pid: pid, name: "App", icon: nil, tint: .blue, windowID: id)
        }
        previews.setTargets([card(1, 11), card(2, 21), card(3, 31)])
        previews.refresh([11, 21, 31]) { _, _ in }
        await fulfillment(of: [ready], timeout: 2)
        previews.stop()
        XCTAssertNotNil(previews.image(for: 11))
        XCTAssertNotNil(previews.image(for: 21))
        previews.setTargets([card(2, 22), card(3, 31)])
        late?(11, image)
        late?(21, image)
        XCTAssertNil(previews.image(for: 11))
        XCTAssertNil(previews.image(for: 21))
        XCTAssertTrue(previews.image(for: 31) === image)
        previews.clear()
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
        var requests = [[CGWindowID]]()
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
        XCTAssertEqual(requests.first?.first,cards[1].previewID)
        XCTAssertTrue(view.cards[1].preview === first)
        view.setPosition(2,instant:true)
        await fulfillment(of:[refreshed],timeout:2)
        XCTAssertEqual(requests.last?.first,cards[2].previewID)
        XCTAssertTrue(view.cards[2].preview === second)
        previews.stop()
        last?(cards[2].previewID,first)
        XCTAssertTrue(view.cards[2].preview === second)
        view.clear()
    }
}
