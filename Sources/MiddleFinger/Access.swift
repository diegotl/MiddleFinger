import AppKit
import SwiftUI

/// The permission to change other apps' clicks.
enum Access {
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    static var isGranted: Bool {
        // From macOS 27.3, AXIsProcessTrusted() is also true when only some apps are allowed.
        if #available(macOS 27.3, *) {
            return AXIsProcessTrustedWithOptions([
                kAXTrustedCheckOptionTargetBundleIdentifier as String: kAXTrustedCheckTargetAllApplications as String
            ] as CFDictionary)
        }
        return AXIsProcessTrusted()
    }

    /// Makes the app known to System Settings. Before macOS 27.3 this also shows the system prompt;
    /// from 27.3 the system drops that prompt for apps without Apple's assistive-technology
    /// entitlement, which is why `AccessView` exists.
    static func request() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
    }
}

struct AccessView: View {
    private var steps: [String] {
        if #available(macOS 27.3, *) {
            return [
                "Open System & App Protection Override in Privacy & Security.",
                "Click + and choose MiddleFinger. If it isn't listed, use Show App in Finder to locate it.",
                "Click Override System Protections. Choose Apps isn't enough, as clicks can go to any app.",
                "Click OK on each item, then Allow System & App Protection Override.",
            ]
        }
        return ["Open Accessibility in Privacy & Security.", "Turn on MiddleFinger."]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("MiddleFinger needs your permission", systemImage: "computermouse.fill")
                .font(.headline)
            Text("It needs to change mouse clicks in other apps, so a three-finger click becomes a middle click.")
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    Text("\(index + 1). \(step)")
                }
            }
            Text("macOS lists everything an app with this permission could do. This app only reads and changes mouse clicks. This window closes once access is granted.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Button("Show App in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }
                Spacer()
                Button("Open System Settings") { NSWorkspace.shared.open(Access.settingsURL) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 440)
    }
}
