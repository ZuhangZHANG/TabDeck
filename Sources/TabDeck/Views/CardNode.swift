import AppKit
import QuartzCore
import DeckKit

extension CALayer {
    func add(_ items: CALayer...) { items.forEach(addSublayer) }

    @discardableResult
    func wash(_ color: NSColor, at point: CGPoint, reach: CGFloat) -> CAGradientLayer {
        let g = CAGradientLayer()
        g.type = .radial
        g.colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
        g.startPoint = point
        g.endPoint = CGPoint(x: point.x + reach, y: point.y + reach * 1.3)
        g.frame = bounds
        g.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        addSublayer(g)
        return g
    }

    static func instant(_ perform: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        perform()
        CATransaction.commit()
    }
}

/// A single backing texture for the preview. Geometry, shade and the title are
/// composited independently. No image processing or SwiftUI layout per frame.
final class CardNode {
    let root = CALayer()
    let label = CALayer()
    let thumb = CALayer()
    let reflection = CALayer()
    private let gloss = CAGradientLayer()
    private let mirrorMask = CAGradientLayer()
    private var thumbIcon = CALayer()
    var hover = Spring(0, frequency: 31)
    private let body = CALayer()
    private let fallback = CAGradientLayer()
    private let preview = CALayer()
    private let dim = CALayer()
    private let rim = CALayer()
    private let icon = CALayer()
    private let text = CATextLayer()
    private let isWindow: Bool
    private let hero = CALayer()
    private var windowButton: CALayer?
    private var unit: CGFloat = 0
    private var lastBorder: CGFloat = -1
    private var lastGridRect: CGRect?
    private var labelWidth: CGFloat = 0
    private var normalWidth: CGFloat = 1
    private var area = CGRect.zero

    init(_ card: Card, host: CALayer, scale: CGFloat, language: AppLanguage = .chinese) {
        isWindow = card.isWindow
        host.add(reflection, root, label, thumb)
        for l in [thumb, reflection] {
            l.contents = card.preview
            l.contentsGravity = .resizeAspect
            l.backgroundColor = (card.preview == nil ? card.tint : .rgb(0x131b2b)).cgColor
            l.cornerCurve = .continuous
            l.masksToBounds = true
            l.isHidden = true
        }
        thumbIcon.contents = card.icon
        thumbIcon.contentsGravity = .resizeAspect
        thumbIcon.isHidden = card.preview != nil
        thumb.add(thumbIcon)
        thumb.zPosition = 250
        thumb.borderColor = NSColor.white.cgColor
        mirrorMask.colors = [NSColor.white.cgColor, NSColor.clear.cgColor]
        mirrorMask.startPoint = CGPoint(x: 0, y: 0)
        mirrorMask.endPoint = CGPoint(x: 0, y: 0.30)
        reflection.mask = mirrorMask
        gloss.colors = [NSColor.white.withAlphaComponent(0.16).cgColor, NSColor.clear.cgColor,
                        NSColor.black.withAlphaComponent(0.13).cgColor]
        root.add(body)
        body.add(fallback, preview, dim, gloss, rim)
        root.shadowColor = NSColor.black.cgColor
        root.shadowOffset = CGSize(width: 0, height: -10)
        root.shadowOpacity = 0.31
        body.masksToBounds = true
        body.cornerCurve = .continuous
        rim.cornerCurve = .continuous
        rim.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
        dim.backgroundColor = NSColor.rgb(0x010714).cgColor

        if card.preview == nil {
            let tint = card.tint
            fallback.startPoint = CGPoint(x: 0, y: 1)
            fallback.endPoint = CGPoint(x: 1, y: 0)
            fallback.colors = [tint.blended(withFraction: 0.38, of: .white)!.cgColor, tint.cgColor,
                               tint.blended(withFraction: 0.70, of: .rgb(0x0c1229))!.cgColor]
            fallback.wash(.white.withAlphaComponent(0.16), at: CGPoint(x: 0.6, y: 0.94), reach: 0.70)
            fallback.wash(.rgb(0x030a2c, 0.33), at: CGPoint(x: 0.04, y: -0.2), reach: 0.72)
            fallback.add(hero)
            hero.contents = card.icon
            hero.contentsGravity = .resizeAspect
            hero.shadowRadius = 14
            hero.shadowOffset = CGSize(width: 0, height: -10)
            hero.shadowOpacity = 0.19
        } else {
            fallback.isHidden = true
        }
        preview.contentsGravity = .resizeAspect
        preview.backgroundColor = NSColor.rgb(0x11151e).cgColor
        preview.isHidden = card.preview == nil
        preview.contents = card.preview
        label.add(icon, text)
        label.shadowColor = NSColor.black.cgColor
        label.shadowRadius = 4
        label.shadowOffset = CGSize(width: 0, height: -1)
        label.shadowOpacity = 0.33
        icon.contents = card.icon
        icon.contentsGravity = .resizeAspect
        text.contentsScale = max(2, scale)
        text.foregroundColor = NSColor.white.cgColor
        text.string = card.name
        // The suffix may distinguish otherwise identical document names.
        text.truncationMode = isWindow ? .middle : .end
        text.alignmentMode = .left

        if card.windowCount > 1 {
            let title = language.pick("\(card.windowCount) 个窗口  ›", "\(card.windowCount) windows  ›")
            let font = NSFont.systemFont(ofSize: 14, weight: .semibold)
            let size = (title as NSString).size(withAttributes: [.font: font])
            let button = CALayer()
            button.bounds = CGRect(x: 0, y: 0, width: ceil(size.width) + 24, height: ceil(size.height) + 12)
            button.cornerRadius = button.bounds.height / 2
            button.backgroundColor = NSColor.rgb(0x101827, 0.80).cgColor
            button.borderColor = NSColor.white.withAlphaComponent(0.23).cgColor
            button.borderWidth = 0.75
            let caption = CATextLayer()
            caption.contentsScale = max(2, scale)
            caption.foregroundColor = NSColor.white.cgColor
            caption.font = font
            caption.fontSize = font.pointSize
            caption.string = title
            caption.alignmentMode = .center
            caption.frame = button.bounds.insetBy(dx: 2, dy: 5)
            button.addSublayer(caption)
            button.isHidden = true
            body.addSublayer(button)
            windowButton = button
        }
    }

