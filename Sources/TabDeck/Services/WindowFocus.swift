import AppKit
import ApplicationServices
import Darwin

/// Only used for an explicitly expanded app. Never infer a window from its
/// title, position, or index: two documents can share all three over time.
@MainActor
enum WindowFocus {
    // Accessibility has no public CGWindowID accessor. Resolve this optional
    // bridge at runtime so normal app switching is independent of it.
    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getWindow: GetWindow? = {
        guard let symbol = dlsym(dlopen(nil, RTLD_LAZY), "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(symbol, to: GetWindow.self)
    }()

    static var supported: Bool { getWindow != nil }
    static var available: Bool { supported && AXIsProcessTrusted() }

    // One budget for the whole operation, even for apps with many windows.
    private struct Deadline {
        let end: CFTimeInterval
        init(_ seconds: Double) { end = CACurrentMediaTime() + seconds }

        func permits(_ element: AXUIElement) -> Bool {
            let remaining = end - CACurrentMediaTime()
            return remaining > 0 && AXUIElementSetMessagingTimeout(element, Float(remaining)) == .success
        }
    }

    private static func windows(for pid: pid_t, by deadline: Deadline) -> [CGWindowID: AXUIElement]? {
        guard pid > 0, let getWindow, AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard deadline.permits(app),
              AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let elements = value as? [AXUIElement] else { return nil }
        var result = [CGWindowID: AXUIElement]()
        for element in elements {
            guard deadline.permits(element) else { return nil }
            var owner: pid_t = 0
            var id = kCGNullWindowID
            guard AXUIElementGetPid(element, &owner) == .success, owner == pid,
                  getWindow(element, &id) == .success, id != kCGNullWindowID else { continue }
            result[id] = element
        }
        return result
    }

    static func windowTitles(for pid: pid_t) -> [CGWindowID: String]? {
        let deadline = Deadline(0.08)
        guard let open = windows(for: pid, by: deadline) else { return nil }
        return open.mapValues { window in
            var title: CFTypeRef?
            guard deadline.permits(window),
                  AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title) == .success
                else { return "" }
            return (title as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
    }

    static func target(_ id: CGWindowID, pid: pid_t, info: [String: Any]?,
                       open: [CGWindowID: AXUIElement]) -> AXUIElement? {
        guard id != kCGNullWindowID, info?[kCGWindowNumber as String] as? CGWindowID == id,
              info?[kCGWindowOwnerPID as String] as? pid_t == pid else { return nil }
        return open[id]
    }

    static func activate(_ app: NSRunningApplication, windowID: CGWindowID) -> Bool {
        let pid = app.processIdentifier
        let deadline = Deadline(0.15)
        // Re-read both lists on commit. Never fall back to another window if
        // the chosen document closed while the switcher was visible.
        guard !app.isTerminated, windowID != kCGNullWindowID,
              let open = windows(for: pid, by: deadline),
              let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, windowID) as? [[String: Any]],
              let window = target(windowID, pid: pid, info: rows.first, open: open),
              deadline.permits(window) else { return false }
        var minimized: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimized) == .success,
           minimized as? Bool == true {
            guard deadline.permits(window),
                  AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success
                else { return false }
        }
        if app.isHidden { app.unhide() }
        guard deadline.permits(window),
              AXUIElementPerformAction(window, kAXRaiseAction as CFString) == .success else { return false }
        if app.isActive { return true }
        if NSApp.isActive { NSApp.yieldActivation(to: app) }
        return app.activate(options: [])
    }
}
