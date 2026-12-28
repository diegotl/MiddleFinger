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

/// The fields of the private `MTTouch` struct that we need.
enum TouchFrame {
    static let stride = 0x60
    static let stateOffset = 0x14
    static let xOffset = 0x20
    static let yOffset = 0x24

    /// Counts fingers on the surface, ignoring contacts at the very edges (the hand gripping the mouse).
    static func fingerCount(_ touches: UnsafeRawPointer?, count: Int) -> Int {
        guard let touches else { return 0 }
        return (0..<count).count { index in
            let touch = touches + index * stride
            let state = touch.load(fromByteOffset: stateOffset, as: Int32.self)
            let x = touch.load(fromByteOffset: xOffset, as: Float.self)
            let y = touch.load(fromByteOffset: yOffset, as: Float.self)
            // 1...4 is a finger arriving or resting; 5...7 is one leaving.
            return (1...4).contains(state) && (0.02...0.98).contains(x) && y <= 0.98
        }
    }
}

// Written on MultitouchSupport's thread, read by the event tap on the main thread.
private let currentFingers = OSAllocatedUnfairLock(initialState: 0)

private let onFrame: MTFrameCallback = { _, touches, count, _, _, _ in
    let fingers = TouchFrame.fingerCount(touches, count: Int(count))
    currentFingers.withLock { $0 = fingers }
    return 0
}

/// Tracks how many fingers are on the Magic Mouse, following it across reconnects and sleep.
final class MagicMouse {
    private static let familyID: Int32 = 112

    private var deviceList: CFArray?  // Owns the devices below.
    private var devices: [MTDevice] = []
    private var pendingRescan: DispatchWorkItem?

    var fingers: Int { currentFingers.withLock { $0 } }

    func start() {
        rescan()
        observeConnections()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.scheduleRescan() }
    }

    private func rescan() {
        for device in devices {
            _ = MTUnregisterContactFrameCallback(device, onFrame)
            _ = MTDeviceStop(device)
        }
        currentFingers.withLock { $0 = 0 }

        let list = MTDeviceCreateList()?.takeRetainedValue()
        devices = (0..<(list.map(CFArrayGetCount) ?? 0)).compactMap { index in
            guard let pointer = CFArrayGetValueAtIndex(list, index) else { return nil }
            let device = MTDevice(mutating: pointer)
            var family: Int32 = 0
            _ = MTDeviceGetFamilyID(device, &family)
            return family == Self.familyID ? device : nil
        }
        deviceList = list

        for device in devices {
            _ = MTRegisterContactFrameCallbackWithRefcon(device, onFrame, nil)
            let status = MTDeviceStart(device, 0x1000_0000)
            if status != 0 { log.error("Couldn't start Magic Mouse: \(status)") }
        }
        log.info("Listening to \(self.devices.count) Magic Mouse device(s)")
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
            MagicMouse.drain(iterator)
            Unmanaged<MagicMouse>.fromOpaque(refcon!).takeUnretainedValue().scheduleRescan()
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
