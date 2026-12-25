import CoreGraphics
import Foundation
import ScreenCaptureKit

/// User intent and the access this process actually has are independent.
/// Only an explicit opt-in or retry may ask macOS for a new grant.
@MainActor
final class PreviewAccess {
    enum State {
        case off, waiting, checking, ready, denied, unavailable
        var requested: Bool { self != .off }
        var needsHelp: Bool { self == .waiting || self == .denied || self == .unavailable }
    }

    private let preflight: () -> Bool
    private let probe: () async throws -> Bool
    private var task: Task<Void, Never>?
    private var verifiedByKit = false
    private var lastPreflight = false
    private(set) var state: State = .off {
        didSet { if state != oldValue { onChange?(state) } }
    }
    var onChange: ((State) -> Void)?

    init(preflight: @escaping () -> Bool = CGPreflightScreenCaptureAccess,
         probe: @escaping () async throws -> Bool = {
             // Check availability through the same API as previews. No pixels or audio.
             let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
             return !content.displays.isEmpty || !content.windows.isEmpty
         }) {
        self.preflight = preflight
        self.probe = probe
    }

    func refresh(preference: Bool?) {
        guard preference != false else {
            cancel()
            state = .off
            return
        }
        guard task == nil else { return }
        let allowed = preflight()
        // A stale positive must not start a prompt loop. A genuine transition
        // after returning from System Settings can recover without a retry.
        let newlyAllowed = allowed && !lastPreflight
        lastPreflight = allowed
        if (state == .denied || state == .unavailable) && !newlyAllowed { return }
        if allowed { verifiedByKit = false }
        if allowed || verifiedByKit {
            state = .ready
        } else {
            state = preference == true ? .waiting : .off
        }
    }

    @discardableResult
    func check() -> Task<Void, Never> {
        if let task { return task }
        state = .checking
        let request = Task { [weak self, probe] in
            guard !Task.isCancelled else { return }
            let outcome: State
            do {
                outcome = try await probe() ? .ready : .unavailable
            } catch {
                outcome = Self.isDenied(error) ? .denied : .unavailable
            }
            guard !Task.isCancelled, let self else { return }
            self.task = nil
            self.lastPreflight = self.preflight()
            self.verifiedByKit = outcome == .ready && !self.lastPreflight
            self.state = outcome
        }
        task = request
        return request
    }

    func captureDenied() {
        cancel()
        lastPreflight = preflight()
        state = .denied
    }

    func cancel() {
        task?.cancel()
        task = nil
        verifiedByKit = false
    }

    nonisolated static func isDenied(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == SCStreamErrorDomain && error.code == SCStreamError.Code.userDeclined.rawValue
    }
}
