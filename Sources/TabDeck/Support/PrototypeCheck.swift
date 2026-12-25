import AppKit

/// Opt-in development check. Only renders the built-in sample deck, never other windows.
@MainActor
enum PrototypeCheck {
    static func start(_ app: AppDelegate) {
        Task { @MainActor in
            let destination = URL(fileURLWithPath: CommandLine.arguments.last!, isDirectory: true)
            func wait(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms*1_000_000) }
            @MainActor func save(_ view: NSView?, _ name: String) {
                guard let view, view.bounds.width > 0 else { return }
                view.layoutSubtreeIfNeeded()
                let factor = min(2, 1700/view.bounds.width)
                guard let context = CGContext(data: nil, width: Int(view.bounds.width * factor), height: Int(view.bounds.height * factor),
                    bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                context.scaleBy(x: factor, y: factor)
                view.layer?.render(in: context)
                if let cg = context.makeImage() {
                    try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: destination.appendingPathComponent(name+".png"))
                }
            }
            await wait(420)
            save(app.settings?.contentView, "settings")
            let deck = app.panel.deck
            var samples = [Double]()
            deck.onFrame = { t in if t > 0 { samples.append(t) } }
            app.show(demo: true, at: 2)
            await wait(580)
            save(deck, "cards")
            deck.setPosition(2.5, instant: true)
            save(deck, "handoff")
            deck.setPosition(3)
            await wait(540)
            deck.step(-1)
            await wait(520)
            let active = app.panel.isKeyWindow
            let rate = app.panel.screen?.maximumFramesPerSecond ?? 0
            let settled = deck.isReady
            let selected = deck.selected
            deck.dismiss()
            await wait(420)
            let closed = !app.panel.isVisible
            let ordered = samples.sorted()
            let p95 = ordered.isEmpty ? 0 : ordered[Int(Double(ordered.count-1)*0.95)] * 1000
            let info = "key=\(active) settled=\(settled) selected=\(selected) closed=\(closed) frames=\(samples.count) hz=\(rate) p95ms=\(p95) touchDriver=\(Trackpad.shared.available)\n"
            try? info.write(to: destination.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }
}
