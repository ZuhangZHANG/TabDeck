import AppKit
import DeckKit
import QuartzCore

/// Both the settings preview and the full-screen switcher use this renderer.
/// A display link runs only while a spring has work to do.
final class DeckView: NSView {
    private let surface = CALayer()
    private let backdrop = Backdrop()
    private var nodes: [Int: CardNode] = [:]
    private var dots: [CALayer] = []
    private var geometry = DeckGeometry(size: .zero, count: 0)
    private var link: CADisplayLink?
    private var previousFrame: CFTimeInterval = 0
    private var snapTimer: Timer?
    private var fromMouse: CGPoint?
    private var origin: Double = 0
    private var moved = false
    private var lastScroll = 0.0
    private var velocity = 0.0
    private var scrollAxis: Bool?
    private var committed: Int?
    private var entryIndex = 0
    private var position = Spring(0, frequency: 23)
    private var reveal = Spring(1, frequency: 23)
    private var isClosing = false
    private var reduce = false
    private var interactive = false
    private var needsPreviews = false
    private var isDemo = false
    private var deferred = false
    private var visibleRange: ClosedRange<Int>?
    private var lastAlpha: CGFloat = -1
    private var lastReported = -1
    private var tracking: NSTrackingArea?
    private var hovered: Int?
    // Only deliberate movement during a held shortcut may override the keyboard.
    // Keep the deck still while hovering so cards never slide out from under the pointer.
    private var shortcutAnchor: CGPoint?
    private var shortcutPoint: CGPoint?
    private var pointerIndex: Int? { shortcutPoint == nil ? nil : hovered }
    var shortcutSelection: Int { pointerIndex ?? targetIndex }
    private var lastWheel: (time: Double, delta: Int) = (0,0)
    private(set) var style: DeckKit.Layout = .stack
    var onMode: ((DeckKit.Layout) -> Void)?
    private var hasHoverAnimation: Bool { nodes.values.contains { !$0.hover.settled } }

    func changeMode(_ value: DeckKit.Layout, animate: Bool = true) {
        guard style != value else { return }
        if let index = pointerIndex ?? hovered, cards.indices.contains(index), !isClosing {
            position.snap(Double(index))
        }
        style = value
        lastReported = -1
        if cards.isEmpty { return }
        resetPointerSelection()
        CALayer.instant {
            if animate && !reduce && window != nil {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.21
                fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                surface.add(fade, forKey: "mode")
            }
            drawFrame()
        }
    }
    private(set) var cards: [Card] = []
    let miniature: Bool
    var onPreview: ((Int) -> Void)?
    var cachedPreview: ((CGWindowID) -> CGImage?)?
    var onVisibility: (([CGWindowID]) -> Void)?
    var onTargets: (([Card]) -> Void)?
    var windowsForApp: ((Card) -> [Card])?
    var onWindowGroup: ((String?) -> Void)?
    private var parentDeck: (cards: [Card], index: Int, style: DeckKit.Layout)?
    var showingWindows: Bool { parentDeck != nil }
    var onDismiss: (() -> Void)?
    var onFinish: ((Card?) -> Void)?
    var onAlpha: ((CGFloat) -> Void)?
    var onFrame: ((Double) -> Void)?
    var onSettings: (() -> Void)?
    var selected: Int { max(0, min(cards.count - 1, Int(position.value.rounded()))) }
    var targetIndex: Int { max(0, min(cards.count - 1, Int(position.target.rounded()))) }
    var isReady: Bool { !isClosing && reveal.settled && position.settled && link == nil }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private(set) var language: AppLanguage

    init(miniature: Bool = false, language: AppLanguage = .chinese) {
        self.language = language
        self.miniature = miniature
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.add(backdrop, surface)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        localize(language)
    }

    func localize(_ language: AppLanguage) {
        self.language = language
        setAccessibilityLabel(language[miniature ? .sampleDeck : .recentApps])
    }
    required init?(coder: NSCoder) { fatalError() }

