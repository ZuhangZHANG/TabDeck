import AppKit
import ServiceManagement
import XCTest
@testable import TabDeck

final class LoginItemTests: XCTestCase {
    private final class Service: LoginItemService {
        var status: SMAppService.Status = .notRegistered
        var operations: [Bool] = []
        var registrationResult: SMAppService.Status = .enabled
        var fail = false

        func register() throws {
            operations.append(true)
            if fail { throw CocoaError(.fileWriteNoPermission) }
            status = registrationResult
        }

        func unregister() throws {
            operations.append(false)
            if fail { throw CocoaError(.fileWriteNoPermission) }
            status = .notRegistered
        }
    }

    @MainActor func testOptInAndIdempotentChanges() async {
        let service = Service()
        let item = LoginItem(service: service)
        item.refresh()
        item.setEnabled(false)
        XCTAssertFalse(item.enabled)
        XCTAssertTrue(service.operations.isEmpty)
        item.setEnabled(true)
        item.setEnabled(true)
        XCTAssertTrue(item.enabled)
        item.setEnabled(false)
        item.setEnabled(false)
        XCTAssertFalse(item.enabled)
        XCTAssertFalse(item.changeFailed)
        XCTAssertEqual(service.operations, [true, false])
    }

    @MainActor func testSystemEditsAreReadWithoutTryingToRegisterAgain() async {
        let service = Service()
        service.status = .enabled
        let item = LoginItem(service: service)
        XCTAssertTrue(item.enabled)
        for state: SMAppService.Status in [.requiresApproval, .notRegistered, .notFound, .enabled] {
            service.status = state
            item.refresh()
            XCTAssertEqual(item.status, state)
            XCTAssertEqual(item.enabled, state == .enabled)
        }
        XCTAssertTrue(service.operations.isEmpty)
    }

    @MainActor func testMissingInitialRecordIsNotAnError() async {
        let service = Service()
        service.status = .notFound
        let item = LoginItem(service: service)
        XCTAssertFalse(item.enabled)
        XCTAssertEqual(item.hint, .loginHint)
        service.fail = true
        item.setEnabled(true)
        XCTAssertEqual(item.hint, .loginUnavailable)
        service.fail = false
        item.setEnabled(true)
        XCTAssertTrue(item.enabled)
        XCTAssertEqual(item.hint, .loginHint)
        XCTAssertEqual(AppLanguage.chinese[.openAtLogin], "登录时启动")
        XCTAssertEqual(AppLanguage.english[.openAtLogin], "Open at Login")
    }

    @MainActor func testPendingApprovalDoesNotClaimSuccessOrReregister() async {
        let service = Service()
        service.registrationResult = .requiresApproval
        var opens = 0
        let item = LoginItem(service: service, openSettings: { opens += 1 })
        item.setEnabled(true)
        XCTAssertFalse(item.enabled)
        XCTAssertEqual(item.status, .requiresApproval)
        XCTAssertFalse(item.changeFailed)
        XCTAssertEqual(opens, 0)
        item.setEnabled(true)
        XCTAssertEqual(opens, 1)
        XCTAssertEqual(service.operations, [true])
        service.status = .enabled
        item.refresh()
        XCTAssertTrue(item.enabled)
        XCTAssertEqual(service.operations, [true])
    }

    @MainActor func testFailuresKeepTheEffectiveSystemValueAndAllowRetry() async {
        let service = Service()
        let item = LoginItem(service: service)
        service.fail = true
        item.setEnabled(true)
        XCTAssertTrue(item.changeFailed)
        XCTAssertFalse(item.enabled)
        service.fail = false
        item.setEnabled(true)
        XCTAssertTrue(item.enabled)
        XCTAssertFalse(item.changeFailed)
        service.fail = true
        item.setEnabled(false)
        XCTAssertTrue(item.enabled)
        XCTAssertTrue(item.changeFailed)
        service.status = .notRegistered
        item.refresh()
        XCTAssertFalse(item.enabled)
        XCTAssertFalse(item.changeFailed)
    }

    @MainActor func testOnlyLoginLaunchSkipsSettings() async {
        func event(_ id: AEEventID, _ marker: OSType? = nil) -> NSAppleEventDescriptor {
            let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: id,
                                               targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                                               transactionID: AETransactionID(kAnyTransactionID))
            if let marker {
                event.setParam(NSAppleEventDescriptor(enumCode: marker), forKeyword: AEKeyword(keyAEPropData))
            }
            return event
        }
        let login = OSType(keyAELaunchedAsLogInItem)
        let open = AEEventID(kAEOpenApplication)
        XCTAssertTrue(LoginItem.launchedAtLogin(event(open, login)))
        XCTAssertFalse(LoginItem.launchedAtLogin(nil))
        XCTAssertFalse(LoginItem.launchedAtLogin(event(open)))
        XCTAssertFalse(LoginItem.launchedAtLogin(event(open, OSType(keyAELaunchedAsServiceItem))))
        XCTAssertFalse(LoginItem.launchedAtLogin(event(AEEventID(kAEReopenApplication), login)))
    }
}
