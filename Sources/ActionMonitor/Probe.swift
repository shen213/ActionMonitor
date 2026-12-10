import ActionMonitorCore
import AppKit

@main
enum ActionMonitor {
    @MainActor static func main() async throws {
        let arguments = CommandLine.arguments.dropFirst()
        if arguments.isEmpty {
            runMenuBar()
            return
        }
        guard arguments.elementsEqual(["--probe"]) else {
            print("Usage: ActionMonitor --probe")
            if !arguments.isEmpty && !arguments.elementsEqual(["--help"]) { exit(64) }
            return
        }
        // Exercise the same bundle gate and read-only status as the settings view.
        let login = LoginItemModel()
        login.refresh()
        if login.isAppBundle {
            print("login-item settings: available (bundle=\(Bundle.main.bundleIdentifier ?? "—"), status=\(login.status.rawValue))")
        } else {
            print("login-item settings: requires app bundle")
        }

        let engine = TelemetryEngine()
        let topology = engine.topology
        print("\(topology.chip) | physical=\(topology.physicalCores.map(String.init) ?? "—") logical=\(topology.logicalCPUs)")
        print("levels:", topology.levels.map { "\($0.name) × \($0.physicalCores)" }.joined(separator: ", "))
        if let groups = topology.groups {
            print("logical IDs: performance=\(groups.performanceIDs) efficiency=\(groups.efficiencyIDs)")
        }
        for index in 1...2 {
            if index == 2 { try await Task.sleep(for: .seconds(1)) }
            let frame = await engine.sample()
            let cpu = frame.cpu, temperature = frame.temperature, power = frame.power
            print("frame \(index) | CPU \(value(cpu?.totalPercent, "%")) | P \(value(cpu?.performancePercent, "%")) | E \(value(cpu?.efficiencyPercent, "%"))")
            if let memory = frame.memory {
                print("  memory: \(memoryGB(memory.usedBytes)) / \(memoryGB(memory.totalBytes)) GB (\(display(memory.usagePercent))%)")
            } else { print("  memory: —") }
            print("  CPU temperature: \(value(temperature?.celsius, " °C")) \(temperature.map { "[\($0.source.rawValue) \($0.point), hottest sampled]" } ?? "") | thermal: \(frame.thermal?.rawValue ?? "—")")
            print("  CPU \(value(power?.cpuWatts, " W")) | GPU \(value(power?.gpuWatts, " W")) | system (PSTR) \(value(power?.systemWatts, " W"))")
            print("  battery \(value(power?.batteryWatts, " W")) | \(power?.batteryState?.rawValue ?? "—") | \(value(power?.batteryPercent, "%"))")
        }
    }

    @MainActor private static func runMenuBar() {
        let app = NSApplication.shared
        let delegate = MenuBarController()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private static func value(_ number: Double?, _ suffix: String) -> String {
        number.map { String(format: "%.2f", $0) + suffix } ?? "—"
    }
}