    func setPreview(_ image: CGImage, animated: Bool) {
        CALayer.instant {
            let initial = preview.isHidden
            preview.contents = image
            reflection.contents = image
            thumb.contents = image
            thumbIcon.isHidden = true
            preview.isHidden = false
            if initial && animated {
                let reveal = CABasicAnimation(keyPath: "opacity")
                reveal.fromValue = 0
                reveal.toValue = 1
                reveal.duration = 0.16
                reveal.timingFunction = CAMediaTimingFunction(name: .easeOut)
                preview.add(reveal, forKey: "reveal")
            }
        }
    }

    func size(_ size: CGSize, small: Bool) {
        lastGridRect = nil
        normalWidth = size.width
        let bounds = CGRect(origin: .zero, size: size)
        let radius = min(size.width * 0.044, small ? 13 : 34)
        root.bounds = bounds
        for layer in [body, fallback, preview, dim, gloss, rim] { layer.frame = bounds }
        reflection.bounds = bounds
        reflection.cornerRadius = radius
        mirrorMask.frame = bounds
        body.cornerRadius = radius
        rim.cornerRadius = radius
        rim.borderWidth = small ? 0.6 : 1
        root.shadowRadius = min(30, size.width * 0.048)
        root.shadowOffset = CGSize(width: 0, height: -size.width * 0.022)
        root.shadowPath = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let side = size.height * 0.44
        hero.frame = CGRect(x: (size.width-side)/2, y: (size.height-side)/2, width: side, height: side)
        unit = small ? 18 : max(30, min(46, size.width * 0.059))
        let font = NSFont.systemFont(ofSize: unit * 0.52, weight: .semibold)
        text.font = font
        text.fontSize = font.pointSize
        let title = text.string as? String ?? ""
        let titleSize = (title as NSString).size(withAttributes: [.font: font])
        let width = ceil(min(size.width * 0.62, titleSize.width+2))
        labelWidth = unit * 1.19 + width
        label.bounds = CGRect(x: 0, y: 0, width: labelWidth, height: unit)
        icon.frame = CGRect(x: 0, y: 0, width: unit, height: unit)
        text.frame = CGRect(x: unit*1.19, y: floor((unit-titleSize.height)/2), width: width, height: ceil(titleSize.height)+1)
    }

