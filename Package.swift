// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SmartKeyboard",
    platforms: [
        .iOS(.v13),
        .macOS(.v10_15)
    ],
    products: [
        .library(
            name: "SmartKeyboard",
            targets: ["SmartKeyboard"]
        )
    ],
    targets: [
        .target(
            name: "SmartKeyboard"
        ),
        .testTarget(
            name: "SmartKeyboardTests",
            dependencies: ["SmartKeyboard"]
        )
    ]
)
