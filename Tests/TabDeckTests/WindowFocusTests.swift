import AppKit
import ApplicationServices
import XCTest
@testable import TabDeck

final class WindowFocusTests: XCTestCase {
    // Stand-ins only. These tests never inspect, raise or focus other apps.
    private func info(_ id: CGWindowID, owner: pid_t) -> [String: Any] {
        [kCGWindowNumber as String: NSNumber(value: id),
         kCGWindowOwnerPID as String: NSNumber(value: owner)]
    }

    @MainActor func testExactSelectionRequiresBothWindowLists() async {
        let pid = getpid()
        let first = AXUIElementCreateApplication(pid)
        let second = AXUIElementCreateApplication(pid)
        let open: [CGWindowID: AXUIElement] = [101: first, 102: second]
        let row = info(102, owner: pid)
        XCTAssertTrue(WindowFocus.target(102, pid: pid, info: row, open: open) === second)
        XCTAssertNil(WindowFocus.target(102, pid: pid, info: nil, open: open))
        XCTAssertNil(WindowFocus.target(102, pid: pid, info: row, open: [101: first]))
        XCTAssertNil(WindowFocus.target(102, pid: pid, info: info(101, owner: pid), open: open))
        XCTAssertNil(WindowFocus.target(102, pid: pid, info: info(102, owner: pid + 1), open: open))
    }

    @MainActor func testInvalidIdentifiersFailWithoutActivatingAnApp() async {
        XCTAssertNil(WindowFocus.windowTitles(for: -1))
        XCTAssertFalse(WindowFocus.activate(.current, windowID: kCGNullWindowID))
    }
}
