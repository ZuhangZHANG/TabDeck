import AppKit
import ApplicationServices
import DeckKit
import ScreenCaptureKit

extension NSColor {
    static func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
}

struct Card {
    let pid: pid_t
    var name: String
    let icon: CGImage?
    let tint: NSColor
    var preview: CGImage?
    var source: NSRunningApplication?
    var windowID: CGWindowID?
    var windowCount = 1
    var isWindow = false
    // Demo and test cards have no system window.
    var previewID: CGWindowID { windowID ?? CGWindowID(bitPattern: pid) }

    static func icon(_ image: NSImage?) -> CGImage? {
        var rect = CGRect(x: 0, y: 0, width: 256, height: 256)
        return image?.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    /// A small icon swatch picks a characteristic color for the privacy fallback.
    static func color(_ image: CGImage?) -> NSColor {
        guard let image, let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8,
            bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let bytes = context.data else {
            return .rgb(0x5476bd)
        }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        let p = bytes.assumingMemoryBound(to: UInt8.self)
        var weights = [CGFloat](repeating: 0, count: 24)
        for i in stride(from: 0, to: 1024, by: 4) where p[i+3] > 192 {
            let r = CGFloat(p[i]) / 255, g = CGFloat(p[i+1]) / 255, b = CGFloat(p[i+2]) / 255
            let chroma = max(r, g, b) - min(r, g, b)
            if chroma > 0.12 {
                let color = NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
                weights[Int((color.hueComponent * 24).rounded()) % 24] += chroma * chroma
            }
        }
        let best = weights.indices.max { weights[$0] < weights[$1] } ?? 0
        guard weights[best] > 2 else { return .rgb(0x697b96) }
        return NSColor(hue: CGFloat(best)/24, saturation: 0.63, brightness: 0.77, alpha: 1)
    }
}

@MainActor
final class Applications {
    private var history = History<pid_t>()
    private var cards: [pid_t: Card] = [:]
    private let workspace = NSWorkspace.shared
    let previews = Previews()
    private var observers: [NSObjectProtocol] = []
    var activated: (() -> Void)?

    func start() {
        reconcile()
        let nc = workspace.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didLaunchApplicationNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self,
                          let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                          app.processIdentifier != getpid() else { return }
                    let pid = app.processIdentifier
                    if note.name == NSWorkspace.didTerminateApplicationNotification {
                        self.history.remove(pid)
                        self.cards[pid] = nil
                        self.previews.drop(pid)
                    } else if app.activationPolicy == .regular {
                        self.remember(app)
                        if note.name == NSWorkspace.didActivateApplicationNotification {
                            self.history.used(pid)
                            self.activated?()
                        }
                    }
                }
            })
        }
    }

    private func remember(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard cards[pid]?.source != app else { return }
        let icon = Card.icon(app.icon)
        cards[pid] = Card(pid: pid, name: app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? "",
                          icon: icon, tint: Card.color(icon), source: app)
    }

    private func reconcile() {
        let apps = workspace.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != getpid() }
        for app in apps { remember(app) }
        var pids = apps.map(\.processIdentifier)
        if history.ordered.isEmpty {
            // The window server only has z-order, not past activation times.
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            let order = windows.compactMap { w -> pid_t? in
                guard w[kCGWindowLayer as String] as? Int == 0 else { return nil }
                return w[kCGWindowOwnerPID as String] as? pid_t
            }
            pids = order.filter { pids.contains($0) } + pids
        }
        history.reconcile(pids)
        if let pid = workspace.frontmostApplication?.processIdentifier, pids.contains(pid) { history.used(pid) }
    }

    func snapshot(language: AppLanguage) -> [Card] {
        reconcile()
        // Closing the last window need not terminate or even deactivate the app.
        // Keep its place in history, but only show apps that still have a window.
        let windows = PreviewWindow.current(for: Set(history.ordered))
        return history.ordered.compactMap { pid in
            guard let group = windows[pid], let first = group.first, var card = cards[pid] else { return nil }
            card.windowID = first.id
            card.windowCount = group.count
            if card.name.isEmpty { card.name = language[.unknownApp] }
            return card
        }
    }

    func windows(for card: Card, language: AppLanguage) -> [Card] {
        guard let app = card.source, !app.isTerminated,
              let group = PreviewWindow.current(for: [card.pid], includeTitles: true)[card.pid] else { return [] }
        let titles = WindowFocus.windowTitles(for: card.pid)
        return card.expanded(windows: group, titles: titles, language: language)
    }

    func activate(_ card: Card) {
        // The target can disappear while the user is choosing a card.
        guard let app = card.source, !app.isTerminated, let id = card.windowID,
              PreviewWindow.prepareForActivation(id, for: card.pid) else {
            previews.drop(card.pid)
            return
        }
        if app.isHidden { app.unhide() }
        if NSApp.isActive { NSApp.yieldActivation(to: app) }
        if !app.activate(options: []), let url = app.bundleURL {
            workspace.openApplication(at: url, configuration: .init(), completionHandler: nil)
        }
    }
}

