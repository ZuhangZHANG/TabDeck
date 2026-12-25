import AppKit
import ImageIO

/// The trial deck uses only built-in app icons, a lake illustration and fictional
/// documents. It does not launch other apps or ask for window-capture permission.
@MainActor
enum Samples {
    static var cards: [Card] { makeCards(miniature: false) }

    // The settings window is just 584 points wide. Keep the full-size artwork
    // out of memory until a user explicitly opens the sample deck.
    static func makeCards(miniature: Bool, language: AppLanguage = .chinese) -> [Card] {
        let definitions = [(language.pick("日历", "Calendar"), "com.apple.iCal"), ("Xcode", "com.apple.dt.Xcode"),
                           (language.pick("照片", "Photos"), "com.apple.Photos"), (language.pick("备忘录", "Notes"), "com.apple.Notes"),
                           (language.pick("访达", "Finder"), "com.apple.finder"), (language.pick("文本编辑", "TextEdit"), "com.apple.TextEdit"),
                           (language.pick("终端", "Terminal"), "com.apple.Terminal")]
        return [2,3,1,0,4,6,5].map { index in
            let item = definitions[index]
            let image = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.1)
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
            let fallback = ["/System/Applications/Calendar.app/Contents/Resources/AppIcon.icns",
                            "/Applications/Xcode.app/Contents/Resources/Xcode.icns",
                            "/System/Applications/Photos.app/Contents/Resources/AppIcon.icns",
                            "/System/Applications/Notes.app/Contents/Resources/AppIcon.icns",
                            "/System/Library/CoreServices/Finder.app/Contents/Resources/Finder.icns",
                            "/System/Applications/TextEdit.app/Contents/Resources/AppIcon.icns",
                            "/System/Applications/Utilities/Terminal.app/Contents/Resources/Terminal.icns"]
            let icon = Card.icon(image) ?? Card.icon(NSImage(contentsOfFile: fallback[index]))
            return Card(pid: -Int32(index+1), name: item.0, icon: icon,
                        tint: Card.color(icon), preview: window(index, miniature: miniature, language: language))
        }
    }
    private static func photo(maxSize: Int) -> CGImage? {
        let file = Bundle.main.url(forResource: "Lake", withExtension: "jpg")?.path
        let testPath = FileManager.default.currentDirectoryPath + "/Resources/Lake.jpg"
        for path in [file ?? testPath, "/System/Library/Wallpapers/.default/DefaultAerial.jpg"] {
            if let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
               let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceThumbnailMaxPixelSize: maxSize,
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceShouldCacheImmediately: true] as CFDictionary) { return image }
        }
        return nil
    }

    private static func window(_ kind: Int, miniature: Bool, language: AppLanguage) -> CGImage? {
        let w: CGFloat = 1100, h: CGFloat = 682
        let density: CGFloat = miniature ? 0.5 : (kind == 2 ? 1.5 : 1)
        guard let context = CGContext(data: nil, width: Int(w*density), height: Int(h*density),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: density, y: density)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Int,
                 _ radius: CGFloat = 0, _ alpha: CGFloat = 1) {
            let rect = CGRect(x: x, y: h-y-height, width: width, height: height)
            NSColor.rgb(color, alpha).setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        }
        func text(_ string: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 19,
                  _ color: Int = 0x24252a, _ weight: NSFont.Weight = .regular, mono: Bool = false) {
            let font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
            (string as NSString).draw(at: CGPoint(x: x, y: h-y-font.ascender+font.descender),
                withAttributes: [.font: font, .foregroundColor: NSColor.rgb(color)])
        }
        func symbol(_ name: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: Int) {
            guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: size, weight: .medium)
                    .applying(.init(paletteColors: [.rgb(color)]))) else { return }
            image.draw(at: CGPoint(x: x, y: h-y-image.size.height), from: .zero, operation: .sourceOver, fraction: 1)
        }
        box(0, 0, w, h, 0xffffff)
        switch kind {
        case 2:
            box(0, 0, w, h, 0x12171c)
            let area = CGRect(x: 0, y: 0, width: w, height: 620)
            if let photo = photo(maxSize: miniature ? 560 : 1680) {
                let scale = max(area.width / CGFloat(photo.width), area.height / CGFloat(photo.height))
                let sw = CGFloat(photo.width)*scale, sh = CGFloat(photo.height)*scale
                context.draw(photo, in: CGRect(x: area.midX-sw/2, y: area.midY-sh/2, width: sw, height: sh))
            }
            box(0, 0, w, 62, 0x151a21)
            symbol("chevron.left", 116, 20, 19, 0xefeff2)
            symbol("square.split.2x1", 168, 20, 18, 0xe5e8f0)
            text(language.pick("太浩湖", "Lake Tahoe"), language == .chinese ? 522 : 504, 9, 17, 0xffffff, .semibold)
            text(language.pick("10月18日  14:32", "Oct 18 at 2:32 PM"), language == .chinese ? 499 : 495, 33, 13, 0xc0c6d0)
            for (i, sym) in ["info.circle", "square.and.arrow.up", "heart", "slider.horizontal.3"].enumerated() {
                symbol(sym, 826 + CGFloat(i)*55, 19, 19, 0xf1f3fb)
            }
            box(1031, 15, 1, 30, 0x434951)
            text(language.pick("编辑", "Edit"), 1047, 19, 16, 0xffffff, .medium)
        case 3:
            box(0, 0, 255, h, 0xf0efeb)
            text(language.pick("文件夹", "Folders"), 22, 82, 15, 0x898888, .semibold)
            let folders = [
                language.pick("全部 iCloud", "All iCloud"), language.pick("备忘录", "Notes"), language.pick("项目", "Projects"),
                language.pick("旅行", "Travel"), language.pick("我的收藏", "Favorites"), language.pick("最近删除", "Recently Deleted")
            ]
            for (i, name) in folders.enumerated() {
                let y = 122 + CGFloat(i)*47
                if i == 3 { box(12, y-9, 231, 42, 0xf8ca48, 10) }
                symbol(i == 5 ? "trash" : "folder", 27, y+1, 18, i == 3 ? 0x564000 : 0xc59222)
                text(name, 65, y, 18, 0x383633, i == 3 ? .semibold : .regular)
                text(["24","8","6","7","3","0"][i], 206, y, 17, 0x77716a)
            }
            symbol("sidebar.left", 202, 21, 18, 0x696967)
            for (i, sym) in ["square.and.pencil", "textformat", "checklist", "tablecells", "paperclip"].enumerated() {
                symbol(sym, 285 + CGFloat(i)*66, 22, 18, 0x666663)
            }
            text(language.pick("10月17日 星期六  21:40", "Sat, Oct 17 at 9:40 PM"), 581, 79, 15, 0x98999a)
            text(language.pick("湖畔周末", "Weekend at the lake"), 314, 131, 36, 0x232428, .bold)
            text(language.pick("周六   ·   东岸步道", "Saturday   ·   East Shore Trail"), 315, 211, 22, 0x353435, .semibold)
            for (i, name) in [
                language.pick("清晨到达湖畔，沿着松林向北走", "Arrive at dawn and head north through the pines"),
                language.pick("在沙港停留，拍摄水面和远山", "Stop at Sand Harbor for photos of the lake and mountains"),
                language.pick("傍晚去观景台看日落", "Walk up to the lookout for sunset")
            ].enumerated() {
                let y = 267 + CGFloat(i)*51
                symbol(i < 2 ? "checkmark.circle.fill" : "circle", 315, y, 22, i < 2 ? 0xeab028 : 0xbdc0c1)
                text(name, 358, y, 20, 0x43454a)
            }
            text(language.pick("随身物品", "What to bring"), 315, 461, 22, 0x353435, .semibold)
            text(language.pick("相机、偏振镜、充电器、轻便外套、饮用水。", "Camera, polarizing filter, charger, light jacket and water."), 315, 512, 20, 0x43454a)
        case 1:
            box(0, 0, w, h, 0x19212d)
            box(0, 0, w, 62, 0x2c3541)
            box(0, 62, 260, h-62, 0x212b38)
            text("TabDeck", 175, 20, 19, 0xe0e6f1, .medium)
            symbol("play.fill", 125, 21, 17, 0xd2dfed)
            box(409, 12, 325, 37, 0x202834, 9)
            text("TabDeck     ›    My Mac", 470, 19, 17, 0xdae3f1)
            for (i, file) in ["TabDeck", "App", "Views", "CardLayer", "DeckView", "Settings", "Services", "Resources"].enumerated() {
                let y = 99 + CGFloat(i)*43
                if i == 4 { box(10, y-8, 240, 38, 0x306cc1, 8) }
                let isFile = (3...5).contains(i)
                let x: CGFloat = isFile ? 64 : 28
                symbol(isFile ? "swift" : "folder.fill", x, y, 16, isFile ? 0xee895f : 0x7bb7f4)
                text(file, x+36, y, 17, 0xe2eaf5)
            }
            let lines = ["import SwiftUI", "", "struct DeckView: View {", "    let cards: [Card]", "    @State var position = 0", "", "    var body: some View {", "        ZStack {", "            ForEach(cards) { card in", "                CardView(card)", "                    .shadow(radius: 24)", "            }", "        }", "        .animation(.spring, value: position)", "    }", "}"]
            for (i, line) in lines.enumerated() {
                let y = 96 + CGFloat(i)*34
                text(String(format: "%2d", i+1), 285, y, 16, 0x718095, mono: true)
                text(line, 345, y, 20, [0xefa0da,0x80d8d0,0x8ec7ff,0xb9ccec,0xfac88a][i%5], mono: true)
            }
            symbol("sidebar.right", 1041, 20, 18, 0xb4c3da)
        case 0:
            text(language.pick("2026 年 10 月", "October 2026"), 35, 89, 36, 0x272727, .bold)
            box(885, 24, 96, 33, 0xf0f0f2, 10)
            text(language.pick("今天", "Today"), 914, 29, 17)
            symbol("chevron.right", 1014, 31, 16, 0x676769)
            let weekdays = language == .chinese ? ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
                                                : ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
            for col in 0..<7 {
                let x = 27 + CGFloat(col)*150
                text(weekdays[col], x+95, 157, 16, 0x66676a)
                if col > 4 { box(x, 189, 150, 470, 0xf9f9fa) }
                for row in 0..<5 {
                    let y = 189 + CGFloat(row)*94
                    let d = row*7+col-2
                    box(x, y, 150, 1, 0xdddddf)
                    if !(1...31).contains(d) { continue }
                    if d == 18 { box(x+103, y+6, 35, 35, 0xf04445, 17.5) }
                    text(String(format: "%2d", d), x+109, y+12, 19, d == 18 ? 0xffffff : 0x303030)
                    if [6, 8, 13, 15, 17, 18, 24, 28].contains(d) {
                        let color = [0x3679eb, 0x178f79, 0xcf6233][d%3]
                        box(x+4, y+49, 140, 27, color, 6, 0.13)
                        text([language.pick("旅行", "Travel"),language.pick("研讨会", "Seminar"),language.pick("工作计划", "Planning")][d%3], x+15, y+52, 15, color, .medium)
                    }
                }
            }
        case 4:
            box(0, 0, 261, h, 0xeaeef5)
            text(language.pick("个人收藏", "Favorites"), 26, 85, 16, 0x878b92, .medium)
            for (i, title) in [
                language.pick("隔空投送", "AirDrop"), language.pick("最近使用", "Recents"), language.pick("应用程序", "Applications"),
                language.pick("桌面", "Desktop"), language.pick("文稿", "Documents"), language.pick("下载", "Downloads")
            ].enumerated() {
                let y = CGFloat(i)*48+130
                if i == 4 { box(14, y-8, 232, 40, 0xd5dbe4, 8) }
                symbol(["airplayaudio","clock","app","menubar.dock.rectangle","doc","arrow.down.circle"][i], 31, y, 17, 0x1681f7)
                text(title, 71, y, 18)
            }
            text(language.pick("文稿", "Documents"), 348, 19, 20, 0x303030, .semibold)
            for (i, name) in [
                language.pick("论文", "Papers"), language.pick("笔记", "Notes"), language.pick("项目", "Projects"),
                language.pick("归档", "Archive"), language.pick("图片", "Pictures"), language.pick("阅读", "Reading")
            ].enumerated() {
                let x = CGFloat(i%3)*243+377, y = CGFloat(i/3)*190+136
                symbol("folder.fill", x, y, 74, 0x50b2fa)
                text(name, x+33, y+113, 18)
            }
        case 6:
            box(0, 0, w, h, 0x11232b)
            box(0, 0, w, 65, 0x263843)
            text("TabDeck   —   zsh",451,22,17,0xc2d6df,.medium)
            let lines = ["~  cd TabDeck", "TabDeck  swift build -c release", "", "Building for production…",
                         "[1/3] Compiling DeckKit", "[2/3] Compiling TabDeck", "[3/3] Linking TabDeck", "",
                         "Build complete!", "", "TabDeck  ▌"]
            for (i,line) in lines.enumerated() {
                text(line,41,103+CGFloat(i)*41,22,i==8 ? 0x79dac6 : 0xd5e7f7,mono:true)
            }
        default:
            box(0, 0, w, 65, 0xf5f6f8)
            text(language.pick("旅行随记", "Travel journal"), language == .chinese ? 510 : 496, 22, 17, 0x36383b, .medium)
            text(language.pick("十月的湖岸", "The lakeshore in October"), 138, 149, 39, 0x1d212b, .bold)
            text(language.pick("松树的影子落在石头上。风吹过来，湖面有了很轻的纹路。", "Pine shadows fell across the rocks. A breeze rippled the water."), 139, 247, 22)
            text(language.pick("沿着东岸的小径慢慢走，远处的山顶还能看见一点雪。", "From the east shore trail, I could still see snow on the peaks."), 139, 299, 22)
        }
        for (i, color) in [0xff6058, 0xffbd39, 0x28c941].enumerated() {
            box(24+CGFloat(i)*23, 25, 14, 14, color, 7)
        }
        return context.makeImage()
    }
}
