import CoreGraphics
import Foundation

/// A critically damped spring, evaluated analytically for the actual display interval.
/// A new target preserves the current velocity, including mid-swipe reversals.
public struct Spring {
    public private(set) var value: Double
    public private(set) var velocity: Double = 0
    public var target: Double
    public var frequency: Double

    public init(_ x: Double, frequency: Double = 24) {
        value = x
        target = x
        self.frequency = frequency
    }
    public var settled: Bool { value == target && velocity == 0 }
    public mutating func snap(_ x: Double) {
        value = x
        velocity = 0
        target = x
    }
    public mutating func advance(_ elapsed: Double) {
        guard elapsed > 0, !settled else { return }
        let offset = value - target
        let c = velocity + frequency * offset
        let decay = exp(-frequency * elapsed)
        value = target + (offset + c * elapsed) * decay
        velocity = (velocity - frequency * c * elapsed) * decay
        if abs(value - target) < 0.00032 && abs(velocity) < 0.016 { snap(target) }
    }
}

