<p align="center"><img src="docs/images/TabDeck.png" width="108" alt="TabDeck icon"></p>
<h1 align="center">TabDeck</h1>
<p align="center"><strong>An iOS-like app switcher for macOS.</strong></p>
<p align="center"><a href="https://github.com/ZuhangZHANG/TabDeck/releases">Get TabDeck</a> · <a href="#install">Install</a> · <a href="README.md">简体中文</a></p>
<p align="center">macOS 14 or later · Apple silicon · Menu bar app · English / Simplified Chinese</p>

![An animated tour of the four layouts using fictional windows](docs/images/en/TabDeck-en.webp)

You leave a draft to check a figure in your browser. Tap **⌥ Tab** to get straight back to your draft. Looking for a spreadsheet from a few minutes ago? Hold **⌥** and tap **Tab** to flip through recent apps. Once you see the chart, point to its card and **release ⌥** to switch without clicking.

TabDeck shows one card per app with an open window. Close the last window and the card disappears the next time you open TabDeck. The order stays fixed while you browse. A keyboard switch starts on the previous app. A trackpad swipe starts on the current one.

| **1 · Stack** | **2 · Cover Flow** |
| --- | --- |
| [![Stack](docs/images/en/stack.jpg)](docs/images/en/stack.jpg) | [![Cover Flow](docs/images/en/flow.jpg)](docs/images/en/flow.jpg) |
| Slide the newest app to the right to uncover the next one. The stacking order stays fixed, even when you reverse direction. | Flip through a row of covers with your selection facing you. |
| **3 · Grid** | **4 · Zoom** |
| [![Grid](docs/images/en/grid.jpg)](docs/images/en/grid.jpg) | [![Zoom](docs/images/en/zoom.jpg)](docs/images/en/zoom.jpg) |
| Scan up to twelve apps per page. | Inspect a larger preview and jump between thumbnails. |

Press **1–4** to change layouts while keeping the card under the pointer selected. In Grid, **↑ / ↓** move to the closest card in the next row and stop at the top or bottom. The images above use sample windows.

### Pick a window within an app

Click the **2 windows ›** badge, right-click the card, or press the **backtick** key on the selected card to see the app’s windows in a grid. Clicking elsewhere on the app card still switches directly to the app.

Use **Tab** or the arrow keys to select a window, then release **⌥** or press **Return**. You can also click a window directly. **Esc** takes you back to the same app and layout. Changing layouts in the window picker leaves your preferred app layout intact.

To bring a specific window to the front, allow TabDeck in **System Settings → Privacy & Security → Accessibility**. You can leave **Replace the System App Switcher** off. Browsing windows and switching apps work without this permission. Windows with unavailable titles are numbered. Some apps or macOS versions may not support individual window selection.

## Install

