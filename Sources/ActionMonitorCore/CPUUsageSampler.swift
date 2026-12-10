import Darwin

struct CPUTicks {
    let user, system, idle, nice: UInt32

    func delta(from old: Self) -> (busy: UInt64, total: UInt64) {
        // Mach tick counters are unsigned 32-bit counters and can wrap.
        let busy = UInt64(user &- old.user) + UInt64(system &- old.system) + UInt64(nice &- old.nice)
        return (busy, busy + UInt64(idle &- old.idle))
    }
}

public final class CPUUsageSampler {
    private let topology: HardwareTopology
    private let readTicks: () -> [CPUTicks]?
    private var previous: [CPUTicks]?

    public convenience init(topology: HardwareTopology) {
        self.init(topology: topology, readTicks: Self.machTicks)
    }

    init(topology: HardwareTopology, readTicks: @escaping () -> [CPUTicks]?) {
        self.topology = topology
        self.readTicks = readTicks
    }

    private static func machTicks() -> [CPUTicks]? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var count: natural_t = 0
        var pointer: processor_info_array_t?
        var words: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &pointer, &words) == KERN_SUCCESS,
              let pointer else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: pointer)),
                          vm_size_t(words) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        let stride = Int(CPU_STATE_MAX)
        guard count > 0, Int(words) == Int(count) * stride else { return nil }
        return (0..<Int(count)).map { cpu in
            func tick(_ state: Int32) -> UInt32 { UInt32(bitPattern: pointer[cpu * stride + Int(state)]) }
            return CPUTicks(user: tick(CPU_STATE_USER), system: tick(CPU_STATE_SYSTEM),
                            idle: tick(CPU_STATE_IDLE), nice: tick(CPU_STATE_NICE))
        }
    }

    public func resetBaseline() { previous = nil }

    public func sample() -> CPUUsageReading? {
        let current = readTicks()
        defer { previous = current }
        guard let current, let previous, current.count == previous.count else { return nil }
        let deltas = zip(current, previous).map { $0.delta(from: $1) }
        func percent(_ ids: some Sequence<Int>) -> Double? {
            var busy: UInt64 = 0, total: UInt64 = 0
            for id in ids {
                busy += deltas[id].busy
                total += deltas[id].total
            }
            return total > 0 ? 100 * Double(busy) / Double(total) : nil
        }
        guard let total = percent(current.indices) else { return nil }
        let groups = current.count == topology.logicalCPUs ? topology.groups : nil
        return CPUUsageReading(totalPercent: total,
            performancePercent: groups.flatMap { percent($0.performanceIDs) },
            efficiencyPercent: groups.flatMap { percent($0.efficiencyIDs) })
    }
}
