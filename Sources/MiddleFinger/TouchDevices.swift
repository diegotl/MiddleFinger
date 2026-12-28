import AppKit
import IOKit
import os

// MultitouchSupport is a private framework: no headers, so declare what we use.
private typealias MTDevice = UnsafeMutableRawPointer
private typealias MTFrameCallback = @convention(c) (
    MTDevice, UnsafeRawPointer?, Int32, Double, Int32, UnsafeMutableRawPointer?
) -> Int32

@_silgen_name("MTDeviceCreateList")
private func MTDeviceCreateList() -> Unmanaged<CFArray>?
@_silgen_name("MTDeviceGetFamilyID")
private func MTDeviceGetFamilyID(_ device: MTDevice, _ family: UnsafeMutablePointer<Int32>) -> Int32
@_silgen_name("MTRegisterContactFrameCallbackWithRefcon")
private func MTRegisterContactFrameCallbackWithRefcon(
    _ device: MTDevice, _ callback: MTFrameCallback, _ refcon: UnsafeMutableRawPointer?) -> Bool
@_silgen_name("MTUnregisterContactFrameCallback")
private func MTUnregisterContactFrameCallback(_ device: MTDevice, _ callback: MTFrameCallback) -> Bool
@_silgen_name("MTDeviceStart")
private func MTDeviceStart(_ device: MTDevice, _ mode: Int32) -> Int32
@_silgen_name("MTDeviceStop")
private func MTDeviceStop(_ device: MTDevice) -> Int32

enum Surface {
    case mouse, trackpad
}

/// One contact on a surface: the fields of the private `MTTouch` struct that we need.
struct Touch {
    static let stride = 0x60

    var id: Int32
    var state: Int32
    /// From 0 to 1. For `y`, 0 is the edge nearest the user.
    var x: Float
    var y: Float
    var size: Float
    var majorAxis: Float
    var minorAxis: Float
    /// In millimetres.
    var position: SIMD2<Float>

    static func read(_ touches: UnsafeRawPointer?, count: Int) -> [Touch] {
        guard let touches else { return [] }
        return (0..<count).map { Touch(touches + $0 * stride) }
    }

    /// Resting on the surface, rather than hovering, arriving or leaving.
    var isTouching: Bool { (3...4).contains(state) }

    /// Whether this looks like a deliberate finger.
    func isFinger(on surface: Surface) -> Bool {
        // 1...4 is a finger arriving or resting; 5...7 is one leaving.
        guard (1...4).contains(state) else { return false }
        switch surface {
        case .mouse:
            // The hand gripping the mouse touches its very edges.
            return (0.02...0.98).contains(x) && y <= 0.98
        case .trackpad:
            let isPalm = majorAxis > 18 && minorAxis > 8
            let isWrist = y < 0.03
            return size >= 0.4 && !isPalm && !isWrist
        }
    }
}

extension Touch {
    private init(_ raw: UnsafeRawPointer) {
        id = raw.load(fromByteOffset: 0x10, as: Int32.self)
        state = raw.load(fromByteOffset: 0x14, as: Int32.self)
        x = raw.load(fromByteOffset: 0x20, as: Float.self)
        y = raw.load(fromByteOffset: 0x24, as: Float.self)
        size = raw.load(fromByteOffset: 0x30, as: Float.self)
        majorAxis = raw.load(fromByteOffset: 0x3c, as: Float.self)
        minorAxis = raw.load(fromByteOffset: 0x40, as: Float.self)
        position = [raw.load(fromByteOffset: 0x44, as: Float.self), raw.load(fromByteOffset: 0x48, as: Float.self)]
    }
}

/// How many fingers are on each connected device.
struct FingerCounts {
    private var devices: [UInt: (surface: Surface, fingers: Int)]

    init(_ surfaces: [UInt: Surface] = [:]) {
        devices = surfaces.mapValues { ($0, 0) }
    }

    func surface(of device: UInt) -> Surface? { devices[device]?.surface }

    /// Ignores unknown devices, so a late frame from a removed one can't leave its fingers behind.
    mutating func set(_ fingers: Int, for device: UInt) {
        devices[device]?.fingers = fingers
    }

    /// `requiredFingers` if any one device has exactly that many. Fingers on different devices don't add up.
    /// Only asks about trackpads when the answer matters, as that reads system settings.
    func fingers(includingTrackpads: @autoclosure () -> Bool) -> Int {
        let mouse = devices.values.filter { $0.surface == .mouse }.map(\.fingers)
        let trackpad = devices.values.filter { $0.surface == .trackpad }.map(\.fingers)
        let required = ClickRewriter.requiredFingers
        if mouse.contains(required) { return required }
        if trackpad.contains(required), includingTrackpads() { return required }
        return mouse.max() ?? 0
    }
}

