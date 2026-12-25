import ScreenCaptureKit
import XCTest
@testable import TabDeck

final class PreviewAccessTests: XCTestCase {
    private static let declined = NSError(domain: SCStreamErrorDomain, code: SCStreamError.Code.userDeclined.rawValue)

    @MainActor func testPassiveChecksRespectIntentAndNeverRequestAccess() {
        var allowed = false
        let access = PreviewAccess(preflight: { allowed }, probe: { XCTFail("unexpected prompt"); return true })
        access.refresh(preference: nil)
        XCTAssertEqual(access.state, .off)
        access.refresh(preference: true)
        XCTAssertEqual(access.state, .waiting)
        XCTAssertTrue(access.state.requested)
        XCTAssertTrue(access.state.needsHelp)
        allowed = true
        access.refresh(preference: true)
        XCTAssertEqual(access.state, .ready)
        access.refresh(preference: false)
        XCTAssertEqual(access.state, .off)
        access.refresh(preference: nil)
        XCTAssertEqual(access.state, .ready)
    }

    @MainActor func testRecheckUsesKitAndCoalescesRequests() async {
        var allowed = false
        var count = 0
        let access = PreviewAccess(preflight: { allowed }, probe: { count += 1; return true })
        access.refresh(preference: true)
        let first = access.check()
        let second = access.check()
        access.refresh(preference: true)
        XCTAssertEqual(access.state, .checking)
        await first.value
        await second.value
        XCTAssertEqual(count, 1)
        access.refresh(preference: true)
        XCTAssertEqual(access.state, .ready)
        allowed = true
        access.refresh(preference: true)
        allowed = false
        access.refresh(preference: true)
        XCTAssertEqual(access.state, .waiting)
    }

    @MainActor func testDeniedDoesNotLoopButCanRecover() async {
        var allowed = true
        var declined = true
        let access = PreviewAccess(preflight: { allowed }, probe: {
            if declined { throw Self.declined }
            return true
        })
        await access.check().value
        XCTAssertEqual(access.state, .denied)
        for _ in 0..<5 { access.refresh(preference: true) }
        XCTAssertEqual(access.state, .denied)
        declined = false
        await access.check().value
        XCTAssertEqual(access.state, .ready)
        access.captureDenied()
        access.refresh(preference: true)
        XCTAssertEqual(access.state, .denied)
        allowed = false
        access.refresh(preference: true)
        allowed = true
        access.refresh(preference: true)
        XCTAssertEqual(access.state, .ready)
    }

    @MainActor func testUnrelatedErrorAndEmptyListAreNotDenials() async {
        let other = NSError(domain: "test", code: Self.declined.code)
        let access = PreviewAccess(preflight: { false }, probe: { throw other })
        await access.check().value
        XCTAssertEqual(access.state, .unavailable)
        let empty = PreviewAccess(preflight: { false }, probe: { false })
        await empty.check().value
        XCTAssertEqual(empty.state, .unavailable)
    }

    @MainActor func testTurningOffRejectsLateAccessResult() async {
        let started = expectation(description: "Waiting for authorization")
        var continuation: CheckedContinuation<Bool, Never>?
        let access = PreviewAccess(preflight: { true }, probe: {
            await withCheckedContinuation { pending in
                continuation = pending
                started.fulfill()
            }
        })
        let request = access.check()
        await fulfillment(of: [started], timeout: 2)
        access.refresh(preference: false)
        continuation?.resume(returning: true)
        await request.value
        XCTAssertEqual(access.state, .off)
        XCTAssertFalse(access.state.requested)
    }

    @MainActor func testRevocationDuringCapturePurgesCachedWindowsAndStopsWork() async throws {
        let denied = expectation(description: "Revoked")
        let image = try XCTUnwrap(Samples.makeCards(miniature: true)[0].preview)
        let previews = Previews { ids, deliver in
            deliver(ids[0], image)
            throw Self.declined
        }
        previews.onPermissionDenied = { denied.fulfill() }
        previews.setEnabled(true)
        previews.refresh([5]) { pid, _ in XCTAssertNotNil(previews.image(for: pid)) }
        await fulfillment(of: [denied], timeout: 2)
        XCTAssertFalse(previews.enabled)
        previews.setEnabled(true)
        XCTAssertNil(previews.image(for: 5))
    }
}