    func prepare(_ cards: [Card], index: Int, demo: Bool, interactive: Bool = false, deferReveal: Bool = false) {
        clear()
        guard !cards.isEmpty else { return }
        self.cards = cards
        setAccessibilityLabel(language[miniature ? .sampleDeck : .recentApps])
        self.interactive = interactive
        geometry = DeckGeometry(size: bounds.size, count: cards.count)
        needsPreviews = !demo && !miniature
        if needsPreviews { onTargets?(cards) }
        let start = min(max(index, 0), cards.count-1)
        position = Spring(Double(start), frequency: 23)
        isDemo = demo
        entryIndex = start
        reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        isClosing = false
        committed = nil
        lastReported = -1
        reveal = Spring(miniature || (reduce && !deferReveal) ? 1 : 0, frequency: 24)
        if !interactive && !deferReveal { reveal.target = 1 }
        deferred = deferReveal
        if deferred {
            // A quick key tap only needs an index. Keep the panel key for Esc
            // and repeat presses but create no card layers or capture requests.
            beginShortcutSelection()
            backdrop.isHidden = true
            lastAlpha = 0
            onAlpha?(0)
            return
        }
        prepareLayers()
    }

    private func prepareLayers() {
        CALayer.instant {
            backdrop.isHidden = false
            for _ in 0..<min(cards.count, 15) {
                let dot = CALayer()
                dot.backgroundColor = NSColor.white.cgColor
                dot.zPosition = 210
                dots.append(dot)
                surface.addSublayer(dot)
            }
            resize()
        }
        wake()
    }

    func clear() {
        snapTimer?.invalidate()
        snapTimer = nil
        stop()
        deferred = false
        visibleRange = nil
        lastAlpha = -1
        fromMouse = nil
        scrollAxis = nil
        lastScroll = 0
        lastWheel = (0,0)
        velocity = 0
        hovered = nil
        shortcutAnchor = nil
        shortcutPoint = nil
        parentDeck = nil
        cards = []
        nodes.values.forEach { $0.remove() }
        nodes.removeAll()
        dots.forEach { $0.removeFromSuperlayer() }
        dots.removeAll()
    }

    override func layout() {
        super.layout()
        if geometry.bounds.size != bounds.size {
            CALayer.instant { resize() }
        }
    }

    private func resize() {
        surface.frame = bounds
        backdrop.frame = bounds
        geometry = DeckGeometry(size: bounds.size, count: cards.count)
        guard geometry.width > 0 else { return }
        nodes.values.forEach { $0.size(CGSize(width: geometry.width, height: geometry.height), small: miniature) }
        drawFrame()
    }

    /// Deterministic stand-alone demonstration frames for UI tests.
    func sampleFrame(position value: Double, progress: Double = 1) {
        precondition(isDemo && cards.allSatisfy { $0.source == nil })
        stop()
        position.snap(value)
        reveal.snap(progress)
        CALayer.instant {
            drawFrame()
            refreshShortcutHover()
            // CALayer.render(in:) ignores zPosition, unlike the display compositor.
            surface.sublayers = surface.sublayers?.sorted { $0.zPosition < $1.zPosition }
        }
    }

    func replace(_ id: CGWindowID, with preview: CGImage) {
        guard let i = cards.firstIndex(where: { $0.previewID == id }) else { return }
        cards[i].preview = preview
        nodes[i]?.setPreview(preview, animated: !reduce)
    }

    private func ensureNodes(_ focus: Int, _ visible: ClosedRange<Int>) {
        let changed = visibleRange != visible
        if changed {
            visibleRange = visible
            for i in nodes.keys where !visible.contains(i) {
                nodes.removeValue(forKey: i)?.remove()
                if needsPreviews { cards[i].preview = nil }
            }
            let scale = window?.backingScaleFactor ?? 2
            for i in visible where nodes[i] == nil {
                if needsPreviews && cards[i].preview == nil { cards[i].preview = cachedPreview?(cards[i].previewID) }
                let node = CardNode(cards[i], host: surface, scale: scale, language: language)
                node.size(CGSize(width: geometry.width, height: geometry.height), small: miniature)
                nodes[i] = node
            }
        }
        guard changed || focus != lastReported else { return }
        lastReported = focus
        setAccessibilityValue(cards[pointerIndex ?? focus].name)
        if needsPreviews {
            let ordered = visible.sorted { abs($0 - focus) < abs($1 - focus) }
            onVisibility?(ordered.map { cards[$0].previewID })
        }
    }

