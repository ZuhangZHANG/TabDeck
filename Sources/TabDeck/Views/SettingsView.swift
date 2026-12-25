import SwiftUI
import AppKit
import DeckKit

@MainActor
final class Preferences: ObservableObject {
    @Published private(set) var language: AppLanguage
    private let defaults: UserDefaults
    var languageChanged: (AppLanguage) -> Void = { _ in }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        language = AppLanguage.preferred(in: defaults)
    }

    func setLanguage(_ newLanguage: AppLanguage) {
        defaults.set(newLanguage.rawValue, forKey: AppLanguage.key)
        guard language != newLanguage else { return }
        cancelRecording()
        language = newLanguage
        languageChanged(newLanguage)
    }

    @Published var shortcut: Shortcut?
    @Published var customShortcut: Shortcut?
    @Published var recording = false
    @Published var heldModifiers = ""
    @Published var shortcutError: Phrase?
    var choices: [Shortcut] {
        guard let custom = customShortcut, !Shortcut.presets.contains(custom) else { return Shortcut.presets }
        return Shortcut.presets + [custom]
    }
    func startRecording() {
        shortcutError = nil
        heldModifiers = ""
        recording = true
    }
    func cancelRecording() {
        guard recording else { return }
        recording = false
        heldModifiers = ""
        shortcutError = nil
    }
    func record(code: UInt16, flags: NSEvent.ModifierFlags) {
        guard recording else { return }
        switch Shortcut.capture(code:code,flags:flags) {
        case .cancel: cancelRecording()
        case .invalid(let reason): shortcutError = reason
        case .recorded(let key):
            changeShortcut(key)
        }
    }
    @Published var style: DeckKit.Layout = .stack
    var changeStyle: (DeckKit.Layout) -> Void = { _ in }
    @Published var fingers = 0
    @Published var commandTabState: CommandTab.State = .off
    var changeCommandTab: (Bool) -> Void = { _ in }
    var retryCommandTab: () -> Void = {}
    @Published var previewStatus: PreviewAccess.State = .off
    @Published var message: Phrase?
    enum UpdateActivity {
        case idle, checking, downloading

        var title: Phrase {
            switch self {
            case .idle: return .checkUpdates
            case .checking: return .checkingUpdates
            case .downloading: return .downloading
            }
        }
    }
    @Published var updateActivity: UpdateActivity = .idle
    var checkForUpdates: () -> Void = {}
    var demo: (Int) -> Void = { _ in }
    var show: () -> Void = {}
    var changeShortcut: (Shortcut) -> Void = { _ in }
    var changeGesture: (Int) -> Void = { _ in }
    var changePreviews: (Bool) -> Void = { _ in }

    var retryPreviews: () -> Void = {}

    func openAccessibility() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    func showAccessibilityHelp() {
        showHelp(title: language[.accessTitle], detail: language[.accessDetail], open: openAccessibility)
    }

    func showPrivacyHelp() {
        showHelp(title: language[.privacyTitle], detail: language[.privacyDetail], open: openPrivacy)
    }

    private func showHelp(title: String, detail: String, open: @escaping () -> Void) {
        let help = NSAlert()
        help.messageText = title
        help.informativeText = detail + language.pick("\n\n当前运行位置\n", "\n\nRunning from\n") + Bundle.main.bundleURL.path
        help.addButton(withTitle: language[.privacySettings])
        help.addButton(withTitle: language[.close])
        help.addButton(withTitle: language[.revealApp])
        guard let window = NSApp.keyWindow else { return }
        help.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { open() }
            if response == .alertThirdButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
            }
        }
    }

    func openTrackpad() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
    func openPrivacy() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(url)
    }
}

private struct MiniDeck: NSViewRepresentable {
    let style: DeckKit.Layout
    let language: AppLanguage
    let open: (Int) -> Void
    func makeNSView(context: Context) -> DeckView {
        let view = DeckView(miniature: true, language: language)
        view.onPreview = open
        view.prepare(Samples.makeCards(miniature: true, language: language), index: 0, demo: true)
        return view
    }
    func updateNSView(_ nsView: DeckView, context: Context) {
        nsView.onPreview = open
        if nsView.language != language {
            let selected = nsView.targetIndex
            nsView.localize(language)
            nsView.prepare(Samples.makeCards(miniature: true, language: language), index: selected, demo: true)
        }
        nsView.changeMode(style)
    }
    static func dismantleNSView(_ nsView: DeckView, coordinator: ()) { nsView.clear() }
}

struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    @StateObject private var loginItem = LoginItem()
    @Environment(\.colorScheme) private var scheme

    private func symbol(_ icon: String, _ color: Color) -> some View {
        Image(systemName: icon)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 31, height: 31)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.primary.opacity(0.06)))
            .accessibilityHidden(true)
    }

    private var language: AppLanguage { prefs.language }

    private var languageMenu: some View {
        Menu {
            ForEach(AppLanguage.allCases, id: \.self) { choice in
                Button {
                    prefs.setLanguage(choice)
                } label: {
                    if choice == language {
                        Label(choice.endonym, systemImage: "checkmark")
                    } else {
                        Text(choice.endonym)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "globe")
                Text(language.endonym)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10).frame(height: 27)
            .background(.black.opacity(0.18), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 0.7))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("语言 / Language")
        .accessibilityValue(language.endonym)
        .help("语言 / Language")
    }

    private var hero: some View {
        ZStack(alignment: .top) {
            MiniDeck(style: prefs.style, language: language, open: prefs.demo)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .help(language[.demoHint])
            HStack {
                languageMenu.padding(.leading, 81)
                Spacer()
                Button(action: prefs.checkForUpdates) {
                    Label(language[prefs.updateActivity == .checking ? .checking : prefs.updateActivity.title], systemImage: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12).frame(height: 27)
                        .background(.black.opacity(0.18), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 0.7))
                }
                .buttonStyle(.plain)
                .disabled(prefs.updateActivity != .idle)
                .help(language[.updateHint])
                .padding(.trailing, 15)
            }
            .overlay {
                HStack(spacing: 5) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 25, height: 25)
                    Text(TabDeckApp.name).font(.system(size: 15, weight: .semibold, design: .rounded))
                    Text("v" + UpdateChecker.current)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.82))
                }.shadow(color: .black.opacity(0.18), radius: 3, y: 1)
            }
            .foregroundStyle(.white)
            .padding(.top, 11)
        }
        .frame(height: min(283, max(115, (NSScreen.main?.visibleFrame.height ?? 800) - 514)))
        .environment(\.colorScheme, .dark)
    }

    private var commandTabRow: some View {
        HStack(spacing: 13) {
            symbol("arrow.left.arrow.right", .cyan)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(language[.replaceSwitcher]).fontWeight(.medium)
                    Text("⌘ Tab")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                }
                Group {
                    switch prefs.commandTabState {
                    case .off:
                        Text(language[.commandOff])
                    case .active:
                        Text(language[.commandActive])
                    case .needsAccess, .unavailable:
                        HStack(spacing: 9) {
                            Text(prefs.commandTabState == .needsAccess ? language[.accessRequired] : language[.commandUnavailable])
                            Button(language[.privacySettings], action: prefs.openAccessibility)
                            Button(language[.recheck], action: prefs.retryCommandTab)
                            Button(language[.alreadyEnabled], action: prefs.showAccessibilityHelp)
                                .accessibilityLabel(language[.accessHint])
                        }.buttonStyle(.link)
                    }
                }.font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle(language[.replaceSwitcher], isOn: Binding(
                get: { prefs.commandTabState.requested }, set: prefs.changeCommandTab))
                .toggleStyle(.switch).labelsHidden()
                .help(language[.commandHint])
        }.frame(height: 65)
    }

    private var loginRow: some View {
        HStack(spacing: 13) {
            symbol("power", .green)
            VStack(alignment: .leading, spacing: 4) {
                Text(language[.openAtLogin]).fontWeight(.medium)
                HStack(spacing: 9) {
                    Text(language[loginItem.hint])
                    if loginItem.status == .requiresApproval || loginItem.changeFailed {
                        Button(language[.loginSettings], action: loginItem.showSettings).buttonStyle(.link)
                    }
                }.font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle(language[.openAtLogin], isOn: Binding(
                get: { loginItem.enabled },
                set: {
                    prefs.cancelRecording()
                    loginItem.setEnabled($0)
                }))
                .toggleStyle(.switch).labelsHidden()
                .help(language[.loginHint])
        }
        .frame(height: 63)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            hero
            VStack(spacing: 0) {
                HStack(spacing: 13) {
                    symbol("square.stack.3d.up", .purple)
                    Text(language[.layout]).fontWeight(.medium)
                    Spacer()
                    Picker(language[.layout], selection: Binding(get: { prefs.style }, set: prefs.changeStyle)) {
                        ForEach(DeckKit.Layout.allCases, id: \.rawValue) { style in
                            Text(language.title(for: style)).tag(style)
                        }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 306)
                        .help(language[.layoutHint])
                }.frame(height: 57)
                Divider().padding(.leading, 44)
                HStack(spacing: 13) {
                    symbol("command", .blue)
                    VStack(alignment:.leading,spacing:3) {
                        Text(language[.shortcut]).fontWeight(.medium)
                        if prefs.recording {
                            Text(language[.cancelRecording]).font(.system(size:11)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if prefs.recording {
                        Text(prefs.heldModifiers.isEmpty ? language[.pressShortcut] : prefs.heldModifiers + " …")
                            .font(.system(size:13, weight:.medium))
                            .foregroundStyle(Color.accentColor)
                            .frame(width:152,height:28)
                            .background(Color.accentColor.opacity(0.08),in:RoundedRectangle(cornerRadius:7))
                            .overlay(RoundedRectangle(cornerRadius:7).stroke(Color.accentColor,lineWidth:1.4))
                            .accessibilityLabel(language[.recordShortcut])
                        Button(language[.cancel],action:prefs.cancelRecording).controlSize(.regular)
                    } else {
                        Picker(language[.shortcut], selection: Binding<Shortcut?>(
                            get: { prefs.shortcut }, set: { if let value = $0 { prefs.changeShortcut(value) } })) {
                            if prefs.shortcut == nil { Text(language[.unassigned]).tag(Shortcut?.none) }
                            ForEach(prefs.choices,id: \.self) { key in Text(key.title).tag(Optional(key)) }
                        }.labelsHidden().fixedSize()
                        Button(action:prefs.startRecording) {
                            Label(language[.record],systemImage:"keyboard")
                        }
                        .help(language[.customShortcut])
                    }
                }.frame(height: 58)
                Divider().padding(.leading, 44)
                commandTabRow
                Divider().padding(.leading, 44)
                HStack(alignment: .top, spacing: 13) {
                    symbol("rectangle.and.hand.point.up.left", .indigo)
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(language[.swipe]).fontWeight(.medium)
                            Spacer()
                            Picker(language[.swipe], selection: Binding(get: { prefs.fingers }, set: prefs.changeGesture)) {
                                Text(language[.off]).tag(0)
                                Text(language[.threeFingers]).tag(3)
                                Text(language[.fourFingers]).tag(4)
                            }.labelsHidden().pickerStyle(.segmented).frame(width: language == .english ? 218 : 174)
                        }
                        HStack(spacing: 3) {
                            Text(language[.gestureHint])
                                .foregroundStyle(.secondary).fixedSize()
                            Button(action: prefs.openTrackpad) {
                                HStack(spacing: 1) {
                                    Text(language[.trackpadSettings])
                                    Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                                }
                            }.buttonStyle(.link)
                        }.font(.system(size: 12))
                    }
                }.padding(.vertical, 14)
                Divider().padding(.leading, 44)
                HStack(spacing: 13) {
                    symbol("macwindow.on.rectangle", .teal)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(language[.previews]).fontWeight(.medium)
                        if prefs.previewStatus.needsHelp {
                            HStack(spacing: 10) {
                                Text(prefs.previewStatus == .unavailable ? language[.previewUnavailable] : language[.recordingRequired])
                                    .foregroundStyle(.secondary)
                                Button(language[.privacySettings], action: prefs.openPrivacy)
                                Button(language[.recheck], action: prefs.retryPreviews)
                                Button(language[.alreadyEnabled], action: prefs.showPrivacyHelp)
                                    .accessibilityLabel(language[.previewHint])
                            }.font(.system(size: 12)).buttonStyle(.link)
                        } else if prefs.previewStatus == .checking {
                            Text(language[.checkingPreviews]).foregroundStyle(.secondary).font(.system(size: 12))
                        } else if prefs.previewStatus == .ready {
                            HStack(spacing: 10) {
                                Text(language[.previewsReady]).foregroundStyle(.secondary)
                                Button(language[.recheck], action: prefs.retryPreviews).buttonStyle(.link)
                            }.font(.system(size: 12))
                        } else {
                            Text(language[.previewsOff])
                                .foregroundStyle(.secondary).font(.system(size: 12))
                        }
                    }
                    Spacer()
                    Toggle(language[.previews], isOn: Binding(get: { prefs.previewStatus.requested }, set: prefs.changePreviews))
                        .toggleStyle(.switch).labelsHidden()
                }.frame(height: 68)
                Divider().padding(.leading, 44)
                loginRow
            }
            .font(.system(size: 14))
            .padding(.horizontal, 16)
            .background(scheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.81),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.primary.opacity(0.09), lineWidth: 0.75))
            .padding(.horizontal, 20).padding(.top, 19)
            HStack(spacing: 8) {
                if let message = prefs.shortcutError ?? (prefs.recording ? nil : prefs.message) {
                    Text(language[message]).foregroundStyle(.orange).font(.system(size: 12)).lineLimit(2)
                } else if prefs.recording {
                    Text(language[.recordHint])
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "arrow.left.arrow.right").fontWeight(.medium)
                    Text(language[.switchHint])
                }
                Spacer()
                Button(action: prefs.show) {
                    Text(language[.showApps]).padding(.horizontal, 9)
                }.buttonStyle(.borderedProminent).controlSize(.large)
            }
            .font(.system(size: 12)).foregroundStyle(.secondary)
            .padding(.horizontal, 24).frame(height: 72)
        }
        .frame(width: 584)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.locale, Locale(identifier: language.rawValue))
        .ignoresSafeArea()
    }
}