    func position(_ rect: CGRect, index: Int, z: CGFloat, exposure: ClosedRange<CGFloat>, alpha: CGFloat, caption: CGFloat,
                  style: Layout, mini: Bool, thumbFrame: CGRect? = nil, suppressFocus: Bool = false) {
        // Once a grid cell is stationary only the incoming and outgoing
        // selections change. Skip repeated layer mutations on all other cells.
        let stable = style == .grid && abs(z) >= 1 && hover.value == 0 && alpha == 1 && caption == 1
        if stable, lastGridRect == rect { return }
        lastGridRect = stable ? rect : nil
        area = rect
        let scale = rect.width / normalWidth
        let distance = abs(z)
        root.position = CGPoint(x: rect.midX, y: rect.midY)
        let focus = suppressFocus ? 0 : max(0, 1-distance)
        let lifted = hover.value
        let angle = style == .flow ? max(-1, min(1,-z)) * (1.04-0.15*lifted) : 0
        var transform = CATransform3DIdentity
        if angle != 0 {
            transform.m34 = -1 / (normalWidth * 1.68)
            transform = CATransform3DRotate(transform, angle, 0, 1, 0)
        }
        root.transform = CATransform3DScale(transform, scale, scale, 1)
        switch style {
        case .stack: root.zPosition = 100 - CGFloat(index)
        case .zoom: root.zPosition = 100 - CGFloat(index) * 0.001
        case .grid, .flow: root.zPosition = 100 - distance
        }
        root.opacity = Float(alpha)
        let isGrid = style == .grid
        let shade = isGrid ? (1-focus)*0.14 : (style == .zoom ? 0 : min(0.52, distance * 0.126))
        dim.opacity = Float(shade * (1-lifted*0.8))
        gloss.opacity = Float(style == .flow ? min(distance,1) : 0)
        let border = max(isGrid ? focus : 0, lifted)
        rim.borderWidth = (mini ? 0.65 : 1) * (1 + 1.55*border) / max(0.25, scale)
        if lastBorder != border {
            rim.borderColor = NSColor.white.withAlphaComponent(0.26 + 0.72*border).cgColor
            lastBorder = border
        }
        root.shadowOpacity = Float(0.32 + 0.13 * lifted)
        reflection.isHidden = style != .flow
        if style == .flow {
            let mirroredY = rect.midY - (mini ? 2.0 : 5.0)
            reflection.position = CGPoint(x: rect.midX, y: mirroredY)
            // Reflect across the whole projected bottom edge, even on the side cards.
            var mirror = root.transform
            mirror.m22 = -mirror.m22
            mirror.m42 = -rect.height
            reflection.transform = mirror
            reflection.zPosition = 15-distance
            reflection.opacity = Float(alpha*0.22)
        }
        thumb.isHidden = thumbFrame == nil
        if let box = thumbFrame {
            thumb.frame = box
            thumb.cornerRadius = box.width*0.089
            let highlight = max(focus, lifted)
            thumb.borderWidth = highlight*(mini ? 1.2 : 2.2)
            thumb.opacity = Float(caption*(0.61 + 0.39*highlight))
            thumbIcon.frame = thumb.bounds.insetBy(dx: box.width*0.26, dy: box.height*0.12)
        }
        let k = isGrid ? (mini ? 0.74 : 0.78) : max(0.74, 1 - distance*0.10)
        let available = exposure.upperBound - exposure.lowerBound
        if preview.isHidden, scale > 0 {
            // Keep the privacy-mode icon legible on the exposed part of each card.
            let half = normalWidth * 0.5
            let targetX = style == .stack ? ((exposure.lowerBound + exposure.upperBound)*0.5 - rect.midX) / scale + half : half
            hero.position = CGPoint(x: min(normalWidth, max(0, targetX)), y: body.bounds.midY)
            let fit = style == .stack ? min(1, max(0.1, available * 0.68 / (hero.bounds.width * scale))) : 1
            hero.setAffineTransform(CGAffineTransform(scaleX: fit, y: fit))
            hero.opacity = Float(min(1, available / 65))
        }
        if isWindow {
            // Fit a long title inside its cell, including when the grid has
            // four columns. Keep the icon anchored when the width changes.
            var frame = text.frame
            let width = max(0, min(labelWidth, (available - unit * 0.16) / k) - frame.minX)
            if frame.width != width {
                frame.size.width = width
                text.frame = frame
            }
        }
        let showName = isWindow ? 1 : min(1, max(0, (available-labelWidth*k-unit*0.16)/(unit*0.3)))
        let start = exposure.lowerBound + unit * (isGrid ? 0.04 : 0.12)
        label.setAffineTransform(CGAffineTransform(scaleX: k, y: k))
        label.position = CGPoint(x: start + labelWidth*k/2, y: rect.maxY + unit*0.78*k)
        label.zPosition = style == .stack ? root.zPosition + 0.05 : 100.05 - distance
        let visible = style == .flow || style == .zoom ? max(0,1-distance*2.3) : 1
        label.opacity = Float(alpha * caption * visible * min(1, max(0, (available/unit-0.68)*2)))
        text.opacity = Float(showName)
        if let button = windowButton {
            // Fit the exposed strip in the stack. Compensate for the smaller
            // cards in a grid so the text and click target remain legible.
            let factor = min(1.15, max(0.86, scale))
            let inset = min(16, rect.width * 0.035)
            let width = button.bounds.width * factor
            let height = button.bounds.height * factor
            button.isHidden = mini || visible == 0 || scale <= 0 ||
                available < width + 2 * inset || rect.height < height + 2 * inset
            if !button.isHidden {
                button.setAffineTransform(CGAffineTransform(scaleX: factor / scale, y: factor / scale))
                button.position = CGPoint(x: (exposure.upperBound - rect.minX - inset - width / 2) / scale,
                                          y: body.bounds.height - (inset + height / 2) / scale)
                button.opacity = Float(caption * visible)
            }
        }
    }

