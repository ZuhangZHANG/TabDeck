import AppKit

/// The server projects a cover using m14. CALayer.render(in:) only honors
/// affine matrices, so the gallery maps each destination pixel back to its
/// source for Y rotations. The application never runs this CPU fallback.
@MainActor
enum Projection {
    private static func bitmap(_ width: Int, _ height: Int) -> CGContext? {
        CGContext(data:nil, width:width, height:height, bitsPerComponent:8, bytesPerRow:width*4,
                  space:CGColorSpaceCreateDeviceRGB(), bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    static func project(_ layer: CALayer, scale: CGFloat) -> CALayer? {
        let t = layer.transform
        guard !layer.isHidden, layer.opacity > 0, t.m14 != 0 else { return nil }
        let w = layer.bounds.width, h = layer.bounds.height
        let density = max(0.55,scale*abs(t.m22)*1.2)
        let cols = Int(ceil(w*density)), rows = Int(ceil(h*density))
        guard let input = bitmap(cols,rows), let data = input.data else { return nil }
        input.scaleBy(x:CGFloat(cols)/w, y:CGFloat(rows)/h)
        layer.render(in:input)
        let source = data.assumingMemoryBound(to: UInt8.self)
        func point(_ a: CGFloat, _ b: CGFloat) -> CGPoint {
            let x = w*a/2, y = h*b/2, s = scale/(1+x*t.m14)
            return CGPoint(x:x*t.m11*s, y:(y*t.m22+t.m42)*s)
        }
        let box = [point(-1,1),point(1,1),point(-1,-1),point(1,-1)].reduce(CGRect.null) {
            $0.union(CGRect(origin:$1,size:.zero))
        }.integral
        let width = Int(box.width), height = Int(box.height)
        guard let output = bitmap(width,height), let bytes = output.data else { return nil }
        let destination = bytes.assumingMemoryBound(to:UInt8.self)
        for i in 0..<width {
            let x = (Double(i)+0.5+box.minX)/scale
            let u = x/(t.m11-x*t.m14)
            let ratio = 1+u*t.m14
            let col = (u/w+0.5)*Double(cols)-0.5
            let left = Int(floor(col))
            guard left >= 0 && left < cols-1 else { continue }
            let dx = col - Double(left)
            for j in 0..<height {
                let y = (box.maxY-Double(j)-0.5)/scale
                let v = (y*ratio-t.m42)/t.m22
                let row = (0.5-v/h)*Double(rows)-0.5
                let top = Int(floor(row))
                guard top >= 0 && top < rows-1 else { continue }
                let dy = row-Double(top)
                let base = (top*cols+left)*4
                let target = (j*width+i)*4
                for k in 0..<4 {
                    let s = base+k, b = s+cols*4
                    let a1 = Double(source[s])*(1-dx) + Double(source[s+4])*dx
                    let a2 = Double(source[b])*(1-dx) + Double(source[b+4])*dx
                    destination[target+k] = UInt8(a1*(1-dy)+a2*dy+0.5)
                }
            }
        }
        let flat = CALayer()
        flat.contents = output.makeImage()
        flat.frame = CGRect(x:layer.position.x+box.minX/scale, y:layer.position.y+box.minY/scale,
                            width:box.width/scale, height:box.height/scale)
        flat.opacity = layer.opacity
        flat.shadowOpacity = layer.shadowOpacity
        flat.shadowRadius = layer.shadowRadius*abs(t.m22)
        flat.shadowOffset = layer.shadowOffset
        return flat
    }

    static func render(_ base: CALayer, in canvas: CGContext, scale: CGFloat) {
        guard let surface = base.sublayers?.last, let original = surface.sublayers else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.sublayers = original.map { project($0, scale:scale) ?? $0 }
        base.render(in:canvas)
        surface.sublayers = original
        CATransaction.commit()
    }
}
