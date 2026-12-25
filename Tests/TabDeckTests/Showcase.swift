import AppKit
import DeckKit
@testable import TabDeck

@MainActor
enum Showcase {
    static func render(_ view: DeckView, width: Int, from previous: CGImage? = nil, mix: Double = 0) -> CGImage {
        let height = Int(CGFloat(width) * view.bounds.height / view.bounds.width)
        let context = CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.scaleBy(x: Double(width)/view.bounds.width, y: Double(height)/view.bounds.height)
        context.setFillColor(NSColor.rgb(0x152543).cgColor)
        context.fill(view.bounds)
        if view.style == .flow, let base = view.layer {
            Projection.render(base, in: context, scale: CGFloat(width)/view.bounds.width)
        } else {
            view.layer?.render(in: context)
        }
        if let previous, mix > 0 {
            context.setAlpha(mix)
            context.draw(previous, in: view.bounds)
        }
        return context.makeImage()!
    }
    static func artwork(_ view: DeckView, directory: URL) throws {
        for (mode,position,name) in [(DeckKit.Layout.stack,0.0,"stack"), (.flow,2.0,"flow"),
                                     (.grid,1.0,"grid"), (.zoom,0.0,"zoom"), (.stack,3.0,"center"), (.stack,0.5,"transition"), (.flow,0.0,"flow-first")] {
            view.changeMode(mode, animate:false)
            view.sampleFrame(position:position)
            let image = render(view,width:2880)
            try NSBitmapImageRep(cgImage:image).representation(using:.jpeg,properties:[.compressionFactor:0.95])!
                .write(to:directory.appendingPathComponent(name+".jpg"))
        }
    }

    static func sequence(_ view: DeckView, directory: URL) throws {
        view.changeMode(.stack, animate:false)
        var spring = Spring(0, frequency: 23)
        let rate = 30
        var previous: CGImage?
        var last: CGImage?
        var changed = -60
        for frame in 0..<(rate*8) {
            let next: [Int: DeckKit.Layout] = [62:.flow, 132:.grid, 185:.zoom, 234:.stack]
            if let mode = next[frame] {
                previous = last
                changed = frame
                view.changeMode(mode,animate:false)
            }
            switch frame {
            case 18: spring.target = 1
            case 39: spring.target = 2
            case 82: spring.target = 3
            case 106: spring.target = 2
            case 148: spring.target = 3
            case 163: spring.snap(1)
            case 202: spring.target = 0
            default: break
            }
            spring.advance(1 / Double(rate))
            try autoreleasepool {
                view.sampleFrame(position: spring.value)
                let fraction = min(1, Double(frame-changed+1)/6)
                let image = render(view, width: 960, from: previous, mix: (1+cos(.pi*fraction))*0.5)
                last = image
                let data = NSBitmapImageRep(cgImage:image).representation(using:.jpeg,properties:[.compressionFactor:0.93])!
                try data.write(to: directory.appendingPathComponent(String(format:"%04d.jpg",frame)))
            }
        }
    }
}
