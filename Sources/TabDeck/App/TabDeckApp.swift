import AppKit
import SwiftUI
import DeckKit

@main
enum TabDeckApp {
    static var name: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "TabDeck" }

    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let prefs = Preferences()
    private var language: AppLanguage { prefs.language }
    private let apps = Applications()
    private let hotKey = HotKey()
    private let commandTab = CommandTab()
    private let previewAccess = PreviewAccess()
    private let defaults = UserDefaults.standard
    private var status: NSStatusItem!
    private var toggleItem: NSMenuItem!
    private var updateItem: NSMenuItem?
    private var updateTask: Task<Void, Never>?
    private(set) var settings: NSWindow?
    private(set) lazy var panel = DeckPanel()
    private var trial = false
    private var trackingUp: Bool?
    private var observations: [NSObjectProtocol] = []
    private var localKeys: Any?
    private var hold: ShortcutHold?
    private var holdTimer: Timer?
    private var revealAt: TimeInterval?
    private var hiddenForSwitch = false
    private var checking = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = ProcessInfo.processInfo.arguments
        checking = args.contains("--check-ui")
        let launchedAtLogin = LoginItem.launchedAtLogin(NSAppleEventManager.shared().currentAppleEvent)
        if !checking {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            if let existing = others.first(where: { $0.processIdentifier != getpid() && !$0.isTerminated }) {
                if !launchedAtLogin, let url = existing.bundleURL {
                    NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil)
                }
                NSApp.terminate(nil)
                return
            }
        }
        panel.localize(language)
        prefs.languageChanged = { [weak self] selection in
            guard let self else { return }
            self.panel.localize(selection)
            if !self.checking { self.setUpMenu() }
        }
        apps.start()
        prefs.style = DeckKit.Layout(rawValue: defaults.integer(forKey: "layout")) ?? .stack
        prefs.changeStyle = { [weak self] mode in
            self?.prefs.style = mode
            self?.defaults.set(mode.rawValue, forKey: "layout")
            self?.panel.deck.changeMode(mode)
        }
        panel.deck.onMode = prefs.changeStyle
        prefs.demo = { [weak self] i in self?.show(demo: true, at: i) }
        prefs.show = { [weak self] in self?.show() }
        prefs.checkForUpdates = { [weak self] in self?.checkForUpdates() }
        prefs.changeShortcut = { [weak self] value in self?.changeShortcut(value) }
        prefs.changeGesture = { [weak self] count in self?.changeGesture(count) }
        prefs.changePreviews = { [weak self] enabled in self?.changePreviews(enabled) }
        prefs.retryPreviews = { [weak self] in self?.changePreviews(true) }
        previewAccess.onChange = { [weak self] state in
            guard let self else { return }
            self.prefs.previewStatus = state
            let enabled = state == .ready
            if self.apps.previews.enabled != enabled { self.apps.previews.setEnabled(enabled) }
            if !enabled && self.panel.isVisible && !self.trial { self.end(nil) }
        }
        apps.previews.onPermissionDenied = { [weak self] in self?.previewAccess.captureDenied() }
        panel.deck.onDismiss = { [weak self] in self?.disarmShortcut() }
        panel.deck.onFinish = { [weak self] card in self?.end(card) }
        panel.deck.onSettings = { [weak self] in self?.end(nil); self?.openSettings() }
        panel.deck.onTargets = { [weak self] cards in self?.apps.previews.setTargets(cards) }
        panel.deck.windowsForApp = { [weak self] card in
            guard let self else { return [] }
            return self.apps.windows(for: card, language: self.language)
        }
        panel.onWindowAccess = { [weak self] in
            self?.end(nil)
            self?.showWindowHelp()
        }
        panel.deck.cachedPreview = { [weak self] id in self?.apps.previews.image(for: id) }
        panel.deck.onVisibility = { [weak self] ids in
            self?.apps.previews.refresh(ids) { [weak self] id, image in self?.panel.deck.replace(id, with: image) }
        }
        panel.onLostKey = { [weak self] in
            guard let self, !self.checking else { return }
            self.panel.deck.dismiss()
        }
        apps.activated = { [weak self] in
            guard let self, self.panel.isVisible, !self.checking else { return }
            self.panel.deck.dismiss()
        }
        if checking {
            openSettings()
            PrototypeCheck.start(self)
            return
        }
        setUpMenu()
        setUpCommandTab()
        hotKey.pressed = { [weak self] in
            guard let self, let shortcut = self.prefs.shortcut else { return }
            self.shortcutPressed(shortcut)
        }
        hotKey.released = { [weak self] in
            guard let self, self.hold?.shortcut != .commandTab else { return }
            self.checkRelease(flags:NSEvent.modifierFlags,keyReleased:true)
        }
        prefs.customShortcut = Shortcut(stored: defaults.array(forKey:"customShortcut") as? [Int])
        changeShortcut(Shortcut.preferred(defaults), initial: true)
        localKeys = NSEvent.addLocalMonitorForEvents(matching: [.keyDown,.keyUp,.flagsChanged]) { [weak self] event in
            guard let self else { return event }
            if self.prefs.recording, self.settings?.isKeyWindow == true {
                if event.type == .flagsChanged {
                    self.prefs.heldModifiers = Shortcut.modifierTitle(event.modifierFlags)
                    return event
                }
                if event.type == .keyUp { return event }
                if !event.isARepeat { self.prefs.record(code:event.keyCode,flags:event.modifierFlags) }
                return nil
            }
            if let hold = self.hold, hold.shortcut != .commandTab {
                if event.type == .flagsChanged {
                    self.checkRelease(flags:event.modifierFlags)
                    return event
                }
                if event.type == .keyUp, Int(event.keyCode) == hold.shortcut.keyCode {
                    self.checkRelease(flags:event.modifierFlags,keyReleased:true)
                    return nil
                }
                if event.type == .keyDown {
                    if event.keyCode == 53 { self.panel.deck.escape(); return nil }
                    if hold.reverse(event.keyCode,flags:event.modifierFlags) {
                        self.panel.deck.step(-1,wrap:true)
                        return nil
                    }
                }
            }
            guard event.type == .keyDown else { return event }
            let flags = event.modifierFlags.intersection([.shift, .command, .option, .control])
            if flags == .command, event.keyCode == 12 { self.quit(); return nil }
            if flags == .command, event.keyCode == 13 {
                if self.panel.isVisible { self.panel.deck.dismiss() }
                else { self.settings?.performClose(nil) }
                return nil
            }
            if self.prefs.shortcut?.matches(event.keyCode,flags:flags) == true {
                self.hotKey.pressed?()
                return nil
            }
            return event
        }
        Trackpad.shared.onEvent = { [weak self] event in self?.sweep(event) }
        changeGesture(defaults.integer(forKey: "fingers"))
        reloadPrivacy()
        observeSystem()
        if !launchedAtLogin { openSettings() }
    }

    private func setUpCommandTab() {
        prefs.changeCommandTab = { [weak self] enabled in
            guard let self else { return }
            self.prefs.cancelRecording()
            self.defaults.set(enabled, forKey: "replaceCommandTab")
            self.commandTab.configure(enabled: enabled, prompt: enabled)
        }
        prefs.retryCommandTab = { [weak self] in
            guard let self, self.defaults.bool(forKey: "replaceCommandTab") else { return }
            self.commandTab.configure(enabled: true)
        }
        commandTab.canStart = { [weak self] in
            guard let self else { return false }
            return !self.prefs.recording && !self.trial && self.trackingUp == nil &&
                self.settings?.attachedSheet == nil && NSApp.modalWindow == nil &&
                (self.hold == nil || self.hold?.shortcut == .commandTab)
        }
        commandTab.onChange = { [weak self] state in
            guard let self else { return }
            self.prefs.commandTabState = state
            if state != .active && self.hold?.shortcut == .commandTab { self.end(nil) }
        }
        commandTab.onAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case let .step(direction):
                self.shortcutPressed(.commandTab, direction: direction)
                if self.hold?.shortcut != .commandTab { self.commandTab.finish() }
            case .release:
                if self.hold?.shortcut == .commandTab { self.checkRelease(flags: []) }
            case .cancel:
                if self.hold?.shortcut == .commandTab { self.panel.deck.escape() }
            }
        }
        commandTab.configure(enabled: defaults.bool(forKey: "replaceCommandTab"))
    }

    private func shortcutPressed(_ shortcut: Shortcut, direction: CommandTabRouter.Direction = .forward) {
        if prefs.recording { prefs.cancelRecording(); return }
        if let hold, hold.shortcut != shortcut { return }
        if panel.isVisible {
            panel.deck.step(direction.rawValue, wrap: true)
            if trial || hold != nil || trackingUp != nil { return }
            // A shortcut can also take over a deck opened from the menu.
            panel.deck.beginShortcutSelection()
        } else {
            // Selecting the previous app first makes a tap toggle between two apps.
            show(shortcut: direction)
            guard panel.isVisible else { return }
            revealAt = ProcessInfo.processInfo.systemUptime + 0.065
        }
        hold = ShortcutHold(shortcut)
        // The panel can miss flagsChanged during the handoff from another app.
        // Poll only modifier state, and only during a keyboard switch.
        let timer = Timer(timeInterval:1.0/90.0, repeats:true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.hold != nil else { return }
                if self.hold?.shortcut != .commandTab || self.commandTab.shouldPollRelease {
                    self.checkRelease(flags:NSEvent.modifierFlags)
                }
                if let deadline = self.revealAt, ProcessInfo.processInfo.systemUptime >= deadline {
                    self.revealAt = nil
                    self.panel.deck.revealHeldCards()
                }
            }
        }
        holdTimer = timer
        RunLoop.main.add(timer, forMode:.common)
    }

    private func checkRelease(flags:NSEvent.ModifierFlags, keyReleased:Bool = false) {
        guard hold?.shouldFinish(flags:flags,keyReleased:keyReleased) == true else { return }
        disarmShortcut()
        if panel.isVisible { panel.deck.commitShortcut() }
    }

    private func disarmShortcut() {
        if hold?.shortcut == .commandTab { commandTab.finish() }
        holdTimer?.invalidate()
        holdTimer = nil
        hold = nil
        revealAt = nil
    }

    private var switcherTitle: String {
        language[.showApps] + (prefs.shortcut.map { "     " + $0.title } ?? "")
    }

    private func setUpMenu() {
        if status == nil {
            status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            status.button?.image = MenuIcon.make()
            status.button?.toolTip = TabDeckApp.name
        }
        let menu = NSMenu()
        let title = NSMenuItem(title: TabDeckApp.name, action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        func item(_ title: String, _ selector: Selector, _ key: String = "") -> NSMenuItem {
            let result = NSMenuItem(title: title, action: selector, keyEquivalent: key)
            result.target = self
            menu.addItem(result)
            return result
        }
        toggleItem = item(switcherTitle, #selector(toggle))
        menu.addItem(.separator())
        _ = item(language[.settings], #selector(openSettings), ",")
        updateItem = item(language[prefs.updateActivity.title], #selector(checkForUpdates))
        menu.addItem(.separator())
        _ = item(language.pick("退出 \(TabDeckApp.name)", "Quit \(TabDeckApp.name)"), #selector(quit), "q")
        status.menu = menu
    }

    @objc private func checkForUpdates() {
        guard prefs.updateActivity == .idle else { return }
        prefs.cancelRecording()
        prefs.updateActivity = .checking
        updateItem?.title = language[.checkingUpdates]
        updateTask = Task { [weak self] in
            let outcome = await UpdateChecker.check()
            guard let self, !Task.isCancelled else { return }
            self.updateTask = nil
            self.presentUpdate(outcome)
        }
    }

    private func presentUpdate(_ outcome: UpdateChecker.Outcome) {
        let alert = NSAlert()
        let installed = language.pick("当前版本 \(UpdateChecker.current)。", "Current version \(UpdateChecker.current). ")
        var download: UpdateInstaller?
        switch outcome {
        case let .available(tag, preview, installer):
            alert.messageText = language.pick("发现新版本 \(tag)", "TabDeck \(tag) is available")
            alert.informativeText = installed + (preview ? language[.prerelease] + language.pick("", " ") : "")
                + language[installer == nil ? .missingDMG : .download]
            download = installer
        case .current:
            alert.messageText = language[.current]
            alert.informativeText = installed + language[.alreadyLatest]
        case .noReleases:
            alert.messageText = language[.noReleases]
            alert.informativeText = installed + language[.checkLater]
        case .notPublished:
            alert.messageText = language[.notPublished]
            alert.informativeText = installed + language[.repositoryPrivate]
        case .rateLimited:
            alert.messageText = language[.rateLimited]
            alert.informativeText = installed + language[.retryLater]
        case .offline:
            alert.messageText = language[.offline]
            alert.informativeText = installed + language[.retryNetwork]
        case .failed:
            alert.messageText = language[.updateFailed]
            alert.informativeText = installed + language[.retryLater]
        }
        if download != nil { alert.addButton(withTitle: language[.directDownload]) }
        alert.addButton(withTitle: language[download == nil ? .ok : .later])
        showUpdateAlert(alert) { [weak self, download] response in
            guard let self else { return }
            if response == .alertFirstButtonReturn, let download {
                self.startDownload(download)
            } else {
                self.endUpdate()
            }
        }
    }

    private func showUpdateAlert(_ alert: NSAlert, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        if let settings, settings.isVisible, settings.attachedSheet == nil {
            alert.beginSheetModal(for: settings, completionHandler: completion)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            completion(alert.runModal())
        }
    }

    private func endUpdate() {
        updateTask = nil
        prefs.updateActivity = .idle
        updateItem?.title = language[.checkUpdates]
    }

    private func startDownload(_ installer: UpdateInstaller) {
        prefs.updateActivity = .downloading
        updateItem?.title = language[.downloading]
        let panel = DownloadPanel.show(installer, language: language, parent: settings) { [weak self] in
            self?.updateTask?.cancel()
        }
        updateTask = Task { [weak self] in
            let result: Result<URL, Error>
            do { result = .success(try await installer.download()) }
            catch { result = .failure(error) }
            panel.sheetParent?.endSheet(panel)
            panel.orderOut(nil)
            guard let self else { return }
            self.endUpdate()
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let url):
                NSWorkspace.shared.activateFileViewerSelecting([url])
            case .failure(let error):
                let alert = NSAlert()
                alert.messageText = self.language[.downloadFailed]
                switch error {
                case UpdateInstaller.Failure.integrity:
                    alert.informativeText = self.language[.integrityError]
                case is CocoaError, UpdateInstaller.Failure.destination:
                    alert.informativeText = self.language[.writeError]
                default:
                    alert.informativeText = self.language[.retryNetwork]
                }
                alert.addButton(withTitle: self.language[.ok])
                self.showUpdateAlert(alert) { _ in }
            }
        }
    }

    private func observeSystem() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.screensDidWakeNotification] {
            observations.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification,
                        NSWorkspace.screensDidWakeNotification].contains(note.name) {
                        self.changeGesture(self.prefs.fingers)
                        self.commandTab.resume(enabled: self.defaults.bool(forKey: "replaceCommandTab"))
                    } else {
                        self.commandTab.suspend()
                        self.end(nil)
                        self.apps.previews.clear()
                        Trackpad.shared.stop()
                    }
                }
            })
        }
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if panel.isVisible { end(nil) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !panel.isVisible { openSettings() }
        return true
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        if !checking {
            reloadPrivacy()
            commandTab.refresh()
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) {
        updateTask?.cancel()
        previewAccess.cancel()
        disarmShortcut()
        commandTab.configure(enabled: false)
        if let localKeys { NSEvent.removeMonitor(localKeys) }
        Trackpad.shared.stop()
        apps.previews.clear()
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func toggle() { DispatchQueue.main.async { self.show() } }

    @objc func openSettings() {
        if !checking { commandTab.refresh() }
        if settings == nil {
            let view = NSHostingView(rootView: SettingsView(prefs: prefs))
            let frame = CGRect(origin: .zero, size: view.fittingSize)
            let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.delegate = self
            window.isReleasedWhenClosed = false
            window.title = TabDeckApp.name
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.acceptsMouseMovedEvents = true
            window.contentView = view
            window.center()
            self.settings = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }

    func windowDidResignKey(_ notification: Notification) { prefs.cancelRecording() }
    func windowWillClose(_ notification: Notification) {
        prefs.cancelRecording()
        // Discard the hosting view and the seven sample textures when closed.
        if let closing = notification.object as? NSWindow, closing === settings {
            settings = nil
        }
    }

    func show(demo: Bool = false, at index: Int = 0, interactive: Bool = false, shortcut: CommandTabRouter.Direction? = nil) {
        guard !panel.isVisible else { return }
        prefs.cancelRecording()
        if !checking { reloadPrivacy() }
        let items = demo ? Samples.makeCards(miniature: false, language: language) : apps.snapshot(language: language)
        guard !items.isEmpty else {
            trackingUp = nil
            guard shortcut == nil, !interactive else { return }
            prefs.message = .noApps
            openSettings()
            return
        }
        if !demo, prefs.message == .noApps { prefs.message = nil }
        trial = demo
        hiddenForSwitch = !demo && settings?.isKeyWindow == true
        if hiddenForSwitch { settings?.orderOut(nil) }
        panel.deck.changeMode(prefs.style, animate: false)
        let selection = shortcut?.initialIndex(count: items.count, firstIsCurrent: items[0].source?.isActive == true)
            ?? min(items.count - 1, index)
        panel.present(items, selection: selection, demo: demo, interactive: interactive,
                      shortcut: shortcut != nil, offerPreviews: prefs.previewStatus.needsHelp || (prefs.previewStatus == .off && defaults.object(forKey:"previews") == nil))
    }
    func end(_ card: Card?) {
        disarmShortcut()
        trackingUp = nil
        guard panel.isVisible else { return }
        apps.previews.stop()
        panel.orderOut(nil)
        panel.deck.clear()
        if !trial, let card {
            if hiddenForSwitch { settings?.close() }
            if card.isWindow {
                guard let app = card.source, let id = card.windowID, WindowFocus.activate(app, windowID: id) else {
                    hiddenForSwitch = false
                    showWindowHelp()
                    return
                }
            } else { apps.activate(card) }
        }
        else if hiddenForSwitch { openSettings() }
        hiddenForSwitch = false
        trial = false
    }

    private func showWindowHelp() {
        let needsAccess = WindowFocus.supported && !WindowFocus.available
        let alert = NSAlert()
        alert.messageText = language[needsAccess ? .windowHelp : .windowUnavailable]
        alert.informativeText = language[needsAccess ? .windowHelpDetail : .windowGone]
        if needsAccess { alert.addButton(withTitle: language[.privacySettings]) }
        alert.addButton(withTitle: language[needsAccess ? .cancel : .ok])
        if needsAccess { alert.addButton(withTitle: language[.revealApp]) }
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        guard needsAccess else { return }
        if response == .alertFirstButtonReturn { prefs.openAccessibility() }
        if response == .alertThirdButtonReturn { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
    }

    private func changeShortcut(_ shortcut: Shortcut, initial: Bool = false) {
        if hotKey.bind(shortcut) {
            prefs.cancelRecording()
            prefs.shortcutError = nil
            if !Shortcut.presets.contains(shortcut) {
                prefs.customShortcut = shortcut
                defaults.set(shortcut.stored,forKey:"customShortcut")
            }
            prefs.shortcut = shortcut
            defaults.set(shortcut.stored, forKey:"shortcutBinding")
            toggleItem.title = switcherTitle
        } else if initial, let alternative = Shortcut.presets.first(where: { hotKey.bind($0) }) {
            prefs.shortcut = alternative
            toggleItem.title = switcherTitle
            prefs.shortcutError = .temporaryShortcut(alternative.title)
        } else if initial {
            prefs.shortcutError = .noPresets
        } else {
            prefs.shortcutError = .shortcutUnavailable
        }
    }
    private func changeGesture(_ fingers: Int) {
        if ![3,4].contains(fingers) {
            Trackpad.shared.stop()
            prefs.fingers = 0
        } else if Trackpad.shared.start(fingers: fingers) {
            prefs.fingers = fingers
            prefs.message = nil
        } else {
            prefs.fingers = 0
            prefs.message = .noTrackpad
        }
        defaults.set(prefs.fingers, forKey: "fingers")
    }
    private func changePreviews(_ enabled: Bool) {
        defaults.set(enabled, forKey: "previews")
        if enabled { previewAccess.check() }
        else { previewAccess.refresh(preference: false) }
    }

    private func reloadPrivacy() {
        previewAccess.refresh(preference: defaults.object(forKey: "previews") as? Bool)
    }

    private func sweep(_ event: Sweep) {
        switch event {
        case .begin(let up):
            guard up != panel.isVisible else { trackingUp = nil; return }
            trackingUp = up
            if up { show(interactive: true) }
        case .motion(let progress, let sideways):
            guard let up = trackingUp, panel.isVisible else { return }
            panel.deck.dragReveal(up ? progress : 1-progress, sideways: up ? sideways : 0)
        case .end(let completed, let navigated):
            guard let up = trackingUp else { return }
            trackingUp = nil
            panel.deck.finishReveal(keep: up == completed, select: up && navigated && completed)
        }
    }
}
