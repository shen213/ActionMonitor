// swift-tools-version: 6.0
import Foundation
import PackageDescription

// Standalone CLT 26 ships Testing.framework but SwiftPM supplies -I/-L
// instead of -F. Xcode toolchains already provide the framework search path.
let cltFrameworks = "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
var testSwiftSettings: [SwiftSetting] = []
var testLinkerSettings: [LinkerSetting] = []
#if !canImport(Testing)
if FileManager.default.fileExists(atPath: cltFrameworks + "/Testing.framework/Testing") {
    // SwiftPM propagates joined -I flags to its generated test runner.
    testSwiftSettings = [.unsafeFlags(["-I" + cltFrameworks + "/Testing.framework/Modules", "-F", cltFrameworks])]
    testLinkerSettings = [.linkedFramework("Testing"), .unsafeFlags([
        "-F", cltFrameworks, "-Xlinker", "-rpath", "-Xlinker", cltFrameworks,
        "-Xlinker", "-rpath", "-Xlinker", cltFrameworks + "/../usr/lib"
    ])]
}
#endif

let package = Package(
    name: "ActionMonitor",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "ActionMonitorCore", targets: ["ActionMonitorCore"]),
        .executable(name: "ActionMonitor", targets: ["ActionMonitor"])
    ],
    targets: [
        .target(name: "CHardwareBridge", linkerSettings: [
            .linkedFramework("IOKit"), .linkedFramework("CoreFoundation")
        ]),
        .target(name: "ActionMonitorCore", dependencies: ["CHardwareBridge"]),
        .executableTarget(name: "ActionMonitor", dependencies: ["ActionMonitorCore"]),
        .testTarget(name: "ActionMonitorCoreTests", dependencies: ["ActionMonitorCore"],
                    swiftSettings: testSwiftSettings, linkerSettings: testLinkerSettings)
    ]
)
