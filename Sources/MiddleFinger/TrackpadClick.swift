import Foundation

/// Whether three fingers on a trackpad make a middle click.
enum TrackpadClick {
    private static let defaultsKey = "trackpadClick"

    /// The user's choice. On unless they turned it off.
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    /// With three-finger drag on, macOS turns three-finger swipes into left-button drags.
    /// We can't tell those from real presses, so we leave the trackpad alone.
    static var isBlockedByThreeFingerDrag: Bool { isOn("TrackpadThreeFingerDrag") }

    static var isActive: Bool { isEnabled && !isBlockedByThreeFingerDrag }

    /// Taps count only for people who use Tap to Click, and not if a three-finger tap already means Look Up.
    static var isTapActive: Bool { isActive && isOn("Clicking") && !isOn("TrackpadThreeFingerTapGesture") }

    /// Reads a macOS trackpad setting. Some are numbers, where 0 is off.
    private static func isOn(_ key: String) -> Bool {
        // Built-in and Bluetooth trackpads store their settings separately.
        ["com.apple.AppleMultitouchTrackpad", "com.apple.driver.AppleBluetoothMultitouch.trackpad"].contains { domain in
            CFPreferencesAppSynchronize(domain as CFString)  // Picks up changes made in System Settings.
            let value = CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? NSNumber
            return value.map { $0.intValue != 0 } ?? false
        }
    }
}
