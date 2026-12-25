import AppKit

final class DeckPanel: NSPanel {
    let deck = DeckView()
    private let blur = NSVisualEffectView()
    private let fade = NSView()
    private let permissionHint = NSButton(title:"", target:nil, action:nil)
    private let windowBack = NSButton(title: "", target: nil, action: nil)
    private var offerPreviews = false
    var onWindowAccess: (() -> Void)?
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
        windowBack.bezelStyle = .accessoryBarAction
        windowBack.contentTintColor = .white
        windowBack.appearance = NSAppearance(named: .darkAqua)
        windowBack.target = self
        windowBack.action = #selector(backToApps)
        windowBack.isHidden = true
        base.addSubview(windowBack)
        deck.onWindowGroup = { [weak self] name in self?.showWindowGroup(name) }
        deck.onAlpha = { [weak self] opacity in
            self?.blur.alphaValue = opacity
            self?.fade.alphaValue = opacity
            self?.demoLabel.alphaValue = opacity
            self?.windowBack.alphaValue = opacity
            self?.permissionHint.alphaValue = opacity
        }
    }
    func localize(_ language: AppLanguage) {
        deck.localize(language)
        permissionHint.title = language[.previewSettings]
        demoLabel.stringValue = language[.demoLabel]
    }

    private func showWindowGroup(_ name: String?) {
        let language = deck.language
        windowBack.isHidden = name == nil
        if let name {
            windowBack.title = language.pick("‹  返回应用    ·    \(name)    Esc", "‹  Back to apps    ·    \(name)    Esc")
            windowBack.sizeToFit()
            let width = min(deck.bounds.width - 40, windowBack.frame.width + 24)
            windowBack.frame = CGRect(x: deck.bounds.midX - width/2, y: deck.bounds.maxY - 51, width: width, height: 30)
        }
        let needsHelp = name != nil && !WindowFocus.available
        permissionHint.title = needsHelp ? language[WindowFocus.supported ? .windowAccess : .windowUnavailable]
                                         : language[.previewSettings]
        permissionHint.isHidden = !needsHelp && !offerPreviews
        let width: CGFloat = needsHelp ? 420 : 224
        permissionHint.frame = CGRect(x: deck.bounds.midX - width/2, y: max(6, deck.bounds.height*0.017),
                                      width: width, height: 26)
    }

    @objc private func backToApps() { deck.goBack() }
    @objc private func configurePreviews() {
        if deck.showingWindows && !WindowFocus.available { onWindowAccess?() }
        else { deck.onSettings?() }
    }
    func present(_ cards: [Card], selection: Int, demo: Bool, interactive: Bool,
                 shortcut: Bool = false, offerPreviews: Bool = false) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        setFrame(screen.frame, display: false)
        let area = CGRect(origin: .zero, size: screen.frame.size)
        for view in [blur, fade, deck] { view.frame = area }
        demoLabel.isHidden = !demo
        demoLabel.frame = CGRect(x: 0, y: max(16, area.height*0.024), width: area.width, height: 23)
        self.offerPreviews = !demo && offerPreviews
        showWindowGroup(nil)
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
