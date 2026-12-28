import simd

/// Spots a quick three-finger tap on one trackpad. macOS sends no click for these, even with Tap to Click on.
struct TapRecognizer {
    /// From the first finger landing to the last one lifting, in seconds.
    static let maxDuration = 0.35
    /// In millimetres. Further than this is a swipe.
    static let maxMovement: Float = 4

    private var began: Double?
    private var landings: [Int32: SIMD2<Float>] = [:]
    private var mostFingersAtOnce = 0
    private var isCancelled = false

    /// Call on a real click, so pressing the trackpad doesn't also count as a tap.
    mutating func cancel() {
        if began != nil { isCancelled = true }
    }

    /// Returns true on the frame that completes a tap.
    mutating func update(_ touches: [Touch], at time: Double) -> Bool {
        let touching = touches.filter(\.isTouching)
        guard !touching.isEmpty else {
            defer { self = TapRecognizer() }
            guard let began, !isCancelled else { return false }
            let required = ClickRewriter.requiredFingers
            return landings.count == required && mostFingersAtOnce == required && time - began <= Self.maxDuration
        }
        if began == nil { began = time }
        for touch in touching {
            if let landing = landings[touch.id] {
                if simd_distance(landing, touch.position) > Self.maxMovement { isCancelled = true }
            } else if touch.isFinger(on: .trackpad) {
                landings[touch.id] = touch.position
            }
        }
        mostFingersAtOnce = max(mostFingersAtOnce, touching.count { landings[$0.id] != nil })
        return false
    }
}