    private func drawFrame() {
        guard !deferred, !cards.isEmpty, geometry.width > 0 else { return }
        let focus = selected
        let group = geometry.group(position.value, mode: style)
        ensureNodes(focus, group)
        let t = max(0, min(1, reveal.value))
        let z = reduce ? 1 : t
        let pos = position.value
        let primary = committed ?? (isClosing ? focus : entryIndex)
        let dim = isClosing ? pow(t, 0.8) : min(1, t*2.1)
        if lastAlpha != dim {
            lastAlpha = dim
            onAlpha?(dim)
            if !miniature { backdrop.opacity = Float(dim * (isDemo ? 1 : 0.38)) }
        }
        let showThumbs = style == .zoom
        let pointer = pointerIndex
        let thumbCount = min(7, cards.count)
        let spacing = min(bounds.width*0.112, bounds.height*0.152)
        let stripStart = geometry.first(pos)
        var frontEdge = bounds.maxX
        // Draw from newest to oldest, using the real leading edge of the
        // preceding card for icon and label placement, including hover.
        for i in group {
            guard let node = nodes[i] else { continue }
            let distance = abs(Double(i)-pos)
            let frame = geometry.rect(for: i, position: pos, mode: style)
            let top = i == primary
            let lift = node.hover.value
            let openingScale = 1 + (1-z) * (top ? (isClosing && committed != nil ? 0.54 : 0.21) : -0.11)
            let suppressFocus = pointer != nil && pointer != i
            let focusScale = style == .grid && !suppressFocus ? 0.028 * max(0,1-distance) : 0
            let scale = openingScale * (1 + focusScale + lift * (style == .grid ? 0.037 : 0.036))
            let shift = (style == .stack || style == .flow) ? min(1,max(-1,(pos-Double(i)))) * lift * frame.width * 0.009 : 0
            let x = frame.midX + (bounds.midX-frame.midX)*(1-z)*(top && style != .stack ? 0.80 : 0.45) + shift
            let y = frame.midY - (1-z)*geometry.height*(top ? 0.018 : 0.14) + lift*frame.height*(style == .stack ? 0.035 : 0.012)
            let display = CGRect(x: x-frame.width*scale/2, y: y-frame.height*scale/2, width: frame.width*scale, height: frame.height*scale)
            let left = max(display.minX, bounds.minX + 3)
            var right = min(display.maxX, bounds.maxX - 3)
            if style == .stack {
                right = min(right, frontEdge - 2)
                frontEdge = display.minX
            }
            var opacity = geometry.visibility(i, position: pos, mode: style)
            var thumbFrame: CGRect?
            if showThumbs {
                let thumbWidth = spacing*(0.83+0.085*(suppressFocus ? 0 : max(0,1-distance))+0.05*lift)
                let center = bounds.midX + (Double(thumbCount-1)*0.5 + stripStart-Double(i))*spacing
                thumbFrame = CGRect(x: center-thumbWidth/2, y: bounds.height*0.113-thumbWidth*0.31,
                                    width: thumbWidth, height: thumbWidth*0.62)
                opacity *= max(0, min(1, (0.80-distance)*1.8))
            }
            let alpha = opacity * (top ? min(1,t*1.55) : t*t)
            node.position(display, index: i, z: pos-Double(i), exposure: left...max(left,right),
                          alpha: alpha, caption: max(0,2*t-1), style: style, mini: miniature, thumbFrame: thumbFrame,
                          suppressFocus: suppressFocus)
            if showThumbs {
                node.thumb.opacity *= Float(geometry.visibility(i, position: pos, mode: style))
            }
        }
        let step: CGFloat = miniature ? 9 : 15
        let pages = style == .grid
        let total = pages ? (cards.count+geometry.page-1)/geometry.page : cards.count
        let shown = min(dots.count,total)
        let mid = CGFloat(shown-1)*0.5
        let base = max(0, min((pages ? focus/geometry.page : focus) - 7, total - shown))
        let indicator = pages ? Double(focus/geometry.page) : (pointer.map { Double($0) } ?? pos)
        for (j, dot) in dots.enumerated() {
            dot.isHidden = showThumbs || j >= shown || total < 2
            if dot.isHidden { continue }
            let amount = max(0, 1-abs(Double(base+j)-indicator))
            let diameter: CGFloat = (miniature ? 4 : 6) * (1 + amount * 0.22)
            dot.cornerRadius = diameter*0.5
            dot.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            dot.position = CGPoint(x: bounds.midX+(mid-CGFloat(j))*step*(pages ? -1 : 1),
                                   y: pages ? bounds.height*0.066 : max(miniature ? 12 : 42, bounds.midY-geometry.height*0.5-(miniature ? 17 : 57)))
            dot.opacity = Float((0.36+amount*0.64)*t*t)
        }
    }

