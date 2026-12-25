import AppKit

// A social preview made from the same app icon and demonstration cards.
let dir = URL(fileURLWithPath:"docs/images")
let canvas = CGContext(data:nil,width:1280,height:640,bitsPerComponent:8,bytesPerRow:0,
    space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
NSGraphicsContext.current = NSGraphicsContext(cgContext:canvas, flipped:false)
canvas.interpolationQuality = .high
func color(_ n:Int, _ alpha:CGFloat = 1) -> NSColor {
    NSColor(srgbRed:CGFloat(n>>16&255)/255,green:CGFloat(n>>8&255)/255,blue:CGFloat(n&255)/255,alpha:alpha)
}
func image(_ name:String) -> CGImage {
    CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(dir.appendingPathComponent(name) as CFURL,nil)!,0,nil)!
}
func text(_ value:String, at point:CGPoint, size:CGFloat, weight:NSFont.Weight, tint:NSColor, spacing:CGFloat = 0) {
    let font = NSFont.systemFont(ofSize:size,weight:weight)
    (value as NSString).draw(at:point,withAttributes:[.font:font,.foregroundColor:tint,.kern:spacing])
}
func glow(_ hex:Int, at point:CGPoint, radius:CGFloat, alpha:CGFloat) {
    let gradient = CGGradient(colorsSpace:nil, colors:[color(hex,alpha).cgColor,color(hex,0).cgColor] as CFArray,locations:[0,1])!
    canvas.drawRadialGradient(gradient,startCenter:point,startRadius:0,endCenter:point,endRadius:radius,options:[])
}
canvas.setFillColor(color(0x0a152e).cgColor)
canvas.fill(CGRect(x:0,y:0,width:1280,height:640))
glow(0x217ea9,at:CGPoint(x:280,y:720),radius:720,alpha:0.49)
glow(0x314ce3,at:CGPoint(x:721,y:-80),radius:710,alpha:0.53)
glow(0x8586fa,at:CGPoint(x:1250,y:620),radius:650,alpha:0.58)
let box = CGRect(x:471,y:89,width:739,height:462)
let path = CGPath(roundedRect:box,cornerWidth:30,cornerHeight:30,transform:nil)
canvas.saveGState()
canvas.setShadow(offset:CGSize(width:0,height:-24),blur:50,color:color(0x030819,0.48).cgColor)
canvas.addPath(path)
canvas.fillPath()
canvas.restoreGState()
canvas.saveGState()
canvas.addPath(path)
canvas.clip()
canvas.draw(image("stack.jpg"),in:box)
canvas.restoreGState()
canvas.addPath(path)
canvas.setLineWidth(1.6)
canvas.setStrokeColor(color(0xffffff,0.42).cgColor)
canvas.strokePath()
canvas.draw(image("TabDeck.png"),in:CGRect(x:64,y:340,width:171,height:171))
text("TabDeck",at:CGPoint(x:76,y:238),size:81,weight:.bold,tint:.white,spacing:-2.6)
text("轻轻一滑，切回上个应用。",at:CGPoint(x:81,y:191),size:25,weight:.medium,tint:color(0xe8f3ff))
text("macOS 14+",at:CGPoint(x:82,y:132),size:18,weight:.semibold,tint:color(0x9cbbdf),spacing:0.3)
let result = NSBitmapImageRep(cgImage:canvas.makeImage()!)
try result.representation(using:.jpeg,properties:[.compressionFactor:0.94])!.write(to:dir.appendingPathComponent("social-preview.jpg"))