    /// Cover Flow cards are rotated in perspective. Project the cursor back
    /// into card coordinates so the empty corners cannot steal a neighbour's hit.
    private func localPoint(_ point: CGPoint) -> CGPoint? {
        let t = root.transform
        let dx = point.x - root.position.x
        let dy = point.y - root.position.y
        let divisor = t.m11 - dx * t.m14
        guard abs(divisor) > 0.0001, t.m22 > 0 else { return nil }
        let x = dx / divisor
        let y = dy * (1 + x * t.m14) / t.m22
        return CGPoint(x: root.bounds.midX + x, y: root.bounds.midY + y)
    }

    func contains(_ point: CGPoint) -> Bool {
        if root.transform.m14 == 0 { return area.contains(point) }
        guard let local = localPoint(point) else { return false }
        return root.bounds.contains(local)
    }

    func windowButtonContains(_ point: CGPoint) -> Bool {
        guard let button = windowButton, !button.isHidden, root.opacity * button.opacity > 0.12,
              let local = localPoint(point) else { return false }
        return button.frame.contains(local)
    }

    func remove() {
        for l in [root, label, reflection, thumb] { l.removeFromSuperlayer() }
    }
}

final class Backdrop: CAGradientLayer {
    override init() {
        super.init()
        startPoint = CGPoint(x: 0.18, y: 1)
        endPoint = CGPoint(x: 0.82, y: 0)
        colors = [0x325b87, 0x294567, 0x0b1b35].map { NSColor.rgb($0).cgColor }
        wash(.rgb(0x70c5dc, 0.85), at: CGPoint(x: 0.14, y: 0.66), reach: 0.67)
        wash(.rgb(0x3356b8, 0.74), at: CGPoint(x: 0.51, y: 0.14), reach: 0.57)
        wash(.rgb(0xb2a3f6, 0.56), at: CGPoint(x: 0.91, y: 1.04), reach: 0.68)
        wash(.rgb(0x081a37, 0.64), at: CGPoint(x: 0.03, y: 0), reach: 0.53)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }
}