1. Download the `-arm64.dmg` file from [Releases](https://github.com/ZuhangZHANG/TabDeck/releases) on a Mac with Apple silicon.
2. Quit any older copy. Open the DMG, drag **TabDeck** to **Applications**, then eject the image.
3. Launch TabDeck from Applications. To reopen the window, click the menu bar icon and choose **Settings…**.

The app is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. Verify the source and integrity of the download and review [Apple's guidance](https://support.apple.com/en-us/102445) or build from source.

## Open at Login

Turn on **Open at Login** in TabDeck Settings. Next time you log in, TabDeck starts in the menu bar without opening a window. Launch it manually to see Settings.

This option is off by default. You can also manage it in System Settings → General → Login Items. If macOS asks for approval, click **Login Items** and allow TabDeck. The switch reflects your choice when you return.

## Switch languages

Click the globe at the top left of Settings and choose **English** or **简体中文**. TabDeck starts with the first supported language in your Mac’s preferred list. Your choice takes effect immediately and persists across launches. Other apps keep their own names and window contents.

## Use ⌘ Tab

Enable **Replace the System App Switcher** in TabDeck, allow TabDeck under **System Settings → Privacy & Security → Accessibility**, then return to the app. Click **Check Again** if needed. This option is off by default and independent of Screen Recording.

Hold ⌘ and tap Tab to advance, add ⇧ to go back, and release ⌘ to switch. Esc cancels. Your custom shortcut stays available. Turn the option off or quit TabDeck to return ⌘ Tab to macOS.

TabDeck filters keyboard events for these shortcuts and Esc during a switch. It passes other keys through without storing typed text or changing macOS shortcuts. Avoid running two ⌘ Tab replacements at once.

## Check for updates

Click **Check for Updates…** in the menu bar or Settings. When an update is available, click **Download**. TabDeck downloads the DMG for your Mac, checks its size and SHA-256 digest, then selects it in Downloads in Finder. You can cancel the download. Existing files are left intact. Quit TabDeck, open the DMG and replace the app in Applications.

In-app downloads are available starting with 0.3.6. If you use 0.3.4 or 0.3.5, [download 0.3.7 for Apple silicon](https://github.com/ZuhangZHANG/TabDeck/releases/download/v0.3.7/TabDeck-v0.3.7-arm64.dmg).

TabDeck only contacts GitHub when you check for an update or request a download. Public prereleases are labeled. Installation is manual. Window contents, app lists and shortcuts stay on your Mac.

## See your windows

Enable **Window Previews** in settings and grant Screen Recording access when prompted. The switch remembers your preference. The label shows the access status. If macOS asks you to restart TabDeck, quit from the menu bar and reopen it from Applications.

**Already allowed, but still seeing icons?** Click **Check Again**. If an update left a stale entry, quit TabDeck and eject the installer. In System Settings → Privacy & Security → Screen & System Audio Recording, remove only TabDeck from the upper list with the minus button. Click plus to add the copy in Applications and allow access. Reopen TabDeck and check again.

TabDeck prefers the frontmost regular window of each app. The selected preview refreshes while the deck is open. If access is unavailable or the window is protected or on another Space, you may see an icon or an earlier snapshot.

If all windows are minimized, TabDeck uses existing Accessibility access to check their state and tries to restore one when you select the app. If it cannot confirm that a window is still open, it omits the card. This check never prompts for permission.

Quick taps skip preview loading. Snapshots stay in memory and expire after about 12 seconds of inactivity. They also clear when you turn off previews, put the Mac to sleep, switch users or quit. TabDeck does not write screenshots to disk, record audio or upload window contents.

## Make it yours

- **Keyboard** · Hold the modifier and tap the shortcut key to advance. Release to switch. Add ⇧ to reverse when the binding does not already include it. Esc cancels. Use the arrow keys, Return or Space when browsing.
- **Custom shortcut** · Click **Record…** beside **Global Shortcut**. Choose a combination with ⌘, ⌥ or ⌃, optionally ⇧, or use F1–F20. Release the last bound ⌘, ⌥ or ⌃ to commit. A standalone function key commits on key-up. If registration fails, the previous shortcut stays active.
- **Keyboard and mouse** · Hold the modifier, hover over a card or a Zoom thumbnail, then release to switch. Press Tab again to continue from the highlighted card. Move into empty space to return to the keyboard selection.
- **Mouse** · Use the wheel, scroll horizontally or drag. Hover to lift a card and click to open it.
- **Trackpad** · Choose three or four fingers under **Swipe Up on Trackpad**. Swipe up and pause to browse, or continue sideways and lift to switch. Swipe down to dismiss. Adjust Mission Control under System Settings → Trackpad → More Gestures if it conflicts. The optional gesture uses the private MultitouchSupport interface and may vary by hardware and macOS version.

## Build

With Xcode 16 or later, run `./script/build_and_run.sh` from the project root. This builds and runs `dist/TabDeck Dev.app`, which has separate settings and permissions. Quit the installed copy before testing global shortcuts. Run `./script/swiftpm test -c release` for tests or `./script/package.sh` to build and verify the DMG and source archive. There are no third-party Swift dependencies. See the [release notes](docs/RELEASE.md) for packaging details in Chinese.

## License

Source is available under [MIT + No Claude 1.0 (MITNC-1.0)](LICENSE). The license excludes Anthropic and the parties defined in Section 2. Read the full terms before use or redistribution. Third-party names, icons and trademarks belong to their respective owners.
