import XCTest
import CoreGraphics
@testable import DeckKit

final class DeckTests: XCTestCase {
    func testRecencyAndFreeze() {
        var history = History<Int>()
        history.reconcile([2, 3, 2, 6, 1])
        history.used(1)
        let session = history.ordered
        history.used(6)
        history.used(6)
        history.reconcile([1, 6, 3, 4, 5])
        XCTAssertEqual(session, [1, 2, 3, 6])
        XCTAssertEqual(history.ordered, [6, 1, 3, 4, 5])
    }

    func testRefreshIndependence() {
        var positions = [Double]()
        for hz in [60, 90, 120] {
            var spring = Spring(0)
            spring.target = 1
            for _ in 0..<(hz / 10) { spring.advance(1 / Double(hz)) }
            positions.append(spring.value)
            spring.target = 0
            for _ in 0..<hz { spring.advance(1 / Double(hz)) }
            XCTAssertTrue(spring.settled)
        }
        XCTAssertEqual(positions[0], positions[2], accuracy: 1e-8)
        XCTAssertEqual(positions[1], positions[2], accuracy: 1e-8)
    }

    func testStackNeighboursStayOverlappedDuringHandoff() {
        for size in [CGSize(width: 1440, height: 900), CGSize(width: 3024, height: 1964),
                     CGSize(width: 2560, height: 1080), CGSize(width: 500, height: 222)] {
            let layout = DeckGeometry(size: size, count: 12)
            for index in 0...10 {
                let position = Double(index) + 0.5
                let left = layout.rect(for: index + 1, position: position)
                let right = layout.rect(for: index, position: position)
                XCTAssertLessThan(left.minX, right.minX)
                XCTAssertGreaterThan(left.maxX, right.minX)
                XCTAssertGreaterThan(right.maxX, left.maxX)
                XCTAssertTrue(layout.bounds.contains(layout.rect(for: index, position: Double(index))))
            }
        }
    }

    func testFixedStackExposesSelectedCardInBothDirections() {
        for size in [CGSize(width: 1440, height: 900), CGSize(width: 2560, height: 1080),
                     CGSize(width: 584, height: 220), CGSize(width: 900, height: 1440)] {
            for count in [1, 2, 3, 7, 8, 23] {
                let g = DeckGeometry(size: size, count: count)
                for tick in 0...((count - 1) * 20) {
                    let pos = Double(tick) / 20
                    let indices = g.group(pos, mode: .stack)
                    let frames = indices.map { g.rect(for: $0, position: pos) }
                    for (front, back) in zip(frames, frames.dropFirst()) {
                        XCTAssertGreaterThan(front.minX, back.minX)
                        XCTAssertGreaterThan(front.maxX, back.maxX)
                        XCTAssertLessThan(front.minX, back.maxX)
                    }
                    if tick % 20 == 0 {
                        let focus = tick / 20
                        let rect = g.rect(for: focus, position: pos)
                        XCTAssertTrue(g.bounds.contains(rect))
                        if focus > 0 {
                            let edge = g.rect(for: focus - 1, position: pos).minX
                            XCTAssertGreaterThan((edge - rect.minX) / rect.width, 0.95)
                        }
                    }
                }
            }
        }
    }

    func testSwipeAndCancellation() {
        var swipe = Swipe()
        func step(_ count: Int, _ x: Double, _ y: Double) -> [Sweep] {
            swipe.sample(fingers: count, required: 4, centroid: CGPoint(x: x, y: y), timestamp: 0)
        }
        XCTAssertTrue(step(3, 0.2, 0.2).isEmpty)
        XCTAssertTrue(step(4, 0.2, 0.2).isEmpty)
        XCTAssertEqual(step(4, 0.2, 0.38).first, .begin(up: true))
        _ = step(4, 0.4, 0.38)
        XCTAssertEqual(step(2, 0.4, 0.38), [.end(completed: true, navigated: true)])
        _ = step(0, 0, 0)
        _ = step(4, 0.2, 0.4)
        XCTAssertEqual(step(4, 0.2, 0.32).first, .begin(up: false))
        _ = step(4, 0.2, 0.398)
        XCTAssertEqual(step(0, 0, 0), [.end(completed: false, navigated: false)])
        _ = step(4, 0.2, 0.2)
        XCTAssertTrue(step(4, 0.5, 0.22).isEmpty)
        XCTAssertTrue(step(4, 0.5, 0.74).isEmpty)
        XCTAssertTrue(step(0, 0, 0).isEmpty)
    }

