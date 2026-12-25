import AppKit
import Carbon.HIToolbox
import DeckKit
import XCTest
@testable import TabDeck

final class LanguageTests: XCTestCase {
    func testFirstLaunchAndUnsupportedLanguages() throws {
        let suite = "TabDeckTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(AppLanguage.preferred(in: defaults, languages: ["zh-Hans-CN", "en-US"]), .chinese)
        XCTAssertEqual(AppLanguage.preferred(in: defaults, languages: ["en_GB", "zh-Hans"]), .english)
        XCTAssertEqual(AppLanguage.preferred(in: defaults, languages: ["fr", "ZH_CN"]), .chinese)
        XCTAssertEqual(AppLanguage.preferred(in: defaults, languages: ["de-DE"]), .english)
        XCTAssertNil(defaults.string(forKey: AppLanguage.key))
        defaults.set("obsolete", forKey: AppLanguage.key)
        XCTAssertEqual(AppLanguage.preferred(in: defaults, languages: ["zh"]), .chinese)
    }

    @MainActor func testImmediateSwitchAndPersistenceWithoutChangingOtherPreferences() async throws {
        let suite = "TabDeckTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("zh-Hans", forKey: AppLanguage.key)
        defaults.set(Shortcut.optionTab.stored, forKey: "shortcutBinding")
        defaults.set(4, forKey: "fingers")
        let prefs = Preferences(defaults: defaults)
        prefs.style = .flow
        prefs.shortcut = .optionTab
        prefs.previewStatus = .ready
        prefs.shortcutError = .shortcutUnavailable
        var changes: [AppLanguage] = []
        prefs.languageChanged = { changes.append($0) }
        prefs.setLanguage(.english)
        prefs.setLanguage(.english)
        XCTAssertEqual(changes, [.english])
        XCTAssertEqual(prefs.language[try XCTUnwrap(prefs.shortcutError)], "This shortcut is unavailable. Choose another one.")
        XCTAssertEqual(Preferences(defaults: defaults).language, .english)
        XCTAssertEqual(AppLanguage.preferred(in: defaults, languages: ["zh"]), .english)
        prefs.startRecording()
        prefs.setLanguage(.chinese)
        XCTAssertEqual(changes, [.english, .chinese])
        XCTAssertFalse(prefs.recording)
        XCTAssertEqual(prefs.shortcut, .optionTab)
        XCTAssertEqual(prefs.style, .flow)
        XCTAssertEqual(prefs.previewStatus, .ready)
        XCTAssertEqual(prefs.commandTabState, .off)
        XCTAssertEqual(Preferences(defaults: defaults).language, .chinese)
        XCTAssertEqual(defaults.integer(forKey: "fingers"), 4)
        XCTAssertEqual(Shortcut.preferred(defaults), .optionTab)
        XCTAssertNil(defaults.persistentDomain(forName: suite)?["AppleLanguages"])
    }

    func testLayoutsAndShortcutErrorAreBilingual() throws {
        XCTAssertEqual(DeckKit.Layout.allCases.map { AppLanguage.english.title(for: $0) },
                       ["Stack", "Cover Flow", "Grid", "Zoom"])
        XCTAssertEqual(DeckKit.Layout.allCases.map { AppLanguage.chinese.title(for: $0) },
                       ["层叠", "唱片架", "平铺", "聚焦"])
        guard case let .invalid(error) = Shortcut.capture(code: UInt16(kVK_Tab), flags: .command) else {
            return XCTFail("⌘ Tab requires opt-in")
        }
        for language in AppLanguage.allCases {
            XCTAssertTrue(language[error].contains(language[.replaceSwitcher]))
        }
    }

    @MainActor func testLocalizedPreviewCardsAndAccessibility() async {
        let view = DeckView(miniature: true, language: .chinese)
        XCTAssertEqual(view.accessibilityLabel(), "TabDeck 动画预览")
        view.localize(.english)
        XCTAssertEqual(view.accessibilityLabel(), "TabDeck layout preview")
        let deck = DeckView()
        deck.localize(.english)
        XCTAssertEqual(deck.accessibilityLabel(), "Recent apps")
        let english = Samples.makeCards(miniature: true, language: .english)
        let chinese = Samples.makeCards(miniature: true, language: .chinese)
        XCTAssertEqual(english.map(\.name), ["Photos", "Notes", "Xcode", "Calendar", "Finder", "Terminal", "TextEdit"])
        XCTAssertEqual(chinese.map(\.name), ["照片", "备忘录", "Xcode", "日历", "访达", "终端", "文本编辑"])
        XCTAssertEqual(english.map(\.pid), chinese.map(\.pid))
        XCTAssertTrue((english + chinese).allSatisfy { $0.preview != nil && $0.source == nil })
    }
}