/// Rank a normal window in front of auxiliary windows, then prefer front-to-back
/// window-server order. An off-Space window can still have a shareable surface.
struct PreviewWindow {
    let pid: pid_t
    let id: CGWindowID
    let layer: Int
    let size: CGSize
    let onScreen: Bool
    var title: String?

    private var isRegular: Bool { layer == 0 && size.width > 125 && size.height > 90 }

    static func groups(_ windows: [PreviewWindow], order: [CGWindowID],
                       hasOpenWindows: (pid_t) -> Bool = { _ in false }) -> [pid_t: [PreviewWindow]] {
        let z = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        func preferred(_ a: PreviewWindow, _ b: PreviewWindow) -> Bool {
            if a.onScreen != b.onScreen { return a.onScreen }
            let af = z[a.id] ?? Int.max, bf = z[b.id] ?? Int.max
            if af != bf { return af < bf }
            return a.size.width*a.size.height > b.size.width*b.size.height
        }
        let candidates = Dictionary(grouping: windows.filter(\.isRegular), by: \.pid)
        return candidates.compactMapValues { group in
            // A retained, ordered-out surface is not an additional window.
            let visible = group.filter { $0.onScreen || z[$0.id] != nil }
            if !visible.isEmpty { return visible.sorted(by: preferred) }
            guard let first = group.min(by: preferred), hasOpenWindows(first.pid) else { return nil }
            return [first]
        }
    }
}

extension PreviewWindow {
    init?(info: [String: Any]) {
        guard let pid = info[kCGWindowOwnerPID as String] as? pid_t,
              let id = info[kCGWindowNumber as String] as? CGWindowID, id != kCGNullWindowID,
              let layer = info[kCGWindowLayer as String] as? Int,
              (info[kCGWindowAlpha as String] as? CGFloat ?? 1) > 0,
              let bounds = info[kCGWindowBounds as String] as? [String: Any],
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
        self.init(pid: pid, id: id, layer: layer, size: frame.size,
                  onScreen: info[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }

    @MainActor static func prepareForActivation(_ id: CGWindowID, for pid: pid_t) -> Bool {
        // Fast path for a tap: verify just the chosen window. Re-scan only
        // when the app might have another window or be on a different Space.
        if let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
           let info = rows.first, let window = PreviewWindow(info: info),
           window.pid == pid, window.onScreen, window.isRegular { return true }
        var minimized: AXUIElement?
        let targets = current(for: [pid]) { minimized = $0 }
        guard targets[pid] != nil else { return false }
        if let minimized {
            // Only restore a confirmed minimized window on explicit selection.
            AXUIElementSetMessagingTimeout(minimized, 0.1)
            AXUIElementSetAttributeValue(minimized, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        return true
    }

    /// Use window metadata even when previews are disabled. AppKit's ordered
    /// list distinguishes windows on other Spaces from ordered-out surfaces.
    @MainActor static func current(for pids: Set<pid_t>, includeTitles: Bool = false,
                                   onMinimized: (AXUIElement) -> Void = { _ in }) -> [pid_t: [PreviewWindow]] {
        guard let raw = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],
                                                  kCGNullWindowID) as? [[String: Any]] else { return [:] }
        let windows = raw.compactMap { info -> PreviewWindow? in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid) else { return nil }
            var window = PreviewWindow(info: info)
            if includeTitles { window?.title = info[kCGWindowName as String] as? String }
            return window
        }
        let order = NSWindow.windowNumbers(options: [.allApplications, .allSpaces])?.map(\.uint32Value)
            ?? windows.filter(\.onScreen).map(\.id)
        // Never prompt for Accessibility. Bound the total time spent checking
        // ambiguous apps so an unresponsive process cannot stall the switcher.
        let deadline = CACurrentMediaTime() + 0.01
        lazy var trusted = AXIsProcessTrusted()
        func withinBudget(_ element: AXUIElement) -> Bool {
            let remaining = deadline - CACurrentMediaTime()
            return remaining > 0 && AXUIElementSetMessagingTimeout(element, Float(remaining)) == .success
        }
        return groups(windows, order: order) { pid in
            let hidden = NSRunningApplication(processIdentifier: pid)?.isHidden == true
            guard trusted else { return hidden }
            let app = AXUIElementCreateApplication(pid)
            var value: CFTypeRef?
            guard withinBudget(app),
                  AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
                  let open = value as? [AXUIElement] else { return hidden }
            if hidden { return !open.isEmpty }
            // Background apps can expose helper windows even with the main
            // window closed. A nonempty AX window list is not sufficient.
            for window in open {
                guard withinBudget(window) else { break }
                var flag: CFTypeRef?
                if AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &flag) == .success,
                   flag as? Bool == true {
                    onMinimized(window)
                    return true
                }
            }
            return false
        }
    }
}

