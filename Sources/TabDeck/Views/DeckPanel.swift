import AppKit

final class DeckPanel: NSPanel {
    let deck = DeckView()
    private let blur = NSVisualEffectView()
    private let fade = NSView()
    private let permissionHint = NSButton(title:"", target:nil, action:nil)
    private let demoLabel = NSTextField(labelWithString: "")
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var onLostKey: (() -> Void)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        title = "TabDeck"
        backgroundColor = .clear
        isOpaque = false
        isReleasedWhenClosed = false
        hasShadow = false
        animationBehavior = .none
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary, .canJoinAllApplications]
        isMovable = false
        acceptsMouseMovedEvents = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isFloatingPanel = true
        let base = NSView()
        base.wantsLayer = true
        contentView = base
        blur.blendingMode = .behindWindow
        blur.material = .fullScreenUI
        blur.appearance = NSAppearance(named: .darkAqua)
        blur.state = .active
        fade.wantsLayer = true
        fade.layer?.backgroundColor = NSColor.rgb(0x0b1222, 0.34).cgColor
        for view in [blur, fade, deck] {
            view.autoresizingMask = [.width, .height]
            base.addSubview(view)
        }
        demoLabel.font = .systemFont(ofSize: 13, weight: .medium)
        demoLabel.textColor = NSColor.white.withAlphaComponent(0.83)
        demoLabel.alignment = .center
        demoLabel.isSelectable = false
        base.addSubview(demoLabel)
        permissionHint.bezelStyle = .accessoryBarAction
        permissionHint.contentTintColor = .white
        permissionHint.font = .systemFont(ofSize:12,weight:.medium)
        permissionHint.appearance = NSAppearance(named:.darkAqua)
        permissionHint.target = self
        permissionHint.action = #selector(configurePreviews)
        base.addSubview(permissionHint)
        deck.onAlpha = { [weak self] opacity in
            self?.blur.alphaValue = opacity
            self?.fade.alphaValue = opacity
            self?.demoLabel.alphaValue = opacity
            self?.permissionHint.alphaValue = opacity
        }
    }
    func localize(_ language: AppLanguage) {
        deck.localize(language)
        permissionHint.title = language[.previewSettings]
        demoLabel.stringValue = language[.demoLabel]
    }

    @objc private func configurePreviews() { deck.onSettings?() }
    func present(_ cards: [Card], selection: Int, demo: Bool, interactive: Bool,
                 shortcut: Bool = false, offerPreviews: Bool = false) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        setFrame(screen.frame, display: false)
        let area = CGRect(origin: .zero, size: screen.frame.size)
        for view in [blur, fade, deck] { view.frame = area }
        demoLabel.isHidden = !demo
        demoLabel.frame = CGRect(x: 0, y: max(16, area.height*0.024), width: area.width, height: 23)
        permissionHint.isHidden = demo || !offerPreviews
        permissionHint.frame = CGRect(x:area.midX-112, y:max(6,area.height*0.017), width:224, height:26)
        blur.isHidden = demo
        fade.isHidden = demo
        deck.prepare(cards, index: selection, demo: demo, interactive: interactive, deferReveal:shortcut)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(deck)
    }
    override func resignKey() {
        super.resignKey()
        if isVisible { onLostKey?() }
    }
}
