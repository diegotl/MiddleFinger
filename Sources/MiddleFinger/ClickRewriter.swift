import CoreGraphics

/// Turns a physical click into a middle click when three fingers rest on the mouse or trackpad.
struct ClickRewriter {
    static let requiredFingers = 3

    static let eventMask: CGEventMask = [
        CGEventType.leftMouseDown, .leftMouseUp, .leftMouseDragged,
        .rightMouseDown, .rightMouseUp, .rightMouseDragged,
    ].reduce(0) { $0 | (1 << $1.rawValue) }

    /// Decided on mouse-down and kept until mouse-up, so lifting a finger mid-click
    /// can't produce a middle-down followed by a left-up.
    private var isMiddleClick = false

    /// `fingers` is only read on mouse-down.
    mutating func rewrite(_ event: CGEvent, type: CGEventType, fingers: @autoclosure () -> Int) {
        switch type {
        // Three fingers can register as either button, depending on where they rest.
        case .leftMouseDown, .rightMouseDown:
            isMiddleClick = fingers() == Self.requiredFingers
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

    /// Sends a whole middle click at the pointer, with any modifier keys being held.
    static func postMiddleClick() {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let location = CGEvent(source: source)?.location else { return }
        for type in [CGEventType.otherMouseDown, .otherMouseUp] {
            let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: location, mouseButton: .center)
            event?.setIntegerValueField(.mouseEventClickState, value: 1)
            event?.post(tap: .cghidEventTap)
        }
    }

    /// Call when clicks may go past unseen. If a middle click is in progress, its mouse-up could be one of
    /// them, so this returns a middle-up to post. The real mouse-up, if it still reaches us, stays as it is.
    mutating func interrupt() -> CGEvent? {
        guard isMiddleClick else { return nil }
        isMiddleClick = false
        return CGEvent(
            mouseEventSource: nil, mouseType: .otherMouseUp,
            mouseCursorPosition: CGEvent(source: nil)?.location ?? .zero, mouseButton: .center)
    }

    private func makeMiddle(_ event: CGEvent, _ type: CGEventType) {
        event.type = type
        event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(CGMouseButton.center.rawValue))
    }
}
