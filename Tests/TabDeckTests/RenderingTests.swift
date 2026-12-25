import XCTest
import AppKit
import DeckKit
@testable import TabDeck

final class RenderingTests: XCTestCase {
    @MainActor func testNavigationAndSelection() async throws {
        let view = DeckView()
        view.frame = CGRect(x:0, y:0, width:1440, height:900)
        view.prepare(Samples.cards, index:0, demo:true, interactive:true)
        view.sampleFrame(position:0)
        view.step(-1)
        XCTAssertEqual(view.targetIndex,0)
        view.step(1)
        XCTAssertEqual(view.targetIndex,1)
        view.sampleFrame(position:1)
        for mode in DeckKit.Layout.allCases {
            view.changeMode(mode,animate:false)
            XCTAssertEqual(view.selected,1)
            XCTAssertEqual(view.cards[view.selected].name,"备忘录")
        }
        view.sampleFrame(position:6)
        view.step(1,wrap:true)
        XCTAssertEqual(view.targetIndex,0)
        view.clear()
        XCTAssertTrue(view.cards.isEmpty)
    }

    @MainActor func testStackLayerOrderNeverChangesOnReversalOrHover() async {
        let host = CALayer()
        let g = DeckGeometry(size: CGSize(width: 1440, height: 900), count: 7)
        let nodes = Samples.cards.enumerated().map { index, card in
            let node = CardNode(card, host: host, scale: 2)
            node.size(CGSize(width: g.width, height: g.height), small: false)
            return node
        }
        for tick in Array(0...120) + Array((0...120).reversed()) {
            let pos = Double(tick) / 20
            for (i, node) in nodes.enumerated() {
                node.hover.snap(i == Int(pos.rounded()) ? 1 : 0)
                node.position(g.rect(for: i, position: pos), index: i, z: pos - Double(i),
                              exposure: 0...1440, alpha: 1, caption: 1, style: .stack, mini: false)
                XCTAssertGreaterThan(node.label.zPosition, node.root.zPosition)
                if i > 0 {
                    XCTAssertGreaterThan(nodes[i - 1].root.zPosition, node.label.zPosition)
                }
            }
        }
        nodes.forEach { $0.remove() }
    }

    @MainActor func testArtwork() async throws {
        let view = DeckView()
        view.frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let language: AppLanguage = ProcessInfo.processInfo.environment["TABDECK_LANGUAGE"] == "en" ? .english : .chinese
        let cards = Samples.makeCards(miniature: false, language: language)
        XCTAssertEqual(cards.count, 7)
        XCTAssertTrue(cards.allSatisfy { $0.pid < 0 && $0.preview != nil && $0.source == nil })
        view.prepare(cards, index: 0, demo: true, interactive: true)
        view.sampleFrame(position: 2.5)
        XCTAssertEqual(view.selected, 3)
        for mode in DeckKit.Layout.allCases {
            view.changeMode(mode, animate: false)
            XCTAssertEqual(view.selected, 3)
        }
        if let path = ProcessInfo.processInfo.environment["TABDECK_GALLERY"] {
            try Showcase.artwork(view, directory: URL(fileURLWithPath: path))
        }
        if let path = ProcessInfo.processInfo.environment["TABDECK_MOVIE"] {
            try Showcase.sequence(view, directory: URL(fileURLWithPath: path))
        }
        view.clear()
    }
}
