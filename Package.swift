// swift-tools-version: 6.0
import PackageDescription

// Run Scripts/build_core.sh first: DesktopCore links core/target/release/libtermstats_desktop_core.a
// (the path is relative to the package root, so swift build/run are run from there).
let package = Package(
    name: "TermstatsDesktop",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DesktopCore", targets: ["DesktopCore"]),
        .executable(name: "TermstatsDesktop", targets: ["TermstatsDesktop"]),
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
                .linkedFramework("CoreFoundation"),
                .linkedFramework("CoreText"),
                .linkedFramework("AppKit"),
                .linkedFramework("AVFAudio"),
                .linkedFramework("CoreAudio")
            ]
        ),
        .executableTarget(
            name: "TermstatsDesktop",
            dependencies: ["DesktopCore"],
            path: "Sources/TermstatsDesktop",
            exclude: ["Resources/Info.plist", "Resources/de.lproj", "Resources/AppIcon.icns"],   // bundled by the app build script, not SwiftPM resources
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("IOSurface"),
                .linkedFramework("IOKit"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("AVFoundation")
            ]
        ),
        .executableTarget(name: "Probe", dependencies: ["DesktopCore"], path: "Sources/Probe"),
        .executableTarget(name: "DesktopTests", dependencies: ["DesktopCore", "CTermstatsCore"],
                          path: "Tests/DesktopTests")
    ]
)
