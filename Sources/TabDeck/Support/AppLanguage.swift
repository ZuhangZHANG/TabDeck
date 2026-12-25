import Foundation
import DeckKit

/// The app's own preference never writes AppleLanguages or changes other apps.
enum AppLanguage: String, CaseIterable {
    case chinese = "zh-Hans"
    case english = "en"

    static let key = "interfaceLanguage"

    static func preferred(in defaults: UserDefaults, languages: [String] = Locale.preferredLanguages) -> Self {
        if let raw = defaults.string(forKey: key), let saved = Self(rawValue: raw) { return saved }
        for language in languages {
            switch language.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first {
            case "zh": return .chinese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }

    var endonym: String { pick("简体中文", "English") }

    func pick(_ chinese: String, _ english: String) -> String {
        self == .chinese ? chinese : english
    }

    subscript(_ phrase: Phrase) -> String { pick(phrase.chinese, phrase.english) }

    func title(for layout: DeckKit.Layout) -> String {
        switch layout {
        case .stack: return pick(layout.name, "Stack")
        case .flow: return pick(layout.name, "Cover Flow")
        case .grid: return pick(layout.name, "Grid")
        case .zoom: return pick(layout.name, "Zoom")
        }
    }
}

/// Keep both translations together, including for an error that is still
/// visible when the language changes. Resolve them only when drawing the UI.
struct Phrase: Equatable {
    let chinese: String
    let english: String

    init(_ chinese: String, _ english: String) {
        self.chinese = chinese
        self.english = english
    }

    // MARK: - Settings and menu bar
    static let showApps = Phrase("显示应用卡片", "Show App Cards")
    static let settings = Phrase("设置…", "Settings…")
    static let checkUpdates = Phrase("检查更新…", "Check for Updates…")
    static let checking = Phrase("检查中…", "Checking…")
    static let checkingUpdates = Phrase("正在检查更新…", "Checking for Updates…")
    static let updateHint = Phrase("手动查询 GitHub 发布的版本，含预发布版", "Check GitHub for releases, including prereleases")
    static let openAtLogin = Phrase("登录时启动", "Open at Login")
    static let loginHint = Phrase("登录 Mac 后在菜单栏运行，不弹出设置窗口。", "Start in the menu bar without opening Settings.")
    static let loginApproval = Phrase("请在系统设置中允许 TabDeck 在登录时打开。", "Allow TabDeck to open at login in System Settings.")
    static let loginFailed = Phrase("更改未生效，请检查系统登录项。", "Couldn’t change this setting. Check Login Items.")
    static let loginUnavailable = Phrase("请从「应用程序」打开 TabDeck 后重试。", "Open TabDeck from Applications and try again.")
    static let loginSettings = Phrase("打开登录项", "Login Items")
    static let demoHint = Phrase("左右轻扫浏览示例，点按卡片进入全屏演示", "Swipe to browse the sample cards. Click a card for a full-screen demo.")
    static let layout = Phrase("切换视图", "Layout")
    static let layoutHint = Phrase("在应用卡片中按 1、2、3、4 也可以切换视图", "Press 1, 2, 3 or 4 to change layouts while browsing.")
    static let shortcut = Phrase("全局快捷键", "Global Shortcut")
    static let cancelRecording = Phrase("按 Esc 取消录制", "Press Esc to cancel")
    static let pressShortcut = Phrase("请按下快捷键", "Press a shortcut")
    static let recordShortcut = Phrase("录制快捷键", "Record shortcut")
    static let cancel = Phrase("取消", "Cancel")
    static let unassigned = Phrase("未注册", "Unassigned")
    static let record = Phrase("录制…", "Record…")
    static let customShortcut = Phrase("自定义全局快捷键", "Record a custom global shortcut")
    static let recordHint = Phrase("按下组合键自动保存，可搭配 ⌘、⌥ 或 ⌃。", "Use ⌘, ⌥ or ⌃. Your shortcut saves automatically.")
    static let switchHint = Phrase("按住修饰键，移到卡片上松开即可切换，Esc 取消", "Use keys or hover, then release to switch. Esc cancels.")

    // MARK: - System app switcher
    static let replaceSwitcher = Phrase("替代系统应用切换器", "Replace the System App Switcher")
    static let commandOff = Phrase("用 ⌘ Tab 打开 TabDeck，需允许「辅助功能」。", "Use ⌘ Tab with TabDeck. Requires Accessibility access.")
    static let commandActive = Phrase("已接管 ⌘ Tab。加按 ⇧ 反向切换，退出后恢复系统快捷键。", "⌘ Tab is active. Add ⇧ to go back. Quit to restore the system shortcut.")
    static let accessRequired = Phrase("等待辅助功能授权", "Needs Accessibility")
    static let commandUnavailable = Phrase("暂未接管 ⌘ Tab", "⌘ Tab is inactive")
    static let privacySettings = Phrase("打开隐私设置", "Privacy Settings")
    static let recheck = Phrase("重新检测", "Check Again")
    static let alreadyEnabled = Phrase("已开启？", "Help")
    static let accessHint = Phrase("已允许辅助功能但仍未接管，查看修复步骤", "Get help if ⌘ Tab still opens the system switcher")
    static let commandHint = Phrase("保留原有快捷键。关闭此项或退出 TabDeck 后，⌘ Tab 恢复系统行为。", "Keep your existing shortcut. Turn this off or quit TabDeck to restore the system switcher.")

    // MARK: - Trackpad and window previews
    static let swipe = Phrase("触控板上滑", "Swipe Up on Trackpad")
    static let off = Phrase("关闭", "Off")
    static let threeFingers = Phrase("三指", "3 Fingers")
    static let fourFingers = Phrase("四指", "4 Fingers")
    static let gestureHint = Phrase("若上滑会打开调度中心，请在「更多手势」中关闭该手势。", "If Mission Control opens, turn off its swipe in More Gestures.")
    static let trackpadSettings = Phrase("触控板设置", "Trackpad Settings")
    static let previews = Phrase("窗口预览", "Window Previews")
    static let previewUnavailable = Phrase("暂时无法读取窗口", "Previews unavailable")
    static let recordingRequired = Phrase("等待录屏授权", "Needs Screen Recording")
    static let previewHint = Phrase("录屏已开启但预览不可用，查看修复步骤", "Get help if previews are missing with Screen Recording enabled")
    static let checkingPreviews = Phrase("正在检查窗口访问权限…", "Checking window access…")
    static let previewsReady = Phrase("录屏已授权。窗口快照仅缓存在本机。", "Screen Recording allowed. Previews stay on this Mac.")
    static let previewsOff = Phrase("开启后可直接看到窗口内容，需要系统录屏权限。", "Show window contents on cards. Requires Screen Recording.")
    static let close = Phrase("关闭", "Close")
    static let revealApp = Phrase("在访达中显示", "Show in Finder")

    // MARK: - Switcher and accessibility
    static let previewSettings = Phrase("窗口预览设置   ⌘ ,", "Preview Settings   ⌘ ,")
    static let demoLabel = Phrase("演示模式    ·    按 1 至 4 切换视图    ·    Esc 返回", "Demo    ·    Press 1–4 to switch layouts    ·    Esc to return")
    static let windowAccess = Phrase("切换到指定窗口需要辅助功能权限…", "Choose a specific window with Accessibility access…")
    static let windowHelp = Phrase("允许 \(TabDeckApp.name) 切换到指定窗口？", "Allow \(TabDeckApp.name) to switch to a specific window?")
    static let windowHelpDetail = Phrase("""
        在「隐私与安全性 → 辅助功能」中允许 \(TabDeckApp.name)，即可将选中的窗口置于前台。如果列表中没有它，可从访达拖入当前应用。普通应用切换无需此权限。
        """, """
        Allow \(TabDeckApp.name) in Privacy & Security → Accessibility to bring a specific window to the front. If it isn’t listed, drag this copy from Finder into the list. Switching apps works without this permission.
        """)
    static let windowUnavailable = Phrase("暂时无法切换到该窗口", "Couldn’t switch to this window")
    static let windowGone = Phrase("窗口可能已关闭，或该应用不支持单独切换窗口。请重新展开应用卡片。", "The window may have closed or this app may not support individual window selection. Reopen the app cards and try again.")
    static let sampleDeck = Phrase("TabDeck 动画预览", "TabDeck layout preview")
    static let recentApps = Phrase("最近使用的应用", "Recent apps")
    static let unknownApp = Phrase("应用", "App")

    // MARK: - Errors
    static let modifierRequired = Phrase("请搭配 ⌘、⌥ 或 ⌃，也可单用功能键。", "Add ⌘, ⌥ or ⌃, or use a function key on its own.")
    static let useSwitcher = Phrase("要使用 ⌘ Tab，请打开「替代系统应用切换器」。", "To use ⌘ Tab, turn on “Replace the System App Switcher”.")
    static let reserved = Phrase("这个组合用于系统或应用操作，请换一个。", "This shortcut is reserved. Try another combination.")
    static let unsupported = Phrase("暂不支持该按键，请换一个。", "This key isn’t supported. Try a different key.")
    static let noApps = Phrase("请先打开一个可切换的窗口。", "Open a window to switch to first.")
    static let noPresets = Phrase("预设快捷键均不可用，请点「录制」自定义。", "No preset is available. Click Record to set a shortcut.")
    static let shortcutUnavailable = Phrase("快捷键已被占用或无法注册，请换一个。", "This shortcut is unavailable. Choose another one.")
    static let noTrackpad = Phrase("未找到兼容的触控板，可使用快捷键。", "No compatible trackpad found. Use the keyboard shortcut.")

    // MARK: - Updates
    static let prerelease = Phrase("这是预发布版，可能存在兼容性问题。", "This prerelease may have compatibility issues.")
    static let download = Phrase("下载并校验安装包后，将在访达中显示。退出 TabDeck 后可手动替换旧版。", "The verified DMG will appear in Finder. Quit TabDeck before replacing the app.")
    static let directDownload = Phrase("直接下载", "Download")
    static let downloading = Phrase("正在下载…", "Downloading…")
    static let missingDMG = Phrase("还没有可供这台 Mac 校验的安装包，请稍后再试。", "No matching DMG with a checksum is available for this Mac yet. Try again later.")
    static let downloadFailed = Phrase("下载未完成", "Download failed")
    static let integrityError = Phrase("安装包未通过完整性校验，已丢弃。请稍后重试。", "The DMG failed verification and was discarded. Try again later.")
    static let writeError = Phrase("无法保存到「下载」文件夹，请检查可用空间和文件夹权限。", "Couldn’t save to Downloads. Check your free space and folder permissions.")
    static let current = Phrase("TabDeck 已是最新版本", "TabDeck is up to date")
    static let alreadyLatest = Phrase("GitHub 上暂时没有更高的公开版本。", "There’s no newer public version on GitHub.")
    static let noReleases = Phrase("还没有公开发行版", "No public releases yet")
    static let checkLater = Phrase("发布后即可在这里检查更新。", "Check here again after the first release.")
    static let notPublished = Phrase("暂时找不到公开仓库", "Repository not found")
    static let repositoryPrivate = Phrase("GitHub 仓库可能还未公开，请稍后再试。", "The GitHub repository may still be private. Try again later.")
    static let rateLimited = Phrase("检查更新过于频繁", "Too many update requests")
    static let retryLater = Phrase("请稍后再试。", "Try again later.")
    static let offline = Phrase("无法连接到 GitHub", "Can’t connect to GitHub")
    static let retryNetwork = Phrase("请检查网络连接后重试。", "Check your internet connection and try again.")
    static let updateFailed = Phrase("暂时无法检查更新", "Can’t check for updates")
    static let ok = Phrase("好", "OK")
    static let later = Phrase("稍后", "Later")

    static func temporaryShortcut(_ title: String) -> Phrase {
        Phrase("原快捷键不可用，暂时换用 " + title, "Shortcut unavailable. Using " + title + " for now.")
    }

    // MARK: - Permission help
    static let accessTitle = Phrase("⌘ Tab 仍然打开系统切换器？", "Does ⌘ Tab still open the system switcher?")
    static let accessDetail = Phrase("""
        请在「隐私与安全性 → 辅助功能」中允许当前这份 TabDeck，回到这里点「重新检测」。如果有其他切换器也在使用 ⌘ Tab，请先停用它的同名快捷键。

        如果更新后仍无法使用，请退出 TabDeck，在「辅助功能」中只移除 TabDeck 的旧记录，再添加「应用程序」里的新版本并重新打开。此权限与录屏分开管理。
        """, """
        Allow this copy of TabDeck in Privacy & Security → Accessibility, then click Check Again. If another app uses ⌘ Tab, turn off that shortcut in the other app.

        If the problem started after an update, quit TabDeck and remove only its old entry from Accessibility. Add TabDeck from Applications and reopen it. Screen Recording is a separate permission.
        """)
    static let privacyTitle = Phrase("录屏已开启，仍看不到窗口？", "Still missing window previews?")
    static let privacyDetail = Phrase("""
        先点「重新检测」。如果 macOS 提示重新打开，请完全退出 TabDeck 后再启动。

        若更新后仍未生效，请退出 TabDeck，在「隐私与安全性 → 录屏与系统录音」上方的列表中选中 TabDeck，点「−」移除旧记录，再点「+」选择「应用程序」里的 TabDeck 并允许录屏。重新打开后再检测。
        """, """
        Click Check Again. If macOS asks you to reopen TabDeck, quit the app and start it again.

        If previews stopped working after an update, quit TabDeck. In Privacy & Security → Screen & System Audio Recording, select TabDeck in the upper list and click “−” to remove its old entry. Click “+”, choose TabDeck from Applications and allow Screen Recording. Reopen TabDeck and click Check Again.
        """)
}
