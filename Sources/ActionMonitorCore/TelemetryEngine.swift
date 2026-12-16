public typealias Metrics = TelemetrySources

public struct TelemetrySources: OptionSet, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let cpu = Self(rawValue: 1)
    public static let temperature = Self(rawValue: 2)
    public static let power = Self(rawValue: 4)
    public static let cpuPower = Self(rawValue: 16)
    public static let thermal = Self(rawValue: 8)
    public static let memory = Self(rawValue: 32)
    public static let all: Self = [.cpu, .temperature, .power, .thermal, .cpuPower, .memory]
    fileprivate var readsEnergy: Bool { contains(.power) || contains(.cpuPower) }
}

public struct TelemetryFrame: Sendable {
    public let cpu: CPUUsageReading?
    public let temperature: TemperatureReading?
    public let power: PowerReading?
    public let memory: MemoryUsageReading?
    public let thermal: ThermalLevel?
}

/// Owns hardware clients and serializes access to their baselines.
/// Call resetBaseline() when suspending the scheduler or waking from sleep.
public actor TelemetryEngine {
    public nonisolated let topology: HardwareTopology
    private lazy var cpu = CPUUsageSampler(topology: topology)
    private lazy var smc = SMCConnection()
    private lazy var temperature = TemperatureSampler(topology: topology, smc: smc)
    private lazy var energy = EnergyRateSampler()
    private lazy var power = PowerSampler(smc: smc, energy: energy)
    private var previousMetrics: Metrics = []

    private let readMemory: @Sendable () -> MemoryUsageReading?

    public init() { self.init(readMemory: MemoryUsageSampler.sample) }

    init(readMemory: @escaping @Sendable () -> MemoryUsageReading?) {
        self.readMemory = readMemory
        topology = TopologyProvider.current
    }

    public func resetBaseline() {
        if previousMetrics.contains(.cpu) { cpu.resetBaseline() }
        if previousMetrics.readsEnergy { energy.resetBaseline() }
        previousMetrics = []
    }

    public func sample(_ metrics: Metrics = .all) -> TelemetryFrame {
        let stopped = previousMetrics.subtracting(metrics)
        if stopped.contains(.cpu) { cpu.resetBaseline() }
        if previousMetrics.readsEnergy && !metrics.readsEnergy { energy.resetBaseline() }
        previousMetrics = metrics
        return TelemetryFrame(cpu: metrics.contains(.cpu) ? cpu.sample() : nil,
            temperature: metrics.contains(.temperature) ? temperature.sample() : nil,
            power: powerReading(for: metrics),
            memory: metrics.contains(.memory) ? readMemory() : nil,
            thermal: metrics.contains(.thermal) ? .current : nil)
    }

    private func powerReading(for metrics: Metrics) -> PowerReading? {
        if metrics.contains(.power) { return power.sample() }
        guard metrics.contains(.cpuPower) else { return nil }
        return PowerReading(cpuWatts: energy.sample().cpu, gpuWatts: nil, systemWatts: nil,
                            batteryWatts: nil, batteryState: nil, batteryPercent: nil)
    }
}
