// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "JoystickAI",
    products: [.executable(name: "joystick-ai", targets: ["JoystickOmarchy"])],
    targets: [
        // Pure, testable logic; Foundation only.
        .target(name: "JoystickCore", swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(name: "CLinuxInput"),
        // evdev, uinput, Hyprland and the local sockets. Swift 5 mode: isolation comes from explicit queues.
        .executableTarget(
            name: "JoystickOmarchy",
            dependencies: ["JoystickCore", "CLinuxInput"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "JoystickCoreTests",
            dependencies: ["JoystickCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