extension Card {
    func expanded(windows: [PreviewWindow], titles: [CGWindowID: String]?, language: AppLanguage) -> [Card] {
        var seen = Set<CGWindowID>()
        let live = windows.filter { window in
            window.pid == pid && seen.insert(window.id).inserted &&
                (titles == nil || titles?[window.id] != nil)
        }
        let labels = live.map { window -> String in
            let ax = titles?[window.id] ?? ""
            return (ax.isEmpty ? window.title ?? "" : ax).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let counts = Dictionary(grouping: labels, by: { $0 }).mapValues(\.count)
        return live.enumerated().map { index, window in
            var card = self
            let title = labels[index]
            if title.isEmpty { card.name = language.pick("窗口 ", "Window ") + String(index + 1) }
            else if counts[title] != 1 { card.name = "\(title) · \(index + 1)" }
            else { card.name = title }
            card.isWindow = true
            card.windowCount = 1
            card.windowID = window.id
            if window.id != windowID { card.preview = nil }
            return card
        }
    }
}

/// At most two simultaneous, single-window stills. Only runs while the deck is open.
@MainActor
final class Previews {
    typealias Delivery = @MainActor (CGWindowID, CGImage) -> Void
    typealias Fetch = @MainActor ([CGWindowID], @escaping Delivery) async throws -> Void
    var onPermissionDenied: (() -> Void)?
    private let fetch: Fetch?
    private var owners: [CGWindowID: pid_t] = [:]
    private let cache = NSCache<NSNumber, CGImage>()
    private let idleLifetime: UInt64
    private var expiration: Task<Void, Never>?
    private var delay: Task<Void, Never>?
    private var work: Task<Void, Never>?
    private var hasImages = false
    private var generation = 0
    private var cursor = 0
    private var visible: [CGWindowID] = []
    private var seen = Set<CGWindowID>()
    private var discarded = Set<CGWindowID>()
    private(set) var enabled = false

    init(idleLifetime: UInt64 = 12_000_000_000, fetch: Fetch? = nil) {
        self.fetch = fetch
        self.idleLifetime = idleLifetime
        cache.totalCostLimit = 24 * 1024 * 1024
        cache.countLimit = 12
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        if !value { clear() }
    }

