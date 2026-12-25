import AppKit

// Finder draws the app, the Applications link and their file names on top.
// Keep these coordinates in sync with the Finder icon positions in finder.py.
func tint(_ n: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(n >> 16 & 255) / 255, green: CGFloat(n >> 8 & 255) / 255,
            blue: CGFloat(n & 255) / 255, alpha: a)
}
func label(_ string: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, color: Int, kern: CGFloat = 0) {
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    let attr: [NSAttributedString.Key: Any] = [.font:font, .foregroundColor:tint(color), .kern:kern]
    let text = string as NSString
    text.draw(at: CGPoint(x: (660 - text.size(withAttributes:attr).width)/2, y:y), withAttributes:attr)
}
let path = URL(fileURLWithPath:CommandLine.arguments[1])
for scale in [1,2] {
    let canvas = CGContext(data:nil, width:660*scale, height:480*scale, bitsPerComponent:8,
                           bytesPerRow:0, space:CGColorSpace(name:CGColorSpace.sRGB)!,
                           bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    canvas.scaleBy(x:CGFloat(scale), y:CGFloat(scale))
    NSGraphicsContext.current = NSGraphicsContext(cgContext:canvas, flipped:false)
    canvas.setFillColor(tint(0xf4f7ff).cgColor)
    canvas.fill(CGRect(x:0,y:0,width:660,height:480))
    // Extra bleed below the icons covers Finder windows without toolbars.
    canvas.translateBy(x:0,y:80)
    func halo(_ hex: Int, _ x: CGFloat, _ y: CGFloat, radius: CGFloat) {
        let colors = [tint(hex).cgColor, tint(hex,0).cgColor] as CFArray
        let gradient = CGGradient(colorsSpace:nil,colors:colors,locations:[0,1])!
        let center = CGPoint(x:x,y:y)
        canvas.drawRadialGradient(gradient,startCenter:center,startRadius:0,endCenter:center,endRadius:radius,options:[])
    }
    halo(0xd5e7ff, 30, 358, radius:360)
    halo(0xe0dbff, 620, -30, radius:390)
    halo(0xc5edff, 12, -60, radius:285)
    halo(0xffffff, 340, 372, radius:255)
    label("安装 TabDeck", y:317, size:31, weight:.bold, color:0x19274b, kern:-0.7)
    label("将 TabDeck 拖到右侧的「应用程序」文件夹", y:281, size:15, weight:.regular, color:0x455575)
    canvas.setLineWidth(4)
    canvas.setLineCap(.round)
    canvas.setLineJoin(.round)
    canvas.setStrokeColor(tint(0x4975db).cgColor)
    canvas.move(to:CGPoint(x:298,y:191))
    canvas.addLine(to:CGPoint(x:362,y:191))
    canvas.move(to:CGPoint(x:348,y:205))
    canvas.addLine(to:CGPoint(x:362,y:191))
    canvas.addLine(to:CGPoint(x:348,y:177))
    canvas.strokePath()
    label("Drag TabDeck to Applications", y:39, size:13, weight:.medium, color:0x596b90)
    let rep = NSBitmapImageRep(cgImage:canvas.makeImage()!)
    rep.size = NSSize(width:660,height:480)
    let file = path.appendingPathComponent("installer-\(scale).tiff")
    try rep.representation(using:.tiff,properties:[.compressionMethod:NSBitmapImageRep.TIFFCompression.lzw.rawValue])!.write(to:file)
}
