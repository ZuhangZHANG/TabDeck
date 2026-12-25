import AppKit
import ServiceManagement

protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

/// The system owns this preference. Never re-register a disabled item at launch.
@MainActor
final class LoginItem: ObservableObject {
    private let service: any LoginItemService
    private let openSettings: () -> Void
    @Published private(set) var status: SMAppService.Status
    @Published private(set) var changeFailed = false

    init(service: any LoginItemService = SMAppService.mainApp,
         openSettings: @escaping () -> Void = SMAppService.openSystemSettingsLoginItems) {
        self.service = service
        self.openSettings = openSettings
        status = service.status
    }

    var enabled: Bool { status == .enabled }

    var hint: Phrase {
        if status == .requiresApproval { return .loginApproval }
        // A fresh install can report .notFound until its first registration.
        guard changeFailed else { return .loginHint }
        return status == .notFound ? .loginUnavailable : .loginFailed
    }

    func refresh() {
        let current = service.status
        if current != status {
            status = current
            changeFailed = false
        }
    }

    func setEnabled(_ enable: Bool) {
        refresh()
        changeFailed = false
        if enable && status == .requiresApproval {
            openSettings()
            return
        }
        guard enable != enabled else { return }
        do {
            if enable { try service.register() }
            else { try service.unregister() }
        } catch {
            // An approval request or an external change can race the operation.
            // Always read back the effective status, even when the call throws.
            NSLog("TabDeck login item: %@", error.localizedDescription)
        }
        refresh()
        changeFailed = status != .requiresApproval && enable != enabled
    }

    func showSettings() { openSettings() }

    /// Inspect the launch event, not the preference. A user can still open an
    /// enabled login item manually and should see Settings in that case.
    static func launchedAtLogin(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event, event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == OSType(keyAELaunchedAsLogInItem)
    }
}