    private func wake() {
        guard !deferred else { return }
        if reduce && !interactive {
            for n in nodes.values { n.hover.snap(n.hover.target) }
            position.snap(position.target)
            reveal.snap(reveal.target)
            CALayer.instant { drawFrame() }
            finishIfNeeded()
            return
        }
        guard link == nil, !reveal.settled || !position.settled || hasHoverAnimation else { return }
        let link = displayLink(target: self, selector: #selector(tick(_:)))
        let maxRate = Float(window?.screen?.maximumFramesPerSecond ?? 60)
        if maxRate > 60 { link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: maxRate, preferred: maxRate) }
        link.add(to: .main, forMode: .common)
        self.link = link
        previousFrame = CACurrentMediaTime()
    }
    private func stop() {
        link?.invalidate()
        link = nil
    }
    @objc private func tick(_ sender: CADisplayLink) {
        let now = CACurrentMediaTime()
        let elapsed = now - previousFrame
        previousFrame = now
        onFrame?(elapsed)
        let movingUnderPointer = shortcutPoint != nil && (!position.settled || !reveal.settled)
        for n in nodes.values { n.hover.advance(min(0.08, elapsed)) }
        position.advance(min(0.08, elapsed))
        reveal.advance(min(0.08, elapsed))
        CALayer.instant { drawFrame() }
        if movingUnderPointer { refreshShortcutHover() }
        if (isClosing && reveal.value < 0.012) || (position.settled && reveal.settled && !hasHoverAnimation) {
            stop()
            finishIfNeeded()
        }
    }
    private func finishIfNeeded() {
        if isClosing && reveal.value < 0.012 {
            let card = committed.flatMap { cards.indices.contains($0) ? cards[$0] : nil }
            onFinish?(card)
        }
    }

    func setPosition(_ newValue: Double, instant: Bool = false) {
        guard !cards.isEmpty, !isClosing else { return }
        resetPointerSelection()
        let target = min(Double(cards.count-1), max(0, newValue))
        if instant || reduce {
            position.snap(target)
            CALayer.instant { drawFrame() }
        } else {
            position.target = target
            wake()
        }
    }
    func step(_ delta: Int, wrap: Bool = false) {
        guard !cards.isEmpty else { return }
        snapTimer?.invalidate()
        // Another Tab continues from the pointed-at card, then the keyboard
        // owns the selection until the next deliberate pointer movement.
        let i = (wrap ? shortcutSelection : targetIndex) + delta
        if wrap, i >= cards.count || i < 0 {
            setPosition(Double((i+cards.count)%cards.count), instant: cards.count > 4)
        } else {
            setPosition(Double(i), instant: style == .grid && (abs(delta) > 1 || i/geometry.page != targetIndex/geometry.page))
        }
    }

    private func moveVertically(_ direction: Int) {
        let index = shortcutSelection
        let next = geometry.verticalNeighbor(of: index, direction: direction)
        guard next != index else { return }
        snapTimer?.invalidate()
        setPosition(Double(next), instant: true)
    }

    /// Keep the panel key and backdrop in place while changing the scope.
    private func swapCards(_ items: [Card], index: Int, layout: DeckKit.Layout) {
        let armed = shortcutAnchor != nil
        clear()
        style = layout
        cards = items
        position = Spring(Double(index), frequency: 23)
        entryIndex = index
        reveal.snap(1)
        lastReported = -1
        onTargets?(cards)
        if armed { beginShortcutSelection() }
        if !reduce, window != nil {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.15
            surface.add(fade, forKey: "scope")
        }
        prepareLayers()
    }

    func expandWindows(at index: Int) {
        guard !isClosing, !miniature, !isDemo, !showingWindows, !interactive,
              cards.indices.contains(index), cards[index].windowCount > 1,
              let items = windowsForApp?(cards[index]), !items.isEmpty else { return }
        let parent = (cards: cards, index: index, style: style)
        let name = cards[index].name
        swapCards(items, index: 0, layout: .grid)
        parentDeck = parent
        setAccessibilityLabel(language.pick(name + "的窗口", "Windows of " + name))
        onWindowGroup?(name)
    }

    func goBack() {
        guard !isClosing, let parent = parentDeck else { return }
        swapCards(parent.cards, index: parent.index, layout: parent.style)
        setAccessibilityLabel(language[.recentApps])
        onWindowGroup?(nil)
    }

    func escape() {
        if showingWindows {
            // A swallowed Command-Esc ends the system shortcut session too.
            onDismiss?()
            shortcutAnchor = nil
            goBack()
        } else { dismiss() }
    }