// Written on MultitouchSupport's thread, read by the event tap on the main thread.
private let currentFingers = OSAllocatedUnfairLock(initialState: FingerCounts())
private let tapRecognizers = OSAllocatedUnfairLock(initialState: [UInt: TapRecognizer]())  // One per trackpad.

private let onFrame: MTFrameCallback = { device, rawTouches, count, time, _, refcon in
    let id = UInt(bitPattern: device)
    guard let surface = currentFingers.withLock({ $0.surface(of: id) }) else { return 0 }
    let touches = Touch.read(rawTouches, count: Int(count))
    let fingers = touches.count { $0.isFinger(on: surface) }
    currentFingers.withLock { $0.set(fingers, for: id) }

    let tapped = tapRecognizers.withLock { $0[id]?.update(touches, at: time) ?? false }
    if tapped, let refcon {
        let touchDevices = Unmanaged<TouchDevices>.fromOpaque(refcon).takeUnretainedValue()
        DispatchQueue.main.async { touchDevices.onThreeFingerTap?() }
    }
    return 0
}

/// Tracks the fingers on Magic Mice and trackpads, following them across reconnects and sleep.
final class TouchDevices {
    private static let magicMouseFamilyID: Int32 = 112

    private var deviceList: CFArray?  // Owns the devices below.
    private var devices: [MTDevice] = []
    private var pendingRescan: DispatchWorkItem?

    /// Called on the main thread.
    var onThreeFingerTap: (() -> Void)?

    func fingers(includingTrackpads: @autoclosure () -> Bool) -> Int {
        currentFingers.withLock { $0 }.fingers(includingTrackpads: includingTrackpads())
    }

    func cancelTaps() {
        tapRecognizers.withLock { recognizers in
            for id in recognizers.keys { recognizers[id]?.cancel() }
        }
    }

    func start() {
        rescan()
        observeConnections()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.scheduleRescan() }
    }

    func rescan() {
        for device in devices {
            _ = MTUnregisterContactFrameCallback(device, onFrame)
            _ = MTDeviceStop(device)
        }

        let list = MTDeviceCreateList()?.takeRetainedValue()
        let includeTrackpads = TrackpadClick.isEnabled
        var surfaces: [UInt: Surface] = [:]
        devices = (0..<(list.map(CFArrayGetCount) ?? 0)).compactMap { index in
            guard let pointer = CFArrayGetValueAtIndex(list, index) else { return nil }
            let device = MTDevice(mutating: pointer)
            var family: Int32 = 0
            // Trackpads have many family IDs, so anything that isn't a Magic Mouse counts as one.
            guard MTDeviceGetFamilyID(device, &family) == 0 else { return nil }
            let surface: Surface = family == Self.magicMouseFamilyID ? .mouse : .trackpad
            guard surface == .mouse || includeTrackpads else { return nil }
            surfaces[UInt(bitPattern: device)] = surface
            return device
        }
        deviceList = list
        currentFingers.withLock { [surfaces] in $0 = FingerCounts(surfaces) }
        tapRecognizers.withLock { [surfaces] in
            $0 = surfaces.filter { $0.value == .trackpad }.mapValues { _ in TapRecognizer() }
        }

        for device in devices {
            _ = MTRegisterContactFrameCallbackWithRefcon(device, onFrame, Unmanaged.passUnretained(self).toOpaque())
            let status = MTDeviceStart(device, 0x1000_0000)
            if status != 0 { log.error("Couldn't start touch device: \(status)") }
        }
        log.info("Listening to \(self.devices.count) touch device(s)")
    }

    /// Connections arrive in bursts, and the device needs a moment before it can be opened.
    private func scheduleRescan() {
        pendingRescan?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.rescan() }
        pendingRescan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func observeConnections() {
        let port = IONotificationPortCreate(kIOMainPortDefault)
        IONotificationPortSetDispatchQueue(port, .main)
        let callback: IOServiceMatchingCallback = { refcon, iterator in
            TouchDevices.drain(iterator)
            Unmanaged<TouchDevices>.fromOpaque(refcon!).takeUnretainedValue().scheduleRescan()
        }
        for notification in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            IOServiceAddMatchingNotification(
                port, notification, IOServiceMatching("AppleMultitouchDevice"),
                callback, Unmanaged.passUnretained(self).toOpaque(), &iterator)
            Self.drain(iterator)  // Notifications only arm once the iterator is emptied.
        }
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }
}
