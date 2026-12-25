import AppKit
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
        // Only visible nodes should retain full window images.
        return history.ordered.compactMap { pid in
            guard var card = cards[pid] else { return nil }
            if card.name.isEmpty { card.name = language[.unknownApp] }
            return card
        }
    }

    func activate(_ card: Card) {
        guard let app = card.source, !app.isTerminated else { NSSound.beep(); return }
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

    static func select(_ windows: [PreviewWindow], order: [CGWindowID]) -> [pid_t:CGWindowID] {
        let z = Dictionary(order.enumerated().map { ($1,$0) }, uniquingKeysWith:min)
        var chosen: [pid_t:PreviewWindow] = [:]
        func preferred(_ a: PreviewWindow, _ b: PreviewWindow) -> Bool {
            if a.onScreen != b.onScreen { return a.onScreen }
            let af = z[a.id] ?? Int.max, bf = z[b.id] ?? Int.max
            if af != bf { return af < bf }
            return a.size.width*a.size.height > b.size.width*b.size.height
        }
        for w in windows where w.layer == 0 && w.size.width > 125 && w.size.height > 90 {
            if let prior = chosen[w.pid], !preferred(w,prior) { continue }
            chosen[w.pid] = w
        }
        return chosen.mapValues { $0.id }
    }
}

/// At most two simultaneous, single-window stills. Only runs while the deck is open.
@MainActor
final class Previews {
    typealias Delivery = @MainActor (pid_t, CGImage) -> Void
    typealias Fetch = @MainActor ([pid_t], @escaping Delivery) async throws -> Void
    var onPermissionDenied: (() -> Void)?
    private let fetch: Fetch
    private let cache = NSCache<NSNumber, CGImage>()
    private let idleLifetime: UInt64
    private var expiration: Task<Void, Never>?
    private var delay: Task<Void, Never>?
    private var work: Task<Void, Never>?
    private var hasImages = false
    private var generation = 0
    private var cursor = 0
    private var visible: [pid_t] = []
    private var seen = Set<pid_t>()
    private var discarded = Set<pid_t>()
    private(set) var enabled = false

    init(idleLifetime: UInt64 = 12_000_000_000, fetch: Fetch? = nil) {
        self.fetch = fetch ?? Self.capture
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

    func drop(_ pid: pid_t) {
        if work != nil || delay != nil { discarded.insert(pid) }
        cache.removeObject(forKey: NSNumber(value:pid))
    }

    func image(for pid: pid_t) -> CGImage? {
        enabled ? cache.object(forKey: NSNumber(value: pid)) : nil
    }

    func refresh(_ ids: [pid_t], update: @escaping Delivery) {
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
        work = Task { [weak self, fetch] in
            do {
                try await fetch(batch) { [weak self] pid, image in
                    guard let self, self.generation == token, self.enabled,
                          !self.discarded.contains(pid), self.visible.contains(pid) else { return }
                    self.hasImages = true
                    self.cache.setObject(image, forKey:NSNumber(value:pid), cost:image.bytesPerRow*image.height)
                    update(pid,image)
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

    nonisolated private static func capture(_ pids: [pid_t], _ receive: @MainActor @escaping (pid_t, CGImage) -> Void) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        guard !Task.isCancelled else { return }
        let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let order = raw.compactMap { $0[kCGWindowNumber as String] as? CGWindowID }
        let targets = Set(pids)
        let candidates = content.windows.compactMap { window -> PreviewWindow? in
            guard let pid = window.owningApplication?.processID, targets.contains(pid) else { return nil }
            return PreviewWindow(pid:pid,id:window.windowID,layer:window.windowLayer,
                                 size:window.frame.size, onScreen:window.isOnScreen)
        }
        let selected = PreviewWindow.select(candidates,order:order)
        let lookup = Dictionary(content.windows.map { ($0.windowID,$0) }, uniquingKeysWith:{ a,_ in a })
        let requests: [(pid_t, SCWindow)] = pids.compactMap { pid in
            guard let id = selected[pid], let window = lookup[id] else { return nil }
            return (pid,window)
        }
        try await withThrowingTaskGroup(of: (pid_t, CGImage?).self) { group in
            var next = 0
            func submit() {
                guard next < requests.count, !Task.isCancelled else { return }
                let (pid, window) = requests[next]
                next += 1
                group.addTask {
                    guard !Task.isCancelled else { return (pid, nil) }
                    let config = SCStreamConfiguration()
                    let size = Self.pixelSize(window.frame.size, focused: pid == pids.first)
                    config.width = Int(size.width)
                    config.height = Int(size.height)
                    config.showsCursor = false
                    config.ignoreShadowsSingleWindow = true
                    config.capturesAudio = false
                    let filter = SCContentFilter(desktopIndependentWindow: window)
                    do {
                        return (pid, try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config))
                    } catch {
                        if PreviewAccess.isDenied(error) { throw error }
                        return (pid, nil)
                    }
                }
            }
            submit()
            submit()
            for try await (pid, image) in group {
                if Task.isCancelled { group.cancelAll(); break }
                if let image { await receive(pid, image) }
                submit()
            }
        }
    }
}
