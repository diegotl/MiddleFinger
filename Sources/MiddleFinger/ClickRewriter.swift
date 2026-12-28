import CoreGraphics

/// Turns a physical click into a middle click when enough fingers rest on the mouse.
struct ClickRewriter {
    static let requiredFingers = 3

    static let eventMask: CGEventMask = [
        CGEventType.leftMouseDown, .leftMouseUp, .leftMouseDragged,
        .rightMouseDown, .rightMouseUp, .rightMouseDragged,
    ].reduce(0) { $0 | (1 << $1.rawValue) }

    /// Decided on mouse-down and kept until mouse-up, so lifting a finger mid-click
    /// can't produce a middle-down followed by a left-up.
    private var isMiddleClick = false

    mutating func rewrite(_ event: CGEvent, type: CGEventType, fingers: Int) {
        switch type {
        // Three fingers can register as either button, depending on where they rest.
        case .leftMouseDown, .rightMouseDown:
            isMiddleClick = fingers == Self.requiredFingers
            if isMiddleClick { makeMiddle(event, .otherMouseDown) }
        case .leftMouseDragged, .rightMouseDragged:
            if isMiddleClick { makeMiddle(event, .otherMouseDragged) }
        case .leftMouseUp, .rightMouseUp:
            if isMiddleClick { makeMiddle(event, .otherMouseUp) }
            isMiddleClick = false
        default:
            break
        }
    }

    private func makeMiddle(_ event: CGEvent, _ type: CGEventType) {
        event.type = type
        event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(CGMouseButton.center.rawValue))
    }
}
