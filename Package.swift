// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Switcher",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Switcher", targets: ["Switcher"]),
        .executable(name: "SwitcherWatchdog", targets: ["SwitcherWatchdog"]),
        .library(name: "SwitcherCore", targets: ["SwitcherCore"]),
    ],
    targets: [
        .target(
            name: "SwitcherCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "Switcher",
            dependencies: ["SwitcherCore"],
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .executableTarget(
            name: "SwitcherWatchdog",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.linkedFramework("CoreGraphics")]
        ),
        .testTarget(
            name: "SwitcherCoreTests",
            dependencies: ["SwitcherCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SwitcherTests",
            dependencies: ["Switcher", "SwitcherCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
