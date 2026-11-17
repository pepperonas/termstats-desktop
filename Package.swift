// swift-tools-version: 6.0
import PackageDescription

// Run Scripts/build_core.sh first: DesktopCore links core/target/release/libtermstats_desktop_core.a
// (the path is relative to the package root, so swift build/run are run from there).
let package = Package(
    name: "TermstatsDesktop",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DesktopCore", targets: ["DesktopCore"]),
        .executable(name: "Probe", targets: ["Probe"]),
        .executable(name: "DesktopTests", targets: ["DesktopTests"])
    ],
    targets: [
        .target(name: "CTermstatsCore", path: "Sources/CTermstatsCore"),
        .target(
            name: "DesktopCore",
            dependencies: ["CTermstatsCore"],
            path: "Sources/DesktopCore",
            linkerSettings: [
                .unsafeFlags(["-Lcore/target/release"]),
                .linkedLibrary("termstats_desktop_core"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation")
            ]
        ),
        .executableTarget(name: "Probe", dependencies: ["DesktopCore"], path: "Sources/Probe"),
        .executableTarget(name: "DesktopTests", dependencies: ["DesktopCore", "CTermstatsCore"],
                          path: "Tests/DesktopTests")
    ]
)
