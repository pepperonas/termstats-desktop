// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "Spike",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "Spike", path: "Sources/Spike")]
)
