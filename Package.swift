// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Denoback",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Denoback",
            path: "Sources/Denoback",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
