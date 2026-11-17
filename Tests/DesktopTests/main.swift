import Foundation

// Homemade runner (no XCTest needed): each suite's run() registers its tests, the process exits
// non-zero when one fails. Run with `swift run DesktopTests` from the package root, after
// Scripts/build_core.sh.
if CommandLine.arguments.contains("--bench") {
    BlitBenchmark.run()
    exit(0)
}
print("Starting termstats-desktop test suite...")
let start = CFAbsoluteTimeGetCurrent()

CoreBridgeTests.run()
GridMetricsTests.run()
BlitterTests.run()
SettingsTests.run()
SettingsStoreTests.run()
TickPolicyTests.run()
TickMachineTests.run()
DownmixTests.run()
AudioFeedTests.run()
AppSupportTests.run()
BlitGoldenTests.run()
MemoryWiringTests.run()
FinalWaveTests.run()

print(String(format: "Total test suite time: %.2f ms", (CFAbsoluteTimeGetCurrent() - start) * 1000))
exit(TestRunner.shared.report() ? 0 : 1)