    func revealHeldCards() {
        guard !isClosing, !cards.isEmpty else { return }
        reveal.target = 1
        if deferred {
            deferred = false
            position.snap(position.target)
            entryIndex = targetIndex
            prepareLayers()
            refreshShortcutHover()
        } else { wake() }
    }

    /// The modifier event can arrive before the last coalesced mouse move.
    /// Sample once on release, never poll the cursor while the deck is idle.
    func commitShortcut() {
        guard !isClosing, !cards.isEmpty, !miniature else { return }
        if !deferred, shortcutAnchor != nil, let point = currentPointer, point != shortcutPoint {
            pointerMoved(to: point)
        }
        let card = cards[shortcutSelection]
        isClosing = true
        snapTimer?.invalidate()
        stop()
        onDismiss?()
        onFinish?(card)
    }

    func dismiss(picking index: Int? = nil) {
        guard !isClosing, !cards.isEmpty else { return }
        if miniature { onPreview?(index ?? selected); return }
        onDismiss?()
        snapTimer?.invalidate()
        interactive = false
        committed = index
        if let i = index {
            position.frequency = 32
            position.target = Double(i)
        }
        reveal.frequency = 34
        reveal.target = 0
        isClosing = true
        if reveal.settled { finishIfNeeded() } else { wake() }
    }

