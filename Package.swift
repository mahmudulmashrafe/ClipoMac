// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClipoMac",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "ClipoMac",
            path: "Sources/ClipoMac"
        )
    ]
)