    func stop() {
        generation &+= 1
        delay?.cancel()
        delay = nil
        work?.cancel()
        work = nil
        visible.removeAll()
        seen.removeAll()
        discarded.removeAll()
        // A short-lived cache makes consecutive switches instant. When idle,
        // one deadline releases images even if there is no memory pressure.
        guard enabled, hasImages, expiration == nil else { return }
        expiration = Task { [weak self, idleLifetime] in
            do { try await Task.sleep(nanoseconds:idleLifetime) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.expiration = nil
            self.purgeImages()
        }
    }

    private func purgeImages() {
        cache.removeAllObjects()
        hasImages = false
    }

    func clear() {
        stop()
        expiration?.cancel()
        expiration = nil
        purgeImages()
    }

    func setTargets(_ cards: [Card]) {
        stop()
        let current = Dictionary(cards.map { ($0.previewID, $0.pid) }, uniquingKeysWith: { first, _ in first })
        for (id, pid) in owners where current[id] != pid {
            cache.removeObject(forKey: NSNumber(value: id))
        }
        owners = current
    }

    func drop(_ pid: pid_t) {
        for (id, owner) in owners where owner == pid {
            if work != nil || delay != nil { discarded.insert(id) }
            cache.removeObject(forKey: NSNumber(value: id))
        }
    }

    func image(for id: CGWindowID) -> CGImage? {
        enabled ? cache.object(forKey: NSNumber(value: id)) : nil
    }

    func refresh(_ ids: [CGWindowID], update: @escaping Delivery) {
        guard enabled, !ids.isEmpty, visible != ids else { return }
        expiration?.cancel()
        expiration = nil
        seen.formIntersection(ids)
        visible = ids
        // Coalesce rapid scrolling. If a batch is running it will pick up the
        // most recent selection on completion, never queue every skipped card.
        if work == nil { schedule(in: 35_000_000, update: update) }
    }

    private func schedule(in interval: UInt64, update: @escaping Delivery) {
        delay?.cancel()
        delay = Task { [weak self] in
            do { try await Task.sleep(nanoseconds:interval) } catch { return }
            guard let self, !Task.isCancelled, self.enabled else { return }
            self.delay = nil
            self.begin(update: update)
        }
    }

    private func begin(update: @escaping Delivery) {
        let available = visible.filter { !discarded.contains($0) }
        guard let focus = available.first else { return }
        let fresh = available.dropFirst().filter { !seen.contains($0) }
        var batch = [focus] + fresh
        if fresh.isEmpty && available.count > 1 {
            batch.append(available[1 + cursor % (available.count-1)])
            cursor += 1
        }
        seen.formUnion(batch)
        let token = generation
        let fetch: Fetch = self.fetch ?? { [owners] ids, receive in
            try await Self.capture(ids, owners: owners, receive)
        }
        work = Task { [weak self, fetch] in
            do {
                try await fetch(batch) { [weak self] id, image in
                    guard let self, self.generation == token, self.enabled,
                          !self.discarded.contains(id), self.visible.contains(id) else { return }
                    self.hasImages = true
                    self.cache.setObject(image, forKey:NSNumber(value:id), cost:image.bytesPerRow*image.height)
                    update(id,image)
                }
            } catch {
                guard let self, self.generation == token, !Task.isCancelled else { return }
                if PreviewAccess.isDenied(error) {
                    self.setEnabled(false)
                    self.onPermissionDenied?()
                    return
                }
                // A temporarily unavailable window server can recover on the next refresh.
            }
            guard let self, self.generation == token, !Task.isCancelled else { return }
            self.work = nil
            let moved = self.visible.first != focus ||
                self.visible.contains { !self.seen.contains($0) && !self.discarded.contains($0) }
            self.schedule(in: moved ? 35_000_000 : 750_000_000, update: update)
        }
    }

    /// The focused card can fill a retina display. Stacked edges and grid
    /// thumbnails rarely need that many pixels. Preserve aspect in both cases.
    nonisolated static func pixelSize(_ size: CGSize, focused: Bool) -> CGSize {
        let scale = min((focused ? 1280 : 704) / size.width,
                        (focused ? 860 : 480) / size.height, 2)
        return CGSize(width:max(1, (size.width * scale).rounded()),
                      height:max(1, (size.height * scale).rounded()))
    }

    nonisolated private static func capture(_ ids: [CGWindowID], owners: [CGWindowID: pid_t],
                                            _ receive: @MainActor @escaping (CGWindowID, CGImage) -> Void) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        guard !Task.isCancelled else { return }
        let lookup = Dictionary(content.windows.map { ($0.windowID,$0) }, uniquingKeysWith:{ a,_ in a })
        let requests: [(CGWindowID, SCWindow)] = ids.compactMap { id in
            guard let owner = owners[id], let window = lookup[id],
                  window.owningApplication?.processID == owner else { return nil }
            return (id, window)
        }
        try await withThrowingTaskGroup(of: (CGWindowID, CGImage?).self) { group in
            var next = 0
            func submit() {
                guard next < requests.count, !Task.isCancelled else { return }
                let (id, window) = requests[next]
                next += 1
                group.addTask {
                    guard !Task.isCancelled else { return (id, nil) }
                    let config = SCStreamConfiguration()
                    let size = Self.pixelSize(window.frame.size, focused: id == ids.first)
                    config.width = Int(size.width)
                    config.height = Int(size.height)
                    config.showsCursor = false
                    config.ignoreShadowsSingleWindow = true
                    config.capturesAudio = false
                    let filter = SCContentFilter(desktopIndependentWindow: window)
                    do {
                        return (id, try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config))
                    } catch {
                        if PreviewAccess.isDenied(error) { throw error }
                        return (id, nil)
                    }
                }
            }
            submit()
            submit()
            for try await (id, image) in group {
                if Task.isCancelled { group.cancelAll(); break }
                if let image { await receive(id, image) }
                submit()
            }
        }
    }
}
