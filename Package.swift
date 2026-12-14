// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ScreenShelf",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "ScreenShelf",
            path: "Sources/ScreenShelf"
        ),
        .testTarget(
            name: "ScreenShelfTests",
            dependencies: ["ScreenShelf"],
            path: "Tests/ScreenShelfTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