    func dragReveal(_ value: Double, sideways: Double) {
        guard !isClosing else { return }
        if !interactive { entryIndex = selected }
        interactive = true
        reveal.snap(reduce ? 1 : value)
        if sideways != 0 || position.value != Double(entryIndex) {
            position.snap(min(Double(cards.count-1), max(0, Double(entryIndex)+sideways)))
        }
        CALayer.instant { drawFrame() }
    }
    func finishReveal(keep: Bool, select: Bool) {
        interactive = false
        if !keep { dismiss() }
        else if select { dismiss(picking: selected) }
        else {
            reveal.target = 1
            position.target = position.value.rounded()
            wake()
        }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123: step(style == .grid ? -1 : 1)
        case 124: step(style == .grid ? 1 : -1)
        case 126 where style == .grid: moveVertically(-1)
        case 125 where style == .grid: moveVertically(1)
        case 50:
            guard !event.isARepeat else { return }
            if showingWindows { goBack() }
            else { expandWindows(at: pointerIndex ?? hovered ?? targetIndex) }
        case 18, 19, 20, 21:
            let mode = DeckKit.Layout(rawValue: Int(event.keyCode)-18) ?? .stack
            changeMode(mode)
            if !showingWindows { onMode?(mode) }
        case 48: step(event.modifierFlags.contains(.shift) ? -1 : 1, wrap: true)
        case 36, 49, 76: dismiss(picking: shortcutSelection)
        case 53, 125: escape()
        case 43 where event.modifierFlags.contains(.command): onSettings?()
        default: super.keyDown(with: event)
        }
    }
    override func cancelOperation(_ sender: Any?) { escape() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved,.mouseEnteredAndExited,.inVisibleRect,.activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }
    private func setHover(_ value: Int?) {
        guard hovered != value else { return }
        if let old = hovered { nodes[old]?.hover.target = 0 }
        hovered = value
        if let i = value { nodes[i]?.hover.target = 1 }
        if shortcutAnchor != nil, !cards.isEmpty {
            setAccessibilityValue(cards[shortcutSelection].name)
        }
        wake()
    }

    private var currentPointer: CGPoint? {
        guard let window else { return nil }
        return convert(window.mouseLocationOutsideOfEventStream, from: nil)
    }

    func beginShortcutSelection(at point: CGPoint? = nil) {
        shortcutAnchor = point ?? currentPointer ?? .zero
        shortcutPoint = nil
        setHover(nil)
    }

    private func resetPointerSelection() {
        if shortcutAnchor != nil {
            shortcutAnchor = currentPointer ?? shortcutPoint ?? shortcutAnchor
            shortcutPoint = nil
        }
        setHover(nil)
    }

    private func refreshShortcutHover() {
        guard !deferred, !isClosing, let point = shortcutPoint else { return }
        setHover(bounds.contains(point) ? hit(point) : nil)
    }

    func pointerMoved(to point: CGPoint) {
        guard !isClosing, !interactive, fromMouse == nil else { return }
        if let anchor = shortcutAnchor {
            if shortcutPoint == nil && hypot(point.x - anchor.x, point.y - anchor.y) < 2 { return }
            shortcutPoint = point
            refreshShortcutHover()
        } else if position.settled && reveal.value > 0.96 {
            setHover(hit(point))
        }
    }

    override func mouseMoved(with event: NSEvent) {
        pointerMoved(to: convert(event.locationInWindow, from: nil))
    }
    override func mouseExited(with event: NSEvent) { resetPointerSelection() }
    private func thumbHit(_ point: CGPoint) -> Int? {
        guard style == .zoom else { return nil }
        return nodes.first { $0.value.thumb.opacity > 0.12 && $0.value.thumb.frame.contains(point) }?.key
    }
    private func hit(_ point: CGPoint) -> Int? {
        if let i = thumbHit(point) { return i }
        var best: (index: Int, depth: CGFloat)?
        for (index, node) in nodes where node.root.opacity > 0.1 {
            let depth = node.root.zPosition
            if let best, best.depth >= depth { continue }
            if node.contains(point) { best = (index, depth) }
        }
        return best?.index
    }
    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let index = hit(point) { expandWindows(at: index) }
    }
    override func mouseDown(with event: NSEvent) {
        resetPointerSelection()
        let p = convert(event.locationInWindow, from: nil)
        fromMouse = p
        origin = position.value
        moved = false
        snapTimer?.invalidate()
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start = fromMouse else { return }
        let p = convert(event.locationInWindow, from: nil)
        if abs(p.x - start.x) > 4 { moved = true }
        if moved { setPosition(origin + (style == .grid ? -1 : 1)*(p.x-start.x)/(geometry.width*0.57), instant: true) }
    }
    override func mouseUp(with event: NSEvent) {
        guard fromMouse != nil else { return }
        fromMouse = nil
        let p = convert(event.locationInWindow, from: nil)
        if moved { setPosition(position.value.rounded()); return }
        if let i = thumbHit(p) { setPosition(Double(i)); return }
        if let i = hit(p), nodes[i]?.windowButtonContains(p) == true {
            expandWindows(at: i)
            return
        }
        if let j = dots.firstIndex(where: { !$0.isHidden && $0.frame.insetBy(dx: -5, dy: -10).contains(p) }) {
            let pages = style == .grid
            let total = pages ? (cards.count+geometry.page-1)/geometry.page : cards.count
            let base = max(0, min((pages ? selected/geometry.page : selected)-7, total-dots.count))
            setPosition(Double((j + base)*(pages ? geometry.page : 1)), instant: pages)
        } else if miniature { onPreview?(hit(p) ?? selected) }
        else if let index = hit(p) { dismiss(picking: index) }
        else { escape() }
    }

    override func scrollWheel(with event: NSEvent) {
        guard !isClosing, !cards.isEmpty, !interactive, event.momentumPhase.isEmpty else { return }
        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY
        if event.phase.contains(.began) || event.timestamp - lastScroll > 0.14 {
            velocity = 0
            scrollAxis = nil
        }
        if scrollAxis == nil && abs(dx)+abs(dy) > 0 { scrollAxis = abs(dx) >= abs(dy) }
        let delta = scrollAxis == true ? dx : dy
        // Conventional wheels, tilt wheels and high-resolution mice may send
        // no gesture phases at all. Do not throw those small deltas away.
        if !event.hasPreciseScrollingDeltas || event.phase.isEmpty {
            guard delta != 0 else { return }
            let direction = (scrollAxis == true && style != .grid ? delta : -delta) > 0 ? 1 : -1
            let minimum = event.hasPreciseScrollingDeltas ? 0.085 : 0.055
            if lastWheel.delta != direction || event.timestamp - lastWheel.time > minimum {
                step(direction)
                lastWheel = (event.timestamp, direction)
            }
            scrollAxis = nil
            return
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            settle()
            return
        }
        guard delta != 0 else { return }
        let distance = (scrollAxis == true && style != .grid ? delta : -delta) / min(410, max(170, geometry.width*0.54))
        let interval = max(1.0/150, min(0.08, event.timestamp-lastScroll))
        velocity = 0.68*velocity + 0.32*distance/interval
        lastScroll = event.timestamp
        setPosition(position.value+distance, instant: true)
        snapTimer?.invalidate()
        let timer = Timer(timeInterval: 0.095, target: self, selector: #selector(settle), userInfo: nil, repeats: false)
        snapTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    @objc private func settle() {
        snapTimer?.invalidate()
        snapTimer = nil
        scrollAxis = nil
        let glide = max(-1.7, min(1.7, velocity * 0.115))
        velocity = 0
        setPosition((position.value + glide).rounded())
    }
}
