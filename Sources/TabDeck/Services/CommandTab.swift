import ApplicationServices
import Carbon.HIToolbox
import Foundation

/// Match only the two switcher chords. Leave modifier transitions alone, and
/// pair consumed down events with their corresponding up events, in either order.
struct CommandTabRouter {
    enum Direction: Int {
        case forward = 1, backward = -1

        func initialIndex(count: Int, firstIsCurrent: Bool = true) -> Int {
            if self == .backward { return max(0, count - 1) }
            return firstIsCurrent && count > 1 ? 1 : 0
        }
    }
    enum Action: Equatable {
        case step(Direction), release, cancel
    }
    struct Result: Equatable {
        var consume = false
        var action: Action?
    }

    private(set) var holding = false
    private var ownsTab = false
    private var ownsEscape = false

    mutating func finish() { holding = false }

    mutating func route(type: CGEventType, code: Int, flags: CGEventFlags,
                        repeating: Bool, canStart: Bool) -> Result {
        if type == .flagsChanged {
            guard holding, !flags.contains(.maskCommand) else { return Result() }
            holding = false
            return Result(action: .release)
        }
        if type == .keyUp {
            if code == kVK_Escape, ownsEscape {
                ownsEscape = false
                return Result(consume: true)
            }
            guard code == kVK_Tab, ownsTab else { return Result() }
            ownsTab = false
            let released = holding && !flags.contains(.maskCommand)
            if released { holding = false }
            return Result(consume: true, action: released ? .release : nil)
        }
        guard type == .keyDown else { return Result() }
        if code == kVK_Escape {
            if repeating { return Result(consume: ownsEscape) }
            ownsEscape = holding
            guard holding else { return Result() }
            holding = false
            return Result(consume: true, action: .cancel)
        }
        guard code == kVK_Tab else { return Result() }
        if !repeating { ownsTab = false }
        if repeating && (!holding || !ownsTab) { return Result(consume: ownsTab) }
        guard flags.contains(.maskCommand),
              flags.intersection([.maskControl, .maskAlternate, .maskSecondaryFn]).isEmpty,
              holding || canStart else { return Result(consume: ownsTab) }
        holding = true
        ownsTab = true
        return Result(consume: true, action: .step(flags.contains(.maskShift) ? .backward : .forward))
    }
}

/// The port and its unretained callback context are both confined to the main run loop.
@MainActor
protocol CommandTabSource: AnyObject {
    var running: Bool { get }
    func start(_ filter: @escaping (CGEventType, CGEvent) -> Bool) -> Bool
    func stop()
}

@MainActor
private final class SessionKeyTap: CommandTabSource {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var filter: ((CGEventType, CGEvent) -> Bool)?

    var running: Bool {
        guard let port, CFMachPortIsValid(port) else { return false }
        return CGEvent.tapIsEnabled(tap: port)
    }

    func start(_ filter: @escaping (CGEventType, CGEvent) -> Bool) -> Bool {
        stop()
        let mask = [CGEventType.keyDown, .keyUp, .flagsChanged].reduce(CGEventMask(0)) {
            $0 | (CGEventMask(1) << $1.rawValue)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let consumed = MainActor.assumeIsolated {
                    let owner = Unmanaged<SessionKeyTap>.fromOpaque(context).takeUnretainedValue()
                    return owner.filter?(type, event) == true
                }
                return consumed ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }
        self.port = tap
        self.source = source
        self.filter = filter
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        if !running { stop(); return false }
        return true
    }

    func stop() {
        filter = nil
        if let port { CGEvent.tapEnable(tap: port, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port { CFMachPortInvalidate(port) }
        source = nil
        port = nil
    }

    deinit {
        if let source { CFRunLoopSourceInvalidate(source) }
        if let port { CFMachPortInvalidate(port) }
    }
}

@MainActor
final class CommandTab {
    enum State: Equatable {
        case off, needsAccess, active, unavailable
        var requested: Bool { self != .off }
    }
    private(set) var state: State = .off {
        didSet { if oldValue != state { onChange?(state) } }
    }
    var onChange: ((State) -> Void)?
    var canStart: () -> Bool = { true }
    var onAction: ((CommandTabRouter.Action) -> Void)?
    private let source: CommandTabSource
    private let trusted: (Bool) -> Bool
    private var router = CommandTabRouter()
    private var generation = 0
    private var pending = 0
    private var suspended = false

    init(source: CommandTabSource? = nil, trusted: @escaping (Bool) -> Bool = { prompt in
        guard prompt else { return AXIsProcessTrusted() }
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }) {
        self.source = source ?? SessionKeyTap()
        self.trusted = trusted
    }

    /// Startup and focus changes only check existing permission. The switch is
    /// the one place allowed to ask the user for Accessibility access.
    func configure(enabled: Bool, prompt: Bool = false) {
        guard enabled else { stop(.off); return }
        guard !suspended else { return }
        guard trusted(prompt) else { stop(.needsAccess); return }
        if state == .active && source.running { return }
        if state == .active { stop(.unavailable) }
        let installed = source.start { [weak self] type, event in
            self?.filter(type, event) ?? false
        }
        if installed && source.running { state = .active }
        else { stop(.unavailable) }
    }

    func refresh() {
        guard state == .needsAccess || state == .active else { return }
        configure(enabled: true)
    }

    func suspend() {
        suspended = true
        if state == .active { stop(.unavailable) }
    }

    func resume(enabled: Bool) {
        suspended = false
        configure(enabled: enabled)
    }

    /// The panel may be closed with the mouse before Command is released.
    func finish() {
        if pending == 0 { router.finish() }
    }

    var shouldPollRelease: Bool { router.holding && pending == 0 }

    private func stop(_ next: State) {
        generation &+= 1
        pending = 0
        router = CommandTabRouter()
        source.stop()
        state = next
    }

    private func filter(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard state == .active, !suspended else { return false }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            stop(.unavailable)
            let token = generation
            if type == .tapDisabledByTimeout {
                // Retry once on the next turn. Respect an explicit system disable.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.generation == token, self.state == .unavailable else { return }
                    self.configure(enabled: true)
                }
            }
            return false
        }

        // No character translation, storage or logging. Discard all other
        // key codes immediately. Modifier changes are never suppressed.
        let code = type == .flagsChanged ? -1 : Int(event.getIntegerValueField(.keyboardEventKeycode))
        guard code == kVK_Tab || code == kVK_Escape ||
                (type == .flagsChanged && router.holding) else { return false }
        let flags = event.flags
        let opening = type == .keyDown && code == kVK_Tab && flags.contains(.maskCommand) && !router.holding
        if opening && !trusted(false) {
            stop(.needsAccess)
            return false
        }
        let result = router.route(type: type, code: code, flags: flags,
                                  repeating: type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                                  canStart: opening && canStart())
        if let action = result.action {
            // Do no window enumeration, rendering or activation in the tap.
            let token = generation
            pending += 1
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token, self.state == .active else { return }
                self.pending -= 1
                self.onAction?(action)
            }
        }
        return result.consume
    }
}
