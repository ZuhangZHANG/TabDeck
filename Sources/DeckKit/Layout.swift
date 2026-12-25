import Foundation
import CoreGraphics

public enum Layout: Int, CaseIterable {
    case stack, flow, grid, zoom

    public var name: String { ["层叠", "唱片架", "平铺", "聚焦"][rawValue] }
    public var symbol: String { ["rectangle.stack", "rectangle.on.rectangle.angled",
                                  "square.grid.2x2", "viewfinder"][rawValue] }
}

public struct DeckGeometry {
    public let bounds: CGRect
    public let width: CGFloat
    public let height: CGFloat
    public let count: Int
    public var columns: Int { count <= 4 ? min(2,max(1,count)) : (count < 7 ? 3 : 4) }
    public var page: Int { columns * 3 }

    public init(size: CGSize, count: Int) {
        self.count = count
        bounds = CGRect(origin: .zero, size: size)
        width = min(size.width * 0.445, size.height * 0.923)
        height = width * 0.62
    }

    public func first(_ pos: Double) -> Double { min(max(0, pos-3), Double(max(0,count-7))) }

    /// A short row is centered, and card spacing can change across pages.
    /// Match the nearest horizontal center in the adjacent row.
    public func verticalNeighbor(of index: Int, direction: Int) -> Int {
        guard index >= 0, index < count, direction == -1 || direction == 1 else { return index }
        let start = (index / columns + direction) * columns
        guard start >= 0, start < count else { return index }
        let row = start..<min(count, start + columns)
        func center(_ i: Int) -> CGFloat { rect(for: i, position: Double(i), mode: .grid).midX }
        let x = center(index)
        return row.min { abs(center($0) - x) < abs(center($1) - x) } ?? index
    }

    public func group(_ pos: Double, mode: Layout) -> ClosedRange<Int> {
        let i = min(max(0, Int(pos.rounded())), max(0, count-1))
        if mode == .grid {
            let base = (i/page)*page
            return base...max(base, min(count-1, base+page-1))
        }
        let begin = Int(first(pos))
        return begin...max(begin, min(count-1, begin+7))
    }

    public func visibility(_ index: Int, position: Double, mode: Layout) -> Double {
        if mode == .grid { return group(position,mode:mode).contains(index) ? 1 : 0 }
        let d = Double(index) - first(position)
        return max(0,min(1,d+1,7-d))
    }

    private func centered(_ x: Double, _ y: Double, _ w: Double) -> CGRect {
        CGRect(x: x-w/2, y: y-w*0.31, width: w, height: w*0.62)
    }

    /// The stack has a permanent front (index zero). Scrolling slides the
    /// near card to the right, uncovering the one underneath. Work in terms
    /// of leading edges so a shrinking card never crosses its neighbour.
    public func rect(for index: Int, position p: Double, mode: Layout = .stack) -> CGRect {
        let signed = p-Double(index), d = abs(signed)
        let direction = signed < 0 ? -1.0 : 1.0
        let newer = max(0, p-first(p))
        let older = max(0, Double(min(6, count-1)) - newer)
        let w = bounds.width, h = bounds.height

        switch mode {
        case .stack:
            func edge(_ n: Double) -> Double { n * (0.276 - 0.015 * n) }
            let inner = edge(newer) + edge(older)
            let pitch = min(width * 1.43, max(0, w * 0.93 - width) / max(0.1, inner))
            let origin = (w - width + (edge(older) - edge(newer)) * pitch) / 2
            // Passed cards line up along the right edge without showing
            // bands from the window behind them above or below the stack.
            let depth = signed > 0 ? 0.079 * min(1, d) : 0.079 * min(3, d) + 0.051 * max(0, d - 3)
            let size = width * (1 - depth)
            // During the hand-off both neighbours remain overlapped. Cards
            // already passed form a fan on the right, still above the focus.
            let left = origin + width * 0.956 * min(1, max(0, signed))
                + pitch * (edge(max(0, signed - 1)) - edge(max(0, -signed)))
            return centered(left + size / 2, bounds.midY - height * (0.009 + 0.006 * (signed > 0 ? min(1, d) : d)), size)
        case .flow:
            let size = min(w*0.393, h*0.78)
            let bias = (max(0,3-newer)-max(0,3-older))/3
            let offset = 0.60 * min(1,d) + min(0.235, 0.147+0.022*(6-max(older,newer)))*max(0,d-1)
            let separation = d < 1 ? 0.067*pow(sin(.pi*d),2) : 0
            let x = bounds.midX + w*bias*0.155 + direction*size*(offset+separation)
            let scale = 1 - 0.205*min(d,1) - 0.048*max(0,d-1)
            return centered(x, h*0.53 - (1-scale)*size*0.21, size*scale)
        case .grid:
            let lower = index/page*page
            let amount = min(page, count-lower)
            let rows = max(1, (amount+columns-1)/columns)
            let row = (index-lower)/columns
            let col = (index-lower)%columns
            let stride = min(w*0.919/Double(columns), h*0.78/(Double(rows)*0.786))
            let rowCount = min(columns,amount-row*columns)
            let x = w*0.5 + (Double(col)-Double(rowCount-1)/2)*stride
            let y = h*0.485 + (Double(rows-1)/2-Double(row))*stride*0.786
            return centered(x, y, stride*0.905)
        case .zoom:
            let size = min(w*0.605, h*(h < 350 ? 0.84 : 0.99))
            let step = min(1,d)
            return centered(w*0.5 + direction*size*0.095*step, h*(h < 350 ? 0.506 : 0.537), size*(1 - 0.18*step))
        }
    }
}
