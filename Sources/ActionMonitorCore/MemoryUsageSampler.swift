import Darwin
import CHardwareBridge

public struct MemoryUsageReading: Sendable {
    public let totalBytes, usedBytes, appBytes, wiredBytes, compressedBytes: UInt64
    public let pressureLevel: Int?
    public var availableBytes: UInt64 { totalBytes - usedBytes }
    public var usagePercent: Double { totalBytes == 0 ? 0 : 100 * (Double(usedBytes) / Double(totalBytes)) }

    init(totalBytes: UInt64, internalPages: UInt32, purgeable: UInt32, wired: UInt32,
         compressed: UInt32, pageSize: UInt32, pressureLevel: Int? = nil) {
        self.totalBytes = totalBytes
        self.pressureLevel = pressureLevel
        let appPages = internalPages - min(internalPages, purgeable)
        appBytes = UInt64(appPages) * UInt64(pageSize)
        wiredBytes = UInt64(wired) * UInt64(pageSize)
        compressedBytes = UInt64(compressed) * UInt64(pageSize)
        // Deduct each component from the remaining capacity to avoid overflowing the sum.
        var remaining = totalBytes
        for bytes in [appBytes, wiredBytes, compressedBytes] { remaining -= min(remaining, bytes) }
        usedBytes = totalBytes - remaining
    }
}

public enum MemoryUsageSampler {
    static let totalBytes: UInt64? = {
        var total: UInt64 = 0
        var size = MemoryLayout.size(ofValue: total)
        guard sysctlbyname("hw.memsize", &total, &size, nil, 0) == 0, total > 0 else { return nil }
        return total
    }()

    public static func sample() -> MemoryUsageReading? {
        guard let totalBytes, let pageSize = UInt32(exactly: am_kernel_page_size()), pageSize > 0 else { return nil }
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var stats = vm_statistics64_data_t()
        let capacity = Int(AM_VM_STATISTICS_WORDS)
        var count = mach_msg_type_number_t(capacity)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.stride) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, count == capacity else { return nil }
        return MemoryUsageReading(totalBytes: totalBytes, internalPages: stats.internal_page_count,
            purgeable: stats.purgeable_count, wired: stats.wire_count,
            compressed: stats.compressor_page_count, pageSize: pageSize,
            pressureLevel: positiveSysctlInt("kern.memorystatus_vm_pressure_level"))
    }
}
