// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MiddleFinger",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MiddleFinger",
            linkerSettings: [
                .unsafeFlags(["-F/System/Library/PrivateFrameworks"]),
                .linkedFramework("MultitouchSupport"),
            ]
        ),
        .testTarget(name: "MiddleFingerTests", dependencies: ["MiddleFinger"]),
    ],
    swiftLanguageModes: [.v5]
)
