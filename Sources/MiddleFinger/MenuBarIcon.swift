import AppKit

/// The menu bar icon the user picked. The raw value is the SVG's name in the app's resources.
enum MenuBarIcon: String, CaseIterable {
    case standard = "MenuBarIcon"
    case middleFinger = "MenuBarIcon-Salute"

    private static let defaultsKey = "menuBarIcon"

    static var selected: MenuBarIcon {
        get { UserDefaults.standard.string(forKey: defaultsKey).flatMap(MenuBarIcon.init) ?? .standard }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }

    var title: String {
        switch self {
        case .standard: "Default"
        case .middleFinger: "Middle Finger"
        }
    }

    var image: NSImage? {
        let image = Bundle.main.image(forResource: rawValue)
        image?.isTemplate = true  // Lets the menu bar pick the colour.
        image?.accessibilityDescription = "MiddleFinger"
        return image
    }
}
