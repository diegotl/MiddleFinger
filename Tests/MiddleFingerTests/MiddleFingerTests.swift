import CoreGraphics
import Testing
@testable import MiddleFinger

private func event(_ type: CGEventType) -> CGEvent {
    let button: CGMouseButton = [.rightMouseDown, .rightMouseUp, .rightMouseDragged].contains(type) ? .right : .left
    return CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero, mouseButton: button)!
}

private func rewrite(_ rewriter: inout ClickRewriter, _ type: CGEventType, fingers: Int) -> (CGEventType, Int64) {
    let event = event(type)
    rewriter.rewrite(event, type: type, fingers: fingers)
    return (event.type, event.getIntegerValueField(.mouseEventButtonNumber))
}

@Test(arguments: [
    [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp],
    [CGEventType.rightMouseDown, .rightMouseDragged, .rightMouseUp],
])
func threeFingersMakeAMiddleClickEvenIfFingersLiftMidClick(types: [CGEventType]) {
    var rewriter = ClickRewriter()
    #expect(rewrite(&rewriter, types[0], fingers: 3) == (.otherMouseDown, 2))
    #expect(rewrite(&rewriter, types[1], fingers: 2) == (.otherMouseDragged, 2))
    #expect(rewrite(&rewriter, types[2], fingers: 0) == (.otherMouseUp, 2))
    #expect(rewrite(&rewriter, types[0], fingers: 1).0 == types[0])
}

@Test(arguments: [0, 1, 2, 4])
func otherFingerCountsAreUntouched(fingers: Int) {
    var rewriter = ClickRewriter()
    #expect(rewrite(&rewriter, .leftMouseDown, fingers: fingers) == (.leftMouseDown, 0))
    #expect(rewrite(&rewriter, .leftMouseDragged, fingers: 3) == (.leftMouseDragged, 0))
    #expect(rewrite(&rewriter, .leftMouseUp, fingers: 3) == (.leftMouseUp, 0))
}

/// The test macros can't call mutating methods themselves.
private func interrupt(_ rewriter: inout ClickRewriter) -> CGEvent? { rewriter.interrupt() }

@Test(arguments: [(CGEventType.leftMouseDown, CGEventType.leftMouseUp), (.rightMouseDown, .rightMouseUp)])
func interruptingAMiddleClickReleasesItOnce(down: CGEventType, up: CGEventType) throws {
    var rewriter = ClickRewriter()
    _ = rewrite(&rewriter, down, fingers: 3)
    let release = try #require(interrupt(&rewriter))
    #expect(release.type == .otherMouseUp)
    #expect(release.getIntegerValueField(.mouseEventButtonNumber) == 2)
    #expect(interrupt(&rewriter) == nil)
    #expect(rewrite(&rewriter, up, fingers: 3).0 == up)
    #expect(rewrite(&rewriter, down, fingers: 3) == (.otherMouseDown, 2))
}

@Test func interruptingAnythingElseReleasesNothing() {
    var rewriter = ClickRewriter()
    #expect(interrupt(&rewriter) == nil)
    _ = rewrite(&rewriter, .leftMouseDown, fingers: 1)
    #expect(interrupt(&rewriter) == nil)
    _ = rewrite(&rewriter, .leftMouseDown, fingers: 3)
    _ = rewrite(&rewriter, .leftMouseUp, fingers: 3)
    #expect(interrupt(&rewriter) == nil)
}

@Test func readsFingersOnlyOnMouseDown() {
    var rewriter = ClickRewriter()
    var reads = 0
    func fingers() -> Int { reads += 1; return 3 }
    for type in [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
        rewriter.rewrite(event(type), type: type, fingers: fingers())
    }
    #expect(reads == 1)
}

private func touch(
    _ id: Int32 = 0, state: Int32 = 4, x: Float = 0.5, y: Float = 0.5, size: Float = 1,
    majorAxis: Float = 9, minorAxis: Float = 7, position: SIMD2<Float> = .zero
) -> Touch {
    Touch(id: id, state: state, x: x, y: y, size: size, majorAxis: majorAxis, minorAxis: minorAxis, position: position)
}

private func fingerCount(_ touches: [Touch], on surface: Surface) -> Int {
    touches.count { $0.isFinger(on: surface) }
}

private let threeFingers = [touch(1, x: 0.2, y: 0.7), touch(2, x: 0.5, y: 0.8), touch(3, state: 3, x: 0.8, y: 0.7)]
private let edgeTouches = [touch(x: 0.01, y: 0.3), touch(x: 0.99, y: 0.3), touch(y: 0.99)]

