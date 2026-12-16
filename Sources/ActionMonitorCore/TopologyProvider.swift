import Foundation
import IOKit

func registryProperty(_ service: io_registry_entry_t, _ key: String) -> Any? {
    IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
}

func positiveSysctlInt(_ key: String) -> Int? {
    var value: Int32 = 0
    var size = MemoryLayout.size(ofValue: value)
    guard sysctlbyname(key, &value, &size, nil, 0) == 0, size == MemoryLayout<Int32>.size,
          value > 0 else { return nil }
    return Int(value)
}

public enum TopologyProvider {
    static let current = read()

    private static func string(_ key: String) -> String? {
        var size = 0
        guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(key, &bytes, &size, nil, 0) == 0 else { return nil }
        return String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
    }

    private static func deviceTreeCPUs() -> [(Int, String)] {
        let parent = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard parent != 0 else { return [] }
        defer { IOObjectRelease(parent) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(parent, "IODeviceTree", &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [(Int, String)] = []
        while case let child = IOIteratorNext(iterator), child != 0 {
            defer { IOObjectRelease(child) }
            guard let id = registryProperty(child, "logical-cpu-id") as? NSNumber,
                  let bytes = registryProperty(child, "cluster-type") as? Data else { continue }
            result.append((id.intValue, String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)))
        }
        return result
    }

    static func verifiedGroups(count: Int, levels: [PerformanceLevel], nodes: [(Int, String)]) -> CoreGroups? {
        guard levels.count == 2,
              let efficiency = levels.first(where: { $0.name == "Efficiency" }),
              let performance = levels.first(where: { ["Performance", "Super"].contains($0.name) }),
              nodes.count == count, Set(nodes.map(\.0)) == Set(0..<count) else { return nil }
        let e = nodes.filter { $0.1 == "E" }.map(\.0).sorted()
        let p = nodes.filter { $0.1 == "P" }.map(\.0).sorted()
        guard e.count == efficiency.logicalCPUs, p.count == performance.logicalCPUs,
              e.count + p.count == count else { return nil }
        return CoreGroups(performanceIDs: p, efficiencyIDs: e)
    }

    public static func read() -> HardwareTopology {
        let count = positiveSysctlInt("hw.logicalcpu") ?? ProcessInfo.processInfo.processorCount
        let levelCount = positiveSysctlInt("hw.nperflevels") ?? 0
        let levels: [PerformanceLevel] = (0..<levelCount).compactMap { index in
            let prefix = "hw.perflevel\(index)."
            guard let name = string(prefix + "name"), let physical = positiveSysctlInt(prefix + "physicalcpu"),
                  let logical = positiveSysctlInt(prefix + "logicalcpu") else { return nil }
            return PerformanceLevel(name: name, physicalCores: physical, logicalCPUs: logical)
        }
        let groups = levels.count == levelCount && levelCount == 2
            ? verifiedGroups(count: count, levels: levels, nodes: deviceTreeCPUs()) : nil
        return HardwareTopology(chip: string("machdep.cpu.brand_string") ?? "Unknown CPU",
            model: string("hw.model"), physicalCores: positiveSysctlInt("hw.physicalcpu"),
            logicalCPUs: count, levels: levels, groups: groups)
    }
}
