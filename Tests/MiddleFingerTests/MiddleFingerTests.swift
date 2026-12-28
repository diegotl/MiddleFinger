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

@Test func countsOnlyFingersRestingInsideTheSurface() {
    let touches: [(state: Int32, x: Float, y: Float)] = [
        (4, 0.2, 0.7), (4, 0.5, 0.8), (3, 0.8, 0.7),  // three fingers
        (7, 0.5, 0.5),  // leaving
        (4, 0.01, 0.3), (4, 0.99, 0.3), (4, 0.5, 0.99),  // gripping the edges
    ]
    let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: touches.count * TouchFrame.stride, alignment: 8)
    defer { buffer.deallocate() }
    buffer.initializeMemory(as: UInt8.self, repeating: 0)
    for (index, touch) in touches.enumerated() {
        let base = index * TouchFrame.stride
        buffer.storeBytes(of: touch.state, toByteOffset: base + TouchFrame.stateOffset, as: Int32.self)
        buffer.storeBytes(of: touch.x, toByteOffset: base + TouchFrame.xOffset, as: Float.self)
        buffer.storeBytes(of: touch.y, toByteOffset: base + TouchFrame.yOffset, as: Float.self)
    }
    #expect(TouchFrame.fingerCount(buffer.baseAddress, count: touches.count) == 3)
    #expect(TouchFrame.fingerCount(nil, count: 0) == 0)
}