@Test func readsTouchesFromRawFrames() {
    let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 2 * Touch.stride, alignment: 8)
    defer { buffer.deallocate() }
    buffer.initializeMemory(as: UInt8.self, repeating: 0)
    let base = Touch.stride  // The second touch, so the stride is tested too.
    buffer.storeBytes(of: 7, toByteOffset: base + 0x10, as: Int32.self)
    buffer.storeBytes(of: 4, toByteOffset: base + 0x14, as: Int32.self)
    for (offset, value) in [(0x20, 0.1), (0x24, 0.2), (0x30, 0.3), (0x3c, 9), (0x40, 7), (0x44, 50), (0x48, 40)] {
        buffer.storeBytes(of: Float(value), toByteOffset: base + offset, as: Float.self)
    }
    let touches = Touch.read(buffer.baseAddress, count: 2)
    #expect(touches.count == 2)
    let second = touches[1]
    #expect((second.id, second.state) == (7, 4))
    #expect((second.x, second.y, second.size) == (0.1, 0.2, 0.3))
    #expect((second.majorAxis, second.minorAxis) == (9, 7))
    #expect(second.position == [50, 40])
    #expect(Touch.read(nil, count: 0).isEmpty)
}

@Test func mouseIgnoresLeavingFingersAndTheGrippingHand() {
    #expect(fingerCount(threeFingers + [touch(state: 7)] + edgeTouches, on: .mouse) == 3)
}

@Test func trackpadIgnoresLeavingFingersLightTouchesPalmsAndWrists() {
    let ignored = [touch(state: 7), touch(size: 0.3), touch(majorAxis: 25, minorAxis: 15), touch(y: 0.01)]
    #expect(fingerCount(threeFingers + ignored, on: .trackpad) == 3)
}

@Test func trackpadCountsFingersAtTheEdges() {
    #expect(fingerCount(edgeTouches, on: .trackpad) == 3)
}

/// Feeds frames to a recognizer and returns how many taps it saw.
private func taps(_ frames: [(time: Double, touches: [Touch])], clickAfterFrame: Int? = nil) -> Int {
    var recognizer = TapRecognizer()
    var taps = 0
    for (index, frame) in frames.enumerated() {
        if recognizer.update(frame.touches, at: frame.time) { taps += 1 }
        if index == clickAfterFrame { recognizer.cancel() }
    }
    return taps
}

private func fingers(_ ids: ClosedRange<Int32>, movedBy distance: Float = 0) -> [Touch] {
    ids.map { touch($0, position: [Float($0) * 20 + distance, 40]) }
}

@Test func recognizesAThreeFingerTapWithUnevenLandingAndLifting() {
    let tap = [(10.0, fingers(1...1)), (10.05, fingers(1...3)), (10.15, fingers(2...3, movedBy: 1)), (10.2, [])]
    #expect(taps(tap) == 1)
    #expect(taps(tap + tap.map { ($0.0 + 1, $0.1) } + [(12, [])]) == 2)
}

@Test func tapEndsWhenFingersAreLeaving() {
    let leaving = (1...3).map { touch($0, state: 5) }
    #expect(taps([(0, fingers(1...3)), (0.1, leaving), (0.11, [])]) == 1)
}

@Test func otherGesturesAreNotTaps() {
    #expect(taps([(0, fingers(1...2)), (0.1, [])]) == 0)
    #expect(taps([(0, fingers(1...4)), (0.1, fingers(1...3)), (0.15, [])]) == 0)
    #expect(taps([(0, fingers(1...3)), (0.5, [])]) == 0)  // resting
    #expect(taps([(0, fingers(1...3)), (0.1, fingers(1...3, movedBy: 10)), (0.15, [])]) == 0)  // swipe
    #expect(taps([(0, fingers(1...1)), (1, fingers(1...3)), (1.1, [])]) == 0)  // two-finger tap beside a resting thumb
    #expect(taps([(0, fingers(1...2)), (0.1, fingers(2...3)), (0.2, [])]) == 0)  // never three at once
}

@Test func aRealClickIsNotAlsoATap() {
    let press = [(0.0, fingers(1...3)), (0.1, fingers(1...3)), (0.2, [])]
    #expect(taps(press, clickAfterFrame: 0) == 0)
    #expect(taps(press + press.map { ($0.0 + 1, $0.1) }, clickAfterFrame: 0) == 1)  // The next tap still works.
}

@Test(arguments: [
    // mouse, trackpad, trackpads included, expected
    (3, 0, true, 3), (0, 3, true, 3), (3, 3, true, 3),
    (3, 4, false, 3),
    (0, 3, false, 0),  // three-finger drag is on, or the user turned it off
    (1, 2, true, 1),  // fingers on different devices don't add up
    (0, 4, true, 0),
])
func usesTheDeviceWithThreeFingers(mouse: Int, trackpad: Int, included: Bool, expected: Int) {
    var counts = FingerCounts([1: .mouse, 2: .trackpad])
    counts.set(mouse, for: 1)
    counts.set(trackpad, for: 2)
    #expect(counts.fingers(includingTrackpads: included) == expected)
}

@Test func ignoresFramesFromRemovedDevices() {
    var counts = FingerCounts([1: .mouse])
    counts.set(3, for: 9)
    #expect(counts.fingers(includingTrackpads: true) == 0)
}
