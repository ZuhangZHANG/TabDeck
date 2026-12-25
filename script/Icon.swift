import AppKit

// Wrap the full-bleed master in the Finder icon safety margin at every scale.
let source = CGImageSourceCreateWithURL(URL(fileURLWithPath:"Artwork/TabDeck-master.png") as CFURL, nil)!
let artwork = CGImageSourceCreateImageAtIndex(source,0,nil)!
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = points * scale
        let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: Double(n)/1024, y: Double(n)/1024)
        let frame = CGRect(x: 100, y: 100, width: 824, height: 824)
        let path = CGPath(roundedRect: frame, cornerWidth: 193, cornerHeight: 193, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 23, color: CGColor(gray:0,alpha:0.24))
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(artwork, in: frame)
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(gray:1,alpha:0.31))
        ctx.setLineWidth(7)
        ctx.strokePath()
        let suffix = scale == 2 ? "@2x" : ""
        let name = "icon_\(points)x\(points)\(suffix).png"
        let data = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
        try data.write(to: dir.appendingPathComponent(name))
    }
}

func chunk(_ tag: String, _ payload: Data) -> Data {
    let size = withUnsafeBytes(of: UInt32(8 + payload.count).bigEndian) { Data($0) }
    return Data(tag.utf8) + size + payload
}
var contents = Data()
for (tag, filename) in [("icp4","16x16"),("ic11","16x16@2x"),("icp5","32x32"),("ic12","32x32@2x"),
                        ("ic07","128x128"),("ic13","128x128@2x"),("ic08","256x256"),
                        ("ic14","256x256@2x"),("ic09","512x512"),("ic10","512x512@2x")] {
    let source = try Data(contentsOf: dir.appendingPathComponent("icon_" + filename + ".png"))
    contents.append(chunk(tag, source))
}
try chunk("icns", contents).write(to: dir.deletingLastPathComponent().appendingPathComponent("TabDeck.icns"))
