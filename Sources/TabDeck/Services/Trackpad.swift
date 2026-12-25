import AppKit
import DeckKit
import Darwin
import os

/// Ignore ordinary pointing and scrolling in the driver callback. Once a
/// possible gesture starts, always forward its final release to the recognizer.
struct ContactGate {
    private let required: Int
    private var participating = Set<UInt>()

    init(fingers: Int = 0) { required = fingers }

    mutating func accepts(_ count: Int, device: UInt) -> Bool {
        guard required > 0 else { return false }
        if count >= required { participating.insert(device) }
        guard participating.contains(device) else { return false }
        if count < 2 { participating.remove(device) }
        return true
    }
}

/// Optional macOS-specific adapter. No event tap or suppression of system gestures.
/// Only a count, centroid and contact set enter the recognizer. Nothing is recorded.
final class Trackpad {
    private typealias Device = UnsafeRawPointer
    private typealias Frame = @convention(c) (Device, UnsafeRawPointer?, Int32, Double, Int32) -> Void
    private typealias Register = @convention(c) (Device, Frame) -> Void
    private typealias Start = @convention(c) (Device, Int32) -> Int32
    private typealias Stop = @convention(c) (Device) -> Int32
    private typealias Devices = @convention(c) () -> Unmanaged<CFArray>?
    private struct Driver {
        let list: Devices
        let register: Register
        let unregister: Register
        let start: Start
        let stop: Stop

        init?() {
            let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
            guard let handle = dlopen(path, RTLD_LAZY | RTLD_LOCAL),
                  let a = dlsym(handle, "MTDeviceCreateList"),
                  let b = dlsym(handle, "MTRegisterContactFrameCallback"),
                  let c = dlsym(handle, "MTUnregisterContactFrameCallback"),
                  let d = dlsym(handle, "MTDeviceStart"),
                  let e = dlsym(handle, "MTDeviceStop") else { return nil }
            list = unsafeBitCast(a, to: Devices.self)
            register = unsafeBitCast(b, to: Register.self)
            unregister = unsafeBitCast(c, to: Register.self)
            start = unsafeBitCast(d, to: Start.self)
            stop = unsafeBitCast(e, to: Stop.self)
        }
    }
    static let shared = Trackpad()
    private lazy var driver = Driver()
    private var retainedDevices: CFArray?
    private var running: [Device] = []
    private var fingerCount = 0
    private let contacts = OSAllocatedUnfairLock(initialState: ContactGate())
    private var recognizers: [UInt: Swipe] = [:]
    private var activeDevice: UInt?
    var onEvent: ((Sweep) -> Void)?
    var available: Bool { driver != nil }

    func stop() {
        contacts.withLock { $0 = ContactGate() }
        if !running.isEmpty, let driver {
            for d in running {
                driver.unregister(d, Self.receive)
                _ = driver.stop(d)
            }
        }
        fingerCount = 0
        retainedDevices = nil
        running.removeAll()
        recognizers.removeAll()
        activeDevice = nil
    }

    func start(fingers: Int) -> Bool {
        stop()
        guard fingers == 3 || fingers == 4, let driver,
              let devices = driver.list()?.takeRetainedValue() else { return false }
        retainedDevices = devices
        for i in 0..<CFArrayGetCount(devices) {
            guard let device = CFArrayGetValueAtIndex(devices, i) else { continue }
            driver.register(device, Self.receive)
            _ = driver.start(device, 0)
            running.append(device)
        }
        fingerCount = fingers
        contacts.withLock { $0 = ContactGate(fingers:fingers) }
        return !running.isEmpty
    }

    private static let receive: Frame = { device, touches, count, time, _ in
        guard (0...16).contains(count) else { return }
        var x = 0.0, y = 0.0, n = 0, signature: UInt64 = 0
        if let touches {
            // 64-bit MTContact layout. Validate normalized data before using it.
            for i in 0..<Int(count) {
                let entry = touches + i * 96
                let state = entry.loadUnaligned(fromByteOffset: 20, as: Int32.self)
                guard (3...5).contains(state) else { continue }
                let px = Double(entry.loadUnaligned(fromByteOffset: 32, as: Float.self))
                let py = Double(entry.loadUnaligned(fromByteOffset: 36, as: Float.self))
                guard (-0.05...1.05).contains(px), (-0.05...1.05).contains(py) else { continue }
                x += px
                y += py
                n += 1
                signature |= 1 << (entry.loadUnaligned(fromByteOffset: 16, as: UInt32.self) % 64)
            }
        }
        let id = UInt(bitPattern: device)
        guard Trackpad.shared.contacts.withLock({ [n] in $0.accepts(n, device:id) }) else { return }
        let center = CGPoint(x: x / Double(max(1, n)), y: y / Double(max(1, n)))
        DispatchQueue.main.async { [n, signature] in
            Trackpad.shared.feed(id, n, center, time, signature)
        }
    }

    private func feed(_ id: UInt, _ n: Int, _ point: CGPoint, _ time: Double, _ signature: UInt64) {
        guard fingerCount > 0, activeDevice == nil || activeDevice == id else { return }
        if n < fingerCount && recognizers[id] == nil { return }
        let events = recognizers[id, default: Swipe()].sample(fingers: n, required: fingerCount,
            centroid: point, timestamp: time, signature: signature)
        for event in events {
            if case .begin = event { activeDevice = id }
            if case .end = event { activeDevice = nil }
            onEvent?(event)
        }
        if n < 2 { recognizers[id] = nil }
    }
}
