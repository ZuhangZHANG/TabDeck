import AppKit

enum MenuIcon {
    /// Three fanned cards, cut out so the menu bar material shows through.
    static func make() -> NSImage {
        let icon = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            NSColor.labelColor.setStroke()
            func outline(_ points: [(CGFloat,CGFloat)]) {
                let line = NSBezierPath()
                line.lineWidth = 1.45
                line.lineJoinStyle = .round
                line.lineCapStyle = .round
                for (i,p) in points.enumerated() {
                    let point = NSPoint(x:p.0, y:p.1)
                    if i == 0 { line.move(to:point) } else { line.line(to:point) }
                }
                line.stroke()
            }
            outline([(3.0,6.4),(1.6,13.3),(1.9,14.0),(10.4,16.7)])
            outline([(4.7,5.3),(4.7,12.9),(5.2,13.5),(14.5,13.5)])
            let front = NSBezierPath(roundedRect: CGRect(x:-5.0,y:-5.1,width:10.0,height:10.2),
                                     xRadius:1.65, yRadius:1.65)
            var placement = AffineTransform()
            placement.translate(x:12.5,y:6.8)
            placement.rotate(byDegrees:-14)
            front.transform(using:placement)
            front.lineWidth = 1.6
            front.stroke()
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = "TabDeck"
        return icon
    }
}
