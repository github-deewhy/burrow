// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Burrow",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Burrow",
            path: "Sources/Burrow"
        )
    ]
)
