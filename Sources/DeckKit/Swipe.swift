import CoreGraphics
import Foundation

public enum Sweep: Equatable {
    case begin(up: Bool)
    case motion(progress: Double, sideways: Double)
    case end(completed: Bool, navigated: Bool)
}

/// Coordinates are the centroid on a unit trackpad. Once a gesture locks to an
/// axis it cannot be reinterpreted until the original fingers leave the surface.
public struct Swipe {
    private enum Phase { case idle, tracking, moving, ignored }
    private var phase = Phase.idle
    private var origin = CGPoint.zero
    private var pivot: Double?
    private var up = true
    private var progress = 0.0
    private var lastTime = 0.0
    private var sideways = 0.0
    private var signature: UInt64 = 0
    public init() {}

    public mutating func sample(fingers: Int, required: Int, centroid point: CGPoint,
                                timestamp: Double, signature: UInt64 = 0) -> [Sweep] {
        if fingers != required || (phase != .idle && self.signature != signature) {
            let ended = phase == .moving
            phase = fingers < 2 ? .idle : (phase == .idle && fingers < required ? .idle : .ignored)
            if ended { return [.end(completed: progress > 0.33, navigated: abs(sideways) > 0.58)] }
            return []
        }
        if phase == .idle {
            self.signature = signature
            phase = .tracking
            origin = point
            pivot = nil
            progress = 0
            sideways = 0
            lastTime = timestamp
            return []
        }
        guard phase != .ignored else { return [] }
        let dy = point.y - origin.y
        let dx = point.x - origin.x
        var events: [Sweep] = []
        if phase == .tracking {
            if abs(dx) > 0.032 && abs(dx) * 1.35 > abs(dy) || timestamp - lastTime > 1.2 {
                phase = .ignored
                return []
            }
            guard abs(dy) > 0.034, abs(dy) > abs(dx) * 1.35 else { return [] }
            up = dy > 0
            phase = .moving
            events.append(.begin(up: up))
        }
        progress = min(1, max(0, ((up ? dy : -dy) - 0.025) / 0.165))
        if progress > 0.42 && pivot == nil { pivot = point.x }
        if let pivot {
            let travel = point.x - pivot
            sideways = max(0, abs(travel) - 0.023) * (travel < 0 ? -1 : 1) / 0.115
        }
        events.append(.motion(progress: progress, sideways: sideways))
        return events
    }
}