    func testOpensWithMostRecentOnRightAndSevenVisible() {
        for n in [1,2,3,5,6,7,8,12,24] {
            let g = DeckGeometry(size: CGSize(width: 1440, height: 900), count:n)
            let visible = (0..<n).filter { g.visibility($0, position:0, mode:.stack) > 0 }
            XCTAssertEqual(visible, Array(0..<min(n,7)))
            let frames = visible.map { g.rect(for:$0, position:0) }
            for frame in frames { XCTAssertTrue(g.bounds.contains(frame)) }
            for (a,b) in zip(frames,frames.dropFirst()) {
                XCTAssertGreaterThan(a.minX,b.minX)
                XCTAssertGreaterThan(a.width,b.width)
            }
            let last = Double(n-1)
            XCTAssertEqual(g.visibility(n-1,position:last,mode:.stack),1)
            for mode in Layout.allCases {
                for index in 0..<n {
                    XCTAssertTrue(g.group(Double(index),mode:mode).contains(index))
                }
            }
        }
    }

    func testGridVerticalNavigationStopsAtEdgesAndCrossesPages() {
        let g = DeckGeometry(size: CGSize(width: 1440, height: 900), count: 18)
        for index in 0..<4 {
            XCTAssertEqual(g.verticalNeighbor(of: index, direction: -1), index)
            XCTAssertEqual(g.verticalNeighbor(of: 8 + index, direction: 1), 12 + index)
            XCTAssertEqual(g.verticalNeighbor(of: 12 + index, direction: -1), 8 + index)
        }
        // Last row has two cards centered under the middle two columns.
        XCTAssertEqual((12...15).map { g.verticalNeighbor(of: $0, direction: 1) }, [16, 16, 17, 17])
        XCTAssertEqual((16...17).map { g.verticalNeighbor(of: $0, direction: -1) }, [13, 14])
        XCTAssertEqual((16...17).map { g.verticalNeighbor(of: $0, direction: 1) }, [16, 17])
    }

    func testGridVerticalNavigationChoosesNearestColumnAtEverySize() {
        for size in [CGSize(width: 1440, height: 900), CGSize(width: 2560, height: 1080)] {
            for count in 1...27 {
                let g = DeckGeometry(size: size, count: count)
                for index in 0..<count {
                    for direction in [-1, 1] {
                        let target = g.verticalNeighbor(of: index, direction: direction)
                        let row = index / g.columns + direction
                        let candidates = (0..<count).filter { $0 / g.columns == row }
                        guard !candidates.isEmpty else {
                            XCTAssertEqual(target, index)
                            continue
                        }
                        XCTAssertTrue(candidates.contains(target))
                        let x = g.rect(for: index, position: Double(index), mode: .grid).midX
                        let distance = abs(g.rect(for: target, position: Double(target), mode: .grid).midX - x)
                        for other in candidates {
                            let otherX = g.rect(for: other, position: Double(other), mode: .grid).midX
                            XCTAssertLessThanOrEqual(distance, abs(otherX - x) + 0.0001)
                        }
                    }
                }
            }
        }
    }

    func testPagesAndNoOverlaps() {
        for size in [CGSize(width:1440,height:900), CGSize(width:2560,height:1080), CGSize(width:584,height:283)] {
            let g = DeckGeometry(size:size,count:27)
            XCTAssertEqual(g.group(0,mode:.grid),0...11)
            XCTAssertEqual(g.group(12,mode:.grid),12...23)
            XCTAssertEqual(g.group(26,mode:.grid),24...26)
            for start in [0,12,24] {
                var previous: [CGRect] = []
                for i in g.group(Double(start),mode:.grid) {
                    let r = g.rect(for:i,position:Double(start),mode:.grid)
                    XCTAssertTrue(g.bounds.contains(r))
                    XCTAssertFalse(previous.contains { $0.intersects(r) })
                    previous.append(r)
                }
            }
        }
    }

    func testMotionReversalAndPositionOfZoom() {
        var s = Spring(0)
        s.target = 6
        s.advance(0.08)
        let velocity = s.velocity
        s.target = 0
        XCTAssertEqual(velocity,s.velocity)
        for _ in 0..<120 { s.advance(1.0/120) }
        XCTAssertEqual(s.value,0)
        let g = DeckGeometry(size:CGSize(width:1440,height:900),count:18)
        for i in [0,3,7,10,17] {
            let rect = g.rect(for:i,position:Double(i),mode:.zoom)
            XCTAssertEqual(rect.midX,g.bounds.midX,accuracy:0.0001)
            XCTAssertTrue(g.bounds.contains(rect))
        }
    }
}
